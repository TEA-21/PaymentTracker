// ignore_for_file: dangling_library_doc_comments
/// categorization_agent.dart
///
/// Zero-Trust Financial Telemetry System — AI Categorization Layer
/// ────────────────────────────────────────────────────────────────
/// Implements a FIFO queue-based agent that processes un-categorized
/// [TransactionRecord] objects through a [LlmInferenceEngine].
///
/// Architecture:
///
///   enqueue() / enqueueAll()
///         │
///         ▼
///   [ _queue: Queue<TransactionRecord> ]
///         │
///         ▼  (single async worker — no parallel inference calls)
///   _skipGuard() ─── already categorized or no merchant ──► Skipped
///         │
///         ▼
///   CategorizationPrompt.build(merchant)
///         │
///         ▼
///   LlmInferenceEngine.complete(prompt)
///         │
///         ▼
///   _parseCategory(raw) ── valid? ──► Assigned
///                       ── invalid ──► "Uncategorized"
///                       ── throws  ──► Failed
///
/// The [onResult] callback fires for every record after it is processed
/// (including skipped records), making it trivial for the UI to update
/// the dashboard in real-time.

import 'dart:collection';
import '../models/transaction_record.dart';
import 'llm_inference_engine.dart';

// ── Result types ──────────────────────────────────────────────────

/// Sealed hierarchy for every possible outcome of processing one record.
sealed class CategorizationResult {
  const CategorizationResult();
}

/// The agent successfully assigned a [category] to the record.
final class CategorizationAssigned extends CategorizationResult {
  final String category;
  const CategorizationAssigned(this.category);
  @override
  String toString() => 'CategorizationAssigned($category)';
}

/// The record was intentionally skipped — no inference was attempted.
/// [reason] is a human-readable diagnostic string.
final class CategorizationSkipped extends CategorizationResult {
  final String reason;
  const CategorizationSkipped(this.reason);
  @override
  String toString() => 'CategorizationSkipped($reason)';
}

/// The inference engine threw an exception.
/// The record's [category] field is NOT modified.
final class CategorizationFailed extends CategorizationResult {
  final String reason;
  const CategorizationFailed(this.reason);
  @override
  String toString() => 'CategorizationFailed($reason)';
}

// ── Prompt template ───────────────────────────────────────────────

/// Builds and owns the structured prompt sent to the LLM.
///
/// The prompt is deliberately constrained to elicit a single-line,
/// category-only response, making it deterministic to validate.
///
/// All supported categories are declared here as a single source of
/// truth — [CategorizationAgent._parseCategory] validates against this list.
class CategorizationPrompt {
  CategorizationPrompt._();

  /// Complete list of categories the LLM may assign.
  /// Order matters: the UI displays them in this order in filter dropdowns.
  static const List<String> supportedCategories = [
    'Food & Dining',
    'Groceries',
    'Transport',
    'Travel',
    'Shopping',
    'Entertainment',
    'Utilities',
    'Healthcare',
    'Finance & Banking',
    'Uncategorized',
  ];

  /// Builds the full prompt string for a given [merchant].
  ///
  /// The "Merchant:" line is the extraction anchor used by
  /// [KeywordInferenceEngine] and must remain on its own line.
  /// The "Category:" suffix signals to the LLM where to place its answer.
  static String build(String merchant) {
    final categoryList =
        supportedCategories.map((c) => '  - $c').join('\n');

    return '''
You are a financial transaction categorization agent operating in a zero-trust system.
Your sole task is to assign exactly one category to the transaction below.

Merchant: $merchant

Available categories (return ONLY the exact name, nothing else):
$categoryList

Rules:
  1. Return ONLY the exact category name from the list above.
  2. Match based on what type of business or service the merchant provides.
  3. If the merchant is unknown, ambiguous, or not in your knowledge, return "Uncategorized".
  4. Do NOT add punctuation, quotes, explanation, or any other text.

Category:'''
        .trim();
  }
}

// ── Agent ─────────────────────────────────────────────────────────

/// FIFO categorization agent with a single async worker.
///
/// Usage — production:
/// ```dart
/// final agent = CategorizationAgent(
///   engine: KeywordInferenceEngine(), // swap for OllamaInferenceEngine
///   onResult: (record, result) {
///     if (result is CategorizationAssigned) setState(() {});
///   },
/// );
/// agent.enqueueAll(uncategorizedRecords);
/// ```
///
/// Usage — test:
/// ```dart
/// final agent = CategorizationAgent(engine: StubInferenceEngine());
/// agent.enqueue(record);
/// await agent.drain();
/// expect(record.category, isNotNull);
/// ```
class CategorizationAgent {
  final LlmInferenceEngine _engine;

