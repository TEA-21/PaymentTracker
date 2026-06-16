// ignore_for_file: dangling_library_doc_comments
/// qr_scan_screen.dart — QR Key Exchange UI
import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import '../services/key_exchange_service.dart';
import '../services/secure_key_store.dart';

enum _ScanPhase { scanning, processing, success, failure }

class QrScanScreen extends StatefulWidget {
  const QrScanScreen({super.key});
  @override
  State<QrScanScreen> createState() => _QrScanScreenState();
}

class _QrScanScreenState extends State<QrScanScreen>
    with SingleTickerProviderStateMixin {
  late final MobileScannerController _scanCtrl;
  late final AnimationController _lineCtrl;
  late final Animation<double> _linePos;

  _ScanPhase _phase = _ScanPhase.scanning;
  String _message = 'Align the QR code within the frame';
  bool _processing = false;

  final _keyService = KeyExchangeService(FlutterSecureKeyStore());

  @override
  void initState() {
    super.initState();
    _scanCtrl = MobileScannerController(
      detectionSpeed: DetectionSpeed.noDuplicates,
      returnImage: false,
      formats: [BarcodeFormat.qrCode],
    );
    _lineCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1800),
    )..repeat(reverse: true);
    _linePos = Tween<double>(begin: 0, end: 1).animate(
      CurvedAnimation(parent: _lineCtrl, curve: Curves.easeInOut),
    );
  }

  @override
  void dispose() {
    _scanCtrl.dispose();
    _lineCtrl.dispose();
    super.dispose();
  }

  Future<void> _onDetect(BarcodeCapture capture) async {
    if (_processing || _phase != _ScanPhase.scanning) return;
    final raw = capture.barcodes.firstOrNull?.rawValue;
    if (raw == null || raw.isEmpty) return;

    setState(() {
      _processing = true;
      _phase = _ScanPhase.processing;
      _message = 'Processing key…';
    });
    await _scanCtrl.stop();

    final result = await _keyService.importKeyFromQr(raw);

    switch (result) {
      case KeyExchangeSuccess():
        _update(_ScanPhase.success, '✓ Key provisioned successfully');
        await Future<void>.delayed(const Duration(milliseconds: 1500));
        if (mounted) Navigator.of(context).pop(true);
      case KeyExchangeInvalidBase64(:final reason):
        _update(_ScanPhase.failure, 'Invalid QR format: $reason');
      case KeyExchangeInvalidLength(:final actualBytes):
        _update(_ScanPhase.failure, 'Key must be 32 bytes — got $actualBytes');
      case KeyExchangeWeakKey(:final reason):
        _update(_ScanPhase.failure, 'Weak key: $reason');
      case KeyExchangeStorageError(:final reason):
        _update(_ScanPhase.failure, 'Storage error: $reason');
    }
  }

  void _update(_ScanPhase phase, String msg) {
    if (!mounted) return;
    setState(() { _phase = phase; _message = msg; _processing = false; });
  }

  Future<void> _retry() async {
    setState(() { _phase = _ScanPhase.scanning; _message = 'Align the QR code within the frame'; });
    await _scanCtrl.start();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.close, color: Colors.white),
          onPressed: () => Navigator.of(context).pop(false),
        ),
        title: const Text('Scan Key QR Code',
            style: TextStyle(color: Colors.white, fontWeight: FontWeight.w600)),
        centerTitle: true,
        actions: [
          ValueListenableBuilder(
            valueListenable: _scanCtrl,
            builder: (_, v, __) => IconButton(
              icon: Icon(
                v.torchState == TorchState.on ? Icons.flash_on : Icons.flash_off,
                color: Colors.white,
              ),
              onPressed: _scanCtrl.toggleTorch,
            ),
          ),
        ],
      ),
      body: Stack(fit: StackFit.expand, children: [
        MobileScanner(controller: _scanCtrl, onDetect: _onDetect),
        AnimatedBuilder(
          animation: _linePos,
          builder: (_, __) => CustomPaint(
            painter: _OverlayPainter(
              phase: _phase,
              lineProgress: _linePos.value,
            ),
            child: const SizedBox.expand(),
          ),
        ),
        Positioned(
          left: 24, right: 24,
          bottom: 48 + MediaQuery.of(context).padding.bottom,
          child: _StatusCard(phase: _phase, message: _message,
              onRetry: _phase == _ScanPhase.failure ? _retry : null),
        ),
      ]),
    );
  }
}

