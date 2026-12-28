import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import '../models/pairing_qr_payload.dart';
import '../widgets/nitro_mobile_artwork.dart';

class QrScanResult {
  const QrScanResult({
    this.rawPayload,
    this.openManualEntry = false,
  });

  final String? rawPayload;
  final bool openManualEntry;
}

class QrScannerScreen extends StatefulWidget {
  const QrScannerScreen({super.key});

  @override
  State<QrScannerScreen> createState() => _QrScannerScreenState();
}

class _QrScannerScreenState extends State<QrScannerScreen> {
  final MobileScannerController _controller = MobileScannerController(
    formats: const [BarcodeFormat.qrCode],
    detectionSpeed: DetectionSpeed.normal,
  );

  bool _handled = false;
  String? _invalidNotice;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _onBarcodeDetect(BarcodeCapture capture) {
    if (_handled || !mounted) return;

    for (final barcode in capture.barcodes) {
      final raw = barcode.rawValue?.trim();
      if (raw == null || raw.isEmpty) continue;

      final parsed = PairingQrPayload.tryParse(raw);
      if (parsed != null) {
        _handled = true;
        _controller.stop();
        Navigator.of(context).pop(QrScanResult(rawPayload: raw));
        return;
      }
    }

    if (_invalidNotice == null) {
      setState(() {
        _invalidNotice =
            'Not a NitroQ QR code. Point at the Standard Printer QR or Secure File Access QR on your PC.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        backgroundColor: Colors.black.withValues(alpha: 0.45),
        foregroundColor: Colors.white,
        elevation: 0,
        title: const Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            MobileAnimated3dQrIcon(size: 24),
            SizedBox(width: 9),
            Flexible(
              child: Text(
                'Scan Host QR Code',
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontWeight: FontWeight.w800, fontSize: 17.5),
              ),
            ),
          ],
        ),
        actions: [
          ValueListenableBuilder<MobileScannerState>(
            valueListenable: _controller,
            builder: (context, state, _) {
              final torchOn = state.torchState == TorchState.on;
              final available = state.torchState != TorchState.unavailable;
              return Padding(
                padding: const EdgeInsets.only(right: 6),
                child: Tooltip(
                  message: torchOn ? 'Turn off flash' : 'Turn on flash',
                  child: InkWell(
                    borderRadius: BorderRadius.circular(999),
                    onTap: available ? _controller.toggleTorch : null,
                    child: Container(
                      width: 38,
                      height: 38,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: Colors.white.withValues(alpha: 0.14),
                        border: Border.all(
                          color: Colors.white.withValues(alpha: 0.22),
                        ),
                      ),
                      child: Icon(
                        torchOn ? Icons.flash_on_rounded : Icons.flash_off_rounded,
                        size: 19,
                        color: torchOn ? const Color(0xFFFACC15) : Colors.white,
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: Tooltip(
              message: 'Switch camera',
              child: InkWell(
                borderRadius: BorderRadius.circular(999),
                onTap: _controller.switchCamera,
                child: Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: Colors.white.withValues(alpha: 0.14),
                    border: Border.all(
                      color: Colors.white.withValues(alpha: 0.22),
                    ),
                  ),
                  child: const Icon(
                    Icons.cameraswitch_rounded,
                    size: 19,
                    color: Colors.white,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
      body: LayoutBuilder(
        builder: (context, constraints) {
          final minSide = constraints.biggest.shortestSide;
          final windowSize = (minSide * 0.68).clamp(210.0, 300.0);
          final scanWindow = Rect.fromCenter(
            center: constraints.biggest.center(const Offset(0, -24)),
            width: windowSize,
            height: windowSize,
          );

          return Stack(
            fit: StackFit.expand,
            children: [
              MobileScanner(
                controller: _controller,
                scanWindow: scanWindow,
                onDetect: _onBarcodeDetect,
                errorBuilder: (context, error) => Container(
                  color: const Color(0xFF0B0F19),
                  padding: const EdgeInsets.all(28),
                  child: Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const MobileHostClayIcon(
                          kind: MobileHostIconKind.qrScan,
                          size: 74,
                        ),
                        const SizedBox(height: 16),
                        const Text(
                          'Camera Unavailable',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 18,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          error.errorDetails?.message ??
                              'Grant Camera permission in Android Settings to scan QR codes, or enter the 8-digit PIN manually.',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: Colors.white.withValues(alpha: 0.78),
                            fontSize: 13,
                            height: 1.4,
                          ),
                        ),
                        const SizedBox(height: 20),
                        FilledButton.icon(
                          onPressed: () => Navigator.of(context).pop(
                            const QrScanResult(openManualEntry: true),
                          ),
                          icon: const Icon(Icons.pin_outlined),
                          label: const Text('Enter PIN / Link Manually'),
                        ),
                      ],
                    ),
                  ),
                ),
                overlayBuilder: (context, _) => CustomPaint(
                  size: constraints.biggest,
                  painter: _QrFramePainter(scanWindow: scanWindow),
                ),
              ),
              Positioned(
                left: 20,
                right: 20,
                bottom: 28,
                child: SafeArea(
                  top: false,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (_invalidNotice != null) ...[
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 10,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xFFFEF3C7),
                            borderRadius: BorderRadius.circular(14),
                          ),
                          child: Row(
                            children: [
                              const Icon(
                                Icons.warning_amber_rounded,
                                size: 18,
                                color: Color(0xFFB45309),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  _invalidNotice!,
                                  style: const TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                    color: Color(0xFF92400E),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 10),
                      ],
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.72),
                          borderRadius: BorderRadius.circular(18),
                          border: Border.all(
                            color: Colors.white.withValues(alpha: 0.14),
                          ),
                        ),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              'Point your camera at the QR code under "Device Pairing" on NitroQ Desktop Host to connect instantly.',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                color: Colors.white.withValues(alpha: 0.9),
                                fontSize: 12.5,
                                height: 1.35,
                              ),
                            ),
                            const SizedBox(height: 12),
                            SizedBox(
                              width: double.infinity,
                              child: OutlinedButton.icon(
                                onPressed: () => Navigator.of(context).pop(
                                  const QrScanResult(openManualEntry: true),
                                ),
                                style: OutlinedButton.styleFrom(
                                  foregroundColor: Colors.white,
                                  side: BorderSide(
                                    color: Colors.white.withValues(alpha: 0.35),
                                  ),
                                  minimumSize: const Size(0, 44),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                ),
                                icon: const Icon(Icons.keyboard_rounded, size: 18),
                                label: const Text(
                                  'Enter PIN / Link Manually',
                                  style: TextStyle(fontWeight: FontWeight.w700),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _QrFramePainter extends CustomPainter {
  const _QrFramePainter({required this.scanWindow});

  final Rect scanWindow;

  @override
  void paint(Canvas canvas, Size size) {
    final overlayPath = Path()
      ..addRect(Offset.zero & size)
      ..addRRect(
        RRect.fromRectAndRadius(scanWindow, const Radius.circular(20)),
      )
      ..fillType = PathFillType.evenOdd;

    canvas.drawPath(
      overlayPath,
      Paint()..color = Colors.black.withValues(alpha: 0.55),
    );

    final borderPaint = Paint()
      ..color = const Color(0xFF3886FB)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 4
      ..strokeCap = StrokeCap.round;

    const cornerLen = 28.0;
    final l = scanWindow.left;
    final t = scanWindow.top;
    final r = scanWindow.right;
    final b = scanWindow.bottom;

    // Top-left corner
    canvas.drawPath(
      Path()
        ..moveTo(l, t + cornerLen)
        ..lineTo(l, t + 10)
        ..quadraticBezierTo(l, t, l + 10, t)
        ..lineTo(l + cornerLen, t),
      borderPaint,
    );
    // Top-right corner
    canvas.drawPath(
      Path()
        ..moveTo(r - cornerLen, t)
        ..lineTo(r - 10, t)
        ..quadraticBezierTo(r, t, r, t + 10)
        ..lineTo(r, t + cornerLen),
      borderPaint,
    );
    // Bottom-left corner
    canvas.drawPath(
      Path()
        ..moveTo(l, b - cornerLen)
        ..lineTo(l, b - 10)
        ..quadraticBezierTo(l, b, l + 10, b)
        ..lineTo(l + cornerLen, b),
      borderPaint,
    );
    // Bottom-right corner
    canvas.drawPath(
      Path()
        ..moveTo(r - cornerLen, b)
        ..lineTo(r - 10, b)
        ..quadraticBezierTo(r, b, r, b - 10)
        ..lineTo(r, b - cornerLen),
      borderPaint,
    );
  }

  @override
  bool shouldRepaint(covariant _QrFramePainter oldDelegate) =>
      oldDelegate.scanWindow != scanWindow;
}
