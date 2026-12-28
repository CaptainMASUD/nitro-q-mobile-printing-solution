import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../theme/app_theme.dart';
import 'app_transitions.dart';

/// Quick tool tile variants shown on the NitroQ mobile home dashboard.
enum MobileQuickToolKind { files, photos, pcFolders, scanQr }

/// Standalone DPI-independent 3D clay icon for Quick Tool categories
/// (Files, Photos, PC folders, Scan QR), reusable inside sheets and cards.
class MobileQuickToolIcon extends StatelessWidget {
  const MobileQuickToolIcon({
    super.key,
    required this.kind,
    this.size = 38,
    this.animate = true,
  });

  final MobileQuickToolKind kind;
  final double size;
  final bool animate;

  @override
  Widget build(BuildContext context) {
    if (kind == MobileQuickToolKind.scanQr) {
      return MobileAnimated3dQrIcon(size: size, animate: animate);
    }
    return RepaintBoundary(
      child: SizedBox(
        width: size,
        height: size,
        child: CustomPaint(
          painter: _QuickToolClayIconPainter(kind: kind),
        ),
      ),
    );
  }
}

/// Crisp frosted white pill container so multi-color 3D clay icons keep
/// high contrast inside dark cobalt or indigo primary action buttons.
class MobileButtonClayBadge extends StatelessWidget {
  const MobileButtonClayBadge({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(2.5),
    this.borderRadius = 7,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final double borderRadius;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: padding,
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.94),
        borderRadius: BorderRadius.circular(borderRadius),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.14),
            blurRadius: 4,
            offset: const Offset(0, 1),
          ),
        ],
      ),
      child: child,
    );
  }
}

/// Studio-rendered 3D wireless printer illustration matching the NitroQ
/// white, cobalt-blue & deep-indigo brand palette.
class MobileHeroPrinterArtwork extends StatelessWidget {
  const MobileHeroPrinterArtwork({super.key, this.size = 136});

  final double size;

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: SizedBox(
        width: size,
        height: size,
        child: Image.asset(
          'assets/illustrations/mobile_hero_printer.png',
          width: size,
          height: size,
          fit: BoxFit.contain,
          filterQuality: FilterQuality.high,
          errorBuilder: (_, __, ___) => CustomPaint(
            painter: _FallbackHeroPrinterPainter(),
          ),
        ),
      ),
    );
  }
}

/// Studio-rendered 3D blue desktop printer illustration for calm empty states.
class MobileEmptyPrinterArtwork extends StatelessWidget {
  const MobileEmptyPrinterArtwork({super.key, this.size = 104});

  final double size;

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: SizedBox(
        width: size,
        height: size,
        child: Image.asset(
          'assets/illustrations/mobile_empty_printer.png',
          width: size,
          height: size,
          fit: BoxFit.contain,
          filterQuality: FilterQuality.high,
          errorBuilder: (_, __, ___) => CustomPaint(
            painter: _FallbackHeroPrinterPainter(),
          ),
        ),
      ),
    );
  }
}

class _FallbackHeroPrinterPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 100.0, size.height / 100.0);
    final body = RRect.fromRectAndRadius(
      const Rect.fromLTWH(16, 36, 68, 34),
      const Radius.circular(12),
    );
    canvas.drawRRect(
      body,
      Paint()
        ..shader = const LinearGradient(
          colors: [Color(0xFFFFFFFF), Color(0xFFD6E4FF)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ).createShader(body.outerRect),
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(30, 56, 40, 26),
        const Radius.circular(6),
      ),
      Paint()..color = Colors.white,
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

/// Desktop-style soft-neumorphic raised tile containing crisp 3D glossy clay icons
/// using the NitroQ Indigo + Blue palette (no purple).
class MobileQuickToolTile extends StatelessWidget {
  const MobileQuickToolTile({
    super.key,
    required this.kind,
    required this.label,
    required this.onTap,
    this.badgeDot = false,
  });

  final MobileQuickToolKind kind;
  final String label;
  final VoidCallback onTap;
  final bool badgeDot;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final colors = Theme.of(context).colorScheme;

    return TappableScale(
      scale: 0.94,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(22),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 2),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Stack(
                clipBehavior: Clip.none,
                children: [
                  Container(
                    width: 64,
                    height: 64,
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: isDark
                            ? const [Color(0xFF212B49), Color(0xFF19223B)]
                            : const [Color(0xFFF7F9FF), Color(0xFFEEF2FB)],
                      ),
                      borderRadius: BorderRadius.circular(21),
                      border: Border.all(
                        color: AppColors.cardBorder(isDark),
                        width: 0.9,
                      ),
                      boxShadow: AppColors.subtleShadows(isDark),
                    ),
                    child: Center(
                      child: kind == MobileQuickToolKind.scanQr
                          ? const MobileAnimated3dQrIcon(size: 42)
                          : SizedBox(
                              width: 40,
                              height: 40,
                              child: CustomPaint(
                                painter: _QuickToolClayIconPainter(kind: kind),
                              ),
                            ),
                    ),
                  ),
                  if (badgeDot)
                    Positioned(
                      top: -2,
                      right: -2,
                      child: Container(
                        width: 11,
                        height: 11,
                        decoration: BoxDecoration(
                          color: AppColors.success,
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: isDark
                                ? AppColors.darkScaffold
                                : AppColors.lightScaffold,
                            width: 2,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 8),
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  label,
                  maxLines: 1,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: colors.onSurface,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _QuickToolClayIconPainter extends CustomPainter {
  const _QuickToolClayIconPainter({required this.kind});

  final MobileQuickToolKind kind;

  Paint _grad(Rect rect, Color c1, Color c2) => Paint()
    ..shader = LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: [c1, c2],
    ).createShader(rect);

  void _drawClayBox(
    Canvas canvas,
    RRect rrect,
    Color c1,
    Color c2, {
    Color? shadowColor,
  }) {
    final bounds = rrect.outerRect;
    canvas.drawRRect(
      rrect.shift(const Offset(0, 2.4)),
      Paint()
        ..color = (shadowColor ?? c2).withValues(alpha: 0.28)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3.0),
    );
    canvas.drawRRect(rrect, _grad(bounds, c1, c2));

    // Upper-left 3D specular highlight matching Desktop nitro_3d_icons
    final glossRect = Rect.fromLTWH(
      bounds.left + 2.2,
      bounds.top + 1.6,
      (bounds.width - 4.4).clamp(4, bounds.width),
      (bounds.height * 0.28).clamp(3, 7),
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(glossRect, Radius.circular(rrect.tlRadiusX * 0.7)),
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Colors.white.withValues(alpha: 0.42),
            Colors.white.withValues(alpha: 0.0),
          ],
        ).createShader(glossRect),
    );
  }

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 48.0, size.height / 48.0);

    switch (kind) {
      case MobileQuickToolKind.files:
        _drawClayBox(
          canvas,
          RRect.fromRectAndRadius(
            const Rect.fromLTWH(9, 5, 30, 38),
            const Radius.circular(8.5),
          ),
          const Color(0xFF42CEFF),
          const Color(0xFF006EFF),
        );
        final line = Paint()..color = Colors.white.withValues(alpha: 0.94);
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            const Rect.fromLTWH(15, 16, 18, 3.6),
            const Radius.circular(1.8),
          ),
          line,
        );
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            const Rect.fromLTWH(15, 23, 14, 3.6),
            const Radius.circular(1.8),
          ),
          line,
        );
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            const Rect.fromLTWH(15, 30, 17, 3.6),
            const Radius.circular(1.8),
          ),
          line,
        );
        break;

      case MobileQuickToolKind.photos:
        _drawClayBox(
          canvas,
          RRect.fromRectAndRadius(
            const Rect.fromLTWH(6, 9, 36, 30),
            const Radius.circular(9),
          ),
          const Color(0xFF569BFF),
          const Color(0xFF1D44D8),
        );
        canvas.drawCircle(
          const Offset(33, 17),
          3.4,
          Paint()..color = const Color(0xFFFFD35A),
        );
        final mtn = Path()
          ..moveTo(10, 34)
          ..lineTo(20, 20)
          ..lineTo(27.5, 29)
          ..lineTo(32.5, 24)
          ..lineTo(39, 34)
          ..close();
        canvas.drawPath(mtn, Paint()..color = Colors.white.withValues(alpha: 0.95));
        break;

      case MobileQuickToolKind.pcFolders:
        final back = Path()
          ..moveTo(6, 13)
          ..quadraticBezierTo(6, 8, 11, 8)
          ..lineTo(19, 8)
          ..quadraticBezierTo(21.5, 8, 23, 11)
          ..lineTo(24.5, 13)
          ..lineTo(37, 13)
          ..quadraticBezierTo(42, 13, 42, 18)
          ..lineTo(42, 34)
          ..quadraticBezierTo(42, 39, 37, 39)
          ..lineTo(11, 39)
          ..quadraticBezierTo(6, 39, 6, 34)
          ..close();
        canvas.drawPath(
          back.shift(const Offset(0, 2.4)),
          Paint()
            ..color = const Color(0xFFFF9200).withValues(alpha: 0.28)
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3),
        );
        canvas.drawPath(
          back,
          _grad(
            const Rect.fromLTWH(6, 8, 36, 31),
            const Color(0xFFFFE270),
            const Color(0xFFFFA512),
          ),
        );
        _drawClayBox(
          canvas,
          RRect.fromRectAndRadius(
            const Rect.fromLTWH(6, 16, 36, 23.5),
            const Radius.circular(8),
          ),
          const Color(0xFFFFD34D),
          const Color(0xFFFF9200),
        );
        break;

      case MobileQuickToolKind.scanQr:
        final shadow = Paint()
          ..color = const Color(0xFF009B72).withValues(alpha: 0.25)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3.8
          ..strokeCap = StrokeCap.round
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2.2);
        final framePaint = Paint()
          ..shader = const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xFF49F4D1), Color(0xFF00B99C)],
          ).createShader(const Rect.fromLTWH(6, 6, 36, 36))
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3.8
          ..strokeCap = StrokeCap.round;
        final corners = [
          Path()..moveTo(6, 16)..lineTo(6, 9)..quadraticBezierTo(6, 6, 9, 6)..lineTo(16, 6),
          Path()..moveTo(32, 6)..lineTo(39, 6)..quadraticBezierTo(42, 6, 42, 9)..lineTo(42, 16),
          Path()..moveTo(6, 32)..lineTo(6, 39)..quadraticBezierTo(6, 42, 9, 42)..lineTo(16, 42),
          Path()..moveTo(32, 42)..lineTo(39, 42)..quadraticBezierTo(42, 42, 42, 39)..lineTo(42, 32),
        ];
        for (final c in corners) {
          canvas.drawPath(c.shift(const Offset(0, 1.5)), shadow);
          canvas.drawPath(c, framePaint);
        }
        final qrFill = Paint()..color = const Color(0xFF0B8A75);
        canvas.drawRRect(
          RRect.fromRectAndRadius(const Rect.fromLTWH(13, 13, 8, 8), const Radius.circular(2.2)),
          qrFill,
        );
        canvas.drawRRect(
          RRect.fromRectAndRadius(const Rect.fromLTWH(27, 13, 8, 8), const Radius.circular(2.2)),
          qrFill,
        );
        canvas.drawRRect(
          RRect.fromRectAndRadius(const Rect.fromLTWH(13, 27, 8, 8), const Radius.circular(2.2)),
          qrFill,
        );
        canvas.drawRRect(
          RRect.fromRectAndRadius(const Rect.fromLTWH(27, 27, 4, 4), const Radius.circular(1)),
          qrFill,
        );
        canvas.drawRRect(
          RRect.fromRectAndRadius(const Rect.fromLTWH(31, 31, 4, 4), const Radius.circular(1)),
          qrFill,
        );
        canvas.drawLine(
          const Offset(8, 24),
          const Offset(40, 24),
          Paint()
            ..color = const Color(0xFF38D5FF).withValues(alpha: 0.72)
            ..strokeWidth = 4.5
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2.5),
        );
        canvas.drawLine(
          const Offset(8, 24),
          const Offset(40, 24),
          Paint()
            ..color = const Color(0xFF74ECFF)
            ..strokeWidth = 2.2
            ..strokeCap = StrokeCap.round,
        );
        break;
    }

    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _QuickToolClayIconPainter oldDelegate) =>
      oldDelegate.kind != kind;
}

