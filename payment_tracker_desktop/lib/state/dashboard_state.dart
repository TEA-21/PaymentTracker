// ignore_for_file: dangling_library_doc_comments
/// dashboard_state.dart
///
/// Single source of truth for the DashboardScreen.
///
/// Non-blocking design:
///   - Decryption is awaited in a microtask (async, not sync CPU work).
///   - Categorization runs on the CategorizationAgent's internal FIFO
///     queue; the onResult callback fires notifyListeners() so the UI
///     updates incrementally as each record is categorized.
///   - Polling is driven by a 30-second Timer, not a blocking loop.
///   - notifyListeners() is only called from the event-loop thread,
///     never from within build().

import 'dart:async';
import 'package:flutter/foundation.dart';
import '../models/transaction_record.dart';
import '../services/categorization_agent.dart';
import '../services/decryption_service.dart';
import '../services/ollama_inference_engine.dart';
import '../services/transaction_client.dart';

class DashboardState extends ChangeNotifier {
  DashboardState({
    required DecryptionService decryption,
    required TransactionClient client,
  })  : _decryption = decryption,
        _client     = client {
    _agent = CategorizationAgent(
      engine: OllamaInferenceEngine(),
      onResult: _onCategorizationResult,
    );
  }

  final DecryptionService  _decryption;
  final TransactionClient  _client;
  late  CategorizationAgent _agent;
  Timer? _pollTimer;

  // ── Observable state ──────────────────────────────────────────

  List<TransactionRecord> _records   = [];
  bool    _loading   = true;
  String? _error;
  DateTime? _lastSync;
  String  _searchQuery = '';
  String? _categoryFilter;        // null = all
  int?    _sortCol;
  bool    _sortAsc = false;

  List<TransactionRecord> get records      => _records;
  bool                    get loading      => _loading;
  String?                 get error        => _error;
  DateTime?               get lastSync     => _lastSync;
  String                  get searchQuery  => _searchQuery;
  String?                 get categoryFilter => _categoryFilter;
  int?                    get sortCol      => _sortCol;
  bool                    get sortAsc      => _sortAsc;

  // ── Derived ───────────────────────────────────────────────────

  /// Records after search + category filter + sort.
  List<TransactionRecord> get filteredRecords {
    final q = _searchQuery.toLowerCase();
    var list = q.isEmpty
        ? List<TransactionRecord>.from(_records)
        : _records.where((r) {
            return (r.merchant ?? '').toLowerCase().contains(q) ||
                   (r.category ?? '').toLowerCase().contains(q) ||
                   (r.notes    ?? '').toLowerCase().contains(q) ||
                   (r.amount?.toString() ?? '').contains(q);
          }).toList();

    if (_categoryFilter != null) {
      list = list.where((r) => r.category == _categoryFilter).toList();
    }

    if (_sortCol != null) {
      list.sort((a, b) {
        final cmp = switch (_sortCol) {
          0 => a.createdAt.compareTo(b.createdAt),
          1 => (a.amount ?? 0).compareTo(b.amount ?? 0),
          2 => (a.merchant ?? '').compareTo(b.merchant ?? ''),
          3 => (a.category ?? '').compareTo(b.category ?? ''),
          _ => 0,
        };
        return _sortAsc ? cmp : -cmp;
      });
    }
    return list;
  }

  /// Total debit spending aggregated by category (for pie chart).
  Map<String, double> get spendingByCategory {
    final map = <String, double>{};
    for (final r in _records) {
      if (r.amount == null || r.amount! <= 0) continue;
      if (r.decryptionFailed) continue;
      final cat = r.category ?? 'Uncategorized';
      map[cat] = (map[cat] ?? 0) + r.amount!;
    }
    return map;
  }

  // ── Lifecycle ─────────────────────────────────────────────────

  Future<void> initialize() async {
    await refresh();
    _pollTimer = Timer.periodic(
      const Duration(seconds: 30),
      (_) => refresh(),
    );
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    _agent.clearQueue();
    super.dispose();
  }

  // ── Actions ───────────────────────────────────────────────────

  Future<void> refresh() async {
    _loading = true;
    _error   = null;
    notifyListeners();

    final result = await _client.fetchPage();

    switch (result) {
      case FetchSuccess(:final records):
        final decrypted = await _decryption.decryptAll(records);
        _records  = decrypted;
        _lastSync = DateTime.now();
        _loading  = false;
        notifyListeners();

        // Purge successfully decrypted ciphertext from the server.
        final decryptedIds = decrypted
            .where((r) => !r.decryptionFailed && r.isEncrypted)
            .map((r) => r.id)
            .toList();
        if (decryptedIds.isNotEmpty) {
          _client.acknowledgeRecords(decryptedIds); // fire-and-forget
        }

        // Queue uncategorized records — agent fires notifyListeners() per record.
        final uncategorized = decrypted
            .where((r) => !r.decryptionFailed &&
                          r.merchant != null &&
                          (r.category == null || r.category!.trim().isEmpty))
            .toList();
        _agent.enqueueAll(uncategorized);


      case FetchFailure(:final reason):
        _error   = reason;
        _loading = false;
        notifyListeners();
    }
  }

  /// Override a record's category locally and persist to backend.
  /// UI is updated immediately (optimistic); backend failure is surfaced
  /// via a returned [PatchResult] without crashing the app.
  Future<PatchResult> overrideCategory(
      TransactionRecord record, String newCategory) async {
    final oldCategory = record.category;

    // Optimistic update — UI refreshes immediately.
    record.category = newCategory;
    notifyListeners();

    final result = await _client.patchCategory(record.id, newCategory);

    if (result is PatchFailure) {
      // Rollback on failure.
      record.category = oldCategory;
      notifyListeners();
    }

    return result;
  }

  // ── Filter / sort setters ─────────────────────────────────────

  void setSearch(String q) {
    _searchQuery = q;
    notifyListeners();
  }

  void setCategoryFilter(String? cat) {
    _categoryFilter = cat;
    notifyListeners();
  }

  void setSort(int col, bool asc) {
    _sortCol = col;
    _sortAsc = asc;
    notifyListeners();
  }

  // ── Internal ──────────────────────────────────────────────────

  void _onCategorizationResult(
      TransactionRecord record, CategorizationResult result) {
    // The agent already mutated record.category for CategorizationAssigned.
    // We just need to push the change to the UI.
    notifyListeners();
  }
}
