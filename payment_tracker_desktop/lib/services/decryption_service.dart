// ignore_for_file: dangling_library_doc_comments
/// decryption_service.dart
///
/// Desktop AES-256-GCM decryption engine.
/// Mirror image of the mobile EncryptionService — takes a
/// TelemetryEnvelope (encryptedData + iv + authTag) and returns
/// the original plaintext Map.

import 'dart:convert';
import 'package:cryptography/cryptography.dart';
import 'package:flutter/foundation.dart';
import '../models/transaction_record.dart';

final _aes = AesGcm.with256bits();

class DecryptionService {
  final SecretKey _secretKey;

  DecryptionService._(this._secretKey);

  /// Production factory — supply the SecretKey loaded by DesktopKeyService.
  factory DecryptionService(SecretKey key) => DecryptionService._(key);

  /// Test factory — injects raw key bytes directly.
  static Future<DecryptionService> fromBytes(List<int> keyBytes) async {
    final key = await _aes.newSecretKeyFromBytes(keyBytes);
    return DecryptionService._(key);
  }

  // ── Public API ─────────────────────────────────────────────────

  /// Decrypts a single [TransactionRecord] in-place.
  ///
  /// On success: fills amount, merchant, category, notes,
  ///             accountSuffix, transactionType, sender.
  /// On failure: sets decryptionFailed = true and logs; never throws.
  Future<void> decryptRecord(TransactionRecord record) async {
    if (!record.isEncrypted) return; // Manual record — nothing to decrypt.

    final enc = record.encryptedData;
    final ivB = record.iv;
    final tag = record.authTag;
    if (enc == null || ivB == null || tag == null) {
      record.decryptionFailed = true;
      return;
    }

    try {
      final box = SecretBox(
        base64.decode(enc),
        nonce: base64.decode(ivB),
        mac:   Mac(base64.decode(tag)),
      );

      final plainBytes = await _aes.decrypt(box, secretKey: _secretKey);
      final payload    = jsonDecode(utf8.decode(plainBytes)) as Map<String, dynamic>;

      record.amount          = (payload['amount']           as num?)?.toDouble();
      record.merchant        = payload['merchant']          as String?;
      record.category        = payload['category']          as String?;
      record.notes           = payload['notes']             as String?;
      record.accountSuffix   = payload['accountSuffix']     as String?;
      record.transactionType = payload['transactionType']   as String?;
      record.sender          = payload['sender']            as String?;
    } on SecretBoxAuthenticationError {
      record.decryptionFailed = true;
      debugPrint('[decrypt] Auth failure for record ${record.id} — wrong key?');
    } catch (e) {
      record.decryptionFailed = true;
      debugPrint('[decrypt] Unexpected error for ${record.id}: $e');
    }
  }

  /// Decrypts a batch of records, returning them in the same order.
  Future<List<TransactionRecord>> decryptAll(
      List<TransactionRecord> records) async {
    for (final r in records) {
      await decryptRecord(r);
    }
    return records;
  }
}