/// Crisp 3D document type badge (`PDF`, `DOCX`, `XLSX`, `IMG`, `TXT`) matching
/// the NitroQ Desktop 3D icon shading.
class MobileDocTypeBadge extends StatelessWidget {
  const MobileDocTypeBadge({
    super.key,
    required this.fileName,
    this.size = 48,
  });

  final String fileName;
  final double size;

  @override
  Widget build(BuildContext context) {
    final ext = _extractExtension(fileName);
    final _BadgeStyle style = _styleFor(ext);

    return SizedBox(
      width: size,
      height: size,
      child: Stack(
        clipBehavior: Clip.none,
        alignment: Alignment.center,
        children: [
          Positioned.fill(
            child: CustomPaint(
              painter: _DocSheetPainter(accent: style.color, ext: ext),
            ),
          ),
          Positioned(
            bottom: 2,
            left: 1,
            right: 1,
            child: Container(
              height: size * 0.34,
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [style.lightColor, style.color],
                ),
                borderRadius: BorderRadius.circular(6),
                boxShadow: [
                  BoxShadow(
                    color: style.color.withValues(alpha: 0.30),
                    blurRadius: 5,
                    offset: const Offset(0, 2),
                  ),
                ],
              ),
              alignment: Alignment.center,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: Text(
                    style.label,
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: size * 0.21,
                      fontWeight: FontWeight.w900,
                      letterSpacing: 0.3,
                      height: 1.0,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  static String _extractExtension(String name) {
    final dot = name.lastIndexOf('.');
    if (dot < 0 || dot >= name.length - 1) return '';
    return name.substring(dot + 1).trim().toLowerCase();
  }

  static _BadgeStyle _styleFor(String ext) {
    switch (ext) {
      case 'pdf':
        return const _BadgeStyle(
          label: 'PDF',
          color: Color(0xFFDC2626),
          lightColor: Color(0xFFF24E4E),
        );
      case 'doc':
      case 'docx':
      case 'rtf':
        return _BadgeStyle(
          label: ext.toUpperCase(),
          color: const Color(0xFF155EEF),
          lightColor: const Color(0xFF3E95FF),
        );
      case 'xls':
      case 'xlsx':
      case 'csv':
        return _BadgeStyle(
          label: ext.toUpperCase(),
          color: const Color(0xFF0E9F57),
          lightColor: const Color(0xFF28C775),
        );
      case 'ppt':
      case 'pptx':
        return const _BadgeStyle(
          label: 'PPTX',
          color: Color(0xFFEA580C),
          lightColor: Color(0xFFFB7B34),
        );
      case 'png':
      case 'jpg':
      case 'jpeg':
      case 'webp':
      case 'gif':
      case 'bmp':
        return const _BadgeStyle(
          label: 'IMG',
          color: Color(0xFF1E4EEB),
          lightColor: Color(0xFF4B9EFF),
        );
      default:
        return _BadgeStyle(
          label: ext.isEmpty ? 'FILE' : ext.toUpperCase(),
          color: const Color(0xFF475569),
          lightColor: const Color(0xFF64748B),
        );
    }
  }
}

class _BadgeStyle {
  const _BadgeStyle({
    required this.label,
    required this.color,
    required this.lightColor,
  });

  final String label;
  final Color color;
  final Color lightColor;
}

class _DocSheetPainter extends CustomPainter {
  const _DocSheetPainter({required this.accent, required this.ext});

  final Color accent;
  final String ext;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 48.0, size.height / 48.0);

    final sheetPath = Path()
      ..moveTo(9, 8)
      ..quadraticBezierTo(9, 3, 14, 3)
      ..lineTo(31, 3)
      ..lineTo(41, 13)
      ..lineTo(41, 41)
      ..quadraticBezierTo(41, 45, 37, 45)
      ..lineTo(14, 45)
      ..quadraticBezierTo(9, 45, 9, 40)
      ..close();

    canvas.drawPath(
      sheetPath.shift(const Offset(1.5, 2.5)),
      Paint()
        ..color = const Color(0xFF6B7AA8).withValues(alpha: 0.22)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3),
    );
    canvas.drawPath(
      sheetPath,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Colors.white, Color(0xFFE7EEFB)],
        ).createShader(const Rect.fromLTWH(9, 3, 32, 42)),
    );

    final corner = Path()
      ..moveTo(31, 3)
      ..lineTo(31, 10)
      ..quadraticBezierTo(31, 13, 34, 13)
      ..lineTo(41, 13)
      ..close();
    canvas.drawPath(corner, Paint()..color = const Color(0xFFD0DCF4));

    if (ext == 'pdf') {
      final loopPaint = Paint()
        ..color = accent.withValues(alpha: 0.85)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.1
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round;
      final path = Path()
        ..moveTo(25, 10)
        ..cubicTo(22, 16, 20, 21, 18, 25)
        ..lineTo(32, 21)
        ..cubicTo(27, 21, 24, 15, 25, 10);
      canvas.drawPath(path, loopPaint);
    } else if (ext == 'xls' || ext == 'xlsx' || ext == 'csv') {
      final gridPaint = Paint()
        ..color = accent.withValues(alpha: 0.65)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4;
      canvas.drawRect(const Rect.fromLTWH(16, 11, 18, 13), gridPaint);
      canvas.drawLine(const Offset(16, 15.5), const Offset(34, 15.5), gridPaint);
      canvas.drawLine(const Offset(16, 20), const Offset(34, 20), gridPaint);
      canvas.drawLine(const Offset(24, 11), const Offset(24, 24), gridPaint);
    } else {
      final bar = Paint()..color = accent.withValues(alpha: 0.72);
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          const Rect.fromLTWH(16, 11, 16, 2.8),
          const Radius.circular(1.4),
        ),
        bar,
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          const Rect.fromLTWH(16, 16.5, 12, 2.8),
          const Radius.circular(1.4),
        ),
        bar,
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          const Rect.fromLTWH(16, 22, 15, 2.8),
          const Radius.circular(1.4),
        ),
        bar,
      );
    }

    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _DocSheetPainter oldDelegate) =>
      oldDelegate.accent != accent || oldDelegate.ext != ext;
}

/// Custom 3D clay icon variants used across the NitroQ mobile Printers & Devices page,
/// matching the Desktop PC Dashboard 3D visual language and NitroQ Indigo+Blue palette.
enum MobilePrinterIconKind {
  windowsPc,
  hosts,
  wifiPrinter,
  radarScan,
  printerDeviceIpp,
  printerDeviceWindows,
}

/// DPI-independent custom-painted 3D clay icon for mobile printer management.
class MobilePrinterClayIcon extends StatelessWidget {
  const MobilePrinterClayIcon({
    super.key,
    required this.kind,
    this.size = 42,
    this.online = true,
  });

  final MobilePrinterIconKind kind;
  final double size;
  final bool online;

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: SizedBox(
        width: size,
        height: size,
        child: CustomPaint(
          painter: _PrinterClayIconPainter(kind: kind, online: online),
        ),
      ),
    );
  }
}

class _PrinterClayIconPainter extends CustomPainter {
  const _PrinterClayIconPainter({
    required this.kind,
    required this.online,
  });

  final MobilePrinterIconKind kind;
  final bool online;

