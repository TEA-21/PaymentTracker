// ignore_for_file: dangling_library_doc_comments
/// ollama_inference_engine.dart
///
/// Live local LLM backend via the Ollama REST API.
///
/// Circuit breaker states:
///   CLOSED   → normal operation; failures increment the counter.
///   OPEN     → threshold exceeded; all requests bypass Ollama and use fallback.
///   HALF_OPEN→ resetTimeout elapsed; one probe request is allowed through.
///
/// On any hard failure (network error, timeout, bad HTTP status, malformed JSON)
/// the engine catches the exception, trips/increments the circuit breaker, and
/// transparently delegates to [_fallback] so the categorization queue never stalls.
///
/// Response sanitization pipeline (applied to every Ollama completion):
///   1. Trim surrounding whitespace.
///   2. Strip surrounding quotation marks (" or ').
///   3. Case-insensitive exact match against supportedCategories.
///   4. Per-line exact scan (handles "Category:\nFood & Dining").
///   5. Full-text substring scan (handles conversational filler).
///   6. Fall back to "Uncategorized".

import 'dart:convert';
import 'dart:io';
import 'package:http/http.dart' as http;
import 'categorization_agent.dart' show CategorizationPrompt;
import 'llm_inference_engine.dart';

// ── Circuit-breaker state ─────────────────────────────────────────

enum OllamaCircuitState { closed, open, halfOpen }

// ── Engine ────────────────────────────────────────────────────────

class OllamaInferenceEngine implements LlmInferenceEngine {
  /// Base URL of the Ollama server (no trailing slash).
  final String host;

  /// Model tag to use — must be pulled on the local Ollama instance.
  final String model;

  /// Per-request HTTP timeout.  Tune down for snappier fallback.
  final Duration timeout;

  /// How many consecutive failures open the circuit.
  final int failureThreshold;

  /// How long the circuit stays OPEN before a probe is attempted.
  final Duration resetTimeout;

  final LlmInferenceEngine _fallback;
  final http.Client _http;

  // ── Circuit-breaker state (mutable) ──────────────────────────────
  OllamaCircuitState _state = OllamaCircuitState.closed;
  int _consecutiveFailures = 0;
  DateTime? _openedAt;

  /// Exposed for testing / observability.
  OllamaCircuitState get circuitState => _state;
  int get consecutiveFailures => _consecutiveFailures;

  OllamaInferenceEngine({
    this.host             = 'http://localhost:11434',
    this.model            = 'llama3.2:1b',
    this.timeout          = const Duration(seconds: 10),
    this.failureThreshold = 3,
    this.resetTimeout     = const Duration(minutes: 1),
    LlmInferenceEngine? fallback,
    http.Client?        httpClient,
  })  : _fallback = fallback ?? const KeywordInferenceEngine(),
        _http     = httpClient ?? http.Client();

  // ── LlmInferenceEngine ────────────────────────────────────────────

  @override
  Future<String> complete(String prompt) async {
    switch (_state) {
      case OllamaCircuitState.open:
        if (DateTime.now().difference(_openedAt!) < resetTimeout) {
          // Still cooling down — use fallback immediately.
          return _fallback.complete(prompt);
        }
        // Reset window elapsed — allow one probe.
        _state = OllamaCircuitState.halfOpen;
        return _tryWithFallback(prompt);

      case OllamaCircuitState.halfOpen:
      case OllamaCircuitState.closed:
        return _tryWithFallback(prompt);
    }
  }

  // ── Internal ──────────────────────────────────────────────────────

  Future<String> _tryWithFallback(String prompt) async {
    try {
      final result = await _callOllama(prompt);
      _onSuccess();
      return result;
    } catch (_) {
      _onFailure();
      return _fallback.complete(prompt);
    }
  }

  Future<String> _callOllama(String prompt) async {
    final uri  = Uri.parse('$host/api/generate');
    final body = jsonEncode({
      'model':  model,
      'prompt': prompt,
      'stream': false,
      'options': {
        'temperature': 0.0,
        'num_predict': 20,
        'stop': ['\n'],
      },
    });

    final response = await _http
        .post(uri, headers: {'Content-Type': 'application/json'}, body: body)
        .timeout(timeout);

    if (response.statusCode != 200) {
      throw HttpException(
        'Ollama HTTP ${response.statusCode}',
        uri: uri,
      );
    }

    final json = jsonDecode(response.body) as Map<String, dynamic>;
    final raw  = (json['response'] as String?) ?? '';
    return _sanitize(raw);
  }

  // ── Circuit-breaker transitions ───────────────────────────────────

  void _onSuccess() {
    _consecutiveFailures = 0;
    _state = OllamaCircuitState.closed;
  }

  void _onFailure() {
    _consecutiveFailures++;
    if (_consecutiveFailures >= failureThreshold) {
      _state    = OllamaCircuitState.open;
      _openedAt = DateTime.now();
    }
  }

  // ── Response sanitization ─────────────────────────────────────────

  /// Extracts the first supported category from a raw LLM response.
  /// Handles: quoted, case-variant, conversational filler, multi-line.
  String _sanitize(String raw) {
    var text = raw.trim();

    // Strip surrounding quotes (" or ')
    if (text.length >= 2) {
      final f = text[0], l = text[text.length - 1];
      if ((f == '"' && l == '"') || (f == "'" && l == "'")) {
        text = text.substring(1, text.length - 1).trim();
      }
    }

    final cats = CategorizationPrompt.supportedCategories;

    // 1. Exact match
    for (final cat in cats) {
      if (text.toLowerCase() == cat.toLowerCase()) return cat;
    }

    // 2. Per-line exact match
    for (final line in text.split('\n')) {
      final t = line.trim();
      for (final cat in cats) {
        if (t.toLowerCase() == cat.toLowerCase()) return cat;
      }
    }

    // 3. Substring scan (first category found wins)
    final lower = text.toLowerCase();
    for (final cat in cats) {
      if (lower.contains(cat.toLowerCase())) return cat;
    }

    return 'Uncategorized';
  }
}
