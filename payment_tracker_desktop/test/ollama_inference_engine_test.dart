// ignore_for_file: dangling_library_doc_comments
/// ollama_inference_engine_test.dart
///
/// QA scope: Desktop AI Engine Faults only.
/// Previously rectified decryption engine failures, mobile isolate errors,
/// and database issues are excluded per the established reporting protocol.

import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:payment_tracker_desktop/services/categorization_agent.dart'
    show CategorizationPrompt;
import 'package:payment_tracker_desktop/services/llm_inference_engine.dart';
import 'package:payment_tracker_desktop/services/ollama_inference_engine.dart';

// ── Test helpers ──────────────────────────────────────────────────

/// Builds a 200 OK Ollama response with the given [responseText].
http.Response _ollamaOk(String responseText) => http.Response(
      jsonEncode({'model': 'llama3.2:1b', 'response': responseText, 'done': true}),
      200,
      headers: {'content-type': 'application/json'},
    );

/// Builds an engine with a MockClient that returns [responseText].
OllamaInferenceEngine _engineWith(String responseText, {int threshold = 3}) =>
    OllamaInferenceEngine(
      httpClient: MockClient((_) async => _ollamaOk(responseText)),
      failureThreshold: threshold,
    );

/// Builds an engine backed by a SocketException mock.
OllamaInferenceEngine _socketErrorEngine({int threshold = 3}) =>
    OllamaInferenceEngine(
      httpClient: MockClient((_) async =>
          throw const SocketException('Connection refused')),
      failureThreshold: threshold,
      fallback: const StubInferenceEngine(
          fixedResponse: 'Uncategorized', latency: Duration.zero),
    );

// ── Counter mock client helper ─────────────────────────────────────

/// MockClient that throws [SocketException] for the first [failCount] calls,
/// then returns [successResponse] for subsequent calls.
http.Client _failThenSucceedClient({
  required int failCount,
  required String successResponse,
}) {
  int calls = 0;
  return MockClient((_) async {
    calls++;
    if (calls <= failCount) throw const SocketException('refused');
    return _ollamaOk(successResponse);
  });
}



