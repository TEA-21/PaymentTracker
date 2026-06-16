// ignore_for_file: dangling_library_doc_comments
/// dashboard_screen.dart
///
/// Main dashboard — wires DashboardState to:
///   • SyncStatusBar   (last-poll timestamp + refresh button)
///   • SpendingPieChart (reactive, updates as categories are assigned)
///   • TransactionListView (sortable, searchable, re-categorizable)
///
/// Uses ListenableBuilder so the whole screen rebuilds efficiently
/// whenever DashboardState calls notifyListeners().

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../services/decryption_service.dart';
import '../services/desktop_key_service.dart';
import '../services/secure_key_store.dart';
import '../services/transaction_client.dart';
import '../state/dashboard_state.dart';
import 'startup_screen.dart';
import 'widgets/spending_pie_chart.dart';
import 'widgets/transaction_list_view.dart';

// ── Palette ───────────────────────────────────────────────────────
const _bg      = Color(0xFF0A0F1E);
const _surface = Color(0xFF111827);
const _border  = Color(0xFF1E293B);
const _accent  = Color(0xFF00FF94);
const _textPri = Color(0xFFF1F5F9);
const _textSec = Color(0xFF94A3B8);
const _errClr  = Color(0xFFFF4560);

class DashboardScreen extends StatefulWidget {
  const DashboardScreen({super.key});

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  DashboardState? _state;
  String? _initError;
  bool _showChart = true;

  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    try {
      final keyService = DesktopKeyService(FlutterSecureKeyStore());
      final key        = await keyService.loadSecretKey();
      final decryption = DecryptionService(key);
      final client     = TransactionClient();

      final state = DashboardState(decryption: decryption, client: client);
      if (!mounted) return;
      setState(() => _state = state);
      await state.initialize();
    } catch (e) {
      if (mounted) setState(() => _initError = 'Key not initialised: $e');
    }
  }

  @override
  void dispose() {
    _state?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_initError != null) return _ErrorScaffold(message: _initError!);
    if (_state == null) {
      return const Scaffold(
        backgroundColor: _bg,
        body: Center(child: CircularProgressIndicator(color: _accent)),
      );
    }

    return ListenableBuilder(
      listenable: _state!,
      builder: (context, _) => _buildScaffold(_state!),
    );
  }

  Widget _buildScaffold(DashboardState state) => Scaffold(
    backgroundColor: _bg,
    appBar: _buildAppBar(state),
    body: Column(children: [
      // ── Search + filter bar ─────────────────────────────────
      _FilterBar(
        state:        state,
        showChart:    _showChart,
        onToggleChart: () => setState(() => _showChart = !_showChart),
      ),
      // ── Body ────────────────────────────────────────────────
      Expanded(child: _buildBody(state)),
    ]),
  );

  PreferredSizeWidget _buildAppBar(DashboardState state) {
    final sync = state.lastSync;
    final syncLabel = sync == null
        ? 'Never synced'
        : 'Synced ${_elapsed(sync)} ago';

    return AppBar(
      backgroundColor: _surface,
      elevation:       0,
      titleSpacing:    20,
      leading:         const SizedBox.shrink(),
      leadingWidth:    0,
      title: Row(children: [
        // Logo
        Container(
          padding: const EdgeInsets.all(6),
          decoration: BoxDecoration(
            color:        _accent.withAlpha(25),
            borderRadius: BorderRadius.circular(8),
          ),
          child: const Icon(Icons.shield_outlined, color: _accent, size: 18),
        ),
        const SizedBox(width: 10),
        Text('Payment Tracker',
            style: GoogleFonts.inter(
                color: _textPri, fontWeight: FontWeight.w700, fontSize: 16)),
        const SizedBox(width: 16),
        _Chip(label: '${state.records.length} records', color: _accent),
        if (state.error != null) ...[
          const SizedBox(width: 8),
          _Chip(label: 'Offline', color: _errClr),
        ],
        const Spacer(),
        // ── Sync status indicator ────────────────────────────
        Row(children: [
          Icon(
            sync == null ? Icons.cloud_off : Icons.cloud_done_outlined,
            color: sync == null ? _errClr : _accent,
            size: 14,
          ),
          const SizedBox(width: 5),
          Text(syncLabel,
              style: GoogleFonts.inter(color: _textSec, fontSize: 12)),
        ]),
        const SizedBox(width: 12),
        // Refresh
        IconButton(
          tooltip:  'Refresh',
          onPressed: state.refresh,
          icon: state.loading
              ? const SizedBox(
                  width: 16, height: 16,
                  child: CircularProgressIndicator(
                      strokeWidth: 2, color: _accent))
              : const Icon(Icons.refresh, color: _textSec, size: 18),
        ),
        // Go to key setup
        IconButton(
          tooltip:  'Key Setup / Pair Mobile',
          onPressed: () => Navigator.pushReplacement(
            context,
            MaterialPageRoute(builder: (_) => const StartupScreen()),
          ),
          icon: const Icon(Icons.qr_code_2, color: _textSec, size: 18),
        ),
      ]),
      bottom: PreferredSize(
        preferredSize: const Size.fromHeight(1),
        child: Container(height: 1, color: _border),
      ),
    );
  }

  Widget _buildBody(DashboardState state) {
    if (state.loading && state.records.isEmpty) {
      return const Center(
          child: CircularProgressIndicator(color: _accent));
    }

    if (state.error != null && state.records.isEmpty) {
      return _OfflineView(onRetry: state.refresh);
    }

    return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
      // ── Left panel: pie chart ──────────────────────────────
      if (_showChart)
        Container(
          width: 280,
          decoration: const BoxDecoration(
            color:  _surface,
            border: Border(right: BorderSide(color: _border)),
          ),
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Spending by Category',
                  style: GoogleFonts.inter(
                      color: _textPri,
                      fontWeight: FontWeight.w600,
                      fontSize: 13)),
              const SizedBox(height: 4),
              Text('Total debit transactions',
                  style: GoogleFonts.inter(
                      color: _textSec, fontSize: 11)),
              const SizedBox(height: 20),
              Expanded(
                child: SpendingPieChart(
                    spending: state.spendingByCategory),
              ),
            ],
          ),
        ),
      // ── Right panel: transaction list ──────────────────────
      Expanded(
        child: TransactionListView(
          records:       state.filteredRecords,
          sortColumnIdx: state.sortCol,
          sortAsc:       state.sortAsc,
          onSort:        state.setSort,
          onRecategorize: (record, newCat) async {
            final messenger = ScaffoldMessenger.of(context);
            final result    = await state.overrideCategory(record, newCat);
            if (result is PatchFailure) {
              messenger.showSnackBar(
                SnackBar(
                  content: Text('Failed to save: ${result.reason}',
                      style: GoogleFonts.inter()),
                  backgroundColor: _errClr,
                  behavior: SnackBarBehavior.floating,
                ),
              );
            }
          },
        ),
      ),
    ]);
  }

  static String _elapsed(DateTime dt) {
    final diff = DateTime.now().difference(dt);
    if (diff.inSeconds < 60) return '${diff.inSeconds}s';
    if (diff.inMinutes < 60) return '${diff.inMinutes}m';
    return '${diff.inHours}h';
  }
}