class _OverlayPainter extends CustomPainter {
  final _ScanPhase phase;
  final double lineProgress;
  static const _frameSize = 260.0;
  static const _cornerLen = 28.0;

  _OverlayPainter({required this.phase, required this.lineProgress});

  Color get _accent => switch (phase) {
    _ScanPhase.success => const Color(0xFF00E676),
    _ScanPhase.failure => const Color(0xFFFF5252),
    _ => const Color(0xFF64FFDA),
  };

  @override
  void paint(Canvas canvas, Size size) {
    final cx = size.width / 2;
    final cy = size.height / 2.15;
    final frame = Rect.fromCenter(center: Offset(cx, cy), width: _frameSize, height: _frameSize);

    // Scrim
    final path = Path()
      ..addRect(Rect.fromLTWH(0, 0, size.width, size.height))
      ..addRRect(RRect.fromRectAndRadius(frame, const Radius.circular(12)))
      ..fillType = PathFillType.evenOdd;
    canvas.drawPath(path, Paint()..color = Colors.black.withAlpha(150));

    // Corners
    final p = Paint()
      ..color = _accent
      ..strokeWidth = 3.5
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;
    for (final corner in [frame.topLeft, frame.topRight, frame.bottomLeft, frame.bottomRight]) {
      final xSign = (corner.dx == frame.left) ? 1.0 : -1.0;
      final ySign = (corner.dy == frame.top) ? 1.0 : -1.0;
      canvas.drawLine(corner, corner + Offset(_cornerLen * xSign, 0), p);
      canvas.drawLine(corner, corner + Offset(0, _cornerLen * ySign), p);
    }

    // Scan line
    if (phase == _ScanPhase.scanning) {
      final ly = frame.top + frame.height * lineProgress;
      canvas.drawLine(
        Offset(frame.left + 8, ly), Offset(frame.right - 8, ly),
        Paint()
          ..shader = LinearGradient(colors: [
            _accent.withAlpha(0), _accent.withAlpha(200), _accent.withAlpha(0),
          ]).createShader(Rect.fromLTWH(frame.left, ly, frame.width, 2))
          ..strokeWidth = 2,
      );
    }
  }

  @override
  bool shouldRepaint(_OverlayPainter old) =>
      old.lineProgress != lineProgress || old.phase != phase;
}

class _StatusCard extends StatelessWidget {
  final _ScanPhase phase;
  final String message;
  final VoidCallback? onRetry;
  const _StatusCard({required this.phase, required this.message, this.onRetry});

  @override
  Widget build(BuildContext context) {
    final accent = switch (phase) {
      _ScanPhase.success => const Color(0xFF00E676),
      _ScanPhase.failure => const Color(0xFFFF5252),
      _ScanPhase.processing => const Color(0xFFFFD740),
      _ScanPhase.scanning => const Color(0xFF64FFDA),
    };
    final icon = switch (phase) {
      _ScanPhase.success => Icons.check_circle_outline,
      _ScanPhase.failure => Icons.error_outline,
      _ScanPhase.processing => Icons.hourglass_empty,
      _ScanPhase.scanning => Icons.qr_code_scanner,
    };
    return Container(
      decoration: BoxDecoration(
        color: Colors.white.withAlpha(18),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: accent.withAlpha(90)),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Row(children: [
          Icon(icon, color: accent, size: 22),
          const SizedBox(width: 12),
          Expanded(child: Text(message,
              style: TextStyle(color: Colors.white.withAlpha(230), fontSize: 14, height: 1.4))),
        ]),
        if (onRetry != null) ...[
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              onPressed: onRetry,
              icon: const Icon(Icons.refresh, size: 16),
              label: const Text('Scan Again'),
              style: OutlinedButton.styleFrom(
                foregroundColor: accent,
                side: BorderSide(color: accent.withAlpha(150)),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
              ),
            ),
          ),
        ],
      ]),
    );
  }
}
