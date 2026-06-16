// ignore_for_file: dangling_library_doc_comments
/// ingest_client.dart
///
/// Zero-Trust Financial Telemetry System — HTTP Transport Layer
/// ────────────────────────────────────────────────────────────
/// Responsible for the single POST /api/ingest call that delivers the
/// E2EE [TelemetryEnvelope] to the blind-persistence backend.
///
/// Design contracts:
///   • Never transmits plaintext — only accepts [TelemetryEnvelope].
///   • Retries on transient network failures and 5xx server errors.
///   • Returns immediately on 4xx client errors (no retry — data issue).
///   • Caller is never blocked by a raw exception; all outcomes are
///     surfaced as typed [IngestResult] subclasses.

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../config/app_config.dart';
import '../models/telemetry_envelope.dart';

// ── Result types ────────────────────────────────────────────────

/// Sealed hierarchy returned by [IngestClient.post].
/// Exhaustive pattern-matching is possible in Dart 3.
sealed class IngestResult {
  const IngestResult();
}

/// The backend accepted the payload and persisted it.
final class IngestSuccess extends IngestResult {
  /// Server-assigned transaction ID (opaque to the client).
  final String transactionId;

  const IngestSuccess(this.transactionId);

  @override
  String toString() => 'IngestSuccess(id: $transactionId)';
}

/// The request failed after all retry attempts.
final class IngestFailure extends IngestResult {
  /// Human-readable failure reason (for diagnostic logging only).
  final String reason;

  /// HTTP status code if a response was received, null for network errors.
  final int? statusCode;

  const IngestFailure(this.reason, {this.statusCode});

  @override
  String toString() =>
      'IngestFailure(reason: $reason, statusCode: $statusCode)';
}

// ── Client ──────────────────────────────────────────────────────

/// Stateless HTTP client that posts [TelemetryEnvelope] objects to the
/// backend ingest endpoint with exponential-back-off retry.
///
/// Inject a custom [http.Client] for unit testing:
/// ```dart
/// final client = IngestClient(httpClient: MockClient(...));
/// ```
class IngestClient {
  final http.Client _http;
  final Uri _endpointUri;

  IngestClient({
    http.Client? httpClient,
    String? endpoint,
  })  : _http = httpClient ?? http.Client(),
        _endpointUri = Uri.parse(endpoint ?? AppConfig.ingestEndpoint);

  // ── Public API ────────────────────────────────────────────────

  /// POSTs [envelope] to the ingest endpoint.
  ///
  /// Retry policy:
  ///   • Up to [AppConfig.maxRetryAttempts] total attempts.
  ///   • Retries on [SocketException], [TimeoutException], and 5xx.
  ///   • Does NOT retry on 4xx — the payload is rejected server-side.
  ///   • Exponential back-off: waits 1 s, 2 s between attempts.
  ///   • All network exceptions are caught; never throws to the caller.
  Future<IngestResult> post(TelemetryEnvelope envelope) async {
    IngestResult lastOutcome = const IngestFailure('Not attempted');

    for (int attempt = 1; attempt <= AppConfig.maxRetryAttempts; attempt++) {
      lastOutcome = await _attempt(envelope, attempt);

      // Immediate success or unrecoverable 4xx — stop.
      if (lastOutcome is IngestSuccess) return lastOutcome;
      if (lastOutcome is IngestFailure &&
          lastOutcome.statusCode != null &&
          lastOutcome.statusCode! >= 400 &&
          lastOutcome.statusCode! < 500) {
        return lastOutcome;
      }

      // Transient failure — apply back-off before the next attempt.
      if (attempt < AppConfig.maxRetryAttempts) {
        final backoff = AppConfig.baseRetryDelay * (1 << (attempt - 1));
        debugPrint(
          '[ingest] Attempt $attempt failed ($lastOutcome). '
          'Retrying in ${backoff.inSeconds}s…',
        );
        await Future<void>.delayed(backoff);
      }
    }

    debugPrint('[ingest] All ${AppConfig.maxRetryAttempts} attempts failed.');
    return lastOutcome;
  }

  // ── Private helpers ───────────────────────────────────────────

  /// Makes a single POST attempt and returns a typed [IngestResult].
  Future<IngestResult> _attempt(
    TelemetryEnvelope envelope,
    int attemptNumber,
  ) async {
    debugPrint(
      '[ingest] Attempt $attemptNumber → POST $_endpointUri',
    );

    try {
      final response = await _http
          .post(
            _endpointUri,
            headers: {
              'Content-Type': 'application/json',
              'Accept': 'application/json',
              'X-Client-Version': '1.0.0',
            },
            body: envelope.toJsonString(),
          )
          .timeout(AppConfig.requestTimeout);

      return _handleResponse(response);
    } on SocketException catch (e) {
      // Device is offline or server is unreachable.
      return IngestFailure('Network unreachable: ${e.message}');
    } on TimeoutException {
      // Request exceeded the per-attempt timeout.
      return IngestFailure(
        'Request timed out after ${AppConfig.requestTimeout.inSeconds}s',
      );
    } on http.ClientException catch (e) {
      // e.g. connection reset, TLS error.
      return IngestFailure('HTTP client error: ${e.message}');
    } catch (e, st) {
      // Unexpected error — log and surface without rethrowing.
      debugPrint('[ingest] Unexpected error: $e\n$st');
      return IngestFailure('Unexpected: $e');
    }
  }

  /// Converts an [http.Response] to a typed [IngestResult].
  IngestResult _handleResponse(http.Response response) {
    debugPrint('[ingest] ← ${response.statusCode}');

    if (response.statusCode == 201) {
      // Backend echoes: { "status": "ok", "data": { "id": "...", ... } }
      try {
        final body = jsonDecode(response.body) as Map<String, dynamic>;
        final data = body['data'] as Map<String, dynamic>;
        final id = data['id'] as String;
        return IngestSuccess(id);
      } on FormatException catch (e) {
        // 201 but malformed JSON — treat as success with unknown ID.
        debugPrint('[ingest] 201 but JSON parse failed: $e');
        return const IngestSuccess('unknown');
      }
    }

    if (response.statusCode >= 400 && response.statusCode < 500) {
      // Validation failure — log but don't retry.
      return IngestFailure(
        'Client error: ${response.reasonPhrase}',
        statusCode: response.statusCode,
      );
    }

    // 5xx or unexpected code — eligible for retry.
    return IngestFailure(
      'Server error: ${response.statusCode} ${response.reasonPhrase}',
      statusCode: response.statusCode,
    );
  }

  /// Releases the underlying HTTP connection pool.
  /// Call when the owning service is shutting down.
  void dispose() => _http.close();
}