  Paint _grad(Rect rect, Color c1, Color c2) => Paint()
    ..shader = LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: [c1, c2],
    ).createShader(rect);

  void _drawClayBox(
    Canvas canvas,
    RRect rrect,
    Color c1,
    Color c2, {
    Color? shadowColor,
  }) {
    final bounds = rrect.outerRect;
    canvas.drawRRect(
      rrect.shift(const Offset(0, 2.2)),
      Paint()
        ..color = (shadowColor ?? c2).withValues(alpha: 0.28)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2.8),
    );
    canvas.drawRRect(rrect, _grad(bounds, c1, c2));

    final glossRect = Rect.fromLTWH(
      bounds.left + 2.0,
      bounds.top + 1.5,
      (bounds.width - 4.0).clamp(4.0, bounds.width),
      (bounds.height * 0.28).clamp(2.5, 6.5),
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        glossRect,
        Radius.circular(rrect.tlRadiusX * 0.65),
      ),
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Colors.white.withValues(alpha: 0.42),
            Colors.white.withValues(alpha: 0.0),
          ],
        ).createShader(glossRect),
    );
  }

  void _drawWifiWaves(Canvas canvas, Offset center, Color color, double maxR) {
    for (var i = 0; i < 2; i++) {
      final r = maxR * (0.58 + i * 0.36);
      final paint = Paint()
        ..color = color.withValues(alpha: i == 0 ? 0.95 : 0.72)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.4
        ..strokeCap = StrokeCap.round;
      canvas.drawArc(
        Rect.fromCircle(center: center, radius: r),
        -2.38,
        1.62,
        false,
        paint,
      );
    }
  }

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 48.0, size.height / 48.0);

    switch (kind) {
      case MobilePrinterIconKind.windowsPc:
        // Stand neck & base
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            const Rect.fromLTWH(20, 35, 8, 5),
            const Radius.circular(2),
          ),
          Paint()..color = const Color(0xFF0A4AB2),
        );
        _drawClayBox(
          canvas,
          RRect.fromRectAndRadius(
            const Rect.fromLTWH(14, 39, 20, 4.2),
            const Radius.circular(2.1),
          ),
          const Color(0xFF4FB3FF),
          const Color(0xFF006BD6),
        );
        // 3D Rounded Monitor
        _drawClayBox(
          canvas,
          RRect.fromRectAndRadius(
            const Rect.fromLTWH(5, 8, 38, 28),
            const Radius.circular(8),
          ),
          const Color(0xFF3FA8FF),
          const Color(0xFF005ED9),
        );
        // Subtle 4-pane window mark inside screen
        final pane = Paint()..color = Colors.white.withValues(alpha: 0.92);
        for (final r in const [
          Rect.fromLTWH(16.5, 14.5, 6.5, 6.0),
          Rect.fromLTWH(25.0, 14.5, 6.5, 6.0),
          Rect.fromLTWH(16.5, 22.5, 6.5, 6.0),
          Rect.fromLTWH(25.0, 22.5, 6.5, 6.0),
        ]) {
          canvas.drawRRect(
            RRect.fromRectAndRadius(r, const Radius.circular(1.5)),
            pane,
          );
        }
        break;

      case MobilePrinterIconKind.hosts:
        // Top server node
        _drawClayBox(
          canvas,
          RRect.fromRectAndRadius(
            const Rect.fromLTWH(7, 8, 34, 14.5),
            const Radius.circular(6.5),
          ),
          const Color(0xFF4C7BFF),
          const Color(0xFF1A3BB0),
        );
        // Bottom server node
        _drawClayBox(
          canvas,
          RRect.fromRectAndRadius(
            const Rect.fromLTWH(7, 25.5, 34, 14.5),
            const Radius.circular(6.5),
          ),
          const Color(0xFF3969F6),
          const Color(0xFF132D8E),
        );
        // Front status LEDs & bars
        final slotPaint = Paint()..color = Colors.white.withValues(alpha: 0.85);
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            const Rect.fromLTWH(13, 13.5, 14, 3.2),
            const Radius.circular(1.6),
          ),
          slotPaint,
        );
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            const Rect.fromLTWH(13, 31, 14, 3.2),
            const Radius.circular(1.6),
          ),
          slotPaint,
        );
        canvas.drawCircle(
          const Offset(34, 15.2),
          2.6,
          Paint()..color = const Color(0xFF28F0A5),
        );
        canvas.drawCircle(
          const Offset(34, 32.7),
          2.6,
          Paint()..color = const Color(0xFF56D2FF),
        );
        break;

      case MobilePrinterIconKind.wifiPrinter:
        // Top paper sheet
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            const Rect.fromLTWH(14, 12, 20, 12),
            const Radius.circular(3.5),
          ),
          _grad(
            const Rect.fromLTWH(14, 12, 20, 12),
            Colors.white,
            const Color(0xFFD6E4FF),
          ),
        );
        _drawWifiWaves(canvas, const Offset(24, 11.5), const Color(0xFF0078FF), 8.5);
        // Rounded 3D printer chassis
        _drawClayBox(
          canvas,
          RRect.fromRectAndRadius(
            const Rect.fromLTWH(6, 20, 36, 17.5),
            const Radius.circular(8.0),
          ),
          const Color(0xFF42CEFF),
          const Color(0xFF006BFF),
        );
        // Front output sheet
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            const Rect.fromLTWH(14, 31, 20, 11.5),
            const Radius.circular(3.5),
          ),
          _grad(
            const Rect.fromLTWH(14, 31, 20, 11.5),
            Colors.white,
            const Color(0xFFE3ECFF),
          ),
        );
        canvas.drawCircle(
          const Offset(35.5, 25.5),
          2.2,
          Paint()..color = const Color(0xFF2AF5A8),
        );
        break;

      case MobilePrinterIconKind.radarScan:
        final bgRect = const Rect.fromLTWH(5, 5, 38, 38);
        canvas.drawCircle(
          const Offset(24, 26),
          19,
          Paint()
            ..color = const Color(0xFF0D56DF).withValues(alpha: 0.25)
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3.0),
        );
        canvas.drawCircle(
          const Offset(24, 24),
          19,
          _grad(bgRect, const Color(0xFF38C9FF), const Color(0xFF1745D6)),
        );
        final ringPaint = Paint()
          ..color = Colors.white.withValues(alpha: 0.48)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.6;
        canvas.drawCircle(const Offset(24, 24), 13.0, ringPaint);
        canvas.drawCircle(const Offset(24, 24), 7.5, ringPaint);
        // Sweep wedge highlight
        canvas.drawArc(
          const Rect.fromLTWH(8, 8, 32, 32),
          -1.2,
          0.95,
          true,
          Paint()..color = Colors.white.withValues(alpha: 0.26),
        );
        canvas.drawCircle(
          const Offset(24, 24),
          3.2,
          Paint()..color = Colors.white,
        );
        break;

      case MobilePrinterIconKind.printerDeviceIpp:
      case MobilePrinterIconKind.printerDeviceWindows:
        final isIpp = kind == MobilePrinterIconKind.printerDeviceIpp;
        final c1 = isIpp ? const Color(0xFF3FB8FF) : const Color(0xFF2A7EFF);
        final c2 = isIpp ? const Color(0xFF0064EB) : const Color(0xFF1638A8);
        // Top input sheet
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            const Rect.fromLTWH(14, 7, 20, 12),
            const Radius.circular(3.5),
          ),
          _grad(
            const Rect.fromLTWH(14, 7, 20, 12),
            Colors.white,
            const Color(0xFFD6E4FF),
          ),
        );
        // Main 3D body
        _drawClayBox(
          canvas,
          RRect.fromRectAndRadius(
            const Rect.fromLTWH(6, 16, 36, 20),
            const Radius.circular(8.5),
          ),
          c1,
          c2,
        );
        // Dark paper slot
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            const Rect.fromLTWH(12, 28, 24, 4.5),
            const Radius.circular(2.2),
          ),
          Paint()..color = const Color(0xFF071B5E).withValues(alpha: 0.55),
        );
        // Output page
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            const Rect.fromLTWH(14.5, 29.5, 19, 12.5),
            const Radius.circular(3.5),
          ),
          _grad(
            const Rect.fromLTWH(14.5, 29.5, 19, 12.5),
            Colors.white,
            const Color(0xFFE3ECFF),
          ),
        );
        // Line details on output page
        final lineP = Paint()..color = const Color(0xFF6A94EE).withValues(alpha: 0.55);
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            const Rect.fromLTWH(18, 33.5, 12, 2.0),
            const Radius.circular(1),
          ),
          lineP,
        );
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            const Rect.fromLTWH(18, 37.5, 8.5, 2.0),
            const Radius.circular(1),
          ),
          lineP,
        );
        // Status LED
        canvas.drawCircle(
          const Offset(36.5, 22),
          2.4,
          Paint()
            ..color = online
                ? const Color(0xFF28F0A5)
                : const Color(0xFFFF6B72),
        );
        // Small type badge dot on top-left corner for Wi-Fi vs Windows
        if (isIpp) {
          _drawWifiWaves(
            canvas,
            const Offset(24, 12),
            const Color(0xFF005ED9),
            6.2,
          );
        } else {
          final winPane = Paint()..color = Colors.white.withValues(alpha: 0.9);
          canvas.drawRRect(
            RRect.fromRectAndRadius(
              const Rect.fromLTWH(11.5, 20.5, 3.2, 3.0),
              const Radius.circular(0.8),
            ),
            winPane,
          );
          canvas.drawRRect(
            RRect.fromRectAndRadius(
              const Rect.fromLTWH(15.5, 20.5, 3.2, 3.0),
              const Radius.circular(0.8),
            ),
            winPane,
          );
        }
        break;
    }

    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _PrinterClayIconPainter oldDelegate) =>
      oldDelegate.kind != kind || oldDelegate.online != online;
}

/// Custom 3D illustrative clay icon types used on the mobile Settings screen,
/// matching the Desktop PC Dashboard 3D visual language and NitroQ Indigo+Blue palette.
enum MobileSettingsIconKind {
  themeSunMoon,
  windowsHosts,
  systemPrint,
  autoRetry,
  formatsDoc,
  networkModes,
  privacyShield,
}

/// DPI-independent custom-painted 3D clay icon for mobile Settings & Preferences rows.
class MobileSettingsClayIcon extends StatelessWidget {
  const MobileSettingsClayIcon({
    super.key,
    required this.kind,
    this.size = 34,
    this.isDark = false,
  });

  final MobileSettingsIconKind kind;
  final double size;
  final bool isDark;

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: SizedBox(
        width: size,
        height: size,
        child: CustomPaint(
          painter: _SettingsClayIconPainter(kind: kind, isDark: isDark),
        ),
      ),
    );
  }
}

class _SettingsClayIconPainter extends CustomPainter {
  const _SettingsClayIconPainter({
    required this.kind,
    required this.isDark,
  });

  final MobileSettingsIconKind kind;
  final bool isDark;

