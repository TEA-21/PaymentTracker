// ignore_for_file: dangling_library_doc_comments
/// key_exchange_service_test.dart
///
/// Unit + integration tests for KeyExchangeService.
/// All tests use InMemoryKeyStore — zero platform channels required.

import 'dart:convert';

import 'package:cryptography/cryptography.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:payment_tracker_app/config/app_config.dart';
import 'package:payment_tracker_app/services/encryption_service.dart';
import 'package:payment_tracker_app/services/key_exchange_service.dart';
import 'package:payment_tracker_app/services/secure_key_store.dart';

// ── Test helpers ──────────────────────────────────────────────────

/// Generates a valid, non-uniform 32-byte key (bytes 1..32).
List<int> _validKeyBytes() => List<int>.generate(32, (i) => i + 1);

/// Base64-encodes [bytes] — the wire format from the Desktop Client.
String _b64(List<int> bytes) => base64.encode(bytes);

/// [SecureKeyStore] that always throws on write — simulates disk full.
class _ThrowingKeyStore implements SecureKeyStore {
  @override Future<String?> read(String key) async => null;
  @override Future<void> write(String key, String value) =>
      Future.error(Exception('Simulated storage failure'));
  @override Future<void> delete(String key) async {}
}

void main() {
  // ══════════════════════════════════════════════════════════════
  //  Group 1 — Valid key import
  // ══════════════════════════════════════════════════════════════
  group('Valid key import', () {
    late InMemoryKeyStore store;
    late KeyExchangeService service;

    setUp(() {
      store = InMemoryKeyStore();
      service = KeyExchangeService(store);
    });

    test('valid 32-byte base64 key returns KeyExchangeSuccess', () async {
      final result = await service.importKeyFromQr(_b64(_validKeyBytes()));
      expect(result, isA<KeyExchangeSuccess>());
    });

    test('key is persisted under AppConfig.aesKeyStorageKey', () async {
      final keyB64 = _b64(_validKeyBytes());
      await service.importKeyFromQr(keyB64);
      expect(store.peek(AppConfig.aesKeyStorageKey), equals(keyB64));
    });

    test('hasStoredKey() returns true after successful import', () async {
      await service.importKeyFromQr(_b64(_validKeyBytes()));
      expect(await service.hasStoredKey(), isTrue);
    });

    test('leading/trailing whitespace is trimmed before decoding', () async {
      final keyB64 = '  ${_b64(_validKeyBytes())}  \n';
      final result = await service.importKeyFromQr(keyB64);
      expect(result, isA<KeyExchangeSuccess>());
      // Stored value must be the trimmed string.
      expect(store.peek(AppConfig.aesKeyStorageKey), equals(keyB64.trim()));
    });

    test('re-import overwrites the previous key', () async {
      final key1 = _b64(List<int>.generate(32, (i) => i + 1));
      final key2 = _b64(List<int>.generate(32, (i) => i + 50));
      await service.importKeyFromQr(key1);
      await service.importKeyFromQr(key2);
      expect(store.peek(AppConfig.aesKeyStorageKey), equals(key2));
    });
  });

  // ══════════════════════════════════════════════════════════════
  //  Group 2 — Base64 format validation
  // ══════════════════════════════════════════════════════════════
  group('Base64 format validation', () {
    late KeyExchangeService service;

    setUp(() => service = KeyExchangeService(InMemoryKeyStore()));

    test('non-base64 string returns KeyExchangeInvalidBase64', () async {
      final result = await service.importKeyFromQr('not-valid-base64!!!');
      expect(result, isA<KeyExchangeInvalidBase64>());
    });

    test('corrupted base64 (odd padding) returns KeyExchangeInvalidBase64', () async {
      final result = await service.importKeyFromQr('abc!@#\$%^&*()');
      expect(result, isA<KeyExchangeInvalidBase64>());
    });
  });

  // ══════════════════════════════════════════════════════════════
  //  Group 3 — Key length validation
  // ══════════════════════════════════════════════════════════════
  group('Key length validation', () {
    late KeyExchangeService service;

    setUp(() => service = KeyExchangeService(InMemoryKeyStore()));

    test('16-byte (AES-128) key returns KeyExchangeInvalidLength(16)', () async {
      final result = await service.importKeyFromQr(_b64(List.filled(16, 0x7F)));
      expect(result, isA<KeyExchangeInvalidLength>());
      expect((result as KeyExchangeInvalidLength).actualBytes, equals(16));
    });

    test('31-byte key returns KeyExchangeInvalidLength(31)', () async {
      final result = await service.importKeyFromQr(
          _b64(List<int>.generate(31, (i) => i + 1)));
      expect(result, isA<KeyExchangeInvalidLength>());
      expect((result as KeyExchangeInvalidLength).actualBytes, equals(31));
    });

    test('33-byte key returns KeyExchangeInvalidLength(33)', () async {
      final result = await service.importKeyFromQr(
          _b64(List<int>.generate(33, (i) => i + 1)));
      expect(result, isA<KeyExchangeInvalidLength>());
      expect((result as KeyExchangeInvalidLength).actualBytes, equals(33));
    });

    test('64-byte key returns KeyExchangeInvalidLength(64)', () async {
      final result = await service.importKeyFromQr(_b64(List.filled(64, 0x42)));
      expect(result, isA<KeyExchangeInvalidLength>());
      expect((result as KeyExchangeInvalidLength).actualBytes, equals(64));
    });

    test('empty base64 string ("") returns KeyExchangeInvalidLength(0)', () async {
      // "" is valid base64 decoding to 0 bytes.
      final result = await service.importKeyFromQr('');
      expect(result, isA<KeyExchangeInvalidLength>());
      expect((result as KeyExchangeInvalidLength).actualBytes, equals(0));
    });
  });

  // ══════════════════════════════════════════════════════════════
  //  Group 4 — Weak key detection
  // ══════════════════════════════════════════════════════════════
  group('Weak key detection', () {
    late KeyExchangeService service;

    setUp(() => service = KeyExchangeService(InMemoryKeyStore()));

    test('all-zero 32 bytes returns KeyExchangeWeakKey', () async {
      final result = await service.importKeyFromQr(_b64(List.filled(32, 0x00)));
      expect(result, isA<KeyExchangeWeakKey>());
      expect((result as KeyExchangeWeakKey).reason, contains('all-zero'));
    });

    test('all-0xFF 32 bytes returns KeyExchangeWeakKey', () async {
      final result = await service.importKeyFromQr(_b64(List.filled(32, 0xFF)));
      expect(result, isA<KeyExchangeWeakKey>());
      expect((result as KeyExchangeWeakKey).reason, contains('0xff'));
    });

    test('uniform byte 0x42 returns KeyExchangeWeakKey', () async {
      final result = await service.importKeyFromQr(_b64(List.filled(32, 0x42)));
      expect(result, isA<KeyExchangeWeakKey>());
      expect((result as KeyExchangeWeakKey).reason, isNotEmpty);
    });
  });

  // ══════════════════════════════════════════════════════════════
  //  Group 5 — Storage lifecycle
  // ══════════════════════════════════════════════════════════════
  group('Storage lifecycle', () {
    late InMemoryKeyStore store;
    late KeyExchangeService service;

    setUp(() {
      store = InMemoryKeyStore();
      service = KeyExchangeService(store);
    });

    test('hasStoredKey() is false on a fresh store', () async {
      expect(await service.hasStoredKey(), isFalse);
    });

    test('hasStoredKey() is true after successful import', () async {
      await service.importKeyFromQr(_b64(_validKeyBytes()));
      expect(await service.hasStoredKey(), isTrue);
    });

    test('clearStoredKey() removes the persisted key', () async {
      await service.importKeyFromQr(_b64(_validKeyBytes()));
      await service.clearStoredKey();
      expect(store.contains(AppConfig.aesKeyStorageKey), isFalse);
    });

    test('hasStoredKey() is false after clearStoredKey()', () async {
      await service.importKeyFromQr(_b64(_validKeyBytes()));
      await service.clearStoredKey();
      expect(await service.hasStoredKey(), isFalse);
    });

    test('read-back after write returns exact base64 string', () async {
      final keyB64 = _b64(_validKeyBytes());
      await service.importKeyFromQr(keyB64);
      expect(store.peek(AppConfig.aesKeyStorageKey), equals(keyB64));
    });
  });

  // ══════════════════════════════════════════════════════════════
  //  Group 6 — Storage errors
  // ══════════════════════════════════════════════════════════════
  group('Storage errors', () {
    test('write failure returns KeyExchangeStorageError', () async {
      final service = KeyExchangeService(_ThrowingKeyStore());
      final result = await service.importKeyFromQr(_b64(_validKeyBytes()));
      expect(result, isA<KeyExchangeStorageError>());
      expect((result as KeyExchangeStorageError).reason, isNotEmpty);
    });
  });

  // ══════════════════════════════════════════════════════════════
  //  Group 7 — EncryptionService integration
  // ══════════════════════════════════════════════════════════════
  group('EncryptionService integration (shared InMemoryKeyStore)', () {
    late InMemoryKeyStore store;
    late KeyExchangeService keyService;

    setUp(() {
      store = InMemoryKeyStore();
      keyService = KeyExchangeService(store);
    });

    test('key imported via KeyExchangeService loads into EncryptionService', () async {
      final keyBytes = List<int>.generate(32, (i) => (i * 7 + 13) % 256);
      await keyService.importKeyFromQr(_b64(keyBytes));

      final encService = await EncryptionService.create(store: store);
      final extracted = await encService.extractKeyBytes();
      expect(extracted, equals(keyBytes));
    });

    test('encrypt → decrypt round-trip with QR-provisioned key', () async {
      final keyBytes = List<int>.generate(32, (i) => (i * 11 + 5) % 256);
      await keyService.importKeyFromQr(_b64(keyBytes));

      final encService = await EncryptionService.create(store: store);
      final payload = {'amount': 500.0, 'merchant': 'SWIGGY', 'type': 'debit'};

      final envelope = await encService.encrypt(payload);
      final recovered = await encService.decrypt(envelope);

      expect(recovered['amount'], equals(500.0));
      expect(recovered['merchant'], equals('SWIGGY'));
      expect(recovered['type'], equals('debit'));
    });

    test('EncryptionService with wrong key cannot decrypt', () async {
      // Provision key A
      final keyA = List<int>.generate(32, (i) => i + 1);
      await keyService.importKeyFromQr(_b64(keyA));
      final serviceA = await EncryptionService.create(store: store);

      // Provision key B (different store)
      final storeB = InMemoryKeyStore();
      final keyServiceB = KeyExchangeService(storeB);
      final keyB = List<int>.generate(32, (i) => 255 - i);
      await keyServiceB.importKeyFromQr(_b64(keyB));
      final serviceB = await EncryptionService.create(store: storeB);

      final envelope = await serviceA.encrypt({'amount': 100.0});
      await expectLater(
        () => serviceB.decrypt(envelope),
        throwsA(isA<SecretBoxAuthenticationError>()),
      );
    });
  });
}
