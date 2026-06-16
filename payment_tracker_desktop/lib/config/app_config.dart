// ignore_for_file: dangling_library_doc_comments
/// app_config.dart — Desktop Client Configuration
class AppConfig {
  AppConfig._();

  // ── Secure storage ─────────────────────────────────────────────
  static const String aesKeyStorageKey = 'zt_desktop_aes256_key_v1';

  // ── Backend ────────────────────────────────────────────────────
  static const String backendBaseUrl = String.fromEnvironment(
    'BACKEND_URL',
    defaultValue: 'http://localhost:3000',
  );

  static String get transactionsEndpoint =>
      '$backendBaseUrl/api/transactions';

  static String transactionPatchEndpoint(String id) =>
      '$backendBaseUrl/api/transactions/$id';

  // ── Polling ────────────────────────────────────────────────────
  static const Duration pollInterval   = Duration(seconds: 30);
  static const Duration requestTimeout = Duration(seconds: 15);
  static const int      pageSize       = 100;
}
