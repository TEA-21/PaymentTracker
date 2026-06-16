// ignore_for_file: dangling_library_doc_comments
/// transaction_record.dart — Unified transaction model

class TransactionRecord {
  final String   id;
  final DateTime createdAt;
  final bool     isEncrypted;

  // E2EE fields
  String? encryptedData;
  String? iv;
  String? authTag;

  // Manual plaintext fields (from server) or decrypted fields (filled client-side)
  double?  amount;
  String?  merchant;
  String?  category;
  String?  notes;

  // Additional fields extracted from the E2EE payload
  String?  accountSuffix;
  String?  transactionType;
  String?  sender;

  // Decryption state
  bool     decryptionFailed = false;

  TransactionRecord({
    required this.id,
    required this.createdAt,
    required this.isEncrypted,
    this.encryptedData,
    this.iv,
    this.authTag,
    this.amount,
    this.merchant,
    this.category,
    this.notes,
  });

  factory TransactionRecord.fromJson(Map<String, dynamic> json) {
    return TransactionRecord(
      id:            json['id']          as String,
      createdAt:     DateTime.parse(json['createdAt'] as String).toLocal(),
      isEncrypted:   json['isEncrypted'] as bool? ?? true,
      encryptedData: json['encryptedData'] as String?,
      iv:            json['iv']            as String?,
      authTag:       json['authTag']       as String?,
      amount:        (json['amount']   as num?)?.toDouble(),
      merchant:      json['merchant']  as String?,
      category:      json['category']  as String?,
      notes:         json['notes']     as String?,
    );
  }

  /// True if this encrypted record has been successfully decrypted.
  bool get isDecrypted =>
      isEncrypted && amount != null && !decryptionFailed;

  /// Display label for the data source.
  String get sourceLabel => isEncrypted ? 'E2EE' : 'Manual';
}
