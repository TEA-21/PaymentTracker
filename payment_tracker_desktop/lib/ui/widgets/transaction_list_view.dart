// ignore_for_file: dangling_library_doc_comments
/// transaction_list_view.dart
///
/// Sortable data table of decrypted TransactionRecords.
/// Each row carries a CategoryBadge and a "Re-Categorize" icon button.
///
/// Non-blocking design: the widget is stateless and purely declarative.
/// All data mutations happen in DashboardState, which notifies listeners.
/// Heavy work (decryption, LLM) never executes inside build().

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import '../../models/transaction_record.dart';
import '../../services/categorization_agent.dart' show CategorizationPrompt;
import 'category_badge.dart';

// ── Palette ───────────────────────────────────────────────────────
const _bg      = Color(0xFF0A0F1E);
const _surface = Color(0xFF111827);
const _border  = Color(0xFF1E293B);
const _accent  = Color(0xFF00FF94);
const _textPri = Color(0xFFF1F5F9);
const _textSec = Color(0xFF94A3B8);
const _debit   = Color(0xFFFF5252);
const _credit  = Color(0xFF00E676);
const _errClr  = Color(0xFFFF4560);

final _dtFmt  = DateFormat('dd MMM  HH:mm');
final _amtFmt = NumberFormat('#,##0.00');

// ── Public widget ─────────────────────────────────────────────────

class TransactionListView extends StatelessWidget {
  final List<TransactionRecord> records;
  final int? sortColumnIdx;
  final bool sortAsc;
  final void Function(int col, bool asc) onSort;

  /// Called when user confirms a category override.
  /// Receives the record and the chosen category string.
  final Future<void> Function(TransactionRecord, String) onRecategorize;

  const TransactionListView({
    super.key,
    required this.records,
    required this.sortColumnIdx,
    required this.sortAsc,
    required this.onSort,
    required this.onRecategorize,
  });

  @override
  Widget build(BuildContext context) {
    if (records.isEmpty) {
      return Center(
        child: Text(
          'No transactions found.',
          style: GoogleFonts.inter(color: _textSec, fontSize: 14),
        ),
      );
    }

    return SingleChildScrollView(
      scrollDirection: Axis.vertical,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: DataTable(
          headingRowColor: WidgetStateProperty.all(_surface),
          dataRowColor: WidgetStateProperty.resolveWith((states) =>
              states.contains(WidgetState.hovered)
                  ? Colors.white.withAlpha(8)
                  : Colors.transparent),
          dividerThickness: 0.5,
          border: TableBorder(
            horizontalInside: BorderSide(color: _border.withAlpha(80), width: 0.5),
            bottom: const BorderSide(color: _border),
          ),
          headingTextStyle: GoogleFonts.inter(
              color: _textSec, fontSize: 11,
              letterSpacing: 1.1, fontWeight: FontWeight.w600),
          dataTextStyle: GoogleFonts.inter(color: _textPri, fontSize: 13),
          sortColumnIndex: sortColumnIdx,
          sortAscending:   sortAsc,
          columns: [
            _col('DATE / TIME', 0),
            _col('AMOUNT',      1, numeric: true),
            _col('MERCHANT',    2),
            _col('CATEGORY',    3),
            // Non-sortable columns
            _plainCol('TYPE'),
            _plainCol('ACCOUNT'),
            _plainCol('NOTES'),
            _plainCol('SOURCE'),
            _plainCol('ACTION'),
          ],
          rows: records.map((r) => _buildRow(context, r)).toList(),
        ),
      ),
    );
  }

  DataColumn _col(String label, int idx, {bool numeric = false}) =>
      DataColumn(numeric: numeric, onSort: onSort, label: Text(label));

  DataColumn _plainCol(String label) =>
      DataColumn(label: Text(label));

  DataRow _buildRow(BuildContext context, TransactionRecord r) {
    final failed    = r.decryptionFailed;
    final typeColor = switch (r.transactionType?.toLowerCase()) {
      'credit' => _credit,
      'debit'  => _debit,
      _        => _textSec,
    };

    return DataRow(cells: [
      // Date
      DataCell(Text(_dtFmt.format(r.createdAt),
          style: GoogleFonts.inter(color: _textSec, fontSize: 12))),

      // Amount
      DataCell(
        failed
            ? const Icon(Icons.lock_outline, color: _errClr, size: 14)
            : r.amount != null
                ? Text('₹${_amtFmt.format(r.amount!)}',
                    style: TextStyle(
                        color:      r.transactionType == 'credit' ? _credit : _textPri,
                        fontWeight: FontWeight.w600))
                : Text('—', style: const TextStyle(color: _textSec)),
      ),

      // Merchant
      DataCell(Text(r.merchant ?? '—',
          style: TextStyle(color: r.merchant != null ? _textPri : _textSec))),

      // Category badge
      DataCell(CategoryBadge(category: r.category)),

      // Transaction type chip
      DataCell(r.transactionType != null
          ? Container(
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
              decoration: BoxDecoration(
                color:        typeColor.withAlpha(25),
                borderRadius: BorderRadius.circular(5),
                border:       Border.all(color: typeColor.withAlpha(60)),
              ),
              child: Text(r.transactionType!.toUpperCase(),
                  style: TextStyle(
                      color: typeColor, fontSize: 10,
                      fontWeight: FontWeight.w700, letterSpacing: 0.8)),
            )
          : const Text('—', style: TextStyle(color: _textSec))),

      // Account suffix
      DataCell(Text(
          r.accountSuffix != null ? '••${r.accountSuffix}' : '—',
          style: GoogleFonts.jetBrainsMono(
              color: r.accountSuffix != null ? _textPri : _textSec,
              fontSize: 12))),

      // Notes
      DataCell(SizedBox(
        width: 160,
        child: Text(r.notes ?? '—',
            style: const TextStyle(color: _textSec),
            overflow: TextOverflow.ellipsis),
      )),

      // Source badge
      DataCell(_SourceBadge(record: r)),

      // Re-Categorize action
      DataCell(_RecategorizeButton(
        record:         r,
        onRecategorize: onRecategorize,
      )),
    ]);
  }
}

