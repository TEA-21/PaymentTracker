// ignore_for_file: dangling_library_doc_comments
/// decryption_service_test.dart
///
/// QA scope: Decryption Engine Failures only.
/// Previously resolved mobile isolate and DB errors are excluded.

import 'dart:convert';
import 'package:cryptography/cryptography.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:payment_tracker_desktop/models/transaction_record.dart';
import 'package:payment_tracker_desktop/services/decryption_service.dart';

// ── Helpers ───────────────────────────────────────────────────────

final _aes = AesGcm.with256bits();

/// Builds a fixed 32-byte key (bytes 1..32).
Future<SecretKey> _makeKey() =>
    _aes.newSecretKeyFromBytes(List.generate(32, (i) => i + 1));

/// Encrypts [payload] with [key] and returns the three envelope fields.
Future<({String enc, String iv, String tag})> _encrypt(
    Map<String, dynamic> payload, SecretKey key) async {
  final nonce     = _aes.newNonce();
  final box       = await _aes.encrypt(
    utf8.encode(jsonEncode(payload)),
    secretKey: key,
    nonce: nonce,
  );
  return (
    enc: base64.encode(box.cipherText),
    iv:  base64.encode(box.nonce),
    tag: base64.encode(box.mac.bytes),
  );
}

/// Builds a minimal E2EE [TransactionRecord] with pre-encrypted fields.
Future<TransactionRecord> _makeRecord(
    Map<String, dynamic> payload, SecretKey key) async {
  final fields = await _encrypt(payload, key);
  final rec = TransactionRecord(
    id:            'test-id',
    createdAt:     DateTime(2026, 5, 19, 10, 30),
    isEncrypted:   true,
    encryptedData: fields.enc,
    iv:            fields.iv,
    authTag:       fields.tag,
  );
  return rec;
}

/// Builds a manual (plaintext) [TransactionRecord].
TransactionRecord _makeManual({double? amount, String? merchant}) =>
    TransactionRecord(
      id:          'manual-id',
      createdAt:   DateTime(2026, 5, 19),
      isEncrypted: false,
      amount:      amount,
      merchant:    merchant,
    );

// ── Tests ─────────────────────────────────────────────────────────

