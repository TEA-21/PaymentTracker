// ignore_for_file: dangling_library_doc_comments
/// encryption_service_test.dart
///
/// Unit test suite for EncryptionService — AES-256-GCM Layer
/// ───────────────────────────────────────────────────────────
/// All tests use EncryptionService.withKey() to inject a fixed,
/// known key so that tests remain fully deterministic and require
/// no platform channels (no FlutterSecureStorage, no Keystore).
///
/// Coverage:
///   ✓ Round-trip integrity      — encrypt → decrypt recovers original map
///   ✓ Determinism               — same key + nonce + payload → same output
///   ✓ Nonce uniqueness          — two random encryptions produce different IVs
///   ✓ Base64 format constraints — iv is 16 chars, authTag is 24 chars
///   ✓ IV embedded in envelope   — envelope.iv equals the injected nonce
///   ✓ Tamper detection          — mutated ciphertext throws
///   ✓ Tamper detection          — mutated authTag throws
///   ✓ Empty map round-trip      — edge: encrypting {} survives
///   ✓ Unicode payload           — UTF-8 merchant names survive
///   ✓ Large payload round-trip  — stress: full ParsedSmsData JSON
///   ✓ Blind-server contract     — rawBody is present in decrypted payload
///   ✓ Key isolation             — different keys cannot decrypt each other
///
/// BUG REPORT PROTOCOL (enforced for all future test runs):
///   TRIGGER : Any test in this file failing.
///   SCOPE   : New, unresolved issues only.
///   FORMAT  : Multi-tier categorised layout.
///     Tier 1 — Mobile Client Isolate Errors
///     Tier 2 — Cryptographic Engine Faults     ← this file
///     Tier 3 — Prisma Schema Type Mismatches
///   EXCLUDE : Previously resolved bugs, known edge cases already documented.

import 'dart:convert';

import 'package:cryptography/cryptography.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:payment_tracker_app/models/telemetry_envelope.dart';
import 'package:payment_tracker_app/services/encryption_service.dart';

// ── Test fixtures ──────────────────────────────────────────────

/// Deterministic 32-byte AES-256 key (bytes 1..32).
/// NEVER use a sequential key in production.
final _fixedKeyBytes = List<int>.generate(32, (i) => i + 1);

/// Deterministic 12-byte GCM nonce (bytes 100..111).
final _fixedNonce = List<int>.generate(12, (i) => i + 100);

/// A second nonce — used for "different nonce → different ciphertext" tests.
final _altNonce = List<int>.generate(12, (i) => i + 200);

/// Representative transaction payload — mirrors ParsedSmsData.toJson().
const _samplePayload = <String, dynamic>{
  'sender': 'VK-HDFCBK',
  'rawBody':
      'Your a/c no. XX1234 is debited for Rs. 500.00 on 19-05-26. '
      'Avl bal Rs. 12,345.67. If not done by you call 1800xxx.',
  'amount': 500.00,
  'merchant': null,
  'transactionType': 'debit',
  'accountSuffix': '1234',
  'availableBalance': 12345.67,
};

/// Helper: creates an [EncryptionService] with the fixed test key.
Future<EncryptionService> _makeService() async {
  final algorithm = AesGcm.with256bits();
  final key = await algorithm.newSecretKeyFromBytes(_fixedKeyBytes);
  return EncryptionService.withKey(key);
}

/// Helper: creates an [EncryptionService] with a DIFFERENT key.
Future<EncryptionService> _makeAltService() async {
  final altKeyBytes = List<int>.generate(32, (i) => 255 - i);
  final algorithm = AesGcm.with256bits();
  final key = await algorithm.newSecretKeyFromBytes(altKeyBytes);
  return EncryptionService.withKey(key);
}

