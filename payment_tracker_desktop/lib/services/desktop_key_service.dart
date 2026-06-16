// ignore_for_file: dangling_library_doc_comments
/// desktop_key_service.dart
///
/// Manages the desktop's AES-256 key lifecycle:
///   - First launch : generate a fresh key, persist it, return it
///   - Subsequent   : load the persisted key
///   - Always       : expose the base64 string for QR rendering
///   - Fingerprint  : first 8 bytes as colon-separated hex for display

import 'dart:convert';
import 'package:cryptography/cryptography.dart';
import '../config/app_config.dart';
import 'secure_key_store.dart';

final _aes = AesGcm.with256bits();

class DesktopKeyService {
  final SecureKeyStore _store;

  DesktopKeyService(this._store);

  // ── Initialise ─────────────────────────────────────────────────

  /// Loads or generates the AES-256 key.
  /// Returns the base64-encoded key string (QR payload).
  Future<String> initKey() async {
    final existing = await _store.read(AppConfig.aesKeyStorageKey);
    if (existing != null) return existing;

    // First launch — generate and persist.
    final key      = await _aes.newSecretKey();
    final keyBytes = await key.extractBytes();
    final b64      = base64.encode(keyBytes);
    await _store.write(AppConfig.aesKeyStorageKey, b64);
    return b64;
  }

  /// Loads the raw [SecretKey] from storage for use by [DecryptionService].
  /// Throws [StateError] if no key has been initialised yet.
  Future<SecretKey> loadSecretKey() async {
    final b64 = await _store.read(AppConfig.aesKeyStorageKey);
    if (b64 == null) throw StateError('No key in store — call initKey() first');
    return _aes.newSecretKeyFromBytes(base64.decode(b64));
  }

  /// Deletes and re-generates the key (for key rotation).
  Future<String> rotateKey() async {
    await _store.delete(AppConfig.aesKeyStorageKey);
    return initKey();
  }

  /// Returns a short visual fingerprint (first 8 bytes, colon-separated hex).
  /// Displayed in the UI so users can verify devices share the same key.
  static String fingerprint(String keyB64) {
    final bytes = base64.decode(keyB64);
    return bytes
        .take(8)
        .map((b) => b.toRadixString(16).padLeft(2, '0').toUpperCase())
        .join(':');
  }
}
