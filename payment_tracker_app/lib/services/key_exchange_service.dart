// ignore_for_file: dangling_library_doc_comments
/// key_exchange_service.dart
///
/// Zero-Trust Financial Telemetry System — Out-of-Band Key Exchange
/// ─────────────────────────────────────────────────────────────────
/// Implements the QR-code-based symmetric key provisioning protocol.
///
/// Protocol overview:
///   1. Desktop Client generates a 32-byte cryptographically random key.
///   2. Desktop Client encodes it as standard base64 and renders a QR code.
///   3. Mobile Client scans the QR code → raw value arrives as a String.
///   4. [KeyExchangeService.importKeyFromQr] validates and persists it.
///   5. [EncryptionService.create] loads this key on the next init.
///
/// Security properties:
///   • The backend NEVER sees the key — it is exchanged entirely out-of-band.
///   • Persistence is in the Android Keystore / iOS Keychain via
///     [SecureKeyStore] (hardware-backed where available).
///   • Weak keys (uniform-byte patterns) are rejected before storage.
///   • A 32-byte (AES-256) minimum is enforced — no AES-128 fallback.

import 'dart:convert';

import '../config/app_config.dart';
import 'secure_key_store.dart';

// ── Result types ─────────────────────────────────────────────────

/// Sealed hierarchy for every possible outcome of [KeyExchangeService.importKeyFromQr].
sealed class KeyExchangeResult {
  const KeyExchangeResult();
}

/// The QR key was validated and persisted successfully.
final class KeyExchangeSuccess extends KeyExchangeResult {
  const KeyExchangeSuccess();

  @override
  String toString() => 'KeyExchangeSuccess()';
}

/// The QR payload was not valid base64.
final class KeyExchangeInvalidBase64 extends KeyExchangeResult {
  final String reason;

  const KeyExchangeInvalidBase64(this.reason);

  @override
  String toString() => 'KeyExchangeInvalidBase64($reason)';
}

/// The decoded key is not exactly 32 bytes (AES-256 requirement).
final class KeyExchangeInvalidLength extends KeyExchangeResult {
  final int actualBytes;

  const KeyExchangeInvalidLength(this.actualBytes);

  @override
  String toString() =>
      'KeyExchangeInvalidLength(got: $actualBytes, required: 32)';
}

/// The key failed a cryptographic strength check (e.g. all-zero).
final class KeyExchangeWeakKey extends KeyExchangeResult {
  final String reason;

  const KeyExchangeWeakKey(this.reason);

  @override
  String toString() => 'KeyExchangeWeakKey($reason)';
}

/// The [SecureKeyStore] threw during the write operation.
final class KeyExchangeStorageError extends KeyExchangeResult {
  final String reason;

  const KeyExchangeStorageError(this.reason);

  @override
  String toString() => 'KeyExchangeStorageError($reason)';
}

// ── Service ──────────────────────────────────────────────────────

/// Validates and persists an AES-256 key received via QR code scan.
///
/// Inject a [SecureKeyStore] for testability:
/// ```dart
/// // Production
/// final service = KeyExchangeService(FlutterSecureKeyStore());
///
/// // Test
/// final service = KeyExchangeService(InMemoryKeyStore());
/// ```
class KeyExchangeService {
  static const int _requiredKeyBytes = 32; // AES-256

  final SecureKeyStore _store;

  const KeyExchangeService(this._store);

  // ── Public API ────────────────────────────────────────────────

  /// Imports a symmetric key from a QR code's raw string value.
  ///
  /// Validation pipeline:
  ///   1. Trim leading/trailing whitespace (QR libraries may add it).
  ///   2. Decode from standard base64.
  ///   3. Assert exactly 32 bytes.
  ///   4. Assert key is not a trivially weak value.
  ///   5. Persist to [SecureKeyStore] under [AppConfig.aesKeyStorageKey].
  ///
  /// Returns a typed [KeyExchangeResult] — never throws.
  Future<KeyExchangeResult> importKeyFromQr(String qrPayload) async {
    // ── 1. Trim ──────────────────────────────────────────────────
    final trimmed = qrPayload.trim();

    // ── 2. Decode base64 ─────────────────────────────────────────
    List<int> keyBytes;
    try {
      keyBytes = base64.decode(trimmed);
    } on FormatException catch (e) {
      return KeyExchangeInvalidBase64(e.message);
    }

    // ── 3. Length ─────────────────────────────────────────────────
    if (keyBytes.length != _requiredKeyBytes) {
      return KeyExchangeInvalidLength(keyBytes.length);
    }

    // ── 4. Strength ───────────────────────────────────────────────
    final weakness = _weaknessReason(keyBytes);
    if (weakness != null) return KeyExchangeWeakKey(weakness);

    // ── 5. Persist ────────────────────────────────────────────────
    try {
      // Store the trimmed base64 string — exactly what EncryptionService
      // expects to read back.
      await _store.write(AppConfig.aesKeyStorageKey, trimmed);
      return const KeyExchangeSuccess();
    } catch (e) {
      return KeyExchangeStorageError(e.toString());
    }
  }

  /// Returns true if a key has been provisioned (via QR or auto-generated).
  Future<bool> hasStoredKey() async {
    final value = await _store.read(AppConfig.aesKeyStorageKey);
    return value != null;
  }

  /// Removes the stored key.
  ///
  /// After calling this, the next [EncryptionService.create] will
  /// auto-generate a new random key. Any ciphertext encrypted with
  /// the removed key becomes permanently unrecoverable.
  Future<void> clearStoredKey() =>
      _store.delete(AppConfig.aesKeyStorageKey);

  // ── Private helpers ───────────────────────────────────────────

  /// Returns a human-readable weakness description, or null if the key
  /// passes all strength checks.
  ///
  /// Checks:
  ///   • All bytes are the same value (includes all-zero, all-0xFF, etc.)
  String? _weaknessReason(List<int> bytes) {
    if (bytes.toSet().length == 1) {
      final val = bytes.first;
      final hex = val.toRadixString(16).padLeft(2, '0');
      final label = val == 0 ? 'all-zero' : 'all-0x$hex';
      return 'Uniform-byte key rejected ($label)';
    }
    return null;
  }
}
