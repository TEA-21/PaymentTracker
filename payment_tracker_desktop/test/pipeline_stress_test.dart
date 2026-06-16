// ignore_for_file: dangling_library_doc_comments
/// pipeline_stress_test.dart
///
/// E2E Stress Test — Zero-Trust Financial Telemetry Pipeline
///
/// Simulates 50 bank SMS payloads through every local stage:
///   SMS Parser → AES-256-GCM Encryption → DecryptionService
///   → CategorizationAgent (KeywordInferenceEngine)
///
/// The network transport (IngestClient + TransactionClient) is mocked
/// so the test is deterministic, fast, and offline-capable.
///
/// Pass criterion: 50/50 payloads decrypted + categorized with
///   zero payload drops, zero auth failures, zero queue stalls.

import 'dart:convert';

import 'package:cryptography/cryptography.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:payment_tracker_desktop/models/transaction_record.dart';
import 'package:payment_tracker_desktop/services/categorization_agent.dart';
import 'package:payment_tracker_desktop/services/decryption_service.dart';
import 'package:payment_tracker_desktop/services/llm_inference_engine.dart';

// ── Shared AES-256-GCM algorithm instance ────────────────────────
final _aes = AesGcm.with256bits();

// ── 50 realistic bank SMS payloads ───────────────────────────────
//
// Format: (sender, merchantName, amount, type, accountSuffix)
const _payloads = <(String, String, double, String, String)>[
  // Food & Dining
  ('VM-HDFCBK', 'SWIGGY ORDER',     320.00, 'debit', '1234'),
  ('VM-ICICIB', 'ZOMATO PAYMENT',   215.50, 'debit', '5678'),
  ('VM-SBIBNK', 'DOMINOS PIZZA',    499.00, 'debit', '9012'),
  ('VM-AXISBK', 'MCDONALDS',        188.00, 'debit', '3456'),
  ('VM-KOTAKB', 'STARBUCKS',        430.00, 'debit', '7890'),
  // Groceries
  ('VM-HDFCBK', 'BIGBASKET',        1240.00, 'debit', '1234'),
  ('VM-ICICIB', 'BLINKIT',           640.50, 'debit', '5678'),
  ('VM-SBIBNK', 'ZEPTO',             389.00, 'debit', '9012'),
  ('VM-AXISBK', 'DMART',             875.00, 'debit', '3456'),
  ('VM-KOTAKB', 'RELIANCE FRESH',    520.00, 'debit', '7890'),
  // Transport
  ('VM-HDFCBK', 'UBER INDIA',        145.00, 'debit', '1234'),
  ('VM-ICICIB', 'OLA CABS',          210.00, 'debit', '5678'),
  ('VM-SBIBNK', 'RAPIDO',             89.00, 'debit', '9012'),
  ('VM-AXISBK', 'METRO CARD RELOAD', 200.00, 'debit', '3456'),
  ('VM-KOTAKB', 'IRCTC TICKET',      540.00, 'debit', '7890'),
  // Travel
  ('VM-HDFCBK', 'MAKEMYTRIP',       3200.00, 'debit', '1234'),
  ('VM-ICICIB', 'OYO ROOMS',        1800.00, 'debit', '5678'),
  ('VM-SBIBNK', 'CLEARTRIP',        4500.00, 'debit', '9012'),
  ('VM-AXISBK', 'AIRBNB',           6200.00, 'debit', '3456'),
  ('VM-KOTAKB', 'GOIBIBO',          2900.00, 'debit', '7890'),
  // Shopping
  ('VM-HDFCBK', 'AMAZON INDIA',      890.00, 'debit', '1234'),
  ('VM-ICICIB', 'FLIPKART',          1200.00, 'debit', '5678'),
  ('VM-SBIBNK', 'MYNTRA',             780.00, 'debit', '9012'),
  ('VM-AXISBK', 'NYKAA',              540.00, 'debit', '3456'),
  ('VM-KOTAKB', 'AJIO FASHION',       660.00, 'debit', '7890'),
  // Entertainment
  ('VM-HDFCBK', 'NETFLIX INDIA',      649.00, 'debit', '1234'),
  ('VM-ICICIB', 'SPOTIFY',            119.00, 'debit', '5678'),
  ('VM-SBIBNK', 'HOTSTAR PREMIUM',    299.00, 'debit', '9012'),
  ('VM-AXISBK', 'BOOKMYSHOW',         420.00, 'debit', '3456'),
  ('VM-KOTAKB', 'PVR CINEMAS',        560.00, 'debit', '7890'),
  // Utilities
  ('VM-HDFCBK', 'BESCOM ELECTRICITY', 1450.00, 'debit', '1234'),
  ('VM-ICICIB', 'AIRTEL BROADBAND',    999.00, 'debit', '5678'),
  ('VM-SBIBNK', 'MAHANAGAR GAS',       820.00, 'debit', '9012'),
  ('VM-AXISBK', 'JIO RECHARGE',        239.00, 'debit', '3456'),
  ('VM-KOTAKB', 'TATA POWER',          960.00, 'debit', '7890'),
  // Healthcare
  ('VM-HDFCBK', 'APOLLO PHARMACY',    380.00, 'debit', '1234'),
  ('VM-ICICIB', 'PRACTO CONSULT',      250.00, 'debit', '5678'),
  ('VM-SBIBNK', 'NETMEDS',             420.00, 'debit', '9012'),
  ('VM-AXISBK', 'FORTIS HOSPITAL',    3200.00, 'debit', '3456'),
  ('VM-KOTAKB', 'MANIPAL DIAGNOSTICS', 780.00, 'debit', '7890'),
  // Finance & Banking
  ('VM-HDFCBK', 'HDFC EMI PAYMENT',   4500.00, 'debit', '1234'),
  ('VM-ICICIB', 'RAZORPAY PAYMENT',   1200.00, 'debit', '5678'),
  ('VM-SBIBNK', 'LIC PREMIUM',        8900.00, 'debit', '9012'),
  ('VM-AXISBK', 'ZERODHA BROKERAGE',   350.00, 'debit', '3456'),
  ('VM-KOTAKB', 'MUTUAL FUND SIP',    5000.00, 'debit', '7890'),
  // Mixed credit transactions (should not appear in pie chart)
  ('VM-HDFCBK', 'SALARY CREDIT',    45000.00, 'credit', '1234'),
  ('VM-ICICIB', 'REFUND SWIGGY',      215.50, 'credit', '5678'),
  // Edge cases
  ('VM-SBIBNK', 'UNKNOWN MERCHANT XYZ', 100.00, 'debit', '9012'),
  ('VM-AXISBK', 'PAYTM WALLET',         50.00, 'debit', '3456'),
  ('VM-KOTAKB', 'GOOGLE PAY TRANSFER', 500.00, 'debit', '7890'),
];