// ── Filter / search bar ───────────────────────────────────────────

class _FilterBar extends StatefulWidget {
  final DashboardState state;
  final bool showChart;
  final VoidCallback onToggleChart;

  const _FilterBar({
    required this.state,
    required this.showChart,
    required this.onToggleChart,
  });

  @override
  State<_FilterBar> createState() => _FilterBarState();
}

class _FilterBarState extends State<_FilterBar> {
  final _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final categories = ['All', ...widget.state.spendingByCategory.keys.toList()..sort()];
    final current    = widget.state.categoryFilter;

    return Container(
      color:   _surface,
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      child: Row(children: [
        // Chart toggle
        IconButton(
          tooltip:  widget.showChart ? 'Hide chart' : 'Show chart',
          onPressed: widget.onToggleChart,
          icon: Icon(
            widget.showChart
                ? Icons.pie_chart
                : Icons.pie_chart_outline,
            color: widget.showChart ? _accent : _textSec,
            size: 18,
          ),
        ),
        const SizedBox(width: 8),
        // Search field
        SizedBox(
          width: 280,
          child: TextField(
            controller: _controller,
            onChanged:  widget.state.setSearch,
            style: GoogleFonts.inter(color: _textPri, fontSize: 13),
            decoration: InputDecoration(
              hintText: 'Search merchant, category…',
              hintStyle: GoogleFonts.inter(color: _textSec, fontSize: 13),
              prefixIcon: const Icon(Icons.search, color: _textSec, size: 16),
              suffixIcon: _controller.text.isNotEmpty
                  ? IconButton(
                      icon: const Icon(Icons.clear, size: 14, color: _textSec),
                      onPressed: () {
                        _controller.clear();
                        widget.state.setSearch('');
                      })
                  : null,
              filled:     true,
              fillColor:  _bg,
              isDense:    true,
              contentPadding: const EdgeInsets.symmetric(vertical: 8),
              border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(8),
                  borderSide: const BorderSide(color: _border)),
              enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(8),
                  borderSide: const BorderSide(color: _border)),
              focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(8),
                  borderSide: const BorderSide(color: _accent, width: 1.5)),
            ),
          ),
        ),
        const SizedBox(width: 12),
        // Category filter chips
        Expanded(
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: categories.map((cat) {
                final selected = cat == 'All'
                    ? current == null
                    : current == cat;
                return Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: FilterChip(
                    label: Text(cat,
                        style: GoogleFonts.inter(
                          fontSize:   11,
                          color:      selected ? Colors.black : _textSec,
                          fontWeight: selected
                              ? FontWeight.w700
                              : FontWeight.normal,
                        )),
                    selected:           selected,
                    onSelected:         (_) => widget.state.setCategoryFilter(
                        cat == 'All' ? null : cat),
                    backgroundColor:    _bg,
                    selectedColor:      _accent,
                    checkmarkColor:     Colors.black,
                    side: BorderSide(
                        color: selected ? _accent : _border, width: 1),
                    padding: const EdgeInsets.symmetric(
                        horizontal: 6, vertical: 2),
                    visualDensity: VisualDensity.compact,
                    showCheckmark: false,
                  ),
                );
              }).toList(),
            ),
          ),
        ),
      ]),
    );
  }
}