  Paint _grad(Rect rect, Color c1, Color c2) => Paint()
    ..shader = LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: [c1, c2],
    ).createShader(rect);

  void _drawClayBox(Canvas canvas, RRect rrect, Color c1, Color c2) {
    final bounds = rrect.outerRect;
    canvas.drawRRect(
      rrect.shift(const Offset(0, 2.0)),
      Paint()
        ..color = c2.withValues(alpha: 0.28)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2.6),
    );
    canvas.drawRRect(rrect, _grad(bounds, c1, c2));

    final gloss = Rect.fromLTWH(
      bounds.left + 2.0,
      bounds.top + 1.5,
      (bounds.width - 4.0).clamp(4.0, bounds.width),
      (bounds.height * 0.28).clamp(2.5, 6.0),
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(gloss, Radius.circular(rrect.tlRadiusX * 0.65)),
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Colors.white.withValues(alpha: 0.42),
            Colors.white.withValues(alpha: 0.0),
          ],
        ).createShader(gloss),
    );
  }

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 48.0, size.height / 48.0);

    switch (kind) {
      case MobileSettingsIconKind.themeSunMoon:
        if (isDark) {
          // 3D Indigo-Cobalt Moon Crescent + twin stars
          canvas.drawCircle(
            const Offset(24, 25),
            15,
            Paint()
              ..color = const Color(0xFF1E4EEB).withValues(alpha: 0.30)
              ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3.0),
          );
          final moon = Path.combine(
            PathOperation.difference,
            Path()..addOval(const Rect.fromLTWH(9, 9, 28, 28)),
            Path()..addOval(const Rect.fromLTWH(20, 6, 24, 24)),
          );
          canvas.drawPath(
            moon,
            _grad(
              const Rect.fromLTWH(9, 9, 28, 28),
              const Color(0xFF77C8FF),
              const Color(0xFF1E4EEB),
            ),
          );
          canvas.drawCircle(
            const Offset(35.5, 14),
            2.3,
            Paint()..color = const Color(0xFFFFD868),
          );
          canvas.drawCircle(
            const Offset(38.5, 22),
            1.6,
            Paint()..color = const Color(0xFF70D6FF),
          );
        } else {
          // 3D Golden Sun matching Desktop light theme icon
          canvas.drawCircle(
            const Offset(24, 25.5),
            10.5,
            Paint()
              ..color = const Color(0xFFFF9D00).withValues(alpha: 0.32)
              ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3.0),
          );
          final rayPaint = Paint()
            ..color = const Color(0xFFFFB224)
            ..strokeWidth = 3.2
            ..strokeCap = StrokeCap.round;
          for (var i = 0; i < 8; i++) {
            final a = (i * math.pi) / 4.0;
            canvas.drawLine(
              Offset(24 + math.cos(a) * 14.5, 24 + math.sin(a) * 14.5),
              Offset(24 + math.cos(a) * 18.0, 24 + math.sin(a) * 18.0),
              rayPaint,
            );
          }
          canvas.drawCircle(
            const Offset(24, 24),
            10.5,
            _grad(
              const Rect.fromLTWH(13.5, 13.5, 21, 21),
              const Color(0xFFFFE570),
              const Color(0xFFFF9200),
            ),
          );
          canvas.drawOval(
            const Rect.fromLTWH(17, 15.5, 8, 4.5),
            Paint()..color = Colors.white.withValues(alpha: 0.48),
          );
        }
        break;

      case MobileSettingsIconKind.windowsHosts:
        _drawClayBox(
          canvas,
          RRect.fromRectAndRadius(
            const Rect.fromLTWH(7, 8, 34, 14.5),
            const Radius.circular(6.5),
          ),
          const Color(0xFF42A8FF),
          const Color(0xFF0064D9),
        );
        _drawClayBox(
          canvas,
          RRect.fromRectAndRadius(
            const Rect.fromLTWH(7, 25.5, 34, 14.5),
            const Radius.circular(6.5),
          ),
          const Color(0xFF3969F6),
          const Color(0xFF1635A6),
        );
        final bar = Paint()..color = Colors.white.withValues(alpha: 0.88);
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            const Rect.fromLTWH(13, 13.5, 14, 3.0),
            const Radius.circular(1.5),
          ),
          bar,
        );
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            const Rect.fromLTWH(13, 31, 14, 3.0),
            const Radius.circular(1.5),
          ),
          bar,
        );
        canvas.drawCircle(
          const Offset(34, 15.2),
          2.5,
          Paint()..color = const Color(0xFF28F0A5),
        );
        canvas.drawCircle(
          const Offset(34, 32.7),
          2.5,
          Paint()..color = const Color(0xFF66DCFF),
        );
        break;

      case MobileSettingsIconKind.systemPrint:
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            const Rect.fromLTWH(14, 7, 20, 13),
            const Radius.circular(3.5),
          ),
          _grad(
            const Rect.fromLTWH(14, 7, 20, 13),
            Colors.white,
            const Color(0xFFD6E4FF),
          ),
        );
        _drawClayBox(
          canvas,
          RRect.fromRectAndRadius(
            const Rect.fromLTWH(6, 17, 36, 18.5),
            const Radius.circular(8.0),
          ),
          const Color(0xFF42CEFF),
          const Color(0xFF006EFF),
        );
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            const Rect.fromLTWH(14, 30, 20, 11.5),
            const Radius.circular(3.5),
          ),
          _grad(
            const Rect.fromLTWH(14, 30, 20, 11.5),
            Colors.white,
            const Color(0xFFE3ECFF),
          ),
        );
        canvas.drawCircle(
          const Offset(35.5, 22.5),
          2.2,
          Paint()..color = const Color(0xFF28F0A5),
        );
        break;

      case MobileSettingsIconKind.autoRetry:
        _drawClayBox(
          canvas,
          RRect.fromRectAndRadius(
            const Rect.fromLTWH(6, 6, 36, 36),
            const Radius.circular(13),
          ),
          const Color(0xFF49F4D1),
          const Color(0xFF00A88A),
        );
        final arcPaint = Paint()
          ..color = Colors.white
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3.2
          ..strokeCap = StrokeCap.round;
        canvas.drawArc(
          const Rect.fromLTWH(14, 14, 20, 20),
          -0.7,
          4.5,
          false,
          arcPaint,
        );
        final arrow = Path()
          ..moveTo(31.5, 13.5)
          ..lineTo(35.5, 19.5)
          ..lineTo(28.5, 20.5)
          ..close();
        canvas.drawPath(arrow, Paint()..color = Colors.white);
        break;

      case MobileSettingsIconKind.formatsDoc:
        // Back tilted sheet
        canvas.save();
        canvas.translate(26, 24);
        canvas.rotate(0.12);
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            const Rect.fromLTWH(-12, -16, 24, 32),
            const Radius.circular(6),
          ),
          _grad(
            const Rect.fromLTWH(-12, -16, 24, 32),
            const Color(0xFF81BFFF),
            const Color(0xFF1D4EEB),
          ),
        );
        canvas.restore();
        // Front glossy sheet
        _drawClayBox(
          canvas,
          RRect.fromRectAndRadius(
            const Rect.fromLTWH(9, 7, 26, 34),
            const Radius.circular(7),
          ),
          const Color(0xFF42CEFF),
          const Color(0xFF006EFF),
        );
        final ln = Paint()..color = Colors.white.withValues(alpha: 0.92);
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            const Rect.fromLTWH(14.5, 16, 15, 3.0),
            const Radius.circular(1.5),
          ),
          ln,
        );
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            const Rect.fromLTWH(14.5, 22.5, 11.5, 3.0),
            const Radius.circular(1.5),
          ),
          ln,
        );
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            const Rect.fromLTWH(14.5, 29, 13.5, 3.0),
            const Radius.circular(1.5),
          ),
          ln,
        );
        break;

      case MobileSettingsIconKind.networkModes:
        _drawClayBox(
          canvas,
          RRect.fromRectAndRadius(
            const Rect.fromLTWH(7, 26, 34, 14),
            const Radius.circular(7),
          ),
          const Color(0xFF468BFF),
          const Color(0xFF143DB8),
        );
        for (var i = 0; i < 2; i++) {
          final r = 8.0 + i * 5.2;
          canvas.drawArc(
            Rect.fromCircle(center: const Offset(24, 24), radius: r),
            -2.42,
            1.70,
            false,
            Paint()
              ..color = const Color(0xFF38C9FF).withValues(alpha: 0.95 - i * 0.25)
              ..style = PaintingStyle.stroke
              ..strokeWidth = 2.8
              ..strokeCap = StrokeCap.round,
          );
        }
        canvas.drawCircle(
          const Offset(24, 23),
          2.6,
          Paint()..color = const Color(0xFF28F0A5),
        );
        canvas.drawCircle(
          const Offset(14.5, 33),
          2.2,
          Paint()..color = const Color(0xFF28F0A5),
        );
        canvas.drawCircle(
          const Offset(21.5, 33),
          2.2,
          Paint()..color = const Color(0xFF70DBFF),
        );
        break;

      case MobileSettingsIconKind.privacyShield:
        final shield = Path()
          ..moveTo(24, 5.5)
          ..lineTo(40, 11.5)
          ..lineTo(40, 23.5)
          ..cubicTo(40, 33.5, 32.5, 40.2, 24, 43.2)
          ..cubicTo(15.5, 40.2, 8, 33.5, 8, 23.5)
          ..lineTo(8, 11.5)
          ..close();
        canvas.drawPath(
          shield.shift(const Offset(0, 2.2)),
          Paint()
            ..color = const Color(0xFF009B72).withValues(alpha: 0.28)
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3.0),
        );
        canvas.drawPath(
          shield,
          _grad(
            const Rect.fromLTWH(8, 5.5, 32, 37.7),
            const Color(0xFF49F4D1),
            const Color(0xFF00A884),
          ),
        );
        final check = Path()
          ..moveTo(16.5, 24.5)
          ..lineTo(22.0, 30.0)
          ..lineTo(32.5, 19.0);
        canvas.drawPath(
          check,
          Paint()
            ..color = Colors.white
            ..style = PaintingStyle.stroke
            ..strokeWidth = 3.5
            ..strokeCap = StrokeCap.round
            ..strokeJoin = StrokeJoin.round,
        );
        break;
    }

    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _SettingsClayIconPainter oldDelegate) =>
      oldDelegate.kind != kind || oldDelegate.isDark != isDark;
}

/// Custom 3D illustrative clay icons for Windows Print Hosts, Pairing,
/// Notifications, and Status Toasts.
enum MobileHostIconKind {
  pcOnline,
  pcOffline,
  pcPending,
  pairingKey,
  qrScan,
  notificationBell,
  toastSuccess,
  toastWarning,
  toastError,
  toastInfo,
  releaseUpdate,
  systemUpdate,
}

/// DPI-independent custom-painted 3D clay icon for hosts, alerts, and toasts.
class MobileHostClayIcon extends StatelessWidget {
  const MobileHostClayIcon({
    super.key,
    required this.kind,
    this.size = 34,
  });

  final MobileHostIconKind kind;
  final double size;

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: SizedBox(
        width: size,
        height: size,
        child: CustomPaint(
          painter: _HostClayIconPainter(kind: kind),
        ),
      ),
    );
  }
}

class _HostClayIconPainter extends CustomPainter {
  const _HostClayIconPainter({required this.kind});

  final MobileHostIconKind kind;

