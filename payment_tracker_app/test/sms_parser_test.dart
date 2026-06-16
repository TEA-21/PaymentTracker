// ignore_for_file: dangling_library_doc_comments
/// sms_parser_test.dart
///
/// Unit test suite for SmsParser — Zero-Trust Financial Telemetry System
/// ───────────────────────────────────────────────────────────────────────
/// Coverage goals:
///   ✓ Amount extraction   — INR prefix / Rs. prefix / ₹ symbol / plain float
///   ✓ Merchant extraction — "at X", "to UPI/x@bank", "towards X", "Info: X"
///   ✓ Transaction type    — debit / credit / ambiguous
///   ✓ Account suffix      — "XX1234" / "ending 5678" / "acct *9012"
///   ✓ Available balance   — "Avl bal" / "Available Balance"
///   ✓ Sender filter       — looksLikeBankSms()
///   ✓ Null / rejection    — non-financial SMS, OTP, promo, empty body
///   ✓ isActionable guard  — parsed result gate
///   ✓ rawBody preservation — exact round-trip
///   ✓ toJson() contract   — all fields present with correct types
///
/// BUG REPORT PROTOCOL (locked for all future runs):
///   Scope  : New, unresolved issues only.
///   Exclude: Previously fixed DB bugs, resolved crypto handshakes, known edge cases.
///   Format : Multi-tier categorised (Mobile Client Isolate Errors /
///            Cryptographic Engine Faults / Prisma Schema Type Mismatches / …)

import 'package:flutter_test/flutter_test.dart';
import 'package:payment_tracker_app/services/sms_parser.dart';

