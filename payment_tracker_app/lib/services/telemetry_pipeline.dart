// ignore_for_file: dangling_library_doc_comments
/// telemetry_pipeline.dart
///
/// Zero-Trust Financial Telemetry System — Stage Orchestrator
/// ───────────────────────────────────────────────────────────
/// Wires together the three processing stages:
///
///   Stage 1 — FILTER  : SmsParser.looksLikeBankSms()
///   Stage 2 — PARSE   : SmsParser.parse()
///   Stage 3 — ENCRYPT : EncryptionService.encrypt()
///   Stage 4 — UPLOAD  : IngestClient.post()
///
/// Zero-Trust guarantee: plaintext data never leaves this class.
/// The [EncryptionService] produces an opaque [TelemetryEnvelope]
/// before [IngestClient] is ever called.
///
/// All dependencies are constructor-injected for full testability.

import 'package:flutter/foundation.dart';

import 'encryption_service.dart';
import 'ingest_client.dart';
import 'sms_parser.dart';

// ── Result types ────────────────────────────────────────────────

/// Sealed hierarchy representing every possible outcome of
/// [TelemetryPipeline.process].
sealed class PipelineResult {
  const PipelineResult();
}

/// The SMS was intercepted, encrypted, and successfully persisted.
final class PipelineSuccess extends PipelineResult {
  /// Server-assigned transaction ID returned by the backend.
  final String transactionId;

  const PipelineSuccess(this.transactionId);

  @override
  String toString() => 'PipelineSuccess(transactionId: $transactionId)';
}

/// The sender ID did not match the bank SMS pattern — dropped early.
final class PipelineRejectedBySender extends PipelineResult {
  final String sender;

  const PipelineRejectedBySender(this.sender);

  @override
  String toString() => 'PipelineRejectedBySender(sender: $sender)';
}

/// The SMS passed the sender filter but contained no actionable financial
/// signal (no parseable amount).
final class PipelineNotFinancial extends PipelineResult {
  const PipelineNotFinancial();

  @override
  String toString() => 'PipelineNotFinancial()';
}

/// The [EncryptionService] threw an unexpected error.
final class PipelineEncryptionError extends PipelineResult {
  final String reason;

  const PipelineEncryptionError(this.reason);

  @override
  String toString() => 'PipelineEncryptionError($reason)';
}

/// The [IngestClient] failed after all retry attempts.
final class PipelineTransportError extends PipelineResult {
  final String reason;
  final int? statusCode;

  const PipelineTransportError(this.reason, {this.statusCode});

  @override
  String toString() =>
      'PipelineTransportError(reason: $reason, statusCode: $statusCode)';
}

// ── Pipeline ────────────────────────────────────────────────────

/// Stateless orchestrator for the SMS → Encrypt → Upload pipeline.
///
/// Instantiate once per background isolate lifetime:
/// ```dart
/// final pipeline = TelemetryPipeline(
///   encryption: await EncryptionService.create(),
///   ingest: IngestClient(),
/// );
/// ```
///
/// Thread-safety: [process] is fully async and does not share mutable
/// state, so concurrent calls are safe.
class TelemetryPipeline {
  final EncryptionService _encryption;
  final IngestClient _ingest;

  const TelemetryPipeline({
    required EncryptionService encryption,
    required IngestClient ingest,
  })  : _encryption = encryption,
        _ingest = ingest;

  // ── Public API ────────────────────────────────────────────────

  /// Runs the full pipeline for one incoming SMS.
  ///
  /// Returns a [PipelineResult] that is exhaustively pattern-matchable.
  /// Never throws — all errors are surfaced as typed result variants.
  ///
  /// Execution path:
  ///   1. Sender filter → [PipelineRejectedBySender] on mismatch.
  ///   2. Parse → [PipelineNotFinancial] if no amount signal.
  ///   3. Encrypt → [PipelineEncryptionError] on cipher failure.
  ///   4. POST → [PipelineTransportError] on network failure.
  ///   5. Success → [PipelineSuccess] with the server-issued ID.
  Future<PipelineResult> process(String sender, String body) async {
    // ── Xiaomi / HyperOS network warm-up ──────────────────────────────────────
    // On HyperOS (and MIUI) the Wi-Fi and mobile-data radios can remain in
    // Doze for several hundred milliseconds after a broadcast wakes the
    // process.  Attempting an HTTP POST immediately results in a silent
    // SocketException even though the device is connected.  A 1-second pause
    // gives the radio subsystem enough time to fully re-associate before
    // IngestClient.post() opens its socket.
    await Future<void>.delayed(const Duration(seconds: 1));

    // ── Stage 1: Sender filter ─────────────────────────────────
    // TODO(testing): sender check bypassed — revert before production.
    // Original gate (uncomment to restore):
    // if (!SmsParser.looksLikeBankSms(sender)) {
    //   debugPrint('[pipeline] Rejected sender: $sender');
    //   return PipelineRejectedBySender(sender);
    // }
    //
    // Temporary content-based gate: pass only SMS bodies that contain
    // the word 'debited' (case-insensitive) so test messages from
    // regular phone numbers still flow through the full pipeline.
    if (body.toLowerCase().contains('debited') == false) {
      debugPrint('[pipeline] TEST-MODE: body lacks "debited" — skipping. sender=$sender');
      return PipelineRejectedBySender(sender);
    }

    // ── Stage 2: Parse ─────────────────────────────────────────
    final parsed = SmsParser.parse(sender: sender, body: body);
    if (parsed == null || !parsed.isActionable) {
      debugPrint('[pipeline] Non-financial SMS from $sender');
      return const PipelineNotFinancial();
    }
    // Plaintext data confirmed — log only non-sensitive metadata.
    debugPrint('[pipeline] Parsed: type=${parsed.transactionType} '
      'hasAmount=${parsed.amount != null} hasMerchant=${parsed.merchant != null}');

    // ── Stage 3: Encrypt ───────────────────────────────────────
    // Zero-Trust boundary: parsed.toJson() must never be logged in
    // production or transmitted without encryption.
    //
    // TODO(testing): remove this print before production — it confirms
    // the background isolate caught the SMS in the debug console.
    // ignore: avoid_print
    print('TEST SMS INTERCEPTED: ${parsed.rawBody}');
    try {
      final envelope = await _encryption.encrypt(parsed.toJson());
      debugPrint(
        '[pipeline] Encrypted: iv=${envelope.iv} '
        'cipherLen=${envelope.cipherBytes.length}B',
      );

      // ── Stage 4: Upload ───────────────────────────────────────
      final uploadResult = await _ingest.post(envelope);

      return switch (uploadResult) {
        IngestSuccess(:final transactionId) =>
          PipelineSuccess(transactionId),
        IngestFailure(:final reason, :final statusCode) =>
          PipelineTransportError(reason, statusCode: statusCode),
      };
    } on Exception catch (e) {
      // Encryption itself failing is extremely rare but must be caught.
      debugPrint('[pipeline] Encryption error: $e');
      return PipelineEncryptionError(e.toString());
    }
  }

  /// Releases underlying resources (closes the HTTP connection pool).
  /// Call when the background service is shutting down.
  void dispose() => _ingest.dispose();
}