  Paint _grad(Rect rect, Color c1, Color c2) => Paint()
    ..shader = LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: [c1, c2],
    ).createShader(rect);

  void _drawClayBox(Canvas canvas, RRect rrect, Color c1, Color c2) {
    final bounds = rrect.outerRect;
    canvas.drawRRect(
      rrect.shift(const Offset(0, 2.0)),
      Paint()
        ..color = c2.withValues(alpha: 0.28)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2.6),
    );
    canvas.drawRRect(rrect, _grad(bounds, c1, c2));

    final gloss = Rect.fromLTWH(
      bounds.left + 2.0,
      bounds.top + 1.5,
      (bounds.width - 4.0).clamp(4.0, bounds.width),
      (bounds.height * 0.28).clamp(2.5, 6.0),
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(gloss, Radius.circular(rrect.tlRadiusX * 0.65)),
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Colors.white.withValues(alpha: 0.42),
            Colors.white.withValues(alpha: 0.0),
          ],
        ).createShader(gloss),
    );
  }

  void _drawMonitor(Canvas canvas, Color c1, Color c2, Color statusDot) {
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(20, 35, 8, 5),
        const Radius.circular(2),
      ),
      Paint()..color = const Color(0xFF14358E),
    );
    _drawClayBox(
      canvas,
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(14, 39, 20, 4.2),
        const Radius.circular(2.1),
      ),
      c1,
      c2,
    );
    _drawClayBox(
      canvas,
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(5, 8, 38, 28),
        const Radius.circular(8),
      ),
      c1,
      c2,
    );
    final screenBar = Paint()..color = Colors.white.withValues(alpha: 0.88);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(12, 16.5, 17, 3.2),
        const Radius.circular(1.6),
      ),
      screenBar,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(12, 22.5, 12, 3.2),
        const Radius.circular(1.6),
      ),
      screenBar,
    );
    // Live LED badge in top-right corner of monitor
    canvas.drawCircle(
      const Offset(36.5, 14.5),
      4.2,
      Paint()..color = Colors.white.withValues(alpha: 0.92),
    );
    canvas.drawCircle(
      const Offset(36.5, 14.5),
      2.8,
      Paint()..color = statusDot,
    );
  }

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 48.0, size.height / 48.0);

    switch (kind) {
      case MobileHostIconKind.pcOnline:
        _drawMonitor(
          canvas,
          const Color(0xFF3FA8FF),
          const Color(0xFF005ED9),
          const Color(0xFF10D88A),
        );
        break;
      case MobileHostIconKind.pcPending:
        _drawMonitor(
          canvas,
          const Color(0xFF5D89FF),
          const Color(0xFF1D44C4),
          const Color(0xFFFFB224),
        );
        break;
      case MobileHostIconKind.pcOffline:
        _drawMonitor(
          canvas,
          const Color(0xFF7D90B8),
          const Color(0xFF47577C),
          const Color(0xFFFF5E67),
        );
        break;
      case MobileHostIconKind.pairingKey:
        _drawClayBox(
          canvas,
          RRect.fromRectAndRadius(
            const Rect.fromLTWH(6, 6, 36, 36),
            const Radius.circular(13),
          ),
          const Color(0xFF4A98FF),
          const Color(0xFF1745D6),
        );
        final keyP = Paint()
          ..color = Colors.white
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3.2
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round;
        canvas.drawCircle(const Offset(18, 24), 5.2, keyP);
        canvas.drawLine(const Offset(23.5, 24), const Offset(35.5, 24), keyP);
        canvas.drawLine(const Offset(31, 24), const Offset(31, 28.5), keyP);
        canvas.drawLine(const Offset(35, 24), const Offset(35, 28), keyP);
        break;
      case MobileHostIconKind.qrScan:
        final strokeP = Paint()
          ..shader = const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xFF49F4D1), Color(0xFF009D84)],
          ).createShader(const Rect.fromLTWH(6, 6, 36, 36))
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3.6
          ..strokeCap = StrokeCap.round;
        for (final p in [
          Path()..moveTo(6, 15)..lineTo(6, 9)..quadraticBezierTo(6, 6, 9, 6)..lineTo(15, 6),
          Path()..moveTo(33, 6)..lineTo(39, 6)..quadraticBezierTo(42, 6, 42, 9)..lineTo(42, 15),
          Path()..moveTo(6, 33)..lineTo(6, 39)..quadraticBezierTo(6, 42, 9, 42)..lineTo(15, 42),
          Path()..moveTo(33, 42)..lineTo(39, 42)..quadraticBezierTo(42, 42, 42, 39)..lineTo(42, 33),
        ]) {
          canvas.drawPath(p, strokeP);
        }
        final blk = Paint()..color = const Color(0xFF0D56DF);
        for (final r in const [
          Rect.fromLTWH(13, 13, 8, 8),
          Rect.fromLTWH(27, 13, 8, 8),
          Rect.fromLTWH(13, 27, 8, 8),
          Rect.fromLTWH(27, 27, 4, 4),
          Rect.fromLTWH(31, 31, 4, 4),
        ]) {
          canvas.drawRRect(
            RRect.fromRectAndRadius(r, const Radius.circular(1.8)),
            blk,
          );
        }
        canvas.drawLine(
          const Offset(9, 24),
          const Offset(39, 24),
          Paint()
            ..color = const Color(0xFF38C9FF)
            ..strokeWidth = 2.4
            ..strokeCap = StrokeCap.round,
        );
        break;
      case MobileHostIconKind.notificationBell:
        final bell = Path()
          ..moveTo(24, 7)
          ..cubicTo(16.5, 7, 13, 13, 13, 20.5)
          ..lineTo(10.5, 30.5)
          ..quadraticBezierTo(9.5, 34, 13.5, 34)
          ..lineTo(34.5, 34)
          ..quadraticBezierTo(38.5, 34, 37.5, 30.5)
          ..lineTo(35, 20.5)
          ..cubicTo(35, 13, 31.5, 7, 24, 7)
          ..close();
        canvas.drawPath(
          bell.shift(const Offset(0, 2.2)),
          Paint()
            ..color = const Color(0xFF1745D6).withValues(alpha: 0.28)
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3.0),
        );
        canvas.drawPath(
          bell,
          _grad(
            const Rect.fromLTWH(10, 7, 28, 27),
            const Color(0xFF4FB3FF),
            const Color(0xFF1643D4),
          ),
        );
        canvas.drawArc(
          const Rect.fromLTWH(19, 34.5, 10, 6.5),
          0,
          math.pi,
          false,
          Paint()
            ..color = const Color(0xFF1236A8)
            ..style = PaintingStyle.fill,
        );
        // Active golden badge dot
        canvas.drawCircle(
          const Offset(35, 12),
          5.2,
          Paint()..color = const Color(0xFFFFB224),
        );
        canvas.drawCircle(
          const Offset(35, 12),
          5.2,
          Paint()
            ..color = Colors.white
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.6,
        );
        break;
      case MobileHostIconKind.toastSuccess:
        _drawClayBox(
          canvas,
          RRect.fromRectAndRadius(
            const Rect.fromLTWH(6, 6, 36, 36),
            const Radius.circular(18),
          ),
          const Color(0xFF3EF0BA),
          const Color(0xFF0A9E6F),
        );
        canvas.drawPath(
          Path()
            ..moveTo(16.5, 24.5)
            ..lineTo(21.8, 29.8)
            ..lineTo(32.0, 18.8),
          Paint()
            ..color = Colors.white
            ..style = PaintingStyle.stroke
            ..strokeWidth = 3.6
            ..strokeCap = StrokeCap.round
            ..strokeJoin = StrokeJoin.round,
        );
        break;
      case MobileHostIconKind.toastWarning:
        _drawClayBox(
          canvas,
          RRect.fromRectAndRadius(
            const Rect.fromLTWH(6, 6, 36, 36),
            const Radius.circular(14),
          ),
          const Color(0xFFFFD354),
          const Color(0xFFEB8600),
        );
        canvas.drawLine(
          const Offset(24, 15.5),
          const Offset(24, 25.5),
          Paint()
            ..color = Colors.white
            ..strokeWidth = 3.8
            ..strokeCap = StrokeCap.round,
        );
        canvas.drawCircle(
          const Offset(24, 32),
          2.2,
          Paint()..color = Colors.white,
        );
        break;
      case MobileHostIconKind.toastError:
        _drawClayBox(
          canvas,
          RRect.fromRectAndRadius(
            const Rect.fromLTWH(6, 6, 36, 36),
            const Radius.circular(14),
          ),
          const Color(0xFFFF7C84),
          const Color(0xFFDC2638),
        );
        final errP = Paint()
          ..color = Colors.white
          ..strokeWidth = 3.6
          ..strokeCap = StrokeCap.round;
        canvas.drawLine(const Offset(17.5, 17.5), const Offset(30.5, 30.5), errP);
        canvas.drawLine(const Offset(30.5, 17.5), const Offset(17.5, 30.5), errP);
        break;
      case MobileHostIconKind.toastInfo:
        _drawClayBox(
          canvas,
          RRect.fromRectAndRadius(
            const Rect.fromLTWH(6, 6, 36, 36),
            const Radius.circular(14),
          ),
          const Color(0xFF4FB3FF),
          const Color(0xFF1745D6),
        );
        canvas.drawCircle(
          const Offset(24, 16),
          2.3,
          Paint()..color = Colors.white,
        );
        canvas.drawLine(
          const Offset(24, 22),
          const Offset(24, 32.5),
          Paint()
            ..color = Colors.white
            ..strokeWidth = 3.8
            ..strokeCap = StrokeCap.round,
        );
        break;
      case MobileHostIconKind.releaseUpdate:
        _drawClayBox(
          canvas,
          RRect.fromRectAndRadius(
            const Rect.fromLTWH(5, 5, 38, 38),
            const Radius.circular(13),
          ),
          const Color(0xFF5388FF),
          const Color(0xFF392EE8),
        );
        final spkMain = Path()
          ..moveTo(22.5, 11.5)
          ..quadraticBezierTo(23.5, 20.5, 32.5, 21.5)
          ..quadraticBezierTo(23.5, 22.5, 22.5, 31.5)
          ..quadraticBezierTo(21.5, 22.5, 12.5, 21.5)
          ..quadraticBezierTo(21.5, 20.5, 22.5, 11.5)
          ..close();
        canvas.drawPath(spkMain, Paint()..color = Colors.white);
        final spkMini = Path()
          ..moveTo(33.5, 26.5)
          ..quadraticBezierTo(34.0, 30.0, 37.5, 30.5)
          ..quadraticBezierTo(34.0, 31.0, 33.5, 34.5)
          ..quadraticBezierTo(33.0, 31.0, 29.5, 30.5)
          ..quadraticBezierTo(33.0, 30.0, 33.5, 26.5)
          ..close();
        canvas.drawPath(
          spkMini,
          Paint()..color = Colors.white.withValues(alpha: 0.92),
        );
        break;
      case MobileHostIconKind.systemUpdate:
        _drawClayBox(
          canvas,
          RRect.fromRectAndRadius(
            const Rect.fromLTWH(5, 5, 38, 38),
            const Radius.circular(13),
          ),
          const Color(0xFF7B4BFF),
          const Color(0xFF3B36EE),
        );
        final dlP = Paint()
          ..color = Colors.white
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3.2
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round;
        canvas.drawLine(const Offset(24, 13.5), const Offset(24, 27.5), dlP);
        canvas.drawPath(
          Path()
            ..moveTo(18.5, 22.5)
            ..lineTo(24, 28)
            ..lineTo(29.5, 22.5),
          dlP,
        );
        canvas.drawPath(
          Path()
            ..moveTo(14.5, 30.5)
            ..lineTo(14.5, 33.5)
            ..lineTo(33.5, 33.5)
            ..lineTo(33.5, 30.5),
          dlP,
        );
        break;
    }

    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _HostClayIconPainter oldDelegate) =>
      oldDelegate.kind != kind;
}

/// Interactive 3D cleaner/trash icon with smooth lid-tilt & sparkle motion
/// when hovered, active, or triggered, idling cleanly at 0% CPU.
class MobileAnimated3dClearIcon extends StatefulWidget {
  const MobileAnimated3dClearIcon({
    super.key,
    this.size = 24,
    this.hovered = false,
    this.isDanger = true,
  });

  final double size;
  final bool hovered;
  final bool isDanger;

  @override
  State<MobileAnimated3dClearIcon> createState() =>
      _MobileAnimated3dClearIconState();
}

class _MobileAnimated3dClearIconState extends State<MobileAnimated3dClearIcon>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 280),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(covariant MobileAnimated3dClearIcon oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.hovered != widget.hovered) {
      _sync();
    }
  }

  void _sync() {
    final reduced = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (reduced) {
      _ctrl.value = widget.hovered ? 1.0 : 0.0;
      return;
    }
    if (widget.hovered) {
      _ctrl.forward();
    } else {
      _ctrl.reverse();
    }
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: SizedBox(
        width: widget.size,
        height: widget.size,
        child: AnimatedBuilder(
          animation: _ctrl,
          builder: (_, __) => CustomPaint(
            painter: _Animated3dClearPainter(
              progress: Curves.easeOutBack.transform(_ctrl.value.clamp(0.0, 1.0)),
              isDanger: widget.isDanger,
            ),
          ),
        ),
      ),
    );
  }
}

class _Animated3dClearPainter extends CustomPainter {
  const _Animated3dClearPainter({
    required this.progress,
    required this.isDanger,
  });

