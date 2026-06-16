// ignore_for_file: dangling_library_doc_comments
/// background_service.dart
///
/// Zero-Trust Financial Telemetry System — Background Isolate
/// ───────────────────────────────────────────────────────────
/// Sets up the Flutter background isolate that keeps the full
/// parse → encrypt → upload pipeline alive even when the app is
/// backgrounded, minimised, or the screen is off.
///
/// Complete data-flow architecture:
///
///   ┌──────────────────────────────────────────────────────────┐
///   │  Android OS                                              │
///   │    ↓  SMS_RECEIVED broadcast (priority 999)              │
///   │  SmsReceiver  (BroadcastReceiver — Java/Kotlin)          │
///   │    ↓  invoke('processSms', {sender, body})               │
///   │  Background Isolate                                      │
///   │    ↓  Stage 1: SmsParser.looksLikeBankSms()   FILTER     │
///   │    ↓  Stage 2: SmsParser.parse()               PARSE     │
///   │    ↓  Stage 3: EncryptionService.encrypt()     ENCRYPT   │
///   │    ↓  Stage 4: IngestClient.post()   (retry)   UPLOAD    │
///   │  Backend /api/ingest  (blind — sees only ciphertext)     │
///   └──────────────────────────────────────────────────────────┘
///
/// The Main Isolate (UI thread) is never blocked.
/// The background isolate owns the [TelemetryPipeline] singleton
/// for its entire lifetime.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_background_service/flutter_background_service.dart';
// Explicit import required for AndroidForegroundType to resolve on Android.
// Without this the AOT compiler cannot find the enum at tree-shake time.
import 'package:flutter_background_service_android/flutter_background_service_android.dart';
import 'package:telephony/telephony.dart';

import 'encryption_service.dart';
import 'ingest_client.dart';
import 'telemetry_pipeline.dart';

// ── Isolate entry-point ─────────────────────────────────────────

/// Top-level entry-point for the background isolate.
///
/// Annotated with @pragma('vm:entry-point') to prevent the AOT
/// compiler from tree-shaking this function out of release builds.
///
/// Called by [flutter_background_service] on Android when the
/// foreground service starts. Also used as the iOS onForeground
/// handler (iOS foreground mode only — see iOS section below).
@pragma('vm:entry-point')
void onBackgroundIsolateStart(ServiceInstance service) {
  // NOTE: Do NOT call WidgetsFlutterBinding.ensureInitialized() or
  // DartPluginRegistrant.ensureInitialized() here.
  // flutter_background_service already bootstraps the isolate before
  // invoking this callback; calling them again corrupts the foreground-
  // service notification and triggers a FATAL EXCEPTION on Android 14.

  // ── Initialise the pipeline ──────────────────────────────────
  // Runs once for the lifetime of this isolate.
  // A nullable variable is used so that pipeline errors don't crash
  // the isolate — SMS events are simply discarded if init fails.
  TelemetryPipeline? pipeline;

  // initialise() is async; we fire-and-forget into the event loop
  // so we don't block the isolate startup sequence.
  Future<void> initPipeline() async {
    try {
      final encryption = await EncryptionService.create();
      pipeline = TelemetryPipeline(
        encryption: encryption,
        ingest: IngestClient(),
      );
      debugPrint('[bg_isolate] TelemetryPipeline ready.');
    } catch (e, st) {
      debugPrint('[bg_isolate] Pipeline init FAILED: $e\n$st');
    }
  }

  initPipeline(); // intentionally not awaited — non-blocking startup

  // ── Control events from main isolate ────────────────────────

  service.on('stopService').listen((_) async {
    debugPrint('[bg_isolate] Stopping service…');
    pipeline?.dispose();
    await service.stopSelf();
  });

  // ── SMS processing loop ──────────────────────────────────────

  service.on('processSms').listen((data) async {
    if (data == null) return;

    final sender = data['sender'] as String? ?? 'UNKNOWN';
    final body   = data['body']   as String? ?? '';

    if (pipeline == null) {
      // Pipeline not yet ready (still initialising) or init failed.
      // The SMS is dropped — the device will process the next one.
      debugPrint('[bg_isolate] Pipeline not ready — SMS dropped.');
      return;
    }

    // ignore: avoid_print — these prints are intentional debug probes for
    // USB logcat visibility on physical devices; remove before shipping.
    try {
      final result = await pipeline!.process(sender, body);

      // Pattern-match the sealed result for structured logging.
      switch (result) {
        case PipelineSuccess(:final transactionId):
          print('BACKGROUND POST SUCCESS'); // visible in USB logcat
          debugPrint('[bg_isolate] ✓ Ingested: $transactionId');

        case PipelineRejectedBySender(:final sender):
          // Expected noise — no-op at info level.
          debugPrint('[bg_isolate] Skipped non-bank sender: $sender');

        case PipelineNotFinancial():
          debugPrint('[bg_isolate] Skipped non-financial SMS.');

        case PipelineEncryptionError(:final reason):
          print('BACKGROUND POST ERROR: encryption — $reason');
          debugPrint('[bg_isolate] ✗ Encryption error: $reason');

        case PipelineTransportError(:final reason, :final statusCode):
          print('BACKGROUND POST ERROR: transport — '
              '${statusCode ?? "network"} $reason');
          debugPrint(
            '[bg_isolate] ✗ Transport failed '
            '(${statusCode ?? "network"}): $reason',
          );
      }
    } catch (e, st) {
      // Catches any exception that escapes TelemetryPipeline — e.g. a
      // platform-channel failure inside the background isolate.
      print('BACKGROUND POST ERROR: $e');
      debugPrint('[bg_isolate] ✗ Unhandled pipeline exception: $e\n$st');
    }
  });
}

