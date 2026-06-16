// ignore_for_file: dangling_library_doc_comments
// main.dart — Zero-Trust Financial Telemetry System — App Entry Point
/// ─────────────────────────────────────────────────────────
/// Boot sequence (order is critical for Android 14 compliance):
///
///   1. WidgetsFlutterBinding.ensureInitialized()
///   2. Initialize flutter_local_notifications with the default app icon
///      (@mipmap/ic_launcher) so the system always has a valid icon fallback.
///   3. Create AndroidNotificationChannel id='my_foreground' explicitly on
///      the device — must happen BEFORE service.configure() is called.
///   4. Request POST_NOTIFICATIONS permission (Android 13+ / API 33+).
///      Android 14 throws CannotPostForegroundServiceNotificationException
///      if the service calls startForeground() without this grant.
///   4b. Request ignoreBatteryOptimizations + systemAlertWindow (Xiaomi /
///       HyperOS survival). These prevent the aggressive background-process
///       killer from terminating the foreground service isolate.
///   5. Call service.configure() only AFTER the channel exists AND the
///      permission is granted. notificationChannelId must exactly match
///      the channel id created in step 3 → 'my_foreground'.
///   6. Start the background service.
///   7. Register the Telephony foreground listener.
///   8. runApp.

import 'package:flutter/material.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:telephony/telephony.dart';

import 'services/background_service.dart';
import 'services/sms_parser.dart';
import 'ui/home_screen.dart';

void main() async {
  // Step 0 — required before any async work in main.
  WidgetsFlutterBinding.ensureInitialized();

  // ── Step 1: Initialize flutter_local_notifications ───────────────────────
  // Initializing with the default launcher icon prevents
  // "bad notification: missing icon" crashes on devices that inspect the
  // SmallIcon before the service's own notification can be posted.
  final FlutterLocalNotificationsPlugin flutterLocalNotificationsPlugin =
      FlutterLocalNotificationsPlugin();

  const AndroidInitializationSettings androidInitSettings =
      AndroidInitializationSettings('@mipmap/ic_launcher');

  const InitializationSettings initSettings =
      InitializationSettings(android: androidInitSettings);

  await flutterLocalNotificationsPlugin.initialize(initSettings);

  // ── Step 2: Explicitly create the notification channel ───────────────────
  // Channel id 'my_foreground' must match notificationChannelId in
  // AndroidConfiguration exactly. Creating it here guarantees the channel
  // exists before service.configure() tries to bind to it.
  const AndroidNotificationChannel channel = AndroidNotificationChannel(
    'my_foreground',                  // ← id — must match AndroidConfiguration
    'Payment Tracker Service',        // human-readable name shown in settings
    description:
        'Keeps the payment monitoring service alive in the background.',
    importance: Importance.low,       // silent — no sound or vibration
  );

  await flutterLocalNotificationsPlugin
      .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin>()
      ?.createNotificationChannel(channel);

  // ── Step 3: Request POST_NOTIFICATIONS permission ─────────────────────────
  // Android 13+ (API 33+) requires this runtime permission before any
  // notification — including a foreground-service notification — can be
  // posted. Android 14 kills the process with
  // CannotPostForegroundServiceNotificationException if it is absent.
  // Must be requested BEFORE service.configure() / startService().
  final PermissionStatus notifStatus =
      await Permission.notification.request();
  final bool canPostNotification = notifStatus.isGranted;

  // ── Step 4b: Xiaomi / HyperOS battery & overlay survival ─────────────────
  // HyperOS (MIUI successor) aggressively kills background processes that are
  // not whitelisted from battery optimisation. We request both permissions
  // here, during the visible setup handshake, so the user sees the system
  // dialog while the app is in the foreground — Android silently ignores
  // these requests when the app is not in the foreground.
  //
  //   ignoreBatteryOptimizations — prevents Doze / App Standby from
  //     suspending the foreground service isolate on MIUI / HyperOS.
  //
  //   systemAlertWindow — required by some HyperOS ROM variants to keep
  //     the foreground-service notification visible in the lock-screen
  //     tray (used as a liveness signal by the ROM's process keeper).
  //
  // Neither permission is mandatory for the service to function on AOSP;
  // we request but do not gate anything on the result.
  await Permission.ignoreBatteryOptimizations.request();
  await Permission.systemAlertWindow.request();
  debugPrint('[main] Xiaomi/HyperOS survival permissions requested.');

  // ── Step 4: Configure and start the background service ───────────────────
  // initBackgroundService() calls service.configure() then service.startService().
  // The channel and permission must both be ready before this call.
  if (canPostNotification) {
    await initBackgroundService();
  } else {
    debugPrint(
      '[main] POST_NOTIFICATIONS denied — background service NOT started. '
      'Payment monitoring will only run while the app is in the foreground.',
    );
  }

  // ── Step 5: Register the Telephony foreground listener ───────────────────
  // When the app IS in the foreground, messages are delivered directly to
  // this closure on the main isolate. When backgrounded, onSmsBackgroundReceived
  // (top-level function in background_service.dart) handles delivery.
  final telephony = Telephony.instance;
  telephony.listenIncomingSms(
    onNewMessage: (SmsMessage message) {
      final sender = message.address ?? 'UNKNOWN';
      final body   = message.body   ?? '';

      // Parse on the main isolate for foreground messages.
      // Safe — the parser is pure CPU work with no I/O.
      final parsed = SmsParser.parse(sender: sender, body: body);
      if (parsed != null && parsed.isActionable) {
        debugPrint('[main_isolate] SMS parsed: actionable=true '
            'hasAmount=${parsed.amount != null} '
            'hasMerchant=${parsed.merchant != null}');
        // TODO: route to HomeScreen state / local DB for UI display
      }
    },
    // Hand off to the background isolate when the app is not active.
    onBackgroundMessage: onSmsBackgroundReceived,
    listenInBackground: canPostNotification,
  );

  runApp(const PaymentTrackerApp());
}

class PaymentTrackerApp extends StatelessWidget {
  const PaymentTrackerApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Payment Tracker',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF6C63FF),
          brightness: Brightness.dark,
        ),
        useMaterial3: true,
      ),
      home: const HomeScreen(),
    );
  }
}