  final double progress;
  final bool isDanger;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 48.0, size.height / 48.0);

    final cLight = isDanger ? const Color(0xFFFF868E) : const Color(0xFF4FB3FF);
    final cDark = isDanger ? const Color(0xFFDF293D) : const Color(0xFF1745D6);
    final lidLight =
        isDanger ? const Color(0xFFFFA5AC) : const Color(0xFF77C8FF);

    // 1. Soft contact shadow underneath the 3D bin
    canvas.drawOval(
      const Rect.fromLTWH(12, 39.5, 24, 5),
      Paint()
        ..color = cDark.withValues(alpha: 0.25)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2.5),
    );

    // 2. Sculpted 3D rounded bin body
    final bodyRRect = RRect.fromRectAndCorners(
      const Rect.fromLTWH(12.5, 17.5, 23, 24),
      topLeft: const Radius.circular(3.5),
      topRight: const Radius.circular(3.5),
      bottomLeft: const Radius.circular(7.5),
      bottomRight: const Radius.circular(7.5),
    );
    canvas.drawRRect(
      bodyRRect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [cLight, cDark],
        ).createShader(bodyRRect.outerRect),
    );

    // Specular highlight along left edge of bin
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(14.0, 19.0, 4.2, 19.0),
        const Radius.circular(2.1),
      ),
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Colors.white.withValues(alpha: 0.36),
            Colors.white.withValues(alpha: 0.0),
          ],
        ).createShader(const Rect.fromLTWH(14.0, 19.0, 4.2, 19.0)),
    );

    // Crisp recessed vertical rib lines
    final ribPaint = Paint()..color = Colors.white.withValues(alpha: 0.85);
    for (final x in const [18.2, 22.8, 27.4]) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(x, 22.5, 2.4, 14.0),
          const Radius.circular(1.2),
        ),
        ribPaint,
      );
    }

    // 3. Articulated 3D lid + top handle that lifts & tilts cleanly with motion
    canvas.save();
    final liftY = -4.2 * progress;
    final tiltRad = -0.32 * progress;
    canvas.translate(10.0, 15.0 + liftY);
    canvas.rotate(tiltRad);
    canvas.translate(-10.0, -15.0);

    // Lid handle arc
    canvas.drawRRect(
      RRect.fromRectAndCorners(
        const Rect.fromLTWH(19.0, 7.2, 10.0, 4.5),
        topLeft: const Radius.circular(3.0),
        topRight: const Radius.circular(3.0),
      ),
      Paint()
        ..color = cDark
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.6,
    );

    // Sculpted 3D lid bar
    final lidRRect = RRect.fromRectAndRadius(
      const Rect.fromLTWH(9.5, 11.2, 29.0, 5.2),
      const Radius.circular(2.6),
    );
    canvas.drawRRect(
      lidRRect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [lidLight, cDark],
        ).createShader(lidRRect.outerRect),
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(11.5, 11.9, 24.0, 1.5),
        const Radius.circular(1.0),
      ),
      Paint()..color = Colors.white.withValues(alpha: 0.45),
    );
    canvas.restore();

    // Subtle animated clean sparkle when tilted open
    if (progress > 0.12) {
      final sparkP = Paint()
        ..color = Colors.white.withValues(alpha: (0.9 * progress).clamp(0.0, 1.0));
      canvas.drawCircle(
        Offset(35.0, 9.0 - 2.0 * progress),
        1.8 * progress,
        sparkP,
      );
      canvas.drawCircle(
        Offset(13.0, 8.5 - 1.5 * progress),
        1.4 * progress,
        sparkP,
      );
    }

    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _Animated3dClearPainter oldDelegate) =>
      oldDelegate.progress != progress || oldDelegate.isDanger != isDanger;
}

/// Custom 3D illustrative clay icon types for the mobile bottom navigation bar,
/// matching Desktop's glossy 3D icon flow and NitroQ Indigo + Blue palette.
enum MobileNavIconKind { home, printers, history, settings }

/// Glossy 3D clay icon rendered inside the mobile floating bottom navigation bar.
class MobileNavClayIcon extends StatelessWidget {
  const MobileNavClayIcon({
    super.key,
    required this.kind,
    this.size = 24,
    this.selected = false,
  });

  final MobileNavIconKind kind;
  final double size;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: AnimatedOpacity(
        duration: const Duration(milliseconds: 180),
        opacity: selected ? 1.0 : 0.78,
        child: AnimatedScale(
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOutCubic,
          scale: selected ? 1.08 : 0.96,
          child: SizedBox(
            width: size,
            height: size,
            child: CustomPaint(
              painter: _NavClayIconPainter(kind: kind, selected: selected),
            ),
          ),
        ),
      ),
    );
  }
}

class _NavClayIconPainter extends CustomPainter {
  const _NavClayIconPainter({required this.kind, required this.selected});

  final MobileNavIconKind kind;
  final bool selected;

  Paint _grad(Rect rect, Color c1, Color c2) => Paint()
    ..shader = LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: [c1, c2],
    ).createShader(rect);

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 48.0, size.height / 48.0);

    switch (kind) {
      case MobileNavIconKind.home:
        final house = Path()
          ..moveTo(21.4, 7.6)
          ..quadraticBezierTo(24.0, 5.4, 26.6, 7.6)
          ..lineTo(39.6, 18.4)
          ..quadraticBezierTo(41.5, 20.0, 41.5, 22.4)
          ..lineTo(41.5, 36.2)
          ..quadraticBezierTo(41.5, 41.0, 36.7, 41.0)
          ..lineTo(11.3, 41.0)
          ..quadraticBezierTo(6.5, 41.0, 6.5, 36.2)
          ..lineTo(6.5, 22.4)
          ..quadraticBezierTo(6.5, 20.0, 8.4, 18.4)
          ..close();

        canvas.drawPath(
          house.shift(const Offset(0, 1.8)),
          Paint()
            ..color = const Color(0xFF1540D0).withValues(alpha: 0.24)
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2.2),
        );
        canvas.drawPath(
          house,
          _grad(
            const Rect.fromLTWH(6.5, 6, 35, 35),
            const Color(0xFF4D94FF),
            const Color(0xFF1641D1),
          ),
        );
        // Glossy top-left sheen
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            const Rect.fromLTWH(16, 12, 16, 4.2),
            const Radius.circular(2.1),
          ),
          Paint()..color = Colors.white.withValues(alpha: 0.24),
        );
        // Crisp white rounded bar inside home
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            const Rect.fromLTWH(17.5, 29.5, 13, 4.0),
            const Radius.circular(2.0),
          ),
          Paint()..color = Colors.white.withValues(alpha: 0.96),
        );
        break;

      case MobileNavIconKind.printers:
        // Top paper sheet
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            const Rect.fromLTWH(14.5, 7, 19, 13),
            const Radius.circular(3.5),
          ),
          _grad(
            const Rect.fromLTWH(14.5, 7, 19, 13),
            Colors.white,
            const Color(0xFFD6E4FF),
          ),
        );
        // 3D Rounded Sky-Cobalt Body
        final bodyRect = const Rect.fromLTWH(6.5, 17, 35, 18.5);
        final bodyRRect = RRect.fromRectAndRadius(
          bodyRect,
          const Radius.circular(8.0),
        );
        canvas.drawRRect(
          bodyRRect.shift(const Offset(0, 1.8)),
          Paint()
            ..color = const Color(0xFF006BFF).withValues(alpha: 0.24)
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2.2),
        );
        canvas.drawRRect(
          bodyRRect,
          _grad(bodyRect, const Color(0xFF42CEFF), const Color(0xFF006EFF)),
        );
        // Top specular rim
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            const Rect.fromLTWH(9.5, 18.6, 29, 4.2),
            const Radius.circular(2.1),
          ),
          Paint()..color = Colors.white.withValues(alpha: 0.34),
        );
        // Output sheet
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            const Rect.fromLTWH(14.5, 30.5, 19, 11.5),
            const Radius.circular(3.5),
          ),
          _grad(
            const Rect.fromLTWH(14.5, 30.5, 19, 11.5),
            Colors.white,
            const Color(0xFFE3ECFF),
          ),
        );
        canvas.drawCircle(
          const Offset(35.5, 22.8),
          2.1,
          Paint()..color = const Color(0xFF28F0A5),
        );
        break;

      case MobileNavIconKind.history:
        final circleRect = const Rect.fromLTWH(7, 7, 34, 34);
        canvas.drawCircle(
          const Offset(24, 25.8),
          17,
          Paint()
            ..color = const Color(0xFF008DFF).withValues(alpha: 0.24)
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2.2),
        );
        canvas.drawCircle(
          const Offset(24, 24),
          17,
          _grad(circleRect, const Color(0xFF38D5FF), const Color(0xFF007BFF)),
        );
        // Upper-left glossy highlight crescent
        canvas.drawOval(
          const Rect.fromLTWH(13, 10, 14, 7),
          Paint()..color = Colors.white.withValues(alpha: 0.28),
        );
        // Crisp clock hands + counter-clockwise arrow arc
        final handP = Paint()
          ..color = Colors.white
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3.2
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round;
        canvas.drawPath(
          Path()
            ..moveTo(24, 15.5)
            ..lineTo(24, 24.5)
            ..lineTo(30.2, 28.0),
          handP,
        );
        break;

      case MobileNavIconKind.settings:
        canvas.drawCircle(
          const Offset(24, 25.8),
          15.5,
          Paint()
            ..color = const Color(0xFF3E5792).withValues(alpha: 0.24)
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2.2),
        );
        // 8-tooth sculpted 3D gear silhouette
        final gearPath = Path();
        for (var i = 0; i < 8; i++) {
          final baseAngle = (i * math.pi) / 4.0;
          final a1 = baseAngle - 0.19;
          final a2 = baseAngle + 0.19;
          final a3 = baseAngle + (math.pi / 4.0) - 0.19;
          final p1 = Offset(24 + math.cos(a1) * 18.2, 24 + math.sin(a1) * 18.2);
          final p2 = Offset(24 + math.cos(a2) * 18.2, 24 + math.sin(a2) * 18.2);
          final p3 = Offset(24 + math.cos(a3) * 13.8, 24 + math.sin(a3) * 13.8);
          final p0 = Offset(
            24 + math.cos(a1 - 0.15) * 13.8,
            24 + math.sin(a1 - 0.15) * 13.8,
          );
          if (i == 0) gearPath.moveTo(p0.dx, p0.dy);
          gearPath.lineTo(p1.dx, p1.dy);
          gearPath.lineTo(p2.dx, p2.dy);
          gearPath.lineTo(p3.dx, p3.dy);
        }
        gearPath.close();

        final centerHole = Path()
          ..addOval(const Rect.fromLTWH(17.5, 17.5, 13, 13));
        final sculptedGear = Path.combine(
          PathOperation.difference,
          gearPath,
          centerHole,
        );
        canvas.drawPath(
          sculptedGear,
          _grad(
            const Rect.fromLTWH(6, 6, 36, 36),
            const Color(0xFF9BB2E2),
            const Color(0xFF47609A),
          ),
        );
        // Subtle inner glossy ring
        canvas.drawCircle(
          const Offset(24, 24),
          8.5,
          Paint()
            ..color = Colors.white.withValues(alpha: 0.35)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2.0,
        );
        break;
    }

    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _NavClayIconPainter oldDelegate) =>
      oldDelegate.kind != kind || oldDelegate.selected != selected;
}

/// Interactive 3D emerald/cyan QR scanner illustration with continuous smooth
/// laser sweep & corner focus motion matching NitroQ Desktop's 3D icon flow.
class MobileAnimated3dQrIcon extends StatefulWidget {
  const MobileAnimated3dQrIcon({
    super.key,
    this.size = 42,
    this.animate = true,
  });

  final double size;
  final bool animate;

  @override
  State<MobileAnimated3dQrIcon> createState() => _MobileAnimated3dQrIconState();
}

class _MobileAnimated3dQrIconState extends State<MobileAnimated3dQrIcon>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1750),
  );

  bool get _isTestBinding =>
      WidgetsBinding.instance.runtimeType.toString().contains('Test');

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(covariant MobileAnimated3dQrIcon oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.animate != widget.animate) {
      _sync();
    }
  }

  void _sync() {
    final reduced = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (reduced || !widget.animate) {
      _ctrl.stop();
      _ctrl.value = 0.5;
      return;
    }
    if (_isTestBinding) {
      // Single bounded sweep in widget tests so pumpAndSettle() always completes.
      if (!_ctrl.isAnimating && _ctrl.value == 0.0) {
        _ctrl.forward(from: 0.0);
      }
    } else {
      if (!_ctrl.isAnimating) {
        _ctrl.repeat(reverse: true);
      }
    }
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: SizedBox(
        width: widget.size,
        height: widget.size,
        child: AnimatedBuilder(
          animation: _ctrl,
          builder: (_, __) => CustomPaint(
            painter: _Animated3dQrPainter(
              t: Curves.easeInOutSine.transform(_ctrl.value.clamp(0.0, 1.0)),
            ),
          ),
        ),
      ),
    );
  }
}

class _Animated3dQrPainter extends CustomPainter {
  const _Animated3dQrPainter({required this.t});

