// ignore_for_file: dangling_library_doc_comments
/// sms_parser.dart
///
/// Zero-Trust Financial Telemetry System — SMS Parser
/// ────────────────────────────────────────────────────
/// Extracts structured financial signals from raw bank SMS text.
///
/// Architecture note — Why a plaintext parser?
/// ─────────────────────────────────────────────
/// The *parsed* data (amount, merchant) is NOT stored on the server.
/// This class produces a [ParsedSmsData] object that is encrypted
/// on-device (AES-256-GCM) before any network call. The server only
/// ever sees opaque ciphertext — it is blind to the plaintext result.
///
/// The regex patterns here are intentionally conservative: if no
/// match is found for a given field it is left null rather than
/// returning a guess. The caller decides whether to proceed.

/// Holds the structured data extracted from a single bank SMS.
class ParsedSmsData {
  /// Raw sender (e.g. "VK-HDFCBK", "AD-ICICIB")
  final String sender;

  /// Transaction amount (positive value, currency-neutral)
  final double? amount;

  /// Merchant / payee name — may be null for ATM withdrawals, etc.
  final String? merchant;

  /// "debit" | "credit" | null
  final String? transactionType;

  /// Last N digits of the card/account referenced in the SMS.
  final String? accountSuffix;

  /// Available account balance after the transaction, if disclosed.
  final double? availableBalance;

  /// Original raw SMS body — preserved for the E2EE payload.
  final String rawBody;

  const ParsedSmsData({
    required this.sender,
    required this.rawBody,
    this.amount,
    this.merchant,
    this.transactionType,
    this.accountSuffix,
    this.availableBalance,
  });

  /// Returns true only when the minimum financial signals are present.
  bool get isActionable => amount != null;

  Map<String, dynamic> toJson() => {
        'sender': sender,
        'rawBody': rawBody,
        'amount': amount,
        'merchant': merchant,
        'transactionType': transactionType,
        'accountSuffix': accountSuffix,
        'availableBalance': availableBalance,
      };

  @override
  String toString() =>
      'ParsedSmsData(sender: $sender, amount: $amount, '
      'merchant: $merchant, type: $transactionType)';
}

/// Stateless SMS parser — call [SmsParser.parse] with a raw SMS body.
class SmsParser {
  SmsParser._(); // purely static — no instantiation needed

  // ──────────────────────────────────────────────────────────────
  //  Amount patterns
  //  Covers:  INR 1,234.56 / Rs.1234.56 / USD 99.00 / ₹500
  //  Groups:  (1) currency?  (2) amount digits+commas+decimal
  // ──────────────────────────────────────────────────────────────
  static final _amountPatterns = <RegExp>[
    // ── Priority 1: plain float immediately before a debit/credit verb ──
    // Most precise — verb-anchored, cannot match balance figures.
    // e.g. "999.99 debited via UPI"
    RegExp(
      r'([\d,]+\.\d{1,2})\s+(?:debited|credited|paid)',
      caseSensitive: false,
    ),

    // ── Priority 2: keyword-prefixed amount ──────────────────────────
    // e.g. "amount of 5,000.00" / "txn of 250"
    RegExp(
      r'(?:amount|txn|transaction)\s+(?:of\s+)?(?:INR|Rs\.?|₹)?\s*([\d,]+(?:\.\d{1,2})?)',
      caseSensitive: false,
    ),

    // ── Priority 3: currency-prefix amount ──────────────────────────
    // e.g. "INR 1,234.56" / "Rs.500.00" / "₹75"
    // Negative lookbehind excludes balance context words so that
    // "Bal Rs.20,000.00" or "Avl bal Rs.12,345.67" are never captured
    // as the transaction amount.
    RegExp(
      r'(?<!(?:bal|balance|avl|avail)[^a-z]{0,10})'
      r'(?:INR|Rs\.?|USD|EUR|GBP|₹)\s*([\d,]+(?:\.\d{1,2})?)',
      caseSensitive: false,
    ),
  ];

  // ──────────────────────────────────────────────────────────────
  //  Transaction type patterns
  // ──────────────────────────────────────────────────────────────
  static final _debitPattern = RegExp(
    r'\b(?:debited|debit|paid|payment|spent|withdrawn|withdrawal)\b',
    caseSensitive: false,
  );
  static final _creditPattern = RegExp(
    r'\b(?:credited|credit|received|refund|cashback)\b',
    caseSensitive: false,
  );

