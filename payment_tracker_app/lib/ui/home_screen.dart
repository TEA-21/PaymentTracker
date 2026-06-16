// ignore_for_file: dangling_library_doc_comments
/// home_screen.dart
///
/// Zero-Trust Financial Telemetry System — Home Screen
/// ─────────────────────────────────────────────────────
/// Minimal status UI — shows service state, a live permission
/// check, key-provisioning state, and a "Scan QR to Pair" entry
/// point.  Real transaction data is never displayed in plaintext.

import 'package:flutter/material.dart';
import 'package:flutter_background_service/flutter_background_service.dart';
import 'package:telephony/telephony.dart';

import '../services/key_exchange_service.dart';
import '../services/secure_key_store.dart';
import 'qr_scan_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  bool _serviceRunning = false;
  bool _smsPermission  = false;
  bool _hasKey         = false;
  String _statusMessage = 'Checking…';

  final _keyService = KeyExchangeService(FlutterSecureKeyStore());

  @override
  void initState() {
    super.initState();
    _checkStatus();
  }

  Future<void> _checkStatus() async {
    final service   = FlutterBackgroundService();
    final telephony = Telephony.instance;

    final isRunning     = await service.isRunning();
    final hasPermission = await telephony.requestPhoneAndSmsPermissions ?? false;
    final hasKey        = await _keyService.hasStoredKey();

    if (!mounted) return;
    setState(() {
      _serviceRunning = isRunning;
      _smsPermission  = hasPermission;
      _hasKey         = hasKey;
      _statusMessage  = isRunning
          ? 'Telemetry service active — monitoring bank alerts.'
          : hasKey
              ? 'Service inactive. Tap "Start" to enable monitoring.'
              : 'Scan the QR code from the dashboard to pair this device.';
    });
  }

  Future<void> _toggleService() async {
    final service = FlutterBackgroundService();
    if (_serviceRunning) {
      service.invoke('stopService');
    } else {
      await service.startService();
    }
    await Future.delayed(const Duration(milliseconds: 500));
    await _checkStatus();
  }

  /// Opens the QR scan screen and refreshes state once it returns.
  Future<void> _openQrScanner() async {
    final paired = await Navigator.of(context).push<bool>(
      MaterialPageRoute(builder: (_) => const QrScanScreen()),
    );
    // `paired` is true when KeyExchangeService stored the key successfully.
    if (paired == true || paired == null) {
      await _checkStatus();
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;

    return Scaffold(
      backgroundColor: cs.surface,
      appBar: AppBar(
        title: const Text('Payment Tracker'),
        backgroundColor: cs.surfaceContainerHighest,
      ),
      body: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // ── Status card ───────────────────────────────────
            _StatusCard(
              running: _serviceRunning,
              message: _statusMessage,
            ),
            const SizedBox(height: 24),

            // ── Permission & key indicators ───────────────────
            _PermissionRow(label: 'SMS Permission',   granted: _smsPermission),
            const SizedBox(height: 8),
            _PermissionRow(label: 'Background Service', granted: _serviceRunning),
            const SizedBox(height: 8),
            _PermissionRow(label: 'AES-256 Key Paired', granted: _hasKey),

            const Spacer(),

            // ── Scan QR to Pair ───────────────────────────────
            // Always visible so the user can re-pair with a new key.
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                onPressed: _openQrScanner,
                icon: const Icon(Icons.qr_code_scanner),
                label: Text(_hasKey ? 'Re-Pair via QR Code' : 'Scan QR to Pair'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: _hasKey ? cs.primary : cs.secondary,
                  side: BorderSide(
                    color: _hasKey
                        ? cs.primary.withValues(alpha: 0.5)
                        : cs.secondary,
                    width: _hasKey ? 1.0 : 1.5,
                  ),
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 12),

            // ── Start / Stop Monitoring ───────────────────────
            // Disabled until a key has been provisioned.
            SizedBox(
              width: double.infinity,
              child: Tooltip(
                message: _hasKey
                    ? ''
                    : 'Scan the QR code from the dashboard first',
                child: FilledButton.icon(
                  onPressed: _hasKey ? _toggleService : null,
                  icon: Icon(
                    _serviceRunning ? Icons.stop_circle : Icons.play_circle,
                  ),
                  label: Text(
                    _serviceRunning ? 'Stop Monitoring' : 'Start Monitoring',
                  ),
                  style: FilledButton.styleFrom(
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ── Sub-widgets ──────────────────────────────────────────────

class _StatusCard extends StatelessWidget {
  const _StatusCard({required this.running, required this.message});
  final bool running;
  final String message;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: running
            ? cs.primaryContainer.withValues(alpha: 0.3)
            : cs.errorContainer.withValues(alpha: 0.3),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: running ? cs.primary : cs.error,
          width: 1.5,
        ),
      ),
      child: Row(
        children: [
          Icon(
            running ? Icons.shield : Icons.shield_outlined,
            color: running ? cs.primary : cs.error,
            size: 36,
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Text(message, style: Theme.of(context).textTheme.bodyMedium),
          ),
        ],
      ),
    );
  }
}

class _PermissionRow extends StatelessWidget {
  const _PermissionRow({required this.label, required this.granted});
  final String label;
  final bool granted;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Row(
      children: [
        Icon(
          granted ? Icons.check_circle : Icons.cancel,
          color: granted ? cs.primary : cs.error,
          size: 20,
        ),
        const SizedBox(width: 8),
        Text(label, style: Theme.of(context).textTheme.bodyMedium),
      ],
    );
  }
}