  final double t;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 48.0, size.height / 48.0);

    // Subtle 3D breathing corner bracket squeeze as laser sweeps across center
    final midPulse = math.sin(t * math.pi);
    final flex = 0.85 * (1.0 - midPulse);

    final shadow = Paint()
      ..color = const Color(0xFF009B72).withValues(alpha: 0.28)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3.9
      ..strokeCap = StrokeCap.round
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2.2);

    final framePaint = Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [Color(0xFF53F9D6), Color(0xFF00B496)],
      ).createShader(const Rect.fromLTWH(5, 5, 38, 38))
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3.9
      ..strokeCap = StrokeCap.round;

    final l = 6.0 - flex;
    final r = 42.0 + flex;
    final corners = [
      Path()
        ..moveTo(l, l + 10)
        ..lineTo(l, l + 3)
        ..quadraticBezierTo(l, l, l + 3, l)
        ..lineTo(l + 10, l),
      Path()
        ..moveTo(r - 10, l)
        ..lineTo(r - 3, l)
        ..quadraticBezierTo(r, l, r, l + 3)
        ..lineTo(r, l + 10),
      Path()
        ..moveTo(l, r - 10)
        ..lineTo(l, r - 3)
        ..quadraticBezierTo(l, r, l + 3, r)
        ..lineTo(l + 10, r),
      Path()
        ..moveTo(r - 10, r)
        ..lineTo(r - 3, r)
        ..quadraticBezierTo(r, r, r, r - 3)
        ..lineTo(r, r - 10),
    ];

    for (final c in corners) {
      canvas.drawPath(c.shift(const Offset(0, 1.6)), shadow);
      canvas.drawPath(c, framePaint);
    }

    // Glossy specular sheen on upper corner brackets
    final cornerGloss = Paint()
      ..color = Colors.white.withValues(alpha: 0.45)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(Offset(l + 2.5, l + 0.8), Offset(l + 9, l + 0.8), cornerGloss);
    canvas.drawLine(Offset(r - 9, l + 0.8), Offset(r - 2.5, l + 0.8), cornerGloss);

    // 3D Sculpted emerald QR finder blocks
    void drawQrBlock(Rect rect, double radius) {
      final rr = RRect.fromRectAndRadius(rect, Radius.circular(radius));
      canvas.drawRRect(
        rr.shift(const Offset(0, 1.2)),
        Paint()
          ..color = const Color(0xFF065F50).withValues(alpha: 0.26)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 1.4),
      );
      canvas.drawRRect(
        rr,
        Paint()
          ..shader = const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xFF14B497), Color(0xFF077D69)],
          ).createShader(rect),
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(rect.left + 1.2, rect.top + 0.9, rect.width - 2.4, 1.8),
          const Radius.circular(0.9),
        ),
        Paint()..color = Colors.white.withValues(alpha: 0.28),
      );
    }

    drawQrBlock(const Rect.fromLTWH(13, 13, 8.2, 8.2), 2.3);
    drawQrBlock(const Rect.fromLTWH(26.8, 13, 8.2, 8.2), 2.3);
    drawQrBlock(const Rect.fromLTWH(13, 26.8, 8.2, 8.2), 2.3);
    drawQrBlock(const Rect.fromLTWH(26.8, 26.8, 4.0, 4.0), 1.1);
    drawQrBlock(const Rect.fromLTWH(31.2, 31.2, 4.0, 4.0), 1.1);
    drawQrBlock(const Rect.fromLTWH(31.2, 26.8, 3.6, 3.4), 1.0);

    // Animated vertical scanning beam + glowing trail sweep (y: 11.5 .. 36.5)
    final scanY = 11.5 + t * 25.0;
    final trailTop = (scanY - 9.0).clamp(9.0, 38.0);
    final trailRect = Rect.fromLTRB(9, trailTop, 39, scanY);
    canvas.drawRect(
      trailRect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            const Color(0xFF38D5FF).withValues(alpha: 0.0),
            const Color(0xFF38D5FF).withValues(alpha: 0.30),
          ],
        ).createShader(trailRect),
    );

    // Outer cyan glow halo
    canvas.drawLine(
      Offset(7.5, scanY),
      Offset(40.5, scanY),
      Paint()
        ..color = const Color(0xFF28E2FF).withValues(alpha: 0.72)
        ..strokeWidth = 4.6
        ..strokeCap = StrokeCap.round
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2.6),
    );
    // Crisp luminous laser core
    canvas.drawLine(
      Offset(7.5, scanY),
      Offset(40.5, scanY),
      Paint()
        ..shader = const LinearGradient(
          colors: [
            Color(0xFF38D5FF),
            Color(0xFFBDF7FF),
            Color(0xFF38D5FF),
          ],
        ).createShader(Rect.fromLTWH(7.5, scanY - 1, 33, 2))
        ..strokeWidth = 2.3
        ..strokeCap = StrokeCap.round,
    );

    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _Animated3dQrPainter oldDelegate) =>
      oldDelegate.t != t;
}

/// Custom 3D clay icons for the top-right header bar (`Notifications` & `Settings`).
enum MobileHeaderIconKind { notifications, settings }

/// DPI-independent custom 3D illustrative icon for mobile AppBar action buttons.
class MobileHeaderClayIcon extends StatelessWidget {
  const MobileHeaderClayIcon({
    super.key,
    required this.kind,
    this.size = 22,
    this.hasAlert = false,
  });

  final MobileHeaderIconKind kind;
  final double size;
  final bool hasAlert;

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: SizedBox(
        width: size,
        height: size,
        child: CustomPaint(
          painter: _HeaderClayIconPainter(kind: kind, hasAlert: hasAlert),
        ),
      ),
    );
  }
}

class _HeaderClayIconPainter extends CustomPainter {
  const _HeaderClayIconPainter({
    required this.kind,
    required this.hasAlert,
  });

  final MobileHeaderIconKind kind;
  final bool hasAlert;

  Paint _grad(Rect rect, Color c1, Color c2) => Paint()
    ..shader = LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: [c1, c2],
    ).createShader(rect);

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 48.0, size.height / 48.0);

    switch (kind) {
      case MobileHeaderIconKind.notifications:
        // Soft ambient shadow
        final bell = Path()
          ..moveTo(24, 7.5)
          ..cubicTo(16.2, 7.5, 12.6, 13.4, 12.6, 21.0)
          ..lineTo(10.0, 31.2)
          ..quadraticBezierTo(9.0, 34.8, 13.2, 34.8)
          ..lineTo(34.8, 34.8)
          ..quadraticBezierTo(39.0, 34.8, 38.0, 31.2)
          ..lineTo(35.4, 21.0)
          ..cubicTo(35.4, 13.4, 31.8, 7.5, 24, 7.5)
          ..close();

        canvas.drawPath(
          bell.shift(const Offset(0, 2.2)),
          Paint()
            ..color = const Color(0xFF1442D8).withValues(alpha: 0.28)
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2.6),
        );
        // Sculpted cobalt-sky bell body
        canvas.drawPath(
          bell,
          _grad(
            const Rect.fromLTWH(9.5, 7.5, 29, 27.3),
            const Color(0xFF4CC6FF),
            const Color(0xFF1745D6),
          ),
        );
        // Glossy specular ridge along upper-left curve
        canvas.drawArc(
          const Rect.fromLTWH(15.2, 11.2, 11, 14),
          math.pi * 1.05,
          math.pi * 0.55,
          false,
          Paint()
            ..color = Colors.white.withValues(alpha: 0.42)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2.4
            ..strokeCap = StrokeCap.round,
        );
        // Bottom clapper orb
        canvas.drawCircle(
          const Offset(24, 38.2),
          4.2,
          _grad(
            const Rect.fromLTWH(19.8, 34.0, 8.4, 8.4),
            const Color(0xFF6AA6FF),
            const Color(0xFF1236A8),
          ),
        );
        // Golden alert dot if attention is needed
        if (hasAlert) {
          canvas.drawCircle(
            const Offset(36.0, 12.2),
            6.2,
            Paint()..color = Colors.white.withValues(alpha: 0.94),
          );
          canvas.drawCircle(
            const Offset(36.0, 12.2),
            4.5,
            _grad(
              const Rect.fromLTWH(31.5, 7.7, 9, 9),
              const Color(0xFFFFD34D),
              const Color(0xFFFF8A00),
            ),
          );
        }
        break;

      case MobileHeaderIconKind.settings:
        canvas.drawCircle(
          const Offset(24, 25.8),
          16,
          Paint()
            ..color = const Color(0xFF3E5792).withValues(alpha: 0.28)
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2.4),
        );

        final gear = Path();
        for (var i = 0; i < 8; i++) {
          final baseAngle = (i * math.pi) / 4.0;
          final a1 = baseAngle - 0.19;
          final a2 = baseAngle + 0.19;
          final a3 = baseAngle + (math.pi / 4.0) - 0.19;
          final p1 = Offset(24 + math.cos(a1) * 19.0, 24 + math.sin(a1) * 19.0);
          final p2 = Offset(24 + math.cos(a2) * 19.0, 24 + math.sin(a2) * 19.0);
          final p3 = Offset(24 + math.cos(a3) * 14.2, 24 + math.sin(a3) * 14.2);
          final p0 = Offset(
            24 + math.cos(a1 - 0.15) * 14.2,
            24 + math.sin(a1 - 0.15) * 14.2,
          );
          if (i == 0) gear.moveTo(p0.dx, p0.dy);
          gear.lineTo(p1.dx, p1.dy);
          gear.lineTo(p2.dx, p2.dy);
          gear.lineTo(p3.dx, p3.dy);
        }
        gear.close();

        final hole = Path()..addOval(const Rect.fromLTWH(17, 17, 14, 14));
        final sculpted = Path.combine(PathOperation.difference, gear, hole);
        canvas.drawPath(
          sculpted,
          _grad(
            const Rect.fromLTWH(5, 5, 38, 38),
            const Color(0xFFA0B6E8),
            const Color(0xFF47609A),
          ),
        );
        // Glossy center hub & sky accent core
        canvas.drawCircle(
          const Offset(24, 24),
          7.0,
          Paint()..color = Colors.white.withValues(alpha: 0.25),
        );
        canvas.drawCircle(
          const Offset(24, 24),
          4.2,
          _grad(
            const Rect.fromLTWH(19.8, 19.8, 8.4, 8.4),
            const Color(0xFF42CEFF),
            const Color(0xFF1E4EEB),
          ),
        );
        break;
    }

    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _HeaderClayIconPainter oldDelegate) =>
      oldDelegate.kind != kind || oldDelegate.hasAlert != hasAlert;
}

/// Custom 3D clay icon kinds for PC Shared Files (`HostFilesScreen`).
enum MobileFileIconKind {
  sharedFolder,
  folderReadWrite,
  emptyFolder,
  securityShield,
  fileLock,
  newFolder,
  uploadFile,
  offlineError,
  pcPairLock,
}

/// DPI-independent 3D illustrative clay icon for PC Shared Folders & security states.
class MobileFileClayIcon extends StatelessWidget {
  const MobileFileClayIcon({
    super.key,
    required this.kind,
    this.size = 38,
  });

  final MobileFileIconKind kind;
  final double size;

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: SizedBox(
        width: size,
        height: size,
        child: CustomPaint(
          painter: _FileClayIconPainter(kind: kind),
        ),
      ),
    );
  }
}