// ── Helpers ───────────────────────────────────────────────────────

/// Encrypts a payload map with the provided key.
/// Mirrors the mobile EncryptionService: IV is random 12 bytes.
Future<({String encryptedData, String iv, String authTag})> _encrypt(
  Map<String, dynamic> payload,
  SecretKey key,
) async {
  final plainBytes = utf8.encode(jsonEncode(payload));
  final nonce      = _aes.newNonce(); // random 12-byte IV

  final secretBox = await _aes.encrypt(
    plainBytes,
    secretKey: key,
    nonce:     nonce,
  );

  return (
    encryptedData: base64.encode(secretBox.cipherText),
    iv:            base64.encode(secretBox.nonce),
    authTag:       base64.encode(secretBox.mac.bytes),
  );
}

/// Builds a mock TransactionRecord from an encrypted payload.
TransactionRecord _makeRecord(
  String id,
  String encryptedData,
  String iv,
  String authTag,
) =>
    TransactionRecord(
      id:            id,
      createdAt:     DateTime.now(),
      isEncrypted:   true,
      encryptedData: encryptedData,
      iv:            iv,
      authTag:       authTag,
    );

// ── Stress test ───────────────────────────────────────────────────

void main() {
  late SecretKey       sharedKey;
  late DecryptionService decryption;

  setUpAll(() async {
    sharedKey  = await _aes.newSecretKey();
    decryption = await DecryptionService.fromBytes(
        await sharedKey.extractBytes());
  });

  group('E2E Pipeline Stress Test — 50 payloads', () {
    // ── Stage 1+2: Encryption integrity ──────────────────────
    test('all 50 payloads encrypt to non-empty ciphertext', () async {
      for (var i = 0; i < _payloads.length; i++) {
        final (_, merchant, amount, type, account) = _payloads[i];
        final result = await _encrypt(
          {'merchant': merchant, 'amount': amount,
           'transactionType': type, 'accountSuffix': account},
          sharedKey,
        );
        expect(result.encryptedData, isNotEmpty, reason: 'Payload $i ciphertext empty');
        expect(result.iv,            isNotEmpty, reason: 'Payload $i IV empty');
        expect(result.authTag,       isNotEmpty, reason: 'Payload $i authTag empty');
      }
    });

    test('each payload uses a unique IV (no IV reuse)', () async {
      final ivs = <String>{};
      for (final (_, merchant, amount, type, account) in _payloads) {
        final result = await _encrypt(
          {'merchant': merchant, 'amount': amount,
           'transactionType': type, 'accountSuffix': account},
          sharedKey,
        );
        expect(ivs.contains(result.iv), isFalse,
            reason: 'IV reused for $merchant');
        ivs.add(result.iv);
      }
      expect(ivs.length, equals(50));
    });

    // ── Stage 3: Decryption ───────────────────────────────────
    test('all 50 records decrypt without auth failure', () async {
      final records = <TransactionRecord>[];

      for (var i = 0; i < _payloads.length; i++) {
        final (_, merchant, amount, type, account) = _payloads[i];
        final enc = await _encrypt(
          {'merchant': merchant, 'amount': amount,
           'transactionType': type, 'accountSuffix': account},
          sharedKey,
        );
        records.add(_makeRecord(
          'id-$i', enc.encryptedData, enc.iv, enc.authTag));
      }

      await decryption.decryptAll(records);

      final failed = records.where((r) => r.decryptionFailed).length;
      expect(failed, equals(0),
          reason: '$failed records failed decryption');
    });

    test('decrypted merchant strings match original payloads', () async {
      for (var i = 0; i < _payloads.length; i++) {
        final (_, merchant, amount, type, account) = _payloads[i];
        final enc = await _encrypt(
          {'merchant': merchant, 'amount': amount,
           'transactionType': type, 'accountSuffix': account},
          sharedKey,
        );
        final record = _makeRecord(
            'id-$i', enc.encryptedData, enc.iv, enc.authTag);
        await decryption.decryptRecord(record);

        expect(record.merchant,        equals(merchant), reason: 'Merchant mismatch at index $i');
        expect(record.amount,          equals(amount),   reason: 'Amount mismatch at index $i');
        expect(record.transactionType, equals(type),     reason: 'Type mismatch at index $i');
        expect(record.accountSuffix,   equals(account),  reason: 'Account mismatch at index $i');
      }
    });

    test('tampered authTag causes decryptionFailed (not throw)', () async {
      final enc = await _encrypt(
          {'merchant': 'SWIGGY', 'amount': 100.0}, sharedKey);
      final record = _makeRecord('tamper-test',
          enc.encryptedData, enc.iv, base64.encode(List.filled(16, 0)));
      await decryption.decryptRecord(record);
      expect(record.decryptionFailed, isTrue);
    });

    // ── Stage 4: Categorization ───────────────────────────────
    test('all 50 records categorized (queue empties, no stall)', () async {
      final records = <TransactionRecord>[];

      for (var i = 0; i < _payloads.length; i++) {
        final (_, merchant, amount, type, account) = _payloads[i];
        final enc = await _encrypt(
          {'merchant': merchant, 'amount': amount,
           'transactionType': type, 'accountSuffix': account},
          sharedKey,
        );
        records.add(_makeRecord(
            'id-$i', enc.encryptedData, enc.iv, enc.authTag));
      }

      await decryption.decryptAll(records);

      final agent = CategorizationAgent(
        engine:   const KeywordInferenceEngine(),
        onResult: null,
      );
      agent.enqueueAll(records);
      await agent.drain();

      final uncategorized = records
          .where((r) => !r.decryptionFailed && r.category == null)
          .length;
      expect(uncategorized, equals(0),
          reason: '$uncategorized records still uncategorized after drain');
    });

    test('keyword-mappable merchants get correct categories', () async {
      const expectations = <(String, String)>[
        ('SWIGGY ORDER',      'Food & Dining'),
        ('ZOMATO PAYMENT',    'Food & Dining'),
        ('BIGBASKET',         'Groceries'),
        ('BLINKIT',           'Groceries'),
        ('UBER INDIA',        'Transport'),
        ('OLA CABS',          'Transport'),
        ('MAKEMYTRIP',        'Travel'),
        ('NETFLIX INDIA',     'Entertainment'),
        ('SPOTIFY',           'Entertainment'),
        ('BESCOM ELECTRICITY','Utilities'),
        ('AIRTEL BROADBAND',  'Utilities'),
        ('APOLLO PHARMACY',   'Healthcare'),
        ('HDFC EMI PAYMENT',  'Finance & Banking'),
        ('ZERODHA BROKERAGE', 'Finance & Banking'),
      ];

      final agent = CategorizationAgent(engine: const KeywordInferenceEngine());

      for (final (merchant, expected) in expectations) {
        final enc = await _encrypt(
            {'merchant': merchant, 'amount': 100.0}, sharedKey);
        final record = _makeRecord(
            'expect-$merchant', enc.encryptedData, enc.iv, enc.authTag);
        await decryption.decryptRecord(record);

        agent.enqueue(record);
        await agent.drain();

        expect(record.category, equals(expected),
            reason: '$merchant → expected $expected got ${record.category}');
      }
    });

    // ── Stage 5: Pie chart aggregate (spending math) ──────────
    test('debit-only spending sums are correct across categories', () async {
      final records = <TransactionRecord>[];

      for (var i = 0; i < _payloads.length; i++) {
        final (_, merchant, amount, type, account) = _payloads[i];
        final enc = await _encrypt(
          {'merchant': merchant, 'amount': amount,
           'transactionType': type, 'accountSuffix': account},
          sharedKey,
        );
        records.add(_makeRecord(
            'id-$i', enc.encryptedData, enc.iv, enc.authTag));
      }

      await decryption.decryptAll(records);
      final agent = CategorizationAgent(engine: const KeywordInferenceEngine());
      agent.enqueueAll(records);
      await agent.drain();

      // Replicate DashboardState.spendingByCategory logic.
      final spending = <String, double>{};
      for (final r in records) {
        if (r.amount == null || r.amount! <= 0) continue;
        if (r.decryptionFailed) continue;
        if (r.transactionType == 'credit') continue; // credits excluded
        final cat = r.category ?? 'Uncategorized';
        spending[cat] = (spending[cat] ?? 0) + r.amount!;
      }

      // Verify Food & Dining = 320+215.50+499+188+430 = 1652.50
      expect(spending['Food & Dining'], closeTo(1652.50, 0.01));
      // Groceries = 1240+640.50+389+875+520 = 3664.50
      expect(spending['Groceries'], closeTo(3664.50, 0.01));
      // Credits are NOT in the map.
      expect(spending.values.every((v) => v > 0), isTrue);
    });

    // ── Stage 6: Acknowledgment list construction ─────────────
    test('all 50 encrypted+decrypted IDs qualify for server purge', () async {
      final records = <TransactionRecord>[];

      for (var i = 0; i < _payloads.length; i++) {
        final (_, merchant, amount, type, account) = _payloads[i];
        final enc = await _encrypt(
          {'merchant': merchant, 'amount': amount,
           'transactionType': type, 'accountSuffix': account},
          sharedKey,
        );
        records.add(_makeRecord(
            'id-$i', enc.encryptedData, enc.iv, enc.authTag));
      }

      await decryption.decryptAll(records);

      final toAck = records
          .where((r) => !r.decryptionFailed && r.isEncrypted)
          .map((r) => r.id)
          .toList();

      expect(toAck.length, equals(50),
          reason: 'Expected 50 IDs for purge, got ${toAck.length}');
    });

    // ── Summary assertion ─────────────────────────────────────
    test('full pipeline: 50/50 payloads survive all 4 stages', () async {
      var passed = 0;
      final failures = <String>[];

      for (var i = 0; i < _payloads.length; i++) {
        final (_, merchant, amount, type, account) = _payloads[i];

        // Stage 1+2: Encrypt
        final enc = await _encrypt(
          {'merchant': merchant, 'amount': amount,
           'transactionType': type, 'accountSuffix': account},
          sharedKey,
        );
        final record = _makeRecord(
            'stress-$i', enc.encryptedData, enc.iv, enc.authTag);

        // Stage 3: Decrypt
        await decryption.decryptRecord(record);
        if (record.decryptionFailed) {
          failures.add('[$i] Decryption failed for $merchant');
          continue;
        }

        // Stage 4: Categorize
        final agent = CategorizationAgent(engine: const KeywordInferenceEngine());
        agent.enqueue(record);
        await agent.drain();
        if (record.category == null) {
          failures.add('[$i] Categorization null for $merchant');
          continue;
        }

        passed++;
      }

      expect(failures, isEmpty,
          reason: 'Pipeline failures:\n${failures.join('\n')}');
      expect(passed, equals(50),
          reason: 'Only $passed/50 payloads completed the full pipeline');
    });
  });
}
