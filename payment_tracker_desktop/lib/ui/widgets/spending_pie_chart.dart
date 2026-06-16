// ignore_for_file: dangling_library_doc_comments
/// spending_pie_chart.dart — "Spending by Category" fl_chart pie chart.

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import 'category_badge.dart';

final _amtFmt = NumberFormat('#,##0.00');

class SpendingPieChart extends StatefulWidget {
  /// category → total amount (debit, non-zero, successfully decrypted).
  final Map<String, double> spending;

  const SpendingPieChart({super.key, required this.spending});

  @override
  State<SpendingPieChart> createState() => _SpendingPieChartState();
}

class _SpendingPieChartState extends State<SpendingPieChart> {
  int _touchedIndex = -1;

  @override
  Widget build(BuildContext context) {
    final entries = widget.spending.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));

    if (entries.isEmpty) {
      return Center(
        child: Text(
          'No spending data yet',
          style: GoogleFonts.inter(color: const Color(0xFF94A3B8), fontSize: 13),
        ),
      );
    }

    final total = entries.fold(0.0, (s, e) => s + e.value);

    return Column(
      children: [
        // ── Chart ──────────────────────────────────────────────
        SizedBox(
          height: 220,
          child: PieChart(
            PieChartData(
              pieTouchData: PieTouchData(
                touchCallback: (event, response) {
                  setState(() {
                    if (!event.isInterestedForInteractions ||
                        response?.touchedSection == null) {
                      _touchedIndex = -1;
                      return;
                    }
                    _touchedIndex =
                        response!.touchedSection!.touchedSectionIndex;
                  });
                },
              ),
              borderData: FlBorderData(show: false),
              sectionsSpace: 2,
              centerSpaceRadius: 48,
              sections: entries.asMap().entries.map((entry) {
                final idx     = entry.key;
                final cat     = entry.value.key;
                final val     = entry.value.value;
                final pct     = val / total * 100;
                final touched = idx == _touchedIndex;
                final color   = categoryColor(cat);

                return PieChartSectionData(
                  value:       val,
                  color:       color,
                  radius:      touched ? 70 : 58,
                  title:       touched ? '${pct.toStringAsFixed(1)}%' : '',
                  titleStyle:  GoogleFonts.inter(
                    fontSize:   12,
                    fontWeight: FontWeight.w700,
                    color:      Colors.white,
                    shadows: const [Shadow(blurRadius: 4, color: Colors.black54)],
                  ),
                  badgeWidget: touched
                      ? _TooltipBadge(cat: cat, amount: val)
                      : null,
                  badgePositionPercentageOffset: 1.3,
                );
              }).toList(),
            ),
          ),
        ),
        const SizedBox(height: 12),
        // ── Legend ─────────────────────────────────────────────
        Wrap(
          spacing: 10,
          runSpacing: 6,
          alignment: WrapAlignment.center,
          children: entries.map((e) {
            final color = categoryColor(e.key);
            return Row(mainAxisSize: MainAxisSize.min, children: [
              Container(
                width: 8, height: 8,
                decoration: BoxDecoration(color: color, shape: BoxShape.circle),
              ),
              const SizedBox(width: 4),
              Text(
                '${e.key}  ₹${_amtFmt.format(e.value)}',
                style: GoogleFonts.inter(
                    color: const Color(0xFF94A3B8), fontSize: 11),
              ),
            ]);
          }).toList(),
        ),
      ],
    );
  }
}

class _TooltipBadge extends StatelessWidget {
  final String cat;
  final double amount;
  const _TooltipBadge({required this.cat, required this.amount});

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
    decoration: BoxDecoration(
      color:        const Color(0xFF1E293B),
      borderRadius: BorderRadius.circular(6),
      border:       Border.all(color: const Color(0xFF334155)),
      boxShadow: const [BoxShadow(blurRadius: 6, color: Colors.black45)],
    ),
    child: Text(
      '₹${_amtFmt.format(amount)}',
      style: GoogleFonts.inter(
          color: Colors.white, fontSize: 11, fontWeight: FontWeight.w600),
    ),
  );
}