class _FileClayIconPainter extends CustomPainter {
  const _FileClayIconPainter({required this.kind});

  final MobileFileIconKind kind;

  Paint _grad(Rect rect, Color c1, Color c2) => Paint()
    ..shader = LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: [c1, c2],
    ).createShader(rect);

  void _drawClayBox(Canvas canvas, RRect rrect, Color c1, Color c2) {
    final bounds = rrect.outerRect;
    canvas.drawRRect(
      rrect.shift(const Offset(0, 2.2)),
      Paint()
        ..color = c2.withValues(alpha: 0.28)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2.6),
    );
    canvas.drawRRect(rrect, _grad(bounds, c1, c2));

    final gloss = Rect.fromLTWH(
      bounds.left + 2.0,
      bounds.top + 1.5,
      (bounds.width - 4.0).clamp(4.0, bounds.width),
      (bounds.height * 0.28).clamp(2.5, 6.0),
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(gloss, Radius.circular(rrect.tlRadiusX * 0.65)),
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Colors.white.withValues(alpha: 0.42),
            Colors.white.withValues(alpha: 0.0),
          ],
        ).createShader(gloss),
    );
  }

  void _drawFolderBase(Canvas canvas, Color tabDark, Color bodyLight, Color bodyDark) {
    _drawClayBox(
      canvas,
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(5, 8, 19, 12),
        const Radius.circular(4.5),
      ),
      bodyLight,
      tabDark,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(10, 12, 28, 7),
        const Radius.circular(2.5),
      ),
      Paint()..color = Colors.white.withValues(alpha: 0.90),
    );
    _drawClayBox(
      canvas,
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(5, 14, 38, 25),
        const Radius.circular(8),
      ),
      bodyLight,
      bodyDark,
    );
  }

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 48.0, size.height / 48.0);

    switch (kind) {
      case MobileFileIconKind.sharedFolder:
        _drawFolderBase(
          canvas,
          const Color(0xFFE57F00),
          const Color(0xFFFFD34D),
          const Color(0xFFFF9200),
        );
        // Subtle white share nodes
        final nodePaint = Paint()..color = Colors.white.withValues(alpha: 0.92);
        final linePaint = Paint()
          ..color = Colors.white.withValues(alpha: 0.85)
          ..strokeWidth = 2.0
          ..strokeCap = StrokeCap.round;
        canvas.drawLine(const Offset(19, 26.5), const Offset(28, 22.0), linePaint);
        canvas.drawLine(const Offset(19, 26.5), const Offset(28, 31.0), linePaint);
        canvas.drawCircle(const Offset(19, 26.5), 2.5, nodePaint);
        canvas.drawCircle(const Offset(28, 22.0), 2.5, nodePaint);
        canvas.drawCircle(const Offset(28, 31.0), 2.5, nodePaint);
        break;

      case MobileFileIconKind.folderReadWrite:
        _drawFolderBase(
          canvas,
          const Color(0xFF1540C9),
          const Color(0xFF42CEFF),
          const Color(0xFF1E4EEB),
        );
        // Crisp edit / read-write badge orb
        canvas.drawCircle(
          const Offset(36, 33),
          8.2,
          Paint()..color = Colors.white.withValues(alpha: 0.95),
        );
        canvas.drawCircle(
          const Offset(36, 33),
          6.8,
          _grad(
            const Rect.fromLTWH(29.2, 26.2, 13.6, 13.6),
            const Color(0xFF49F4D1),
            const Color(0xFF00B99C),
          ),
        );
        canvas.drawLine(
          const Offset(33.2, 35.8),
          const Offset(38.8, 30.2),
          Paint()
            ..color = Colors.white
            ..strokeWidth = 2.2
            ..strokeCap = StrokeCap.round,
        );
        break;

      case MobileFileIconKind.emptyFolder:
        _drawFolderBase(
          canvas,
          const Color(0xFF536B9B),
          const Color(0xFFB5C5E8),
          const Color(0xFF6B81B3),
        );
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            const Rect.fromLTWH(15, 25.5, 18, 3.2),
            const Radius.circular(1.6),
          ),
          Paint()..color = Colors.white.withValues(alpha: 0.65),
        );
        break;

      case MobileFileIconKind.securityShield:
        final shield = Path()
          ..moveTo(24, 5)
          ..lineTo(40, 11.5)
          ..lineTo(40, 23.5)
          ..cubicTo(40, 34.0, 31.8, 41.0, 24, 43.5)
          ..cubicTo(16.2, 41.0, 8, 34.0, 8, 23.5)
          ..lineTo(8, 11.5)
          ..close();
        canvas.drawPath(
          shield.shift(const Offset(0, 2.2)),
          Paint()
            ..color = const Color(0xFF008E77).withValues(alpha: 0.28)
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2.8),
        );
        canvas.drawPath(
          shield,
          _grad(
            const Rect.fromLTWH(8, 5, 32, 38.5),
            const Color(0xFF49F4D1),
            const Color(0xFF00B99C),
          ),
        );
        final check = Path()
          ..moveTo(16.8, 24.0)
          ..lineTo(22.0, 29.2)
          ..lineTo(31.8, 18.8);
        canvas.drawPath(
          check,
          Paint()
            ..color = Colors.white
            ..style = PaintingStyle.stroke
            ..strokeWidth = 3.6
            ..strokeCap = StrokeCap.round
            ..strokeJoin = StrokeJoin.round,
        );
        break;

      case MobileFileIconKind.fileLock:
        // Chrome shackle
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            const Rect.fromLTWH(15, 7, 18, 20),
            const Radius.circular(9),
          ),
          Paint()
            ..shader = const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [Color(0xFFB7C7EC), Color(0xFF667DB2)],
            ).createShader(const Rect.fromLTWH(15, 7, 18, 20))
            ..style = PaintingStyle.stroke
            ..strokeWidth = 4.2,
        );
        // Sculpted Cobalt-Indigo lock body
        _drawClayBox(
          canvas,
          RRect.fromRectAndRadius(
            const Rect.fromLTWH(9, 19, 30, 23),
            const Radius.circular(8.5),
          ),
          const Color(0xFF4B89FF),
          const Color(0xFF1A46D8),
        );
        canvas.drawCircle(
          const Offset(24, 28.5),
          3.2,
          Paint()..color = Colors.white.withValues(alpha: 0.94),
        );
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            const Rect.fromLTWH(22.5, 30, 3, 6),
            const Radius.circular(1.5),
          ),
          Paint()..color = Colors.white.withValues(alpha: 0.94),
        );
        break;

      case MobileFileIconKind.newFolder:
        _drawFolderBase(
          canvas,
          const Color(0xFFE57F00),
          const Color(0xFFFFD34D),
          const Color(0xFFFF9200),
        );
        canvas.drawCircle(
          const Offset(36.5, 34.5),
          8.2,
          Paint()..color = Colors.white.withValues(alpha: 0.95),
        );
        canvas.drawCircle(
          const Offset(36.5, 34.5),
          6.8,
          _grad(
            const Rect.fromLTWH(29.7, 27.7, 13.6, 13.6),
            const Color(0xFF49F4D1),
            const Color(0xFF00B99C),
          ),
        );
        final plusPaint = Paint()
          ..color = Colors.white
          ..strokeWidth = 2.4
          ..strokeCap = StrokeCap.round;
        canvas.drawLine(const Offset(36.5, 31.2), const Offset(36.5, 37.8), plusPaint);
        canvas.drawLine(const Offset(33.2, 34.5), const Offset(39.8, 34.5), plusPaint);
        break;

      case MobileFileIconKind.uploadFile:
        _drawClayBox(
          canvas,
          RRect.fromRectAndRadius(
            const Rect.fromLTWH(8, 25, 32, 15),
            const Radius.circular(6.5),
          ),
          const Color(0xFF42CEFF),
          const Color(0xFF1E4EEB),
        );
        final arrow = Path()
          ..moveTo(24, 7.5)
          ..lineTo(34.5, 18.5)
          ..lineTo(28.5, 18.5)
          ..lineTo(28.5, 30.5)
          ..lineTo(19.5, 30.5)
          ..lineTo(19.5, 18.5)
          ..lineTo(13.5, 18.5)
          ..close();
        canvas.drawPath(
          arrow.shift(const Offset(0, 1.8)),
          Paint()
            ..color = const Color(0xFF1442D8).withValues(alpha: 0.25)
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2.0),
        );
        canvas.drawPath(
          arrow,
          _grad(
            const Rect.fromLTWH(13.5, 7.5, 21, 23),
            const Color(0xFF6AE0FF),
            const Color(0xFF1B57F5),
          ),
        );
        break;

      case MobileFileIconKind.offlineError:
        final cloud = Path()
          ..addRRect(RRect.fromRectAndRadius(
              const Rect.fromLTWH(8, 19, 32, 15), const Radius.circular(7.5)))
          ..addOval(const Rect.fromLTWH(12, 11, 16, 16))
          ..addOval(const Rect.fromLTWH(23, 14, 13, 13));
        canvas.drawPath(
          cloud.shift(const Offset(0, 2.0)),
          Paint()
            ..color = const Color(0xFFDC2626).withValues(alpha: 0.25)
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2.4),
        );
        canvas.drawPath(
          cloud,
          _grad(
            const Rect.fromLTWH(8, 11, 32, 23),
            const Color(0xFFFF8F8F),
            const Color(0xFFEF4444),
          ),
        );
        final xPaint = Paint()
          ..color = Colors.white
          ..strokeWidth = 2.8
          ..strokeCap = StrokeCap.round;
        canvas.drawLine(const Offset(20.5, 22.5), const Offset(27.5, 29.5), xPaint);
        canvas.drawLine(const Offset(27.5, 22.5), const Offset(20.5, 29.5), xPaint);
        break;

      case MobileFileIconKind.pcPairLock:
        // Monitor stand
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            const Rect.fromLTWH(19, 33, 8, 5),
            const Radius.circular(2),
          ),
          Paint()..color = const Color(0xFF14358E),
        );
        _drawClayBox(
          canvas,
          RRect.fromRectAndRadius(
            const Rect.fromLTWH(13, 37, 20, 4.2),
            const Radius.circular(2.1),
          ),
          const Color(0xFF42CEFF),
          const Color(0xFF1E4EEB),
        );
        _drawClayBox(
          canvas,
          RRect.fromRectAndRadius(
            const Rect.fromLTWH(5, 8, 36, 26),
            const Radius.circular(7.5),
          ),
          const Color(0xFF42CEFF),
          const Color(0xFF1E4EEB),
        );
        // Mint security shield badge bottom-right
        canvas.drawCircle(
          const Offset(36.5, 31.5),
          9.0,
          Paint()..color = Colors.white.withValues(alpha: 0.96),
        );
        canvas.drawCircle(
          const Offset(36.5, 31.5),
          7.4,
          _grad(
            const Rect.fromLTWH(29.1, 24.1, 14.8, 14.8),
            const Color(0xFF49F4D1),
            const Color(0xFF00B99C),
          ),
        );
        final miniCheck = Path()
          ..moveTo(33.2, 31.5)
          ..lineTo(35.6, 33.9)
          ..lineTo(39.8, 29.1);
        canvas.drawPath(
          miniCheck,
          Paint()
            ..color = Colors.white
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2.2
            ..strokeCap = StrokeCap.round
            ..strokeJoin = StrokeJoin.round,
        );
        break;
    }

    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _FileClayIconPainter oldDelegate) =>
      oldDelegate.kind != kind;
}