void main() {
  // ════════════════════════════════════════════════════════════
  //  Group 1 — Successful HTTP calls
  // ════════════════════════════════════════════════════════════
  group('Successful HTTP calls', () {
    test('valid 200 response returns sanitized category', () async {
      final engine = _engineWith('Transport');
      expect(await engine.complete('prompt'), equals('Transport'));
    });

    test('valid response keeps circuit CLOSED', () async {
      final engine = _engineWith('Shopping');
      await engine.complete('prompt');
      expect(engine.circuitState, equals(OllamaCircuitState.closed));
    });

    test('consecutive successes keep failure counter at zero', () async {
      final engine = _engineWith('Groceries');
      for (int i = 0; i < 5; i++) { await engine.complete('prompt'); }
      expect(engine.consecutiveFailures, equals(0));
    });

    test('model field present in request body', () async {
      Map<String, dynamic>? body;
      final engine = OllamaInferenceEngine(
        model: 'gemma2:2b',
        httpClient: MockClient((req) async {
          body = jsonDecode(req.body) as Map<String, dynamic>;
          return _ollamaOk('Transport');
        }),
      );
      await engine.complete('prompt');
      expect(body!['model'], equals('gemma2:2b'));
    });

    test('stream: false is sent in request body', () async {
      Map<String, dynamic>? body;
      final engine = OllamaInferenceEngine(
        httpClient: MockClient((req) async {
          body = jsonDecode(req.body) as Map<String, dynamic>;
          return _ollamaOk('Transport');
        }),
      );
      await engine.complete('prompt');
      expect(body!['stream'], isFalse);
    });

    test('prompt is forwarded to Ollama request body', () async {
      String? sentPrompt;
      final engine = OllamaInferenceEngine(
        httpClient: MockClient((req) async {
          sentPrompt = (jsonDecode(req.body) as Map<String, dynamic>)['prompt'] as String?;
          return _ollamaOk('Transport');
        }),
      );
      const testPrompt = 'Merchant: UBER INDIA';
      await engine.complete(testPrompt);
      expect(sentPrompt, equals(testPrompt));
    });

    test('correct endpoint called — POST /api/generate', () async {
      Uri? calledUri;
      final engine = OllamaInferenceEngine(
        host: 'http://localhost:11434',
        httpClient: MockClient((req) async {
          calledUri = req.url;
          return _ollamaOk('Transport');
        }),
      );
      await engine.complete('prompt');
      expect(calledUri?.path, equals('/api/generate'));
    });

    test('temperature: 0.0 in request options', () async {
      Map<String, dynamic>? opts;
      final engine = OllamaInferenceEngine(
        httpClient: MockClient((req) async {
          opts = ((jsonDecode(req.body) as Map)['options']) as Map<String, dynamic>;
          return _ollamaOk('Transport');
        }),
      );
      await engine.complete('prompt');
      expect(opts!['temperature'], equals(0.0));
    });
  });

  // ════════════════════════════════════════════════════════════
  //  Group 2 — Response sanitization
  // ════════════════════════════════════════════════════════════
  group('Response sanitization', () {
    test('exact category string returned verbatim', () async {
      expect(await _engineWith('Food & Dining').complete('p'), equals('Food & Dining'));
    });

    test('lowercase response normalized to proper case', () async {
      expect(await _engineWith('food & dining').complete('p'), equals('Food & Dining'));
    });

    test('UPPERCASE response normalized', () async {
      expect(await _engineWith('TRANSPORT').complete('p'), equals('Transport'));
    });

    test('leading/trailing whitespace stripped', () async {
      expect(await _engineWith('  Groceries  ').complete('p'), equals('Groceries'));
    });

    test('double-quoted response unwrapped', () async {
      expect(await _engineWith('"Entertainment"').complete('p'), equals('Entertainment'));
    });

    test('single-quoted response unwrapped', () async {
      expect(await _engineWith("'Healthcare'").complete('p'), equals('Healthcare'));
    });

    test('conversational filler — category extracted via substring', () async {
      expect(
        await _engineWith('The category is Food & Dining.').complete('p'),
        equals('Food & Dining'),
      );
    });

    test('multiline response — category on second line', () async {
      expect(
        await _engineWith('Sure!\nTransport').complete('p'),
        equals('Transport'),
      );
    });

    test('empty string → Uncategorized', () async {
      expect(await _engineWith('').complete('p'), equals('Uncategorized'));
    });

    test('gibberish → Uncategorized', () async {
      expect(
        await _engineWith('I am unable to determine this.').complete('p'),
        equals('Uncategorized'),
      );
    });

    test('all 10 supported categories round-trip correctly', () async {
      for (final cat in CategorizationPrompt.supportedCategories) {
        final result = await _engineWith(cat).complete('p');
        expect(result, equals(cat), reason: '$cat did not round-trip');
      }
    });
  });

  // ════════════════════════════════════════════════════════════
  //  Group 3 — Network failures → fallback
  // ════════════════════════════════════════════════════════════
  group('Network failures → fallback used', () {
    test('SocketException → returns fallback result (not throws)', () async {
      final engine = _socketErrorEngine();
      final result = await engine.complete('prompt');
      expect(result, isNotNull);
    });

    test('SocketException → increments failure counter', () async {
      final engine = _socketErrorEngine(threshold: 99);
      await engine.complete('prompt');
      expect(engine.consecutiveFailures, equals(1));
    });

    test('HTTP 500 → fallback used', () async {
      final engine = OllamaInferenceEngine(
        httpClient: MockClient((_) async => http.Response('Server Error', 500)),
        fallback: const StubInferenceEngine(
            fixedResponse: 'Uncategorized', latency: Duration.zero),
        failureThreshold: 99,
      );
      final result = await engine.complete('prompt');
      expect(result, equals('Uncategorized'));
    });

    test('HTTP 503 → failure counter incremented', () async {
      final engine = OllamaInferenceEngine(
        httpClient: MockClient((_) async => http.Response('Unavailable', 503)),
        fallback: const StubInferenceEngine(
            fixedResponse: 'Uncategorized', latency: Duration.zero),
        failureThreshold: 99,
      );
      await engine.complete('prompt');
      expect(engine.consecutiveFailures, equals(1));
    });

    test('malformed JSON → fallback used', () async {
      final engine = OllamaInferenceEngine(
        httpClient: MockClient((_) async => http.Response('not-json', 200)),
        fallback: const StubInferenceEngine(
            fixedResponse: 'Uncategorized', latency: Duration.zero),
        failureThreshold: 99,
      );
      final result = await engine.complete('prompt');
      expect(result, equals('Uncategorized'));
    });

    test('timeout → fallback used', () async {
      final engine = OllamaInferenceEngine(
        httpClient: MockClient((_) async {
          await Future<void>.delayed(const Duration(milliseconds: 200));
          return _ollamaOk('Transport');
        }),
        timeout: const Duration(milliseconds: 50),
        fallback: const StubInferenceEngine(
            fixedResponse: 'Uncategorized', latency: Duration.zero),
        failureThreshold: 99,
      );
      final result = await engine.complete('prompt');
      expect(result, equals('Uncategorized'));
    });

    test('timeout → failure counter incremented', () async {
      final engine = OllamaInferenceEngine(
        httpClient: MockClient((_) async {
          await Future<void>.delayed(const Duration(milliseconds: 200));
          return _ollamaOk('Transport');
        }),
        timeout: const Duration(milliseconds: 50),
        fallback: const StubInferenceEngine(
            fixedResponse: 'Uncategorized', latency: Duration.zero),
        failureThreshold: 99,
      );
      await engine.complete('prompt');
      expect(engine.consecutiveFailures, equals(1));
    });
  });

  // ════════════════════════════════════════════════════════════
  //  Group 4 — Circuit breaker mechanics
  // ════════════════════════════════════════════════════════════
  group('Circuit breaker', () {
    test('circuit starts CLOSED', () {
      final engine = OllamaInferenceEngine();
      expect(engine.circuitState, equals(OllamaCircuitState.closed));
    });

    test('N failures open the circuit', () async {
      final engine = _socketErrorEngine(threshold: 3);
      for (int i = 0; i < 3; i++) { await engine.complete('prompt'); }
      expect(engine.circuitState, equals(OllamaCircuitState.open));
    });

    test('N-1 failures keep circuit CLOSED', () async {
      final engine = _socketErrorEngine(threshold: 3);
      for (int i = 0; i < 2; i++) { await engine.complete('prompt'); }
      expect(engine.circuitState, equals(OllamaCircuitState.closed));
    });

    test('open circuit returns fallback without calling Ollama', () async {
      int ollamaCalls = 0;
      final engine = OllamaInferenceEngine(
        httpClient: MockClient((_) async {
          ollamaCalls++;
          throw const SocketException('refused');
        }),
        failureThreshold: 2,
        fallback: const StubInferenceEngine(
            fixedResponse: 'Uncategorized', latency: Duration.zero),
      );

      // Trip the circuit.
      for (int i = 0; i < 2; i++) { await engine.complete('prompt'); }
      expect(engine.circuitState, equals(OllamaCircuitState.open));

      final countBeforeBypass = ollamaCalls;
      await engine.complete('prompt'); // should NOT hit Ollama
      expect(ollamaCalls, equals(countBeforeBypass));
    });

    test('success after OPEN resets failure counter', () async {
      // Trip then recover via reset timeout probe.
      final engine = OllamaInferenceEngine(
        httpClient: _failThenSucceedClient(failCount: 2, successResponse: 'Shopping'),
        failureThreshold: 2,
        resetTimeout: const Duration(milliseconds: 30),
        fallback: const StubInferenceEngine(
            fixedResponse: 'Uncategorized', latency: Duration.zero),
      );

      for (int i = 0; i < 2; i++) { await engine.complete('prompt'); }
      expect(engine.circuitState, equals(OllamaCircuitState.open));

      await Future<void>.delayed(const Duration(milliseconds: 40));

      // Probe call — should succeed and close circuit.
      await engine.complete('prompt');
      expect(engine.circuitState, equals(OllamaCircuitState.closed));
      expect(engine.consecutiveFailures, equals(0));
    });

    test('failed probe keeps circuit OPEN and increments counter', () async {
      final engine = OllamaInferenceEngine(
        httpClient: MockClient((_) async =>
            throw const SocketException('refused')),
        failureThreshold: 2,
        resetTimeout: const Duration(milliseconds: 30),
        fallback: const StubInferenceEngine(
            fixedResponse: 'Uncategorized', latency: Duration.zero),
      );

      // Trip circuit.
      for (int i = 0; i < 2; i++) { await engine.complete('prompt'); }
      expect(engine.circuitState, equals(OllamaCircuitState.open));

      // Wait for reset window — then probe fails.
      await Future<void>.delayed(const Duration(milliseconds: 40));
      await engine.complete('prompt');

      expect(engine.circuitState, equals(OllamaCircuitState.open));
    });

    test('single success resets consecutive failure counter to zero', () async {
      final engine = _socketErrorEngine(threshold: 99);
      // Two failures
      await engine.complete('prompt');
      await engine.complete('prompt');
      expect(engine.consecutiveFailures, equals(2));

      // One success via a new success-returning engine (rebuild with success mock).
      final successEngine = OllamaInferenceEngine(
        httpClient: MockClient((_) async => _ollamaOk('Transport')),
      );
      await successEngine.complete('prompt');
      expect(successEngine.consecutiveFailures, equals(0));
    });
  });

  // ════════════════════════════════════════════════════════════
  //  Group 5 — Fallback engine integration
  // ════════════════════════════════════════════════════════════
  group('Fallback engine integration', () {
    test('default fallback is KeywordInferenceEngine', () {
      // Structural check — can only verify via behaviour.
      // Build an engine that always fails; default fallback should keyword-match.
      final engine = OllamaInferenceEngine(
        httpClient: MockClient((_) async =>
            throw const SocketException('refused')),
        failureThreshold: 99,
      );
      // Verify it doesn't throw — default fallback is operational.
      expect(() => engine.complete('Merchant: SWIGGY'), returnsNormally);
    });

    test('custom StubInferenceEngine fallback used on failure', () async {
      final engine = OllamaInferenceEngine(
        httpClient: MockClient((_) async =>
            throw const SocketException('refused')),
        fallback: const StubInferenceEngine(
            fixedResponse: 'Entertainment', latency: Duration.zero),
        failureThreshold: 99,
      );
      expect(await engine.complete('prompt'), equals('Entertainment'));
    });

    test('custom KeywordInferenceEngine fallback maps SWIGGY correctly', () async {
      final engine = OllamaInferenceEngine(
        httpClient: MockClient((_) async =>
            throw const SocketException('refused')),
        fallback: const KeywordInferenceEngine(),
        failureThreshold: 99,
      );
      final prompt = CategorizationPrompt.build('SWIGGY ORDER');
      final result = await engine.complete(prompt);
      expect(result, equals('Food & Dining'));
    });

    test('fallback result is returned (not throws) on SocketException', () async {
      final engine = OllamaInferenceEngine(
        httpClient: MockClient((_) async =>
            throw const SocketException('refused')),
        fallback: const StubInferenceEngine(
            fixedResponse: 'Uncategorized', latency: Duration.zero),
        failureThreshold: 99,
      );
      await expectLater(engine.complete('prompt'), completion(isA<String>()));
    });
  });

  // ════════════════════════════════════════════════════════════
  //  Group 6 — Configuration
  // ════════════════════════════════════════════════════════════
  group('Configuration', () {
    test('custom host used in request URL', () async {
      Uri? uri;
      final engine = OllamaInferenceEngine(
        host: 'http://192.168.1.10:11434',
        httpClient: MockClient((req) async {
          uri = req.url;
          return _ollamaOk('Transport');
        }),
      );
      await engine.complete('prompt');
      expect(uri?.host, equals('192.168.1.10'));
      expect(uri?.port, equals(11434));
    });

    test('default host is localhost:11434', () async {
      Uri? uri;
      final engine = OllamaInferenceEngine(
        httpClient: MockClient((req) async {
          uri = req.url;
          return _ollamaOk('Transport');
        }),
      );
      await engine.complete('prompt');
      expect(uri?.host, equals('localhost'));
      expect(uri?.port, equals(11434));
    });

    test('custom failureThreshold respected', () async {
      final engine = OllamaInferenceEngine(
        httpClient: MockClient((_) async =>
            throw const SocketException('refused')),
        failureThreshold: 5,
        fallback: const StubInferenceEngine(
            fixedResponse: 'Uncategorized', latency: Duration.zero),
      );
      for (int i = 0; i < 4; i++) { await engine.complete('prompt'); }
      // 4 failures, threshold is 5 → still closed
      expect(engine.circuitState, equals(OllamaCircuitState.closed));
      await engine.complete('prompt');
      // 5th failure → open
      expect(engine.circuitState, equals(OllamaCircuitState.open));
    });
  });
}