// ── Small helpers ─────────────────────────────────────────────────

class _Chip extends StatelessWidget {
  final String label;
  final Color  color;
  const _Chip({required this.label, required this.color});

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
    decoration: BoxDecoration(
      color:        color.withAlpha(20),
      borderRadius: BorderRadius.circular(12),
      border:       Border.all(color: color.withAlpha(60)),
    ),
    child: Text(label,
        style: TextStyle(color: color, fontSize: 11, fontWeight: FontWeight.w600)),
  );
}

class _OfflineView extends StatelessWidget {
  final VoidCallback onRetry;
  const _OfflineView({required this.onRetry});

  @override
  Widget build(BuildContext context) => Center(
    child: Column(mainAxisSize: MainAxisSize.min, children: [
      const Icon(Icons.wifi_off, color: _errClr, size: 48),
      const SizedBox(height: 12),
      Text('Cannot reach the ingestion server.',
          style: GoogleFonts.inter(color: _textSec)),
      const SizedBox(height: 16),
      FilledButton.icon(
        onPressed: onRetry,
        icon:  const Icon(Icons.refresh, size: 16),
        label: const Text('Retry'),
        style: FilledButton.styleFrom(
            backgroundColor: _accent, foregroundColor: Colors.black),
      ),
    ]),
  );
}

class _ErrorScaffold extends StatelessWidget {
  final String message;
  const _ErrorScaffold({required this.message});

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: _bg,
    body: Center(
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        const Icon(Icons.key_off, color: _errClr, size: 48),
        const SizedBox(height: 12),
        Text(message, style: GoogleFonts.inter(color: _textSec)),
        const SizedBox(height: 16),
        FilledButton.icon(
          icon:  const Icon(Icons.qr_code_2, size: 16),
          label: const Text('Go to Key Setup'),
          style: FilledButton.styleFrom(
              backgroundColor: _accent, foregroundColor: Colors.black),
          onPressed: () => Navigator.pushReplacement(
            context,
            MaterialPageRoute(builder: (_) => const StartupScreen()),
          ),
        ),
      ]),
    ),
  );
}
