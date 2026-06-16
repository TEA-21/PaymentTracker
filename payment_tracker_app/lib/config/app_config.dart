// ignore_for_file: dangling_library_doc_comments
/// app_config.dart
///
/// Centralised, compile-time configuration for the Zero-Trust
/// Financial Telemetry System edge client.
///
/// Values are resolved at *compile* time via --dart-define flags:
///
///   flutter run --dart-define=INGEST_URL=https://your-host/api/ingest
///
/// If no flag is supplied the development defaults are used, which
/// point to the Android emulator's host-machine loopback alias.

/// Immutable runtime configuration resolved from dart-define constants.
class AppConfig {
  AppConfig._(); // static-only; no instantiation

  // ── Secure storage keys ─────────────────────────────────────────

  /// flutter_secure_storage key under which the base64 AES-256 key
  /// is persisted.  Both [EncryptionService] and [KeyExchangeService]
  /// reference this constant — do NOT duplicate it.
  static const String aesKeyStorageKey = 'zt_aes256_key_v1';

  // ── Ingest endpoint ─────────────────────────────────────────────

  /// Full URL of the POST /api/ingest endpoint.
  ///
  /// Android emulator default — 10.0.2.2 maps to the host machine's
  /// 127.0.0.1, allowing the emulator to reach a local dev server.
  /// Replace with your production hostname before shipping.
  static const String ingestEndpoint = String.fromEnvironment(
    'INGEST_URL',
    defaultValue: 'http://10.0.2.2:3000/api/ingest',
  );

  // ── Transport tuning ────────────────────────────────────────────

  /// Maximum number of POST attempts before giving up.
  static const int maxRetryAttempts = 3;

  /// Per-attempt timeout. Kept short so the isolate is never blocked.
  static const Duration requestTimeout = Duration(seconds: 10);

  /// Base delay for exponential back-off.
  /// Attempt n waits: baseRetryDelay * 2^(n-1)
  ///   Attempt 1 fails → wait 1 s
  ///   Attempt 2 fails → wait 2 s
  ///   Attempt 3 fails → give up
  static const Duration baseRetryDelay = Duration(seconds: 1);
}