void main() {
  // ══════════════════════════════════════════════════════════════
  //  Group 1 — Round-trip integrity
  // ══════════════════════════════════════════════════════════════
  group('Round-trip integrity', () {
    late EncryptionService service;

    setUpAll(() async => service = await _makeService());

    test('encrypt → decrypt recovers exact Map', () async {
      final envelope = await service.encrypt(_samplePayload, nonce: _fixedNonce);
      final recovered = await service.decrypt(envelope);

      expect(recovered['sender'], equals(_samplePayload['sender']));
      expect(recovered['rawBody'], equals(_samplePayload['rawBody']));
      expect(recovered['amount'], equals(_samplePayload['amount']));
      expect(recovered['merchant'], isNull);
      expect(recovered['transactionType'], equals('debit'));
      expect(recovered['accountSuffix'], equals('1234'));
      expect(recovered['availableBalance'], equals(12345.67));
    });

    test('decrypted map has same key count as original', () async {
      final envelope = await service.encrypt(_samplePayload, nonce: _fixedNonce);
      final recovered = await service.decrypt(envelope);
      expect(recovered.length, equals(_samplePayload.length));
    });

    test('rawBody survives verbatim (blind-server contract)', () async {
      // The backend never decrypts, but the app must be able to recover
      // the original rawBody for its own audit log.
      final envelope = await service.encrypt(_samplePayload, nonce: _fixedNonce);
      final recovered = await service.decrypt(envelope);
      expect(recovered['rawBody'], equals(_samplePayload['rawBody']));
    });
  });

  // ══════════════════════════════════════════════════════════════
  //  Group 2 — Determinism
  // ══════════════════════════════════════════════════════════════
  group('Determinism (fixed key + fixed nonce)', () {
    late EncryptionService service;

    setUpAll(() async => service = await _makeService());

    test('same inputs produce identical encryptedData', () async {
      final e1 = await service.encrypt(_samplePayload, nonce: _fixedNonce);
      final e2 = await service.encrypt(_samplePayload, nonce: _fixedNonce);
      expect(e1.encryptedData, equals(e2.encryptedData));
    });

    test('same inputs produce identical iv', () async {
      final e1 = await service.encrypt(_samplePayload, nonce: _fixedNonce);
      final e2 = await service.encrypt(_samplePayload, nonce: _fixedNonce);
      expect(e1.iv, equals(e2.iv));
    });

    test('same inputs produce identical authTag', () async {
      final e1 = await service.encrypt(_samplePayload, nonce: _fixedNonce);
      final e2 = await service.encrypt(_samplePayload, nonce: _fixedNonce);
      expect(e1.authTag, equals(e2.authTag));
    });

    test('different nonce produces different encryptedData', () async {
      final e1 = await service.encrypt(_samplePayload, nonce: _fixedNonce);
      final e2 = await service.encrypt(_samplePayload, nonce: _altNonce);
      expect(e1.encryptedData, isNot(equals(e2.encryptedData)));
    });

    test('different nonce produces different authTag', () async {
      final e1 = await service.encrypt(_samplePayload, nonce: _fixedNonce);
      final e2 = await service.encrypt(_samplePayload, nonce: _altNonce);
      expect(e1.authTag, isNot(equals(e2.authTag)));
    });
  });

  // ══════════════════════════════════════════════════════════════
  //  Group 3 — Nonce uniqueness (production random path)
  // ══════════════════════════════════════════════════════════════
  group('Nonce uniqueness (random nonce generation)', () {
    late EncryptionService service;

    setUpAll(() async => service = await _makeService());

    test('two random-nonce encryptions produce different IVs', () async {
      // Do NOT inject a nonce — exercise the production code path.
      final e1 = await service.encrypt(_samplePayload);
      final e2 = await service.encrypt(_samplePayload);
      // Probability of collision: 1/2^96 ≈ 0. If this ever fails, the
      // CSPRNG is broken — escalate as a Tier 2 Cryptographic Engine Fault.
      expect(e1.iv, isNot(equals(e2.iv)));
    });

    test('two random-nonce encryptions produce different ciphertexts', () async {
      final e1 = await service.encrypt(_samplePayload);
      final e2 = await service.encrypt(_samplePayload);
      expect(e1.encryptedData, isNot(equals(e2.encryptedData)));
    });
  });

  // ══════════════════════════════════════════════════════════════
  //  Group 4 — Base64 / envelope format constraints
  // ══════════════════════════════════════════════════════════════
  group('TelemetryEnvelope format constraints', () {
    late EncryptionService service;
    late TelemetryEnvelope envelope;

    setUpAll(() async {
      service = await _makeService();
      envelope = await service.encrypt(_samplePayload, nonce: _fixedNonce);
    });

    test('iv decodes to exactly 12 bytes', () {
      // AES-GCM nonce must be 12 bytes to match backend Zod minLen 16
      expect(base64.decode(envelope.iv).length, equals(12));
    });

    test('iv is exactly 16 base64 characters', () {
      // 12 bytes with no padding → base64 output is ceil(12/3)*4 = 16 chars
      expect(envelope.iv.length, equals(16));
    });

    test('authTag decodes to exactly 16 bytes', () {
      // AES-GCM tag is always 128 bits = 16 bytes
      expect(base64.decode(envelope.authTag).length, equals(16));
    });

    test('authTag is exactly 24 base64 characters', () {
      // 16 bytes → ceil(16/3)*4 = 24 chars (with one "=" pad)
      expect(envelope.authTag.length, equals(24));
    });

    test('encryptedData is non-empty base64', () {
      expect(envelope.encryptedData, isNotEmpty);
      // Should decode without throwing
      expect(() => base64.decode(envelope.encryptedData), returnsNormally);
    });

    test('iv embedded in envelope matches injected nonce', () {
      // The envelope.iv must exactly round-trip the injected nonce bytes.
      expect(envelope.ivBytes, equals(_fixedNonce));
    });

    test('toJson() produces backend-compatible structure', () {
      final json = envelope.toJson();
      expect(json.keys, containsAll(['encryptedData', 'iv', 'authTag']));
      expect(json['encryptedData'], isA<String>());
      expect(json['iv'], isA<String>());
      expect(json['authTag'], isA<String>());
    });

    test('fromJson() round-trips toJson() without data loss', () {
      final restored = TelemetryEnvelope.fromJson(envelope.toJson());
      expect(restored.encryptedData, equals(envelope.encryptedData));
      expect(restored.iv, equals(envelope.iv));
      expect(restored.authTag, equals(envelope.authTag));
    });
  });

  // ══════════════════════════════════════════════════════════════
  //  Group 5 — Tamper detection (GCM authentication)
  // ══════════════════════════════════════════════════════════════
  group('Tamper detection — SecretBoxAuthenticationError', () {
    late EncryptionService service;
    late TelemetryEnvelope goodEnvelope;

    setUpAll(() async {
      service = await _makeService();
      goodEnvelope =
          await service.encrypt(_samplePayload, nonce: _fixedNonce);
    });

    test('mutated ciphertext byte throws SecretBoxAuthenticationError', () async {
      final tampered = List<int>.from(base64.decode(goodEnvelope.encryptedData));
      tampered[0] ^= 0xFF; // flip all bits in first byte

      final tamperedEnvelope = TelemetryEnvelope(
        encryptedData: base64.encode(tampered),
        iv: goodEnvelope.iv,
        authTag: goodEnvelope.authTag,
      );

      await expectLater(
        () => service.decrypt(tamperedEnvelope),
        throwsA(isA<SecretBoxAuthenticationError>()),
      );
    });

    test('mutated authTag byte throws SecretBoxAuthenticationError', () async {
      final tampered = List<int>.from(base64.decode(goodEnvelope.authTag));
      tampered[0] ^= 0x01; // flip one bit

      final tamperedEnvelope = TelemetryEnvelope(
        encryptedData: goodEnvelope.encryptedData,
        iv: goodEnvelope.iv,
        authTag: base64.encode(tampered),
      );

      await expectLater(
        () => service.decrypt(tamperedEnvelope),
        throwsA(isA<SecretBoxAuthenticationError>()),
      );
    });

    test('mutated IV causes SecretBoxAuthenticationError', () async {
      // Wrong IV → decryption produces garbage → tag mismatch → throws.
      final tampered = List<int>.from(goodEnvelope.ivBytes);
      tampered[0] ^= 0xFF;

      final tamperedEnvelope = TelemetryEnvelope(
        encryptedData: goodEnvelope.encryptedData,
        iv: base64.encode(tampered),
        authTag: goodEnvelope.authTag,
      );

      await expectLater(
        () => service.decrypt(tamperedEnvelope),
        throwsA(isA<SecretBoxAuthenticationError>()),
      );
    });
  });

  // ══════════════════════════════════════════════════════════════
  //  Group 6 — Key isolation
  // ══════════════════════════════════════════════════════════════
  group('Key isolation', () {
    late EncryptionService serviceA;
    late EncryptionService serviceB;

    setUpAll(() async {
      serviceA = await _makeService();
      serviceB = await _makeAltService();
    });

    test('payload encrypted by key A cannot be decrypted by key B', () async {
      final envelope = await serviceA.encrypt(_samplePayload, nonce: _fixedNonce);

      await expectLater(
        () => serviceB.decrypt(envelope),
        throwsA(isA<SecretBoxAuthenticationError>()),
      );
    });
  });

  // ══════════════════════════════════════════════════════════════
  //  Group 7 — Edge-case payloads
  // ══════════════════════════════════════════════════════════════
  group('Edge-case payloads', () {
    late EncryptionService service;

    setUpAll(() async => service = await _makeService());

    test('empty map {} round-trips correctly', () async {
      final envelope = await service.encrypt({}, nonce: _fixedNonce);
      final recovered = await service.decrypt(envelope);
      expect(recovered, isEmpty);
    });

    test('Unicode merchant name survives UTF-8 round-trip', () async {
      final payload = <String, dynamic>{
        'merchant': 'スシロー', // Japanese characters
        'amount': 1200.0,
      };
      final envelope = await service.encrypt(payload, nonce: _fixedNonce);
      final recovered = await service.decrypt(envelope);
      expect(recovered['merchant'], equals('スシロー'));
    });

    test('null values in map survive JSON round-trip', () async {
      final payload = <String, dynamic>{
        'merchant': null,
        'amount': 99.0,
        'notes': null,
      };
      final envelope = await service.encrypt(payload, nonce: _fixedNonce);
      final recovered = await service.decrypt(envelope);
      expect(recovered['merchant'], isNull);
      expect(recovered['notes'], isNull);
      expect(recovered['amount'], equals(99.0));
    });

    test('large payload (full ParsedSmsData + 1000-char notes) round-trips', () async {
      final bigPayload = Map<String, dynamic>.from(_samplePayload)
        ..['notes'] = 'X' * 1000;
      final envelope = await service.encrypt(bigPayload, nonce: _fixedNonce);
      final recovered = await service.decrypt(envelope);
      expect((recovered['notes'] as String).length, equals(1000));
    });

    test('ciphertext length is same as plaintext length (GCM stream cipher)', () async {
      final plainText = jsonEncode(_samplePayload);
      final envelope = await service.encrypt(_samplePayload, nonce: _fixedNonce);
      // GCM is a stream cipher — ciphertext length == plaintext length.
      expect(
        base64.decode(envelope.encryptedData).length,
        equals(utf8.encode(plainText).length),
      );
    });
  });
}