  /// Called once per processed record with the outcome.
  /// Invoked on the same microtask that completes the record's processing,
  /// so it is safe to call [setState] inside it.
  final void Function(TransactionRecord record, CategorizationResult result)?
      onResult;

  final Queue<TransactionRecord> _queue = Queue();
  bool _isProcessing = false;

  /// Number of records currently waiting in the queue.
  int get queueLength => _queue.length;

  /// True while the async worker is actively processing records.
  bool get isProcessing => _isProcessing;

  CategorizationAgent({
    LlmInferenceEngine? engine,
    this.onResult,
  }) : _engine = engine ?? const StubInferenceEngine();

  // ── Public API ──────────────────────────────────────────────────

  /// Enqueues [record] for categorization.
  ///
  /// Records are skipped immediately (without being queued) if:
  ///   - [TransactionRecord.merchant] is null, empty, or whitespace-only.
  ///   - [TransactionRecord.category] is already set (non-empty).
  ///   - [TransactionRecord.decryptionFailed] is true (no plaintext available).
  void enqueue(TransactionRecord record) {
    final skipReason = _skipReason(record);
    if (skipReason != null) {
      onResult?.call(record, CategorizationSkipped(skipReason));
      return;
    }
    _queue.addLast(record);
    _startWorkerIfIdle();
  }

  /// Convenience wrapper — enqueues each record in [records] in order.
  void enqueueAll(List<TransactionRecord> records) {
    for (final r in records) {
      enqueue(r);
    }
  }

  /// Waits until the queue is empty and the worker has finished.
  ///
  /// Designed for use in tests and graceful shutdown sequences.
  /// Polls every 5 ms — acceptable overhead for those use-cases.
  Future<void> drain() async {
    while (_isProcessing || _queue.isNotEmpty) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
  }

  /// Clears all pending records without processing them.
  /// The current in-flight record (if any) finishes normally.
  void clearQueue() => _queue.clear();

  // ── Worker ──────────────────────────────────────────────────────

  void _startWorkerIfIdle() {
    if (_isProcessing) return;
    _runWorker(); // fire-and-forget; errors handled inside
  }

  Future<void> _runWorker() async {
    _isProcessing = true;
    try {
      while (_queue.isNotEmpty) {
        final record = _queue.removeFirst();
        await _processRecord(record);
      }
    } finally {
      _isProcessing = false;
    }
  }

  Future<void> _processRecord(TransactionRecord record) async {
    // Sanitise merchant — may have been set since enqueue time.
    final merchant = record.merchant?.trim();
    if (merchant == null || merchant.isEmpty) {
      // Edge case: merchant cleared after enqueue.
      onResult?.call(
        record,
        const CategorizationSkipped('Merchant cleared after enqueue'),
      );
      return;
    }

    try {
      final prompt = CategorizationPrompt.build(merchant);
      final raw    = await _engine.complete(prompt);
      final cat    = _parseCategory(raw);
      record.category = cat;
      onResult?.call(record, CategorizationAssigned(cat));
    } catch (e) {
      // Do NOT modify record.category on failure.
      onResult?.call(record, CategorizationFailed(e.toString()));
    }
  }

  // ── Skip guard ──────────────────────────────────────────────────

  /// Returns a skip reason string if the record should not be queued,
  /// or null if it is eligible for categorization.
  String? _skipReason(TransactionRecord record) {
    if (record.decryptionFailed) {
      return 'Record decryption failed — no plaintext available';
    }
    final merchant = record.merchant;
    if (merchant == null) return 'Merchant is null';
    if (merchant.trim().isEmpty) return 'Merchant is blank';
    final cat = record.category;
    if (cat != null && cat.trim().isNotEmpty) {
      return 'Already categorized as "$cat"';
    }
    return null; // eligible
  }

  // ── Category parser ─────────────────────────────────────────────

  /// Validates the raw LLM response against [CategorizationPrompt.supportedCategories].
  ///
  /// Matching is case-insensitive and trims surrounding whitespace.
  /// Any unrecognised or empty response falls back to "Uncategorized".
  String _parseCategory(String raw) {
    final trimmed = raw.trim();
    for (final cat in CategorizationPrompt.supportedCategories) {
      if (trimmed.toLowerCase() == cat.toLowerCase()) return cat;
    }
    return 'Uncategorized';
  }
}