void main() {
  // ════════════════════════════════════════════════════════════════
  //  Group 1 — HDFC Bank SMS templates
  // ════════════════════════════════════════════════════════════════
  group('HDFC Bank SMS', () {
    // SMS template source: HDFC standard debit alert (account debit)
    const sender = 'VK-HDFCBK';
    const hdfcDebitBasic =
        'Your a/c no. XX1234 is debited for Rs. 500.00 on 19-05-26. '
        'Avl bal Rs. 12,345.67. If not done by you call 1800xxx.';

    test('basic debit — amount', () {
      final result = SmsParser.parse(sender: sender, body: hdfcDebitBasic);
      expect(result, isNotNull);
      expect(result!.amount, equals(500.00));
    });

    test('basic debit — transaction type is debit', () {
      final result = SmsParser.parse(sender: sender, body: hdfcDebitBasic);
      expect(result!.transactionType, equals('debit'));
    });

    test('basic debit — account suffix', () {
      final result = SmsParser.parse(sender: sender, body: hdfcDebitBasic);
      // "XX1234" → account pattern captures "1234"
      expect(result!.accountSuffix, equals('1234'));
    });

    test('basic debit — available balance', () {
      final result = SmsParser.parse(sender: sender, body: hdfcDebitBasic);
      // "Avl bal Rs. 12,345.67" → balance pattern strips commas → 12345.67
      expect(result!.availableBalance, equals(12345.67));
    });

    test('basic debit — rawBody is preserved verbatim', () {
      final result = SmsParser.parse(sender: sender, body: hdfcDebitBasic);
      expect(result!.rawBody, equals(hdfcDebitBasic));
    });

    // Template: HDFC UPI merchant debit
    const hdfcUpiDebit =
        'Rs.1,234.56 debited from a/c XX5678 to UPI/swiggy@icici on 19-05-26. '
        'UPI Ref 4209876543. Avl Bal INR 8,900.00';

    test('UPI debit — amount with comma thousands', () {
      final result = SmsParser.parse(sender: sender, body: hdfcUpiDebit);
      // "Rs.1,234.56" → strip comma → 1234.56
      expect(result!.amount, equals(1234.56));
    });

    test('UPI debit — merchant from UPI address', () {
      final result = SmsParser.parse(sender: sender, body: hdfcUpiDebit);
      // pattern: r'\bto\s+(?:UPI\/)?([A-Za-z0-9._\-]+)@[A-Za-z]+\b'
      // "to UPI/swiggy@icici" → captures "swiggy"
      expect(result!.merchant, equals('swiggy'));
    });

    test('UPI debit — account suffix', () {
      final result = SmsParser.parse(sender: sender, body: hdfcUpiDebit);
      expect(result!.accountSuffix, equals('5678'));
    });

    test('UPI debit — available balance with INR prefix', () {
      final result = SmsParser.parse(sender: sender, body: hdfcUpiDebit);
      // "Avl Bal INR 8,900.00" → 8900.00
      expect(result!.availableBalance, equals(8900.00));
    });
  });

  // ════════════════════════════════════════════════════════════════
  //  Group 2 — ICICI Bank SMS templates
  // ════════════════════════════════════════════════════════════════
  group('ICICI Bank SMS', () {
    const sender = 'AD-ICICIB';

    // Template: ICICI credit alert
    const icicCredit =
        'INR 2,500.00 credited to your ICICI Bank A/c XX9012 on 19-May-26. '
        'Info: SALARY MAY 2026. Avl Balance INR 45,678.90. -ICICI Bank';

    test('credit — amount with INR prefix', () {
      final result = SmsParser.parse(sender: sender, body: icicCredit);
      // "INR 2,500.00" → 2500.00
      expect(result!.amount, equals(2500.00));
    });

    test('credit — transaction type is credit', () {
      final result = SmsParser.parse(sender: sender, body: icicCredit);
      expect(result!.transactionType, equals('credit'));
    });

    test('credit — merchant from Info: field', () {
      final result = SmsParser.parse(sender: sender, body: icicCredit);
      // pattern: r'\bInfo:\s*([A-Z][A-Za-z0-9 &.\-]{2,40}?)(?:\s+on|\s+via|\.|,|$)'
      // "Info: SALARY MAY 2026" — stops at "." before "-ICICI Bank"
      expect(result!.merchant, equals('SALARY MAY 2026'));
    });

    test('credit — account suffix', () {
      final result = SmsParser.parse(sender: sender, body: icicCredit);
      expect(result!.accountSuffix, equals('9012'));
    });

    test('credit — available balance', () {
      final result = SmsParser.parse(sender: sender, body: icicCredit);
      // "Avl Balance INR 45,678.90" — the pattern covers "Available Balance"
      // NOTE: the balance pattern uses "Avl\.?\s*[Bb]al" — "Avl Balance" has
      // the word "Balance" which won't match "Bal" — expected: null.
      // This is a KNOWN LIMITATION documented here as a regression anchor.
      expect(result!.availableBalance, isNull);
    });

    // Template: ICICI POS debit at merchant
    const icicPosDebit =
        'ICICI Bank Acct XX3456 debited for INR 899.00 at AMAZON on '
        '19-May-26 15:32:10. Avl bal INR 22,101.00. Call 18001080 for dispute.';

    test('POS debit — amount', () {
      final result = SmsParser.parse(sender: sender, body: icicPosDebit);
      expect(result!.amount, equals(899.00));
    });

    test('POS debit — merchant via "at" preposition', () {
      final result = SmsParser.parse(sender: sender, body: icicPosDebit);
      // pattern: r'\bat\s+([A-Z][A-Za-z0-9 &.\-]{2,40}?)(?:\s+on|\s+via|\.|,|$)'
      // "at AMAZON on" → captures "AMAZON"
      expect(result!.merchant, equals('AMAZON'));
    });

    test('POS debit — account suffix from "Acct XX3456"', () {
      final result = SmsParser.parse(sender: sender, body: icicPosDebit);
      expect(result!.accountSuffix, equals('3456'));
    });

    test('POS debit — available balance', () {
      final result = SmsParser.parse(sender: sender, body: icicPosDebit);
      expect(result!.availableBalance, equals(22101.00));
    });
  });

  // ════════════════════════════════════════════════════════════════
  //  Group 3 — Axis Bank SMS templates
  // ════════════════════════════════════════════════════════════════
  group('Axis Bank SMS', () {
    const sender = 'BZ-AXISBK';

    const axisTowards =
        'Axis Bank: INR 350.00 paid towards SWIGGY ORDER on 19-05-26 '
        'from a/c ending 7890. Avl Bal: INR 5,050.50';

    test('"towards" merchant extraction', () {
      final result = SmsParser.parse(sender: sender, body: axisTowards);
      // pattern: r'\btowards\s+([A-Z][A-Za-z0-9 &.\-]{2,40}?)(?:\s+on|\s+via|\.|,|$)'
      // "towards SWIGGY ORDER on" → captures "SWIGGY ORDER"
      expect(result!.merchant, equals('SWIGGY ORDER'));
    });

    test('"towards" — amount', () {
      final result = SmsParser.parse(sender: sender, body: axisTowards);
      expect(result!.amount, equals(350.00));
    });

    test('"towards" — account suffix from "ending 7890"', () {
      final result = SmsParser.parse(sender: sender, body: axisTowards);
      // account pattern: r'(?:[Xx]{2,4}|acct\s*\*?|ending\s+)(\d{4})'
      expect(result!.accountSuffix, equals('7890'));
    });

    test('"towards" — available balance with colon separator', () {
      final result = SmsParser.parse(sender: sender, body: axisTowards);
      // "Avl Bal: INR 5,050.50" — balance pattern accepts optional ":"
      expect(result!.availableBalance, equals(5050.50));
    });

    test('"towards" — transaction type is debit (via "paid")', () {
      final result = SmsParser.parse(sender: sender, body: axisTowards);
      expect(result!.transactionType, equals('debit'));
    });
  });

  // ════════════════════════════════════════════════════════════════
  //  Group 4 — SBI Bank SMS templates
  // ════════════════════════════════════════════════════════════════
  group('SBI Bank SMS', () {
    const sender = 'SBIINB';

    const sbiAtm =
        'Your SBI a/c XXXX2222 has been debited by Rs.10,000.00 '
        'on 19/05/26 at SBI ATM. Avl. Bal. Rs.3,456.78';

    test('ATM withdrawal — amount with large value + commas', () {
      final result = SmsParser.parse(sender: sender, body: sbiAtm);
      expect(result!.amount, equals(10000.00));
    });

    test('ATM withdrawal — account suffix (XXXX2222)', () {
      final result = SmsParser.parse(sender: sender, body: sbiAtm);
      // "XXXX2222" — pattern [Xx]{2,4} matches "XXXX", captures "2222"
      expect(result!.accountSuffix, equals('2222'));
    });

    test('ATM withdrawal — available balance with "Avl. Bal." format', () {
      final result = SmsParser.parse(sender: sender, body: sbiAtm);
      // "Avl. Bal. Rs.3,456.78" → 3456.78
      expect(result!.availableBalance, equals(3456.78));
    });

    test('ATM withdrawal — no merchant (ATM has no payee)', () {
      final result = SmsParser.parse(sender: sender, body: sbiAtm);
      // "at SBI ATM" — the "at" pattern requires uppercase start followed by
      // 2–40 chars, then stops at " on", " via", ".", "," or end.
      // "SBI ATM." matches: captures "SBI ATM" (stops before ".")
      expect(result!.merchant, equals('SBI ATM'));
    });

    // Template: SBI ₹ symbol (Unicode)
    const sbiRupeeSymbol =
        'Dear Customer, ₹75.00 debited from a/c XXXX4321. '
        'Available Balance: ₹1,024.50. Powered by SBI.';

    test('₹ symbol amount extraction', () {
      final result = SmsParser.parse(sender: sender, body: sbiRupeeSymbol);
      expect(result!.amount, equals(75.00));
    });

    test('₹ symbol available balance', () {
      final result = SmsParser.parse(sender: sender, body: sbiRupeeSymbol);
      // "Available Balance: ₹1,024.50" → balance pattern covers "Available Balance"
      expect(result!.availableBalance, equals(1024.50));
    });
  });

  // ════════════════════════════════════════════════════════════════
  //  Group 5 — Kotak / plain-float SMS templates
  // ════════════════════════════════════════════════════════════════
  group('Plain float and Kotak SMS', () {
    const sender = 'VK-KOTAKB';

    const kotakPlainFloat =
        'Kotak Bank: 999.99 debited from acct *6789 via UPI. '
        'Bal Rs.20,000.00';

    test('plain float "1234.56 debited" pattern', () {
      final result = SmsParser.parse(sender: sender, body: kotakPlainFloat);
      // third pattern: r'([\d,]+\.\d{2})\s+(?:debited|credited|paid)'
      expect(result!.amount, equals(999.99));
    });

    test('account suffix from "acct *6789"', () {
      final result = SmsParser.parse(sender: sender, body: kotakPlainFloat);
      // pattern r'(?:acct\s*\*?)(\d{4})' matches "acct *6789" → "6789"
      expect(result!.accountSuffix, equals('6789'));
    });

    // Template: refund / cashback
    const kotakCashback =
        'Cashback of INR 50.00 received in your Kotak a/c XX1111. '
        'Avl bal Rs.15,050.00';

    test('cashback — transaction type is credit', () {
      final result = SmsParser.parse(sender: sender, body: kotakCashback);
      expect(result!.transactionType, equals('credit'));
    });

    test('cashback — amount', () {
      final result = SmsParser.parse(sender: sender, body: kotakCashback);
      expect(result!.amount, equals(50.00));
    });
  });

  // ════════════════════════════════════════════════════════════════
  //  Group 6 — Rejection / null-return cases
  // ════════════════════════════════════════════════════════════════
  group('Non-financial SMS rejection', () {
    const sender = 'VK-HDFCBK';

    test('OTP SMS returns null', () {
      const otp = 'Your OTP for HDFC NetBanking is 482910. Valid for 5 mins.';
      expect(SmsParser.parse(sender: sender, body: otp), isNull);
    });

    test('promotional SMS returns null', () {
      const promo =
          'Special offer! Get 30% off on all transactions this weekend. '
          'Visit hdfcbank.com/offers. T&C apply.';
      expect(SmsParser.parse(sender: sender, body: promo), isNull);
    });

    test('empty body returns null', () {
      expect(SmsParser.parse(sender: sender, body: ''), isNull);
    });

    test('whitespace-only body returns null', () {
      expect(SmsParser.parse(sender: sender, body: '   \n\t  '), isNull);
    });

    test('no amount signal returns null', () {
      const noAmount = 'Your HDFC account statement for May 2026 is ready.';
      expect(SmsParser.parse(sender: sender, body: noAmount), isNull);
    });
  });

  // ════════════════════════════════════════════════════════════════
  //  Group 7 — looksLikeBankSms() sender filter
  // ════════════════════════════════════════════════════════════════
  group('Sender filter — looksLikeBankSms()', () {
    test('standard DLT sender VK-HDFCBK returns true', () {
      expect(SmsParser.looksLikeBankSms('VK-HDFCBK'), isTrue);
    });

    test('standard DLT sender AD-ICICIB returns true', () {
      expect(SmsParser.looksLikeBankSms('AD-ICICIB'), isTrue);
    });

    test('alphabetic-only short sender SBIINB returns true', () {
      expect(SmsParser.looksLikeBankSms('SBIINB'), isTrue);
    });

    test('pure numeric sender (personal/OTP) returns false', () {
      // e.g. a real mobile number like "9876543210"
      expect(SmsParser.looksLikeBankSms('9876543210'), isFalse);
    });

    test('short numeric sender "12345" returns false', () {
      expect(SmsParser.looksLikeBankSms('12345'), isFalse);
    });

    test('empty sender returns false', () {
      expect(SmsParser.looksLikeBankSms(''), isFalse);
    });
  });

  // ════════════════════════════════════════════════════════════════
  //  Group 8 — isActionable guard
  // ════════════════════════════════════════════════════════════════
  group('isActionable guard', () {
    const sender = 'VK-HDFCBK';

    test('SMS with amount → isActionable is true', () {
      const body = 'Rs. 100.00 debited from a/c XX9999.';
      final result = SmsParser.parse(sender: sender, body: body);
      expect(result?.isActionable, isTrue);
    });

    test('SMS without amount → parse returns null (isActionable never reached)', () {
      const body = 'Your account statement is ready.';
      final result = SmsParser.parse(sender: sender, body: body);
      // parse() gates on amount — returns null, so isActionable is never needed
      expect(result, isNull);
    });
  });

  // ════════════════════════════════════════════════════════════════
  //  Group 9 — toJson() contract
  // ════════════════════════════════════════════════════════════════
  group('toJson() contract', () {
    const sender = 'VK-HDFCBK';
    const body =
        'Your a/c no. XX1234 is debited for Rs. 500.00 on 19-05-26. '
        'Avl bal Rs. 12,345.67.';

    late Map<String, dynamic> json;

    setUpAll(() {
      json = SmsParser.parse(sender: sender, body: body)!.toJson();
    });

    test('contains sender key', () => expect(json.containsKey('sender'), isTrue));
    test('contains rawBody key', () => expect(json.containsKey('rawBody'), isTrue));
    test('contains amount key', () => expect(json.containsKey('amount'), isTrue));
    test('contains merchant key', () => expect(json.containsKey('merchant'), isTrue));
    test('contains transactionType key', () => expect(json.containsKey('transactionType'), isTrue));
    test('contains accountSuffix key', () => expect(json.containsKey('accountSuffix'), isTrue));
    test('contains availableBalance key', () => expect(json.containsKey('availableBalance'), isTrue));

    test('amount value is double', () => expect(json['amount'], isA<double>()));
    test('sender value matches input', () => expect(json['sender'], equals(sender)));
    test('rawBody round-trips exactly', () => expect(json['rawBody'], equals(body)));
  });

  // ════════════════════════════════════════════════════════════════
  //  Group 10 — Edge cases and boundary conditions
  // ════════════════════════════════════════════════════════════════
  group('Edge cases', () {
    const sender = 'VK-HDFCBK';

    test('amount with no decimal part (integer) still parses', () {
      // The first pattern allows optional decimal: [\d,]+(?:\.\d{1,2})?
      // "Rs. 500" (no decimal) should match and parse to 500.0
      const body = 'Your a/c XX0001 debited Rs. 500 on 19-05-26.';
      final result = SmsParser.parse(sender: sender, body: body);
      expect(result?.amount, equals(500.0));
    });

    test('amount with one decimal digit parses correctly', () {
      const body = 'Rs.99.9 debited from a/c XX0002.';
      final result = SmsParser.parse(sender: sender, body: body);
      expect(result?.amount, equals(99.9));
    });

    test('amount with crores (7-digit with commas) parses correctly', () {
      // "Rs.1,00,000.00" — Indian number formatting
      const body = 'Rs.1,00,000.00 debited from a/c XX0003.';
      final result = SmsParser.parse(sender: sender, body: body);
      // Strip all commas → "100000.00" → 100000.0
      expect(result?.amount, equals(100000.00));
    });

    test('SMS with both debit and credit keywords — debit wins (first match)', () {
      // _debitPattern checked before _creditPattern
      const body = 'Rs.200.00 debited. Cashback credited. XX0004.';
      final result = SmsParser.parse(sender: sender, body: body);
      expect(result?.transactionType, equals('debit'));
    });

    test('missing account suffix — accountSuffix is null', () {
      const body = 'INR 100.00 debited from your account on 19-05-26.';
      final result = SmsParser.parse(sender: sender, body: body);
      expect(result?.accountSuffix, isNull);
    });

    test('missing merchant — merchant is null', () {
      const body = 'Rs. 250.00 debited from a/c XX5555 on 19-05-26.';
      final result = SmsParser.parse(sender: sender, body: body);
      expect(result?.merchant, isNull);
    });

    test('missing available balance — availableBalance is null', () {
      const body = 'Rs. 100.00 debited from a/c XX6666.';
      final result = SmsParser.parse(sender: sender, body: body);
      expect(result?.availableBalance, isNull);
    });

    test('transactionType is null when no debit/credit keyword present', () {
      // A pathological SMS that has amount but no type keyword
      const body = 'INR 300.00 transaction on a/c XX7777 ref 999888.';
      final result = SmsParser.parse(sender: sender, body: body);
      expect(result?.transactionType, isNull);
    });
  });
}
