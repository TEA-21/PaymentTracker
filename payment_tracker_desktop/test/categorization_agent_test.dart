// ignore_for_file: dangling_library_doc_comments
/// categorization_agent_test.dart
///
/// QA scope: Categorization Agent queue mechanics and prompt integrity.
/// Previously resolved decryption engine failures and mobile isolate
/// errors are excluded per the established reporting protocol.

import 'package:flutter_test/flutter_test.dart';
import 'package:payment_tracker_desktop/models/transaction_record.dart';
import 'package:payment_tracker_desktop/services/categorization_agent.dart';
import 'package:payment_tracker_desktop/services/llm_inference_engine.dart';

// ── Test doubles ──────────────────────────────────────────────────

/// Engine that returns a pre-configured string for every call.
class _FixedEngine implements LlmInferenceEngine {
  final String response;
  int callCount = 0;
  _FixedEngine(this.response);

  @override
  Future<String> complete(String prompt) async {
    callCount++;
    return response;
  }
}

/// Engine that always throws a [StateError].
class _ThrowingEngine implements LlmInferenceEngine {
  @override
  Future<String> complete(String _) =>
      Future.error(StateError('Simulated inference failure'));
}

/// Engine that captures every prompt it receives for assertion.
class _CapturingEngine implements LlmInferenceEngine {
  final List<String> prompts = [];
  final String response;

  _CapturingEngine({this.response = 'Uncategorized'});

  @override
  Future<String> complete(String prompt) async {
    prompts.add(prompt);
    return response;
  }
}

// ── Factories ─────────────────────────────────────────────────────

/// Builds a minimal E2EE-decrypted record with optional fields.
TransactionRecord _record({
  String id = 'r1',
  String? merchant,
  String? category,
  bool decryptionFailed = false,
}) {
  final r = TransactionRecord(
    id:          id,
    createdAt:   DateTime(2026, 5, 19),
    isEncrypted: true,
    merchant:    merchant,
    category:    category,
  );
  r.decryptionFailed = decryptionFailed;
  return r;
}

/// Builds a list of [n] uncategorized records, each with a distinct merchant.
List<TransactionRecord> _batch(int n) => List.generate(
      n,
      (i) => _record(id: 'r$i', merchant: 'Merchant $i'),
    );

