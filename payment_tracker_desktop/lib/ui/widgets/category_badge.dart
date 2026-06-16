// ignore_for_file: dangling_library_doc_comments
/// category_badge.dart — Colored chip for a transaction category.

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

// Palette is shared with SpendingPieChart — keep in sync.
const Map<String, Color> kCategoryColors = {
  'Food & Dining':    Color(0xFFFF6B6B),
  'Groceries':        Color(0xFF51CF66),
  'Transport':        Color(0xFF339AF0),
  'Travel':           Color(0xFF845EF7),
  'Shopping':         Color(0xFFFF922B),
  'Entertainment':    Color(0xFFF06595),
  'Utilities':        Color(0xFF66D9E8),
  'Healthcare':       Color(0xFF63E6BE),
  'Finance & Banking':Color(0xFFFFD43B),
  'Uncategorized':    Color(0xFF868E96),
};

Color categoryColor(String? category) =>
    kCategoryColors[category] ?? const Color(0xFF868E96);

class CategoryBadge extends StatelessWidget {
  final String? category;
  const CategoryBadge({super.key, this.category});

  @override
  Widget build(BuildContext context) {
    final label = category ?? 'Uncategorized';
    final color = categoryColor(label);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color:        color.withAlpha(28),
        borderRadius: BorderRadius.circular(6),
        border:       Border.all(color: color.withAlpha(70), width: 1),
      ),
      child: Text(
        label,
        style: GoogleFonts.inter(
          color:       color,
          fontSize:    11,
          fontWeight:  FontWeight.w600,
          letterSpacing: 0.3,
        ),
      ),
    );
  }
}