// ── Service configuration ────────────────────────────────────────

/// Configures and starts the background service.
/// Must be called from [main] before [runApp], after
/// [WidgetsFlutterBinding.ensureInitialized].
Future<void> initBackgroundService() async {
  final service = FlutterBackgroundService();

  await service.configure(
    // ── Android ─────────────────────────────────────────────────
    androidConfiguration: AndroidConfiguration(
      onStart: onBackgroundIsolateStart,
      autoStart: true,

      // Foreground service keeps the process alive on Android 8+.
      isForegroundMode: true,

      // ── Notification binding ────────────────────────────────────
      // notificationChannelId MUST exactly match the AndroidNotificationChannel
      // id created in main() via flutter_local_notifications BEFORE
      // service.configure() is called. Both sides use 'my_foreground'.
      notificationChannelId: 'my_foreground',
      initialNotificationTitle: 'Payment Tracker',
      initialNotificationContent: 'Monitoring for bank alerts…',

      // foregroundServiceNotificationId must be a non-zero integer.
      // Android uses this id when calling startForeground(id, notification).
      foregroundServiceNotificationId: 888,

      // Android 14 (API 34) requires the foreground service type to be
      // declared both here and in AndroidManifest.xml
      // (android:foregroundServiceType="dataSync").
      foregroundServiceTypes: [AndroidForegroundType.dataSync],
    ),

    // ── iOS (background fetch only) ──────────────────────────────
    // iOS does not support persistent foreground services.
    // Full SMS interception on iOS requires CallKit / a notification
    // service extension and is out-of-scope for this milestone.
    iosConfiguration: IosConfiguration(
      autoStart: true,
      onForeground: onBackgroundIsolateStart,
      onBackground: _iosBackgroundFetch,
    ),
  );

  await service.startService();
  debugPrint('[main] Background service started.');
}

/// iOS background-fetch callback.
@pragma('vm:entry-point')
Future<bool> _iosBackgroundFetch(ServiceInstance service) async {
  // No WidgetsFlutterBinding / DartPluginRegistrant calls — the
  // flutter_background_service isolate is already initialised.
  return true;
}

// ── Telephony integration ────────────────────────────────────────

/// Top-level callback invoked by the [telephony] package when an SMS
/// arrives on the platform's background thread.
///
/// Must be a top-level function (not a closure or instance method)
/// because it is called directly by the Android platform layer.
///
/// Bridges the SMS into the background isolate's event bus via
/// [FlutterBackgroundService.invoke].
@pragma('vm:entry-point')
void onSmsBackgroundReceived(SmsMessage message) {
  final sender = message.address ?? 'UNKNOWN';
  final body   = message.body   ?? '';

  // Hand off to the background isolate — this returns immediately.
  FlutterBackgroundService().invoke('processSms', {
    'sender': sender,
    'body':   body,
  });
}

// ── Legacy stub (retained for SmsParser filter tests) ───────────

/// Direct handler kept for in-process calls (e.g. debug triggers from
/// the UI). In production all processing goes through the pipeline.
@visibleForTesting
Future<void> handleIncomingSmsForTesting({
  required String sender,
  required String body,
  required TelemetryPipeline pipeline,
}) =>
    pipeline.process(sender, body).then((r) => debugPrint('[test] $r'));