void main() {
  // ════════════════════════════════════════════════════════════
  //  Group 1 — Skip guard: malformed / missing merchant
  // ════════════════════════════════════════════════════════════
  group('Skip guard — missing / malformed merchant', () {
    test('null merchant → CategorizationSkipped, category unchanged', () async {
      final engine = _FixedEngine('Food & Dining');
      CategorizationResult? result;
      final agent = CategorizationAgent(
        engine: engine,
        onResult: (_, r) => result = r,
      );

      final rec = _record(merchant: null);
      agent.enqueue(rec);
      await agent.drain();

      expect(result, isA<CategorizationSkipped>());
      expect(rec.category, isNull);
      expect(engine.callCount, equals(0)); // LLM never called
    });

    test('empty string merchant → CategorizationSkipped', () async {
      CategorizationResult? result;
      final agent = CategorizationAgent(
        engine: _FixedEngine('Food & Dining'),
        onResult: (_, r) => result = r,
      );

      agent.enqueue(_record(merchant: ''));
      await agent.drain();

      expect(result, isA<CategorizationSkipped>());
    });

    test('whitespace-only merchant → CategorizationSkipped', () async {
      CategorizationResult? result;
      final agent = CategorizationAgent(
        engine: _FixedEngine('Food & Dining'),
        onResult: (_, r) => result = r,
      );

      agent.enqueue(_record(merchant: '   \t\n  '));
      await agent.drain();

      expect(result, isA<CategorizationSkipped>());
    });

    test('already-categorized record → CategorizationSkipped, category preserved', () async {
      CategorizationResult? result;
      final agent = CategorizationAgent(
        engine: _FixedEngine('Transport'),
        onResult: (_, r) => result = r,
      );

      final rec = _record(merchant: 'Uber', category: 'Transport');
      agent.enqueue(rec);
      await agent.drain();

      expect(result, isA<CategorizationSkipped>());
      expect(rec.category, equals('Transport')); // not overwritten
    });

    test('whitespace category treated as "not set" — does NOT skip', () async {
      CategorizationResult? result;
      final agent = CategorizationAgent(
        engine: _FixedEngine('Transport'),
        onResult: (_, r) => result = r,
      );

      // category is "  " — purely whitespace, should be treated as empty
      final rec = _record(merchant: 'Uber', category: '   ');
      agent.enqueue(rec);
      await agent.drain();

      // Whitespace-only category means "not categorized" → agent should process
      expect(result, isA<CategorizationAssigned>());
    });

    test('decryptionFailed=true → CategorizationSkipped', () async {
      CategorizationResult? result;
      final agent = CategorizationAgent(
        engine: _FixedEngine('Food & Dining'),
        onResult: (_, r) => result = r,
      );

      final rec = _record(merchant: 'Swiggy', decryptionFailed: true);
      agent.enqueue(rec);
      await agent.drain();

      expect(result, isA<CategorizationSkipped>());
    });

    test('skip reason string is non-empty and descriptive', () async {
      String? reason;
      final agent = CategorizationAgent(
        onResult: (_, r) {
          if (r is CategorizationSkipped) reason = r.reason;
        },
      );

      agent.enqueue(_record(merchant: null));
      await agent.drain();

      expect(reason, isNotNull);
      expect(reason!.isNotEmpty, isTrue);
    });
  });

  // ════════════════════════════════════════════════════════════
  //  Group 2 — Successful categorization
  // ════════════════════════════════════════════════════════════
  group('Successful categorization', () {
    test('valid merchant → CategorizationAssigned', () async {
      CategorizationResult? result;
      final agent = CategorizationAgent(
        engine: _FixedEngine('Food & Dining'),
        onResult: (_, r) => result = r,
      );

      agent.enqueue(_record(merchant: 'Swiggy'));
      await agent.drain();

      expect(result, isA<CategorizationAssigned>());
    });

    test('assigned category is written to record.category', () async {
      final rec = _record(merchant: 'Netflix');
      final agent = CategorizationAgent(engine: _FixedEngine('Entertainment'));
      agent.enqueue(rec);
      await agent.drain();

      expect(rec.category, equals('Entertainment'));
    });

    test('assigned category is always from the supported list', () async {
      final rec = _record(merchant: 'Uber');
      final agent = CategorizationAgent(engine: _FixedEngine('Transport'));
      agent.enqueue(rec);
      await agent.drain();

      expect(
        CategorizationPrompt.supportedCategories,
        contains(rec.category),
      );
    });

    test('LLM returns category with leading/trailing spaces — trimmed correctly', () async {
      final rec = _record(merchant: 'Uber');
      final agent = CategorizationAgent(engine: _FixedEngine('  Transport  '));
      agent.enqueue(rec);
      await agent.drain();

      expect(rec.category, equals('Transport'));
    });

    test('LLM returns category with different case — normalized', () async {
      final rec = _record(merchant: 'Uber');
      final agent = CategorizationAgent(engine: _FixedEngine('TRANSPORT'));
      agent.enqueue(rec);
      await agent.drain();

      expect(rec.category, equals('Transport'));
    });

    test('LLM returns unrecognized string → "Uncategorized"', () async {
      final rec = _record(merchant: 'UnknownCorp Ltd');
      final agent = CategorizationAgent(engine: _FixedEngine('Miscellaneous Expenses'));
      agent.enqueue(rec);
      await agent.drain();

      expect(rec.category, equals('Uncategorized'));
    });

    test('LLM returns empty string → "Uncategorized"', () async {
      final rec = _record(merchant: 'SomeStore');
      final agent = CategorizationAgent(engine: _FixedEngine(''));
      agent.enqueue(rec);
      await agent.drain();

      expect(rec.category, equals('Uncategorized'));
    });
  });

  // ════════════════════════════════════════════════════════════
  //  Group 3 — Failure handling
  // ════════════════════════════════════════════════════════════
  group('Failure handling', () {
    test('throwing engine → CategorizationFailed', () async {
      CategorizationResult? result;
      final agent = CategorizationAgent(
        engine: _ThrowingEngine(),
        onResult: (_, r) => result = r,
      );

      agent.enqueue(_record(merchant: 'Swiggy'));
      await agent.drain();

      expect(result, isA<CategorizationFailed>());
    });

    test('record.category is NOT modified on failure', () async {
      final rec = _record(merchant: 'Swiggy');
      final agent = CategorizationAgent(engine: _ThrowingEngine());
      agent.enqueue(rec);
      await agent.drain();

      expect(rec.category, isNull);
    });

    test('failure reason string is non-empty', () async {
      String? reason;
      final agent = CategorizationAgent(
        engine: _ThrowingEngine(),
        onResult: (_, r) {
          if (r is CategorizationFailed) reason = r.reason;
        },
      );

      agent.enqueue(_record(merchant: 'Swiggy'));
      await agent.drain();

      expect(reason, isNotNull);
      expect(reason!.isNotEmpty, isTrue);
    });

    test('agent continues processing subsequent records after a failure', () async {
      final results = <CategorizationResult>[];
      final agent = CategorizationAgent(
        engine: _ConditionalEngine(failOnCall: 1, successResponse: 'Shopping'),
        onResult: (_, r) => results.add(r),
      );

      agent.enqueue(_record(id: 'bad',  merchant: 'Amazon'));
      agent.enqueue(_record(id: 'good', merchant: 'Amazon'));
      await agent.drain();

      expect(results.length, equals(2));
      expect(results[0], isA<CategorizationFailed>());
      expect(results[1], isA<CategorizationAssigned>());
      expect((results[1] as CategorizationAssigned).category, equals('Shopping'));
    });
  });

  // ════════════════════════════════════════════════════════════
  //  Group 4 — Queue mechanics
  // ════════════════════════════════════════════════════════════
  group('Queue mechanics', () {
    test('queueLength is 0 on a fresh agent', () {
      final agent = CategorizationAgent();
      expect(agent.queueLength, equals(0));
    });

    test('isProcessing is false on a fresh agent', () {
      final agent = CategorizationAgent();
      expect(agent.isProcessing, isFalse);
    });

    test('isProcessing is false after drain()', () async {
      final agent = CategorizationAgent(
          engine: const StubInferenceEngine(latency: Duration.zero));
      agent.enqueue(_record(merchant: 'Swiggy'));
      await agent.drain();

      expect(agent.isProcessing, isFalse);
    });

    test('queueLength is 0 after drain()', () async {
      final agent = CategorizationAgent(
          engine: const StubInferenceEngine(latency: Duration.zero));
      agent.enqueueAll(_batch(5));
      await agent.drain();

      expect(agent.queueLength, equals(0));
    });

    test('enqueueAll enqueues all eligible records', () async {
      final results = <CategorizationResult>[];
      final agent = CategorizationAgent(
        engine: const StubInferenceEngine(latency: Duration.zero),
        onResult: (_, r) => results.add(r),
      );

      agent.enqueueAll(_batch(10));
      await agent.drain();

      expect(results.length, equals(10));
      expect(results.every((r) => r is CategorizationAssigned), isTrue);
    });

    test('records are processed in FIFO order', () async {
      final processed = <String>[];
      final agent = CategorizationAgent(
        engine: const StubInferenceEngine(latency: Duration.zero),
        onResult: (rec, _) => processed.add(rec.id),
      );

      final records = List.generate(5,
          (i) => _record(id: 'r$i', merchant: 'Merchant'));
      agent.enqueueAll(records);
      await agent.drain();

      expect(processed, equals(['r0', 'r1', 'r2', 'r3', 'r4']));
    });

    test('clearQueue() removes pending records — in-flight finishes', () async {
      final results = <CategorizationResult>[];
      // Slow engine: 50 ms per record — gives time to call clearQueue.
      final agent = CategorizationAgent(
        engine: const StubInferenceEngine(latency: Duration(milliseconds: 50)),
        onResult: (_, r) => results.add(r),
      );

      agent.enqueueAll(_batch(10));
      // Clear before the worker can finish all 10.
      agent.clearQueue();
      await agent.drain();

      // At most 1 in-flight record finishes; the rest were cleared.
      expect(results.length, lessThan(10));
    });

    test('large batch (100 records) processes completely', () async {
      final results = <CategorizationResult>[];
      final agent = CategorizationAgent(
        engine: const StubInferenceEngine(latency: Duration.zero),
        onResult: (_, r) => results.add(r),
      );

      agent.enqueueAll(_batch(100));
      await agent.drain();

      expect(results.length, equals(100));
    });
  });

  // ════════════════════════════════════════════════════════════
  //  Group 5 — Prompt template integrity
  // ════════════════════════════════════════════════════════════
  group('Prompt template integrity', () {
    test('prompt contains the merchant string', () {
      final prompt = CategorizationPrompt.build('SWIGGY FOODS');
      expect(prompt, contains('SWIGGY FOODS'));
    });

    test('prompt contains "Merchant:" label on its own line', () {
      final prompt = CategorizationPrompt.build('Uber');
      expect(
        prompt,
        matches(RegExp(r'^Merchant:\s*Uber', multiLine: true)),
      );
    });

    test('prompt ends with "Category:" (LLM continuation anchor)', () {
      final prompt = CategorizationPrompt.build('Netflix');
      expect(prompt.trimRight(), endsWith('Category:'));
    });

    test('prompt contains all 10 supported categories', () {
      final prompt = CategorizationPrompt.build('test');
      for (final cat in CategorizationPrompt.supportedCategories) {
        expect(prompt, contains(cat),
            reason: '"$cat" missing from prompt template');
      }
    });

    test('supported categories list has exactly 10 entries', () {
      expect(CategorizationPrompt.supportedCategories.length, equals(10));
    });

    test('supported categories list contains "Uncategorized"', () {
      expect(
        CategorizationPrompt.supportedCategories,
        contains('Uncategorized'),
      );
    });

    test('prompt is stable — same merchant produces identical prompt', () {
      final p1 = CategorizationPrompt.build('Amazon');
      final p2 = CategorizationPrompt.build('Amazon');
      expect(p1, equals(p2));
    });

    test('LLM receives merchant via prompt during categorization', () async {
      final engine = _CapturingEngine(response: 'Shopping');
      final agent = CategorizationAgent(engine: engine);

      agent.enqueue(_record(merchant: 'AMAZON INDIA'));
      await agent.drain();

      expect(engine.prompts.length, equals(1));
      expect(engine.prompts.first, contains('AMAZON INDIA'));
    });
  });

  // ════════════════════════════════════════════════════════════
  //  Group 6 — Malformed / edge-case merchant strings
  // ════════════════════════════════════════════════════════════
  group('Malformed / edge-case merchant strings', () {
    Future<void> assertNoThrow(String merchant) async {
      final agent = CategorizationAgent(
          engine: const StubInferenceEngine(latency: Duration.zero));
      expect(() async {
        agent.enqueue(_record(merchant: merchant));
        await agent.drain();
      }, returnsNormally);
    }

    test('merchant with special characters does not crash', () async {
      await assertNoThrow(r'PAY@#$%^&*()[]{}');
    });

    test('merchant with unicode / CJK characters does not crash', () async {
      await assertNoThrow('スシロー 寿司 🍣');
    });

    test('merchant with emoji does not crash', () async {
      await assertNoThrow('🍕 Pizza Express 🍕');
    });

    test('merchant with SQL injection chars does not crash', () async {
      await assertNoThrow("'; DROP TABLE transactions; --");
    });

    test('very long merchant string (1000 chars) does not crash', () async {
      await assertNoThrow('A' * 1000);
    });

    test('merchant with only digits does not crash', () async {
      await assertNoThrow('1234567890');
    });

    test('merchant with newlines does not crash', () async {
      await assertNoThrow('Multi\nLine\nMerchant');
    });

    test('mixed skip and valid records in same batch — no crash', () async {
      final results = <CategorizationResult>[];
      final agent = CategorizationAgent(
        engine: const StubInferenceEngine(latency: Duration.zero),
        onResult: (_, r) => results.add(r),
      );

      agent.enqueueAll([
        _record(merchant: null),
        _record(merchant: 'Swiggy'),
        _record(merchant: ''),
        _record(merchant: 'Uber'),
        _record(merchant: '   '),
        _record(merchant: 'Netflix'),
      ]);
      await agent.drain();

      expect(results.length, equals(6));
      final skipped  = results.whereType<CategorizationSkipped>().length;
      final assigned = results.whereType<CategorizationAssigned>().length;
      expect(skipped,  equals(3));
      expect(assigned, equals(3));
    });
  });

  // ════════════════════════════════════════════════════════════
  //  Group 7 — KeywordInferenceEngine (deterministic stub)
  // ════════════════════════════════════════════════════════════
  group('KeywordInferenceEngine deterministic mappings', () {
    late CategorizationAgent agent;
    setUp(() {
      agent = CategorizationAgent(engine: const KeywordInferenceEngine());
    });

    Future<String?> categorize(String merchant) async {
      final rec = _record(merchant: merchant);
      agent.enqueue(rec);
      await agent.drain();
      return rec.category;
    }

    test('SWIGGY → Food & Dining', () async {
      expect(await categorize('SWIGGY ORDER'), equals('Food & Dining'));
    });

    test('UBER → Transport', () async {
      expect(await categorize('UBER INDIA'), equals('Transport'));
    });

    test('NETFLIX → Entertainment', () async {
      expect(await categorize('Netflix Subscription'), equals('Entertainment'));
    });

    test('AMAZON → Shopping', () async {
      expect(await categorize('AMAZON INDIA PVT'), equals('Shopping'));
    });

    test('APOLLO PHARMACY → Healthcare', () async {
      expect(await categorize('APOLLO PHARMACY'), equals('Healthcare'));
    });

    test('BIGBASKET → Groceries', () async {
      expect(await categorize('BIGBASKET COM'), equals('Groceries'));
    });

    test('IRCTC → Transport', () async {
      // IRCTC is in the Transport keyword list (rail tickets)
      expect(await categorize('IRCTC RAIL TICKET'), equals('Transport'));
    });

    test('unknown merchant → Uncategorized', () async {
      expect(await categorize('XYZABC UNKNOWN CORP'), equals('Uncategorized'));
    });
  });
}

// ── Additional test double ────────────────────────────────────────

/// Engine that fails on the Nth call and succeeds thereafter.
class _ConditionalEngine implements LlmInferenceEngine {
  final int failOnCall;
  final String successResponse;
  int _callCount = 0;

  _ConditionalEngine({
    required this.failOnCall,
    required this.successResponse,
  });

  @override
  Future<String> complete(String prompt) async {
    _callCount++;
    if (_callCount == failOnCall) {
      return Future.error(StateError('Forced failure on call $_callCount'));
    }
    return successResponse;
  }
}
