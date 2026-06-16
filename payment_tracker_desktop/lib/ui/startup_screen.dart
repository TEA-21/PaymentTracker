// ignore_for_file: dangling_library_doc_comments
/// startup_screen.dart — QR Key Display
///
/// Shown on first launch (or when the user explicitly visits it).
/// Displays the AES-256 key as a QR code for the mobile app to scan.

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:qr_flutter/qr_flutter.dart';
import '../services/desktop_key_service.dart';
import '../services/secure_key_store.dart';
import 'dashboard_screen.dart';

class StartupScreen extends StatefulWidget {
  const StartupScreen({super.key});
  @override
  State<StartupScreen> createState() => _StartupScreenState();
}

class _StartupScreenState extends State<StartupScreen> {
  final _keyService = DesktopKeyService(FlutterSecureKeyStore());

  String?  _keyB64;
  String?  _fingerprint;
  bool     _loading   = true;
  String?  _error;
  bool     _copied    = false;

  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    try {
      final b64 = await _keyService.initKey();
      setState(() {
        _keyB64       = b64;
        _fingerprint  = DesktopKeyService.fingerprint(b64);
        _loading      = false;
      });
    } catch (e) {
      setState(() { _error = e.toString(); _loading = false; });
    }
  }

  Future<void> _rotateKey() async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        backgroundColor: const Color(0xFF111827),
        title: const Text('Rotate Key?',
            style: TextStyle(color: Colors.white)),
        content: const Text(
          'This will generate a new key. The mobile app must re-scan the '
          'new QR code. Existing encrypted records will become permanently '
          'unreadable.',
          style: TextStyle(color: Color(0xFF94A3B8)),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel')),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            style: FilledButton.styleFrom(backgroundColor: const Color(0xFFFF5252)),
            child: const Text('Rotate'),
          ),
        ],
      ),
    );
    if (confirm != true) return;
    setState(() { _loading = true; });
    final b64 = await _keyService.rotateKey();
    setState(() {
      _keyB64      = b64;
      _fingerprint = DesktopKeyService.fingerprint(b64);
      _loading     = false;
    });
  }

  Future<void> _copyKey() async {
    if (_keyB64 == null) return;
    await Clipboard.setData(ClipboardData(text: _keyB64!));
    setState(() => _copied = true);
    await Future<void>.delayed(const Duration(seconds: 2));
    if (mounted) setState(() => _copied = false);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF0A0F1E),
      body: _loading
          ? const Center(child: CircularProgressIndicator(color: Color(0xFF00FF94)))
          : _error != null
              ? _ErrorView(message: _error!, onRetry: _init)
              : _KeyView(
                  keyB64:      _keyB64!,
                  fingerprint: _fingerprint!,
                  copied:      _copied,
                  onCopy:      _copyKey,
                  onRotate:    _rotateKey,
                  onContinue:  () => Navigator.pushReplacement(
                    context,
                    MaterialPageRoute(builder: (_) => const DashboardScreen()),
                  ),
                ),
    );
  }
}

// ── Key View ─────────────────────────────────────────────────────

class _KeyView extends StatelessWidget {
  final String keyB64;
  final String fingerprint;
  final bool   copied;
  final VoidCallback onCopy;
  final VoidCallback onRotate;
  final VoidCallback onContinue;

  const _KeyView({
    required this.keyB64,
    required this.fingerprint,
    required this.copied,
    required this.onCopy,
    required this.onRotate,
    required this.onContinue,
  });

  @override
  Widget build(BuildContext context) {
    return Center(
      child: SizedBox(
        width: 820,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            // ── QR panel ──────────────────────────────────────────
            _GlassCard(
              width: 340,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: QrImageView(
                      data:        keyB64,
                      version:     QrVersions.auto,
                      size:        260,
                      gapless:     false,
                      errorCorrectionLevel: QrErrorCorrectLevel.M,
                    ),
                  ),
                  const SizedBox(height: 20),
                  Text('Key Fingerprint',
                      style: GoogleFonts.inter(
                          color: const Color(0xFF64748B), fontSize: 11,
                          letterSpacing: 1.2)),
                  const SizedBox(height: 6),
                  Text(fingerprint,
                      style: GoogleFonts.jetBrainsMono(
                          color: const Color(0xFF00FF94), fontSize: 13,
                          letterSpacing: 1.5)),
                  const SizedBox(height: 16),
                  // Copy key button
                  OutlinedButton.icon(
                    onPressed: onCopy,
                    icon: Icon(copied ? Icons.check : Icons.copy, size: 14),
                    label: Text(copied ? 'Copied!' : 'Copy Key'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: const Color(0xFF94A3B8),
                      side: const BorderSide(color: Color(0xFF1E293B)),
                    ),
                  ),
                ],
              ),
            ),

