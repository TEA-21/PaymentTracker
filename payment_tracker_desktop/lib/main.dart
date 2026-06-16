// ignore_for_file: dangling_library_doc_comments
/// main.dart — Desktop App Entry Point
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'ui/startup_screen.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const PaymentTrackerDesktopApp());
}

class PaymentTrackerDesktopApp extends StatelessWidget {
  const PaymentTrackerDesktopApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Payment Tracker',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        brightness: Brightness.dark,
        scaffoldBackgroundColor: const Color(0xFF0A0F1E),
        colorScheme: const ColorScheme.dark(
          primary:    Color(0xFF00FF94),
          secondary:  Color(0xFF64FFDA),
          surface:    Color(0xFF111827),
          error:      Color(0xFFFF5252),
        ),
        textTheme: GoogleFonts.interTextTheme(
          ThemeData.dark().textTheme,
        ),
        appBarTheme: const AppBarTheme(
          backgroundColor: Color(0xFF111827),
          foregroundColor: Color(0xFFF1F5F9),
        ),
        dataTableTheme: const DataTableThemeData(
          headingRowHeight: 44,
          dataRowMinHeight: 48,
          dataRowMaxHeight: 56,
        ),
        filledButtonTheme: FilledButtonThemeData(
          style: FilledButton.styleFrom(
            backgroundColor: const Color(0xFF00FF94),
            foregroundColor: Colors.black,
          ),
        ),
      ),
      home: const StartupScreen(),
    );
  }
}