  // ──────────────────────────────────────────────────────────────
  //  Merchant patterns
  //  Tries to capture the name after common prepositions.
  //  Examples:
  //    "at AMAZON"             → "AMAZON"
  //    "to UPI/merchant@bank"  → "merchant"
  //    "towards SWIGGY"        → "SWIGGY"
  // ──────────────────────────────────────────────────────────────
  static final _merchantPatterns = <RegExp>[
    // "at Merchant Name" — stops at sentence boundaries
    RegExp(r'\bat\s+([A-Z][A-Za-z0-9 &.\-]{2,40}?)(?:\s+on|\s+via|\.|,|$)'),
    // "to UPI/some-merchant@bank"
    RegExp(r'\bto\s+(?:UPI\/)?([A-Za-z0-9._\-]+)@[A-Za-z]+\b'),
    // "towards <Merchant>"
    RegExp(r'\btowards\s+([A-Z][A-Za-z0-9 &.\-]{2,40}?)(?:\s+on|\s+via|\.|,|$)'),
    // "Info: <Merchant Name>"
    RegExp(r'\bInfo:\s*([A-Z][A-Za-z0-9 &.\-]{2,40}?)(?:\s+on|\s+via|\.|,|$)'),
  ];

  // ──────────────────────────────────────────────────────────────
  //  Account suffix  "XX1234" / "ending 5678" / "acct *9012"
  // ──────────────────────────────────────────────────────────────
  static final _accountPattern = RegExp(
    r'(?:[Xx]{2,4}|acct\s*\*?|ending\s+)(\d{4})',
    caseSensitive: false,
  );

  // ──────────────────────────────────────────────────────────────
  //  Available balance  "Avl bal INR 10,234.56"
  // ──────────────────────────────────────────────────────────────
  static final _balancePattern = RegExp(
    r'(?:Avl\.?\s*[Bb]al\.?|Available\s+[Bb]alance)\s*:?\s*(?:INR|Rs\.?|₹)?\s*([\d,]+(?:\.\d{1,2})?)',
    caseSensitive: false,
  );

  // ──────────────────────────────────────────────────────────────
  //  SMS origin filter
  //  Bank SMS originators typically use 6-char alphanumeric codes.
  //  Pure numeric senders are almost certainly OTP / personal SMS.
  // ──────────────────────────────────────────────────────────────
  static bool looksLikeBankSms(String sender) {
    // Sender IDs like "VK-HDFCBK", "AD-ICICIB", "BZ-AXISBK"
    return RegExp(r'^[A-Za-z]{2}-[A-Za-z0-9]{4,}$').hasMatch(sender) ||
        RegExp(r'^[A-Za-z]{2,8}$').hasMatch(sender);
  }

  // ──────────────────────────────────────────────────────────────
  //  Public API
  // ──────────────────────────────────────────────────────────────

  /// Parses [body] (raw SMS text) from [sender].
  ///
  /// Returns null if the SMS does not appear to be a bank
  /// transaction message (no amount signal found).
  static ParsedSmsData? parse({
    required String sender,
    required String body,
  }) {
    final amount = _extractAmount(body);
    if (amount == null) return null; // not a financial SMS

    return ParsedSmsData(
      sender: sender,
      rawBody: body,
      amount: amount,
      merchant: _extractMerchant(body),
      transactionType: _extractType(body),
      accountSuffix: _extractAccountSuffix(body),
      availableBalance: _extractBalance(body),
    );
  }

  // ─── Private helpers ──────────────────────────────────────────

  static double? _extractAmount(String body) {
    for (final pattern in _amountPatterns) {
      final match = pattern.firstMatch(body);
      if (match != null) {
        final raw = match.group(1)?.replaceAll(',', '');
        if (raw != null) return double.tryParse(raw);
      }
    }
    return null;
  }

  static String? _extractMerchant(String body) {
    for (final pattern in _merchantPatterns) {
      final match = pattern.firstMatch(body);
      if (match != null) {
        final name = match.group(1)?.trim();
        if (name != null && name.length >= 2) return name;
      }
    }
    return null;
  }

  static String? _extractType(String body) {
    if (_debitPattern.hasMatch(body)) return 'debit';
    if (_creditPattern.hasMatch(body)) return 'credit';
    return null;
  }

  static String? _extractAccountSuffix(String body) {
    final match = _accountPattern.firstMatch(body);
    return match?.group(1);
  }

  static double? _extractBalance(String body) {
    final match = _balancePattern.firstMatch(body);
    if (match == null) return null;
    final raw = match.group(1)?.replaceAll(',', '');
    return raw == null ? null : double.tryParse(raw);
  }
}