            const SizedBox(width: 40),

            // ── Instructions panel ────────────────────────────────
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(children: [
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: const Color(0xFF00FF94).withAlpha(25),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: const Icon(Icons.lock_outline,
                          color: Color(0xFF00FF94), size: 22),
                    ),
                    const SizedBox(width: 12),
                    Text('Payment Tracker',
                        style: GoogleFonts.inter(
                            color: Colors.white, fontSize: 22,
                            fontWeight: FontWeight.w700)),
                  ]),
                  const SizedBox(height: 8),
                  Text('Zero-Trust Key Setup',
                      style: GoogleFonts.inter(
                          color: const Color(0xFF64748B), fontSize: 13,
                          letterSpacing: 0.4)),
                  const SizedBox(height: 32),

                  _Step(n: 1, text: 'A cryptographically secure AES-256 key has been generated and stored in your system\'s secure vault.'),
                  _Step(n: 2, text: 'Open the Payment Tracker mobile app and tap "Scan QR Key" to pair your device.'),
                  _Step(n: 3, text: 'Align the QR code on the left within the mobile scanner frame. The key is transferred exclusively via camera — never the network.'),
                  _Step(n: 4, text: 'Once paired, all bank SMS data encrypted on the mobile device can only be decrypted on this desktop.'),

                  const SizedBox(height: 36),

                  Row(children: [
                    FilledButton.icon(
                      onPressed: onContinue,
                      icon: const Icon(Icons.dashboard_outlined, size: 18),
                      label: const Text('Open Dashboard'),
                      style: FilledButton.styleFrom(
                        backgroundColor: const Color(0xFF00FF94),
                        foregroundColor: Colors.black,
                        padding: const EdgeInsets.symmetric(
                            horizontal: 24, vertical: 14),
                        textStyle: GoogleFonts.inter(
                            fontWeight: FontWeight.w600, fontSize: 14),
                      ),
                    ),
                    const SizedBox(width: 12),
                    OutlinedButton.icon(
                      onPressed: onRotate,
                      icon: const Icon(Icons.refresh, size: 16),
                      label: const Text('Rotate Key'),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: const Color(0xFFFF5252),
                        side: const BorderSide(color: Color(0xFFFF5252), width: 1),
                        padding: const EdgeInsets.symmetric(
                            horizontal: 20, vertical: 14),
                      ),
                    ),
                  ]),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ── Step widget ───────────────────────────────────────────────────

class _Step extends StatelessWidget {
  final int    n;
  final String text;
  const _Step({required this.n, required this.text});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 24, height: 24,
            decoration: BoxDecoration(
              color: const Color(0xFF00FF94).withAlpha(20),
              shape: BoxShape.circle,
              border: Border.all(
                  color: const Color(0xFF00FF94).withAlpha(80), width: 1),
            ),
            child: Center(
              child: Text('$n',
                  style: GoogleFonts.inter(
                      color: const Color(0xFF00FF94), fontSize: 11,
                      fontWeight: FontWeight.w700)),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(text,
                style: GoogleFonts.inter(
                    color: const Color(0xFF94A3B8), fontSize: 13, height: 1.5)),
          ),
        ],
      ),
    );
  }
}

// ── Glass card ────────────────────────────────────────────────────

class _GlassCard extends StatelessWidget {
  final Widget child;
  final double? width;
  const _GlassCard({required this.child, this.width});

  @override
  Widget build(BuildContext context) => Container(
    width: width,
    padding: const EdgeInsets.all(28),
    decoration: BoxDecoration(
      color: const Color(0xFF111827),
      borderRadius: BorderRadius.circular(20),
      border: Border.all(color: const Color(0xFF1E293B)),
    ),
    child: child,
  );
}

// ── Error view ────────────────────────────────────────────────────

class _ErrorView extends StatelessWidget {
  final String message;
  final VoidCallback onRetry;
  const _ErrorView({required this.message, required this.onRetry});

  @override
  Widget build(BuildContext context) => Center(
    child: Column(mainAxisSize: MainAxisSize.min, children: [
      const Icon(Icons.error_outline, color: Color(0xFFFF5252), size: 48),
      const SizedBox(height: 16),
      Text(message,
          style: GoogleFonts.inter(color: const Color(0xFF94A3B8))),
      const SizedBox(height: 16),
      FilledButton(onPressed: onRetry, child: const Text('Retry')),
    ]),
  );
}