void main() {
  // ════════════════════════════════════════════════════════════
  //  Group 1 — Basic decryption round-trip
  // ════════════════════════════════════════════════════════════
  group('Basic round-trip', () {
    late SecretKey key;
    late DecryptionService svc;

    setUpAll(() async {
      key = await _makeKey();
      svc = DecryptionService(key);
    });

    test('decryptRecord fills amount from payload', () async {
      final rec = await _makeRecord({'amount': 500.0}, key);
      await svc.decryptRecord(rec);
      expect(rec.amount, equals(500.0));
    });

    test('decryptRecord fills merchant from payload', () async {
      final rec = await _makeRecord({'merchant': 'SWIGGY'}, key);
      await svc.decryptRecord(rec);
      expect(rec.merchant, equals('SWIGGY'));
    });

    test('decryptRecord fills transactionType from payload', () async {
      final rec = await _makeRecord({'transactionType': 'debit'}, key);
      await svc.decryptRecord(rec);
      expect(rec.transactionType, equals('debit'));
    });

    test('decryptRecord fills accountSuffix from payload', () async {
      final rec = await _makeRecord({'accountSuffix': '1234'}, key);
      await svc.decryptRecord(rec);
      expect(rec.accountSuffix, equals('1234'));
    });

    test('decryptRecord fills sender from payload', () async {
      final rec = await _makeRecord({'sender': 'VK-HDFCBK'}, key);
      await svc.decryptRecord(rec);
      expect(rec.sender, equals('VK-HDFCBK'));
    });

    test('decryptRecord fills notes from payload', () async {
      final rec = await _makeRecord({'notes': 'lunch money'}, key);
      await svc.decryptRecord(rec);
      expect(rec.notes, equals('lunch money'));
    });

    test('full payload round-trip recovers all seven fields', () async {
      final payload = {
        'amount': 1200.50,
        'merchant': 'スシロー',
        'transactionType': 'debit',
        'accountSuffix': '5678',
        'sender': 'AD-ICICIB',
        'notes': 'dinner out',
        'category': 'Food',
      };
      final rec = await _makeRecord(payload, key);
      await svc.decryptRecord(rec);
      expect(rec.amount,          equals(1200.50));
      expect(rec.merchant,        equals('スシロー'));
      expect(rec.transactionType, equals('debit'));
      expect(rec.accountSuffix,   equals('5678'));
      expect(rec.sender,          equals('AD-ICICIB'));
      expect(rec.notes,           equals('dinner out'));
      expect(rec.category,        equals('Food'));
    });

    test('decryptionFailed is false after successful decryption', () async {
      final rec = await _makeRecord({'amount': 100.0}, key);
      await svc.decryptRecord(rec);
      expect(rec.decryptionFailed, isFalse);
    });
  });

  // ════════════════════════════════════════════════════════════
  //  Group 2 — Manual (plaintext) record handling
  // ════════════════════════════════════════════════════════════
  group('Manual record handling', () {
    late DecryptionService svc;
    setUpAll(() async => svc = DecryptionService(await _makeKey()));

    test('manual record is a no-op — existing fields untouched', () async {
      final rec = _makeManual(amount: 300.0, merchant: 'Amazon');
      await svc.decryptRecord(rec);
      expect(rec.amount,   equals(300.0));
      expect(rec.merchant, equals('Amazon'));
      expect(rec.decryptionFailed, isFalse);
    });

    test('isDecrypted is false for manual records', () {
      final rec = _makeManual(amount: 50.0);
      expect(rec.isDecrypted, isFalse);
    });
  });

  // ════════════════════════════════════════════════════════════
  //  Group 3 — Tamper detection
  // ════════════════════════════════════════════════════════════
  group('Tamper detection (GCM authentication)', () {
    late SecretKey key;
    late DecryptionService svc;

    setUpAll(() async {
      key = await _makeKey();
      svc = DecryptionService(key);
    });

    test('mutated ciphertext → decryptionFailed = true', () async {
      final rec = await _makeRecord({'amount': 999.0}, key);
      final tampered = List<int>.from(base64.decode(rec.encryptedData!));
      tampered[0] ^= 0xFF;
      rec.encryptedData = base64.encode(tampered);

      await svc.decryptRecord(rec);
      expect(rec.decryptionFailed, isTrue);
      expect(rec.amount, isNull);
    });

    test('mutated authTag → decryptionFailed = true', () async {
      final rec = await _makeRecord({'amount': 888.0}, key);
      final tampered = List<int>.from(base64.decode(rec.authTag!));
      tampered[0] ^= 0x01;
      rec.authTag = base64.encode(tampered);

      await svc.decryptRecord(rec);
      expect(rec.decryptionFailed, isTrue);
    });

    test('mutated IV → decryptionFailed = true', () async {
      final rec = await _makeRecord({'amount': 777.0}, key);
      final tampered = List<int>.from(base64.decode(rec.iv!));
      tampered[0] ^= 0xFF;
      rec.iv = base64.encode(tampered);

      await svc.decryptRecord(rec);
      expect(rec.decryptionFailed, isTrue);
    });
  });

  // ════════════════════════════════════════════════════════════
  //  Group 4 — Wrong key
  // ════════════════════════════════════════════════════════════
  group('Wrong key isolation', () {
    test('record encrypted by key A fails decryption with key B', () async {
      final keyA   = await _makeKey();
      final keyB   = await _aes.newSecretKeyFromBytes(List.generate(32, (i) => 255 - i));
      final svcB   = DecryptionService(keyB);
      final rec    = await _makeRecord({'amount': 500.0}, keyA);

      await svcB.decryptRecord(rec);
      expect(rec.decryptionFailed, isTrue);
      expect(rec.amount, isNull);
    });
  });

  // ════════════════════════════════════════════════════════════
  //  Group 5 — Null / missing envelope fields
  // ════════════════════════════════════════════════════════════
  group('Missing envelope fields', () {
    late DecryptionService svc;
    setUpAll(() async => svc = DecryptionService(await _makeKey()));

    test('null encryptedData → decryptionFailed = true', () async {
      final rec = TransactionRecord(
          id: 'x', createdAt: DateTime.now(),
          isEncrypted: true, iv: 'aGVsbG8=', authTag: 'dGVzdA==');
      await svc.decryptRecord(rec);
      expect(rec.decryptionFailed, isTrue);
    });

    test('null iv → decryptionFailed = true', () async {
      final rec = TransactionRecord(
          id: 'x', createdAt: DateTime.now(),
          isEncrypted: true, encryptedData: 'aGVsbG8=', authTag: 'dGVzdA==');
      await svc.decryptRecord(rec);
      expect(rec.decryptionFailed, isTrue);
    });
  });

  // ════════════════════════════════════════════════════════════
  //  Group 6 — decryptAll batch
  // ════════════════════════════════════════════════════════════
  group('decryptAll batch', () {
    late SecretKey key;
    late DecryptionService svc;

    setUpAll(() async {
      key = await _makeKey();
      svc = DecryptionService(key);
    });

    test('decryptAll returns same-length list', () async {
      final records = await Future.wait([
        _makeRecord({'amount': 1.0}, key),
        _makeRecord({'amount': 2.0}, key),
        _makeRecord({'amount': 3.0}, key),
      ]);
      final result = await svc.decryptAll(records);
      expect(result.length, equals(3));
    });

    test('decryptAll decrypts all records in order', () async {
      final payloads = [
        {'amount': 100.0},
        {'amount': 200.0},
        {'amount': 300.0},
      ];
      final records = await Future.wait(
          payloads.map((p) => _makeRecord(p, key)));
      final result = await svc.decryptAll(records);
      expect(result.map((r) => r.amount).toList(),
          equals([100.0, 200.0, 300.0]));
    });

    test('decryptAll: failed record does not affect others', () async {
      final good = await _makeRecord({'amount': 42.0}, key);
      final bad  = await _makeRecord({'amount': 0.0},  key);
      // Corrupt the bad record
      bad.encryptedData = 'AAAAAAAAAAAAAAAA'; // random invalid
      final result = await svc.decryptAll([good, bad]);
      expect(result[0].amount,         equals(42.0));
      expect(result[1].decryptionFailed, isTrue);
    });
  });

  // ════════════════════════════════════════════════════════════
  //  Group 7 — DecryptionService.fromBytes factory
  // ════════════════════════════════════════════════════════════
  group('fromBytes factory', () {
    test('creates service from raw key bytes and decrypts correctly', () async {
      final keyBytes = List<int>.generate(32, (i) => i + 1);
      final keyForEnc = await _aes.newSecretKeyFromBytes(keyBytes);
      final rec = await _makeRecord({'amount': 55.0}, keyForEnc);

      final svc = await DecryptionService.fromBytes(keyBytes);
      await svc.decryptRecord(rec);
      expect(rec.amount, equals(55.0));
    });
  });
}