// ── Re-Categorize button & dialog ─────────────────────────────────

class _RecategorizeButton extends StatefulWidget {
  final TransactionRecord record;
  final Future<void> Function(TransactionRecord, String) onRecategorize;

  const _RecategorizeButton({
    required this.record,
    required this.onRecategorize,
  });

  @override
  State<_RecategorizeButton> createState() => _RecategorizeButtonState();
}

class _RecategorizeButtonState extends State<_RecategorizeButton> {
  bool _saving = false;

  Future<void> _open() async {
    String? chosen = widget.record.category;

    final confirmed = await showDialog<String>(
      context: context,
      builder: (ctx) => _RecategorizeDialog(
        currentCategory: chosen,
        merchant:        widget.record.merchant ?? 'Unknown',
      ),
    );

    if (confirmed == null || confirmed == widget.record.category) return;

    setState(() => _saving = true);
    try {
      await widget.onRecategorize(widget.record, confirmed);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => _saving
      ? const SizedBox(
          width: 16, height: 16,
          child: CircularProgressIndicator(strokeWidth: 1.5, color: _accent))
      : Tooltip(
          message: 'Re-Categorize',
          child: IconButton(
            icon:     const Icon(Icons.edit_outlined, size: 16),
            color:    _textSec,
            padding:  EdgeInsets.zero,
            constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
            onPressed: widget.record.decryptionFailed ? null : _open,
          ),
        );
}

class _RecategorizeDialog extends StatefulWidget {
  final String? currentCategory;
  final String  merchant;
  const _RecategorizeDialog({this.currentCategory, required this.merchant});

  @override
  State<_RecategorizeDialog> createState() => _RecategorizeDialogState();
}

class _RecategorizeDialogState extends State<_RecategorizeDialog> {
  late String _selected;

  @override
  void initState() {
    super.initState();
    _selected = widget.currentCategory ??
        CategorizationPrompt.supportedCategories.last;
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    backgroundColor: _surface,
    shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: const BorderSide(color: _border)),
    title: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text('Re-Categorize',
          style: GoogleFonts.inter(
              color: _textPri, fontWeight: FontWeight.w700, fontSize: 15)),
      const SizedBox(height: 2),
      Text(widget.merchant,
          style: GoogleFonts.inter(color: _textSec, fontSize: 12)),
    ]),
    content: SizedBox(
      width: 300,
      child: DropdownButtonFormField<String>(
        value:       _selected,
        dropdownColor: _bg,
        style:       GoogleFonts.inter(color: _textPri, fontSize: 13),
        decoration: InputDecoration(
          filled:      true,
          fillColor:   _bg,
          border:      OutlineInputBorder(
              borderRadius: BorderRadius.circular(8),
              borderSide: const BorderSide(color: _border)),
          enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(8),
              borderSide: const BorderSide(color: _border)),
          focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(8),
              borderSide: const BorderSide(color: _accent, width: 1.5)),
          contentPadding:
              const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        ),
        items: CategorizationPrompt.supportedCategories
            .map((cat) => DropdownMenuItem(
                  value: cat,
                  child: Row(children: [
                    Container(
                      width: 8, height: 8,
                      margin: const EdgeInsets.only(right: 8),
                      decoration: BoxDecoration(
                          color:  categoryColor(cat),
                          shape:  BoxShape.circle),
                    ),
                    Text(cat),
                  ]),
                ))
            .toList(),
        onChanged: (v) { if (v != null) setState(() => _selected = v); },
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.of(context).pop(null),
        child: Text('Cancel',
            style: GoogleFonts.inter(color: _textSec)),
      ),
      FilledButton(
        onPressed: () => Navigator.of(context).pop(_selected),
        style: FilledButton.styleFrom(
            backgroundColor: _accent, foregroundColor: Colors.black),
        child: Text('Apply',
            style: GoogleFonts.inter(fontWeight: FontWeight.w700)),
      ),
    ],
  );
}

// ── Source badge ──────────────────────────────────────────────────

class _SourceBadge extends StatelessWidget {
  final TransactionRecord record;
  const _SourceBadge({required this.record});

  @override
  Widget build(BuildContext context) {
    if (record.decryptionFailed) return _chip('FAILED', _errClr);
    if (!record.isEncrypted)     return _chip('MANUAL', _textSec);
    return _chip('E2EE', _accent);
  }

  Widget _chip(String label, Color color) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
    decoration: BoxDecoration(
      color:        color.withAlpha(20),
      borderRadius: BorderRadius.circular(5),
      border:       Border.all(color: color.withAlpha(60)),
    ),
    child: Text(label,
        style: TextStyle(color: color, fontSize: 10,
            fontWeight: FontWeight.w700, letterSpacing: 0.8)),
  );
}
