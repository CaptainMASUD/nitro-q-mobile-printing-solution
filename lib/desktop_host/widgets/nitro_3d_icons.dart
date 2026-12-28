import 'dart:math' as math;

import 'package:flutter/material.dart';

/// All custom 3D dimensional icon types matching NitroQ Desktop's reference set.
enum NitroIconKind {
  dashboard,
  printers,
  sharedFolders,
  sharedFolderUser,
  connectPhone,
  printQueueSheet,
  printQueueDocs,
  wifi,
  settingsSlate,
  settingsPurple,
  security,
  pairedDevices,
  printDocumentWhite,
  printDocumentViolet,
  refresh,
  themeToggle,
  restart,
  stop,
  copy,
  rotatePin,
  history,
  qrFrame,
  systemShares,
  clearTrash,
  softwareUpdate,
}

/// Interactive, DPI-independent custom 3D vector icon with smooth per-icon
/// micro-animations (respecting reduced-motion preferences and idling at 0% CPU).
class NitroAnimatedIcon extends StatefulWidget {
  const NitroAnimatedIcon({
    super.key,
    required this.kind,
    this.size = 32,
    this.hovered = false,
    this.hoverable = false,
    this.active = false,
    this.busy = false,
    this.confirmed = false,
    this.isDark = false,
    this.online = true,
  });

  final NitroIconKind kind;
  final double size;
  final bool hovered;
  final bool hoverable;
  final bool active;
  final bool busy;
  final bool confirmed;
  final bool isDark;
  final bool online;

  @override
  State<NitroAnimatedIcon> createState() => _NitroAnimatedIconState();
}

class _NitroAnimatedIconState extends State<NitroAnimatedIcon>
    with TickerProviderStateMixin {
  late final AnimationController _pulseCtrl = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 360),
  );

  late final AnimationController _loopCtrl = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 950),
  );
  bool _selfHovered = false;

  bool get _effectiveHovered =>
      widget.hovered || (widget.hoverable && _selfHovered);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncAnimations();
  }

  @override
  void didUpdateWidget(covariant NitroAnimatedIcon oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.hovered != widget.hovered ||
        oldWidget.hoverable != widget.hoverable ||
        oldWidget.active != widget.active ||
        oldWidget.busy != widget.busy ||
        oldWidget.confirmed != widget.confirmed ||
        oldWidget.isDark != widget.isDark) {
      _syncAnimations();
    }
  }

  void _syncAnimations() {
    final reduced = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (reduced) {
      _pulseCtrl.value = (_effectiveHovered || widget.active) ? 1.0 : 0.0;
      _loopCtrl.stop();
      return;
    }

    if (_effectiveHovered || widget.confirmed) {
      _pulseCtrl.forward();
    } else {
      _pulseCtrl.reverse();
    }

    if (widget.busy) {
      if (!_loopCtrl.isAnimating) {
        _loopCtrl.repeat();
      }
    } else {
      if (_loopCtrl.isAnimating) {
        _loopCtrl.stop();
        _loopCtrl.value = 0;
      }
    }
  }

  @override
  void dispose() {
    _pulseCtrl.dispose();
    _loopCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reduced = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final scaleTarget = (!reduced && (_effectiveHovered || widget.active))
        ? (_effectiveHovered ? 1.07 : 1.04)
        : 1.0;

    final child = RepaintBoundary(
      child: AnimatedScale(
        scale: scaleTarget,
        duration: reduced ? Duration.zero : const Duration(milliseconds: 190),
        curve: Curves.easeOutCubic,
        child: SizedBox(
          width: widget.size,
          height: widget.size,
          child: AnimatedBuilder(
            animation: Listenable.merge([_pulseCtrl, _loopCtrl]),
            builder: (context, _) {
              final hoverT =
                  Curves.easeOutCubic.transform(_pulseCtrl.value);
              return CustomPaint(
                painter: _NitroIconPainter(
                  kind: widget.kind,
                  hoverT: hoverT,
                  loopT: _loopCtrl.value,
                  active: widget.active,
                  busy: widget.busy,
                  confirmed: widget.confirmed,
                  isDark: widget.isDark,
                  online: widget.online,
                ),
              );
            },
          ),
        ),
      ),
    );

    if (!widget.hoverable) return child;
    return MouseRegion(
      onEnter: (_) {
        if (!_selfHovered) {
          _selfHovered = true;
          _syncAnimations();
          setState(() {});
        }
      },
      onExit: (_) {
        if (_selfHovered) {
          _selfHovered = false;
          _syncAnimations();
          setState(() {});
        }
      },
      child: child,
    );
  }
}

class _NitroIconPainter extends CustomPainter {
  const _NitroIconPainter({
    required this.kind,
    required this.hoverT,
    required this.loopT,
    required this.active,
    required this.busy,
    required this.confirmed,
    required this.isDark,
    required this.online,
  });

  final NitroIconKind kind;
  final double hoverT;
  final double loopT;
  final bool active;
  final bool busy;
  final bool confirmed;
  final bool isDark;
  final bool online;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    // Normalize coordinate space to 64x64 for crisp vector layout at any DPI.
    canvas.scale(size.width / 64.0, size.height / 64.0);

    switch (kind) {
      case NitroIconKind.dashboard:
        _paintDashboard(canvas);
        break;
      case NitroIconKind.printers:
        _paintPrinter(canvas, const Color(0xFF42CEFF), const Color(0xFF0078FF));
        break;
      case NitroIconKind.sharedFolders:
        _paintFolder(canvas, withUser: false);
        break;
      case NitroIconKind.sharedFolderUser:
        _paintFolder(canvas, withUser: true);
        break;
      case NitroIconKind.connectPhone:
        _paintConnectPhone(canvas);
        break;
      case NitroIconKind.printQueueSheet:
        _paintQueueSheet(canvas);
        break;
      case NitroIconKind.printQueueDocs:
        _paintQueueDocs(canvas);
        break;
      case NitroIconKind.wifi:
        _paintWifi(canvas);
        break;
      case NitroIconKind.settingsSlate:
        _paintGear(canvas, const Color(0xFFA6B5D8), const Color(0xFF536B9B));
        break;
      case NitroIconKind.settingsPurple:
        _paintGear(canvas, const Color(0xFFA467FF), const Color(0xFF6925ED));
        break;
      case NitroIconKind.security:
        _paintSecurity(canvas);
        break;
      case NitroIconKind.pairedDevices:
        _paintPairedDevices(canvas);
        break;
      case NitroIconKind.printDocumentWhite:
        _paintPrintWhite(canvas);
        break;
      case NitroIconKind.printDocumentViolet:
        _paintPrinter(canvas, const Color(0xFFB383FF), const Color(0xFF6B2CF5));
        break;
      case NitroIconKind.refresh:
        _paintRefresh(canvas);
        break;
      case NitroIconKind.themeToggle:
        _paintThemeToggle(canvas);
        break;
      case NitroIconKind.restart:
        _paintRestart(canvas);
        break;
      case NitroIconKind.stop:
        _paintStop(canvas);
        break;
      case NitroIconKind.copy:
        _paintCopy(canvas);
        break;
      case NitroIconKind.rotatePin:
        _paintRotatePin(canvas);
        break;
      case NitroIconKind.history:
        _paintHistory(canvas);
        break;
      case NitroIconKind.qrFrame:
        _paintQrFrame(canvas);
        break;
      case NitroIconKind.systemShares:
        _paintSystemShares(canvas);
        break;
      case NitroIconKind.clearTrash:
        _paintClearTrash(canvas);
        break;
      case NitroIconKind.softwareUpdate:
        _paintSoftwareUpdate(canvas);
        break;
    }

    canvas.restore();
  }

  Paint _gradPaint(
    Rect rect,
    Color c1,
    Color c2, {
    Alignment begin = Alignment.topLeft,
    Alignment end = Alignment.bottomRight,
  }) {
    return Paint()
      ..shader = LinearGradient(
        begin: begin,
        end: end,
        colors: [c1, c2],
      ).createShader(rect);
  }

  void _drawClayBox(
    Canvas canvas,
    RRect rrect,
    Color c1,
    Color c2, {
    Color? shadowColor,
  }) {
    final bounds = rrect.outerRect;
    final shadow = Paint()
      ..color = (shadowColor ?? c2).withValues(alpha: 0.30)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3.6);
    canvas.drawRRect(rrect.shift(const Offset(0, 2.8)), shadow);

    canvas.drawRRect(rrect, _gradPaint(bounds, c1, c2));

    // Upper-left 3D specular highlight
    final glossRect = Rect.fromLTWH(
      bounds.left + 2.5,
      bounds.top + 1.8,
      (bounds.width - 5).clamp(4, bounds.width),
      (bounds.height * 0.30).clamp(3, 8),
    );
    final gloss = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          Colors.white.withValues(alpha: 0.42),
          Colors.white.withValues(alpha: 0.0),
        ],
      ).createShader(glossRect);
    canvas.drawRRect(
      RRect.fromRectAndRadius(glossRect, Radius.circular(rrect.tlRadiusX * 0.7)),
      gloss,
    );
  }

  void _paintDashboard(Canvas canvas) {
    final cells = [
      const Rect.fromLTWH(8, 8, 21.5, 21.5),
      const Rect.fromLTWH(34.5, 8, 21.5, 21.5),
      const Rect.fromLTWH(8, 34.5, 21.5, 21.5),
      const Rect.fromLTWH(34.5, 34.5, 21.5, 21.5),
    ];
    for (var i = 0; i < cells.length; i++) {
      final stagger = ((hoverT * 1.45) - i * 0.14).clamp(0.0, 1.0);
      final lift = -1.6 * stagger;
      final rr = RRect.fromRectAndRadius(
        cells[i].shift(Offset(0, lift)),
        const Radius.circular(7),
      );
      _drawClayBox(
        canvas,
        rr,
        const Color(0xFFA467FF),
        const Color(0xFF6925ED),
      );
    }
  }

  void _paintPrinter(Canvas canvas, Color c1, Color c2) {
    // Top tray paper
    _drawClayBox(
      canvas,
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(18, 9, 28, 15),
        const Radius.circular(5.5),
      ),
      Color.lerp(c1, Colors.white, 0.18)!,
      c1,
    );

    // Body
    _drawClayBox(
      canvas,
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(7.5, 20, 49, 24.5),
        const Radius.circular(10),
      ),
      c1,
      c2,
    );

    // Status LED on printer shoulder
    final ledColor = online ? const Color(0xFF00F28A) : const Color(0xFFFF6B73);
    canvas.drawCircle(
      const Offset(48.5, 27),
      2.3,
      Paint()..color = ledColor,
    );

    // Front paper sliding out on hover or while busy printing
    final slide = busy
        ? (math.sin(loopT * math.pi * 2) * 0.5 + 0.5) * 4.0
        : hoverT * 3.0;
    _drawClayBox(
      canvas,
      RRect.fromRectAndRadius(
        Rect.fromLTWH(19.5, 34.5 + slide, 25, 19),
        const Radius.circular(5),
      ),
      Colors.white,
      const Color(0xFFDDE3FA),
      shadowColor: const Color(0xFF7D88B9),
    );
  }

  void _paintFolder(Canvas canvas, {required bool withUser}) {
    // Back tab
    final backPath = Path()
      ..moveTo(8, 18)
      ..quadraticBezierTo(8, 11, 15, 11)
      ..lineTo(24.5, 11)
      ..quadraticBezierTo(27.5, 11, 29.5, 14)
      ..lineTo(31.8, 17.5)
      ..lineTo(49, 17.5)
      ..quadraticBezierTo(56, 17.5, 56, 24.5)
      ..lineTo(56, 44)
      ..quadraticBezierTo(56, 51, 49, 51)
      ..lineTo(15, 51)
      ..quadraticBezierTo(8, 51, 8, 44)
      ..close();

    canvas.drawPath(
      backPath.shift(const Offset(0, 2.5)),
      Paint()
        ..color = const Color(0xFFFF9200).withValues(alpha: 0.28)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3.5),
    );
    canvas.drawPath(
      backPath,
      _gradPaint(
        const Rect.fromLTWH(8, 11, 48, 40),
        const Color(0xFFFFE270),
        const Color(0xFFFFA512),
      ),
    );

    // Front folder flap subtly tilts open on hover
    final lidDrop = hoverT * 2.2;
    final frontRect = Rect.fromLTWH(8, 21.5 + lidDrop, 48, 30 - lidDrop * 0.45);
    _drawClayBox(
      canvas,
      RRect.fromRectAndRadius(frontRect, const Radius.circular(9.5)),
      const Color(0xFFFFD34D),
      const Color(0xFFFF9200),
    );

    if (withUser) {
      final white = Paint()..color = Colors.white.withValues(alpha: 0.96);
      canvas.drawCircle(Offset(32, 31.5 + lidDrop * 0.5), 4.6, white);
      final shoulders = RRect.fromRectAndCorners(
        Rect.fromLTWH(23.5, 37.8 + lidDrop * 0.5, 17, 7.6),
        topLeft: const Radius.circular(8),
        topRight: const Radius.circular(8),
        bottomLeft: const Radius.circular(3.5),
        bottomRight: const Radius.circular(3.5),
      );
      canvas.drawRRect(shoulders, white);
    }
  }

  void _paintConnectPhone(Canvas canvas) {
    final shadow = Paint()
      ..color = const Color(0xFF8134FF).withValues(alpha: 0.28)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3);
    final stroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 5.4
      ..strokeCap = StrokeCap.round
      ..shader = const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [Color(0xFFC17AFF), Color(0xFF8134FF)],
      ).createShader(const Rect.fromLTWH(8, 8, 48, 48));

    final boxes = [
      RRect.fromRectAndRadius(const Rect.fromLTWH(10, 10, 18.5, 18.5), const Radius.circular(5.5)),
      RRect.fromRectAndRadius(const Rect.fromLTWH(35.5, 10, 18.5, 18.5), const Radius.circular(5.5)),
      RRect.fromRectAndRadius(const Rect.fromLTWH(10, 35.5, 18.5, 18.5), const Radius.circular(5.5)),
    ];
    for (final b in boxes) {
      canvas.drawRRect(b.shift(const Offset(0, 2)), shadow..style = PaintingStyle.stroke..strokeWidth = 5.4);
      canvas.drawRRect(b, stroke);
    }

    // Bottom-right rounded cross
    canvas.drawLine(const Offset(38.5, 38.5), const Offset(51.5, 51.5), stroke..strokeWidth = 5.8);
    canvas.drawLine(const Offset(51.5, 38.5), const Offset(38.5, 51.5), stroke);

    // Subtle scan beam sweeps vertically on hover
    if (hoverT > 0.02) {
      final y = 10 + hoverT * 44;
      final scan = Paint()
        ..color = const Color(0xFFD7A8FF).withValues(alpha: 0.72 * math.sin(hoverT * math.pi))
        ..strokeWidth = 2.6
        ..strokeCap = StrokeCap.round;
      canvas.drawLine(Offset(10, y), Offset(54, y), scan);
    }
  }

  void _paintQueueSheet(Canvas canvas) {
    final shift = busy ? math.sin(loopT * math.pi * 2) * 1.4 : hoverT * -1.8;
    _drawClayBox(
      canvas,
      RRect.fromRectAndRadius(
        Rect.fromLTWH(15, 10 + shift, 36, 42),
        const Radius.circular(10),
      ),
      const Color(0xFFFF9292),
      const Color(0xFFFF414B),
    );
    // Curled bottom lip
    _drawClayBox(
      canvas,
      RRect.fromRectAndRadius(
        Rect.fromLTWH(10, 42 + shift * 0.5, 38, 12),
        const Radius.circular(6),
      ),
      const Color(0xFFFF7A82),
      const Color(0xFFFF3A45),
    );
    final linePaint = Paint()..color = Colors.white.withValues(alpha: 0.94);
    canvas.drawRRect(
      RRect.fromRectAndRadius(Rect.fromLTWH(22, 20 + shift, 21, 4.4), const Radius.circular(2.2)),
      linePaint,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(Rect.fromLTWH(22, 29 + shift, 15, 4.4), const Radius.circular(2.2)),
      linePaint,
    );
  }

  void _paintQueueDocs(Canvas canvas) {
    final backShift = hoverT * -1.8 + (busy ? math.sin(loopT * math.pi * 2) * 1.2 : 0);
    final frontShift = hoverT * 1.2;

    _drawClayBox(
      canvas,
      RRect.fromRectAndRadius(
        Rect.fromLTWH(9.5, 15 + backShift, 34, 41),
        const Radius.circular(8.5),
      ),
      const Color(0xFF9357FF),
      const Color(0xFF6321EC),
    );
    _drawClayBox(
      canvas,
      RRect.fromRectAndRadius(
        Rect.fromLTWH(18.5, 8 + frontShift, 36, 42),
        const Radius.circular(8.5),
      ),
      const Color(0xFFB580FF),
      const Color(0xFF7738FF),
    );

    final linePaint = Paint()..color = Colors.white.withValues(alpha: 0.94);
    canvas.drawRRect(
      RRect.fromRectAndRadius(Rect.fromLTWH(25, 18 + frontShift, 22, 4.2), const Radius.circular(2.1)),
      linePaint,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(Rect.fromLTWH(25, 27 + frontShift, 16, 4.2), const Radius.circular(2.1)),
      linePaint,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(Rect.fromLTWH(25, 36 + frontShift, 20, 4.2), const Radius.circular(2.1)),
      linePaint,
    );
  }

  void _paintWifi(Canvas canvas) {
    final wave2Alpha = online ? (0.85 + 0.15 * hoverT) : 0.35;
    final shadow = Paint()
      ..color = const Color(0xFF008DFF).withValues(alpha: 0.25)
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 6.2
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2.5);

    Paint arcPaint(double alpha) => Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 6.0
      ..shader = LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [
          const Color(0xFF38D5FF).withValues(alpha: alpha),
          const Color(0xFF008DFF).withValues(alpha: alpha),
        ],
      ).createShader(const Rect.fromLTWH(10, 14, 44, 38));

    final outer = Path()..addArc(const Rect.fromLTWH(10, 16, 44, 42), -math.pi * 0.78, math.pi * 0.56);
    final mid = Path()..addArc(const Rect.fromLTWH(18.5, 24.5, 27, 27), -math.pi * 0.78, math.pi * 0.56);

    canvas.drawPath(outer.shift(const Offset(0, 2)), shadow);
    canvas.drawPath(outer, arcPaint(wave2Alpha));
    canvas.drawPath(mid.shift(const Offset(0, 2)), shadow);
    canvas.drawPath(mid, arcPaint(1.0));

    canvas.drawCircle(
      const Offset(32, 48.5),
      5.2,
      Paint()
        ..color = const Color(0xFF008DFF).withValues(alpha: 0.28)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2.5),
    );
    canvas.drawCircle(
      const Offset(32, 46.5),
      5.2,
      _gradPaint(
        Rect.fromCircle(center: const Offset(32, 46.5), radius: 5.2),
        const Color(0xFF38D5FF),
        const Color(0xFF008DFF),
      ),
    );
  }

  void _paintGear(Canvas canvas, Color c1, Color c2) {
    canvas.save();
    canvas.translate(32, 32);
    canvas.rotate(hoverT * (math.pi / 4.0)); // 45-deg smooth spin on hover

    const teeth = 7;
    const outerR = 23.0;
    const innerR = 17.0;
    final path = Path();
    for (var i = 0; i < teeth * 2; i++) {
      final r = i.isEven ? outerR : innerR;
      final angle = (i * math.pi) / teeth - math.pi / 2;
      final nextAngle = ((i + 1) * math.pi) / teeth - math.pi / 2;
      final midAngle = (angle + nextAngle) / 2;
      final p1 = Offset(math.cos(angle) * r, math.sin(angle) * r);
      final p2 = Offset(math.cos(midAngle) * r, math.sin(midAngle) * r);
      if (i == 0) {
        path.moveTo(p1.dx, p1.dy);
      } else {
        path.quadraticBezierTo(p1.dx, p1.dy, p2.dx, p2.dy);
      }
    }
    path.close();

    // Combine hole with outer path using evenOdd
    final gearWithHole = Path()
      ..addPath(path, Offset.zero)
      ..addOval(Rect.fromCircle(center: Offset.zero, radius: 7.4))
      ..fillType = PathFillType.evenOdd;

    canvas.drawPath(
      gearWithHole.shift(const Offset(0, 2.4)),
      Paint()
        ..color = c2.withValues(alpha: 0.28)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3),
    );
    canvas.drawPath(
      gearWithHole,
      _gradPaint(const Rect.fromLTWH(-23, -23, 46, 46), c1, c2),
    );
    canvas.restore();
  }

  void _paintSecurity(Canvas canvas) {
    final lift = hoverT * -1.8;
    final shield = Path()
      ..moveTo(32, 7.5 + lift)
      ..lineTo(50.5, 14.8 + lift)
      ..lineTo(50.5, 29.5 + lift)
      ..cubicTo(50.5, 42.5 + lift, 42.5, 51.8 + lift, 32, 56.2 + lift)
      ..cubicTo(21.5, 51.8 + lift, 13.5, 42.5 + lift, 13.5, 29.5 + lift)
      ..lineTo(13.5, 14.8 + lift)
      ..close();

    canvas.drawPath(
      shield.shift(const Offset(0, 2.6)),
      Paint()
        ..color = const Color(0xFF00B99C).withValues(alpha: 0.32)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3.2),
    );
    canvas.drawPath(
      shield,
      _gradPaint(
        Rect.fromLTWH(13.5, 7.5 + lift, 37, 49),
        const Color(0xFF49F4D1),
        const Color(0xFF00B99C),
      ),
    );

    // Checkmark scales slightly on hover
    final check = Path()
      ..moveTo(22.5, 32 + lift)
      ..lineTo(29.3, 38.8 + lift)
      ..lineTo(42.5, 24.8 + lift);
    canvas.drawPath(
      check,
      Paint()
        ..color = Colors.white
        ..style = PaintingStyle.stroke
        ..strokeWidth = 5.2
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
  }

  void _paintPairedDevices(Canvas canvas) {
    final phoneForward = hoverT * 2.0;
    // Monitor
    _drawClayBox(
      canvas,
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(7.5, 12.5, 38.5, 29.5),
        const Radius.circular(7),
      ),
      const Color(0xFF67FFE0),
      const Color(0xFF00C8AD),
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(12, 17, 29.5, 20.5),
        const Radius.circular(4.5),
      ),
      Paint()..color = Colors.white.withValues(alpha: 0.28),
    );
    _drawClayBox(
      canvas,
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(19, 43.5, 15.5, 4.5),
        const Radius.circular(2.2),
      ),
      const Color(0xFF56F4D6),
      const Color(0xFF00B8A0),
    );

    // Foreground Smartphone
    final phoneRRect = RRect.fromRectAndRadius(
      Rect.fromLTWH(34.5 + phoneForward * 0.5, 22 - phoneForward * 0.5, 21.5, 32.5),
      const Radius.circular(6.5),
    );
    canvas.drawRRect(
      phoneRRect.inflate(1.6),
      Paint()..color = Colors.white.withValues(alpha: isDark ? 0.22 : 0.92),
    );
    _drawClayBox(
      canvas,
      phoneRRect,
      const Color(0xFF67FFE0),
      const Color(0xFF00BFA4),
    );
    canvas.drawCircle(
      Offset(45.2 + phoneForward * 0.5, 49.5 - phoneForward * 0.5),
      2.3,
      Paint()..color = Colors.white,
    );
  }

  void _paintPrintWhite(Canvas canvas) {
    final white = Paint()..color = Colors.white.withValues(alpha: 0.95);
    final softWhite = Paint()..color = Colors.white.withValues(alpha: 0.80);
    canvas.drawRRect(
      RRect.fromRectAndRadius(const Rect.fromLTWH(18, 10, 28, 14), const Radius.circular(4.5)),
      softWhite,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(const Rect.fromLTWH(8.5, 21, 47, 23), const Radius.circular(8.5)),
      white,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(const Rect.fromLTWH(19, 36.5, 26, 17), const Radius.circular(4.5)),
      Paint()..color = const Color(0xFFF3EEFF),
    );
  }

  void _paintRefresh(Canvas canvas) {
    canvas.save();
    canvas.translate(32, 32);
    final angle = busy
        ? loopT * math.pi * 2
        : hoverT * (math.pi * 0.45);
    canvas.rotate(angle);

    final stroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 6.0
      ..strokeCap = StrokeCap.round
      ..shader = const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [Color(0xFF42C9FF), Color(0xFF008CFF)],
      ).createShader(const Rect.fromLTWH(-20, -20, 40, 40));

    canvas.drawArc(const Rect.fromLTWH(-18, -18, 36, 36), -math.pi * 0.92, math.pi * 0.72, false, stroke);
    canvas.drawArc(const Rect.fromLTWH(-18, -18, 36, 36), math.pi * 0.08, math.pi * 0.72, false, stroke);

    final fill = Paint()
      ..color = const Color(0xFF008CFF)
      ..style = PaintingStyle.fill;
    final topArrow = Path()
      ..moveTo(19, -15)
      ..lineTo(20, -3)
      ..lineTo(8, -5)
      ..close();
    final botArrow = Path()
      ..moveTo(-19, 15)
      ..lineTo(-20, 3)
      ..lineTo(-8, 5)
      ..close();
    canvas.drawPath(topArrow, fill);
    canvas.drawPath(botArrow, fill);
    canvas.restore();
  }

  void _paintThemeToggle(Canvas canvas) {
    if (isDark) {
      // Smooth golden-indigo crescent moon for dark mode button
      final moon = Path()
        ..moveTo(41, 13.5)
        ..cubicTo(30, 15, 22.5, 24, 23, 34.5)
        ..cubicTo(23.5, 44.5, 32, 52, 42.5, 52)
        ..cubicTo(46.5, 52, 50, 50.8, 53, 48.5)
        ..cubicTo(47.5, 53.5, 40.5, 56, 33, 55)
        ..cubicTo(21, 53.5, 11.8, 43, 12, 30.5)
        ..cubicTo(12.2, 19, 20.5, 10, 31.8, 8.5)
        ..close();
      canvas.drawPath(
        moon,
        _gradPaint(
          const Rect.fromLTWH(12, 8.5, 41, 47),
          const Color(0xFF9EB4FF),
          const Color(0xFF5D74EB),
        ),
      );
      return;
    }

    canvas.save();
    canvas.translate(32, 32);
    canvas.rotate(hoverT * 0.35);

    canvas.drawCircle(
      const Offset(0, 2),
      11.5,
      Paint()
        ..color = const Color(0xFFFF9D00).withValues(alpha: 0.32)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3),
    );
    canvas.drawCircle(
      Offset.zero,
      11.2,
      _gradPaint(
        Rect.fromCircle(center: Offset.zero, radius: 11.2),
        const Color(0xFFFFE065),
        const Color(0xFFFF9D00),
      ),
    );

    final rayPaint = _gradPaint(
      const Rect.fromLTWH(-25, -25, 50, 50),
      const Color(0xFFFFE065),
      const Color(0xFFFF9D00),
    );
    for (var i = 0; i < 8; i++) {
      canvas.save();
      canvas.rotate((i * math.pi) / 4);
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          const Rect.fromLTWH(-2.4, -24.5, 4.8, 8.5),
          const Radius.circular(2.4),
        ),
        rayPaint,
      );
      canvas.restore();
    }
    canvas.restore();
  }

  void _paintRestart(Canvas canvas) {
    final ring = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 6.2
      ..strokeCap = StrokeCap.round
      ..shader = const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [Color(0xFF4DE8C2), Color(0xFF00B89C)],
      ).createShader(const Rect.fromLTWH(12, 10, 40, 45));

    canvas.drawArc(
      const Rect.fromLTWH(12, 15, 40, 40),
      -math.pi * 0.25,
      math.pi * 1.50,
      false,
      ring,
    );
    _drawClayBox(
      canvas,
      RRect.fromRectAndRadius(
        Rect.fromLTWH(28.8, 9 - hoverT * 1.2, 6.4, 21.5),
        const Radius.circular(3.2),
      ),
      const Color(0xFF4DE8C2),
      const Color(0xFF00B89C),
    );
  }

  void _paintStop(Canvas canvas) {
    _drawClayBox(
      canvas,
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(11.5, 11.5, 41, 41),
        const Radius.circular(13),
      ),
      const Color(0xFFFF8686),
      const Color(0xFFFF4646),
    );
    final innerInset = hoverT * 1.0;
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(24 + innerInset * 0.5, 24 + innerInset * 0.5, 16 - innerInset, 16 - innerInset),
        const Radius.circular(4.2),
      ),
      Paint()..color = Colors.white,
    );
  }

  void _paintCopy(Canvas canvas) {
    if (confirmed) {
      final check = Path()
        ..moveTo(16, 33)
        ..lineTo(27.5, 44.5)
        ..lineTo(48.5, 21.5);
      canvas.drawPath(
        check,
        Paint()
          ..color = const Color(0xFF00C98D)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 6.2
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round,
      );
      return;
    }

    final stroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 5.0
      ..color = const Color(0xFF783BFF);
    canvas.drawRRect(
      RRect.fromRectAndRadius(const Rect.fromLTWH(12, 18, 27, 34), const Radius.circular(7)),
      stroke,
    );
    _drawClayBox(
      canvas,
      RRect.fromRectAndRadius(
        Rect.fromLTWH(24 + hoverT * 1.2, 10 - hoverT * 1.2, 27, 34),
        const Radius.circular(7),
      ),
      const Color(0xFFA467FF),
      const Color(0xFF6925ED),
    );
  }

  void _paintRotatePin(Canvas canvas) {
    canvas.save();
    canvas.translate(32, 32);
    canvas.rotate(busy ? loopT * math.pi * 2 : hoverT * 0.7);
    final stroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 5.8
      ..strokeCap = StrokeCap.round
      ..shader = const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [Color(0xFFA467FF), Color(0xFF6925ED)],
      ).createShader(const Rect.fromLTWH(-20, -20, 40, 40));

    canvas.drawArc(const Rect.fromLTWH(-18, -18, 36, 36), -math.pi * 0.25, math.pi * 1.48, false, stroke);
    final arrow = Path()
      ..moveTo(19, -20)
      ..lineTo(19, -7)
      ..lineTo(6, -9)
      ..close();
    canvas.drawPath(arrow, Paint()..color = const Color(0xFF783BFF));
    canvas.restore();
  }

  void _paintHistory(Canvas canvas) {
    final stroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 5.4
      ..strokeCap = StrokeCap.round
      ..color = const Color(0xFF783BFF);

    canvas.drawArc(
      const Rect.fromLTWH(12, 12, 40, 40),
      -math.pi * 0.75,
      math.pi * 1.65,
      false,
      stroke,
    );
    final arrow = Path()
      ..moveTo(11, 22)
      ..lineTo(14, 11)
      ..lineTo(24, 15)
      ..close();
    canvas.drawPath(arrow, Paint()..color = const Color(0xFF783BFF));

    canvas.save();
    canvas.translate(32, 32);
    canvas.rotate(hoverT * 0.25);
    canvas.drawLine(Offset.zero, const Offset(0, -10), stroke..strokeWidth = 4.6);
    canvas.drawLine(Offset.zero, const Offset(8, 5), stroke);
    canvas.restore();
  }

  void _paintQrFrame(Canvas canvas) {
    final p = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 5.2
      ..strokeCap = StrokeCap.round
      ..color = const Color(0xFF783BFF);
    // Corner brackets + inner grid dots matching "Show full QR" icon
    final corners = [
      Path()..moveTo(10, 22)..lineTo(10, 12)..quadraticBezierTo(10, 10, 12, 10)..lineTo(22, 10),
      Path()..moveTo(42, 10)..lineTo(52, 10)..quadraticBezierTo(54, 10, 54, 12)..lineTo(54, 22),
      Path()..moveTo(10, 42)..lineTo(10, 52)..quadraticBezierTo(10, 54, 12, 54)..lineTo(22, 54),
      Path()..moveTo(42, 54)..lineTo(52, 54)..quadraticBezierTo(54, 54, 54, 52)..lineTo(54, 42),
    ];
    for (final c in corners) {
      canvas.drawPath(c, p);
    }
    final fill = Paint()..color = const Color(0xFF783BFF);
    canvas.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(20, 20, 9, 9), const Radius.circular(2.5)), fill);
    canvas.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(35, 20, 9, 9), const Radius.circular(2.5)), fill);
    canvas.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(20, 35, 9, 9), const Radius.circular(2.5)), fill);
    canvas.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(35, 35, 9, 9), const Radius.circular(2.5)), fill);
  }

  void _paintSystemShares(Canvas canvas) {
    final connector = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 4.6
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..color = const Color(0xFF2889FF);

    final tree = Path()
      ..moveTo(32, 23)
      ..lineTo(32, 33)
      ..moveTo(18, 43)
      ..lineTo(18, 35)
      ..quadraticBezierTo(18, 33, 20, 33)
      ..lineTo(44, 33)
      ..quadraticBezierTo(46, 33, 46, 35)
      ..lineTo(46, 43);
    canvas.drawPath(tree, connector);

    _drawClayBox(
      canvas,
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(24.5, 9.5, 15, 14),
        const Radius.circular(4.5),
      ),
      const Color(0xFF56D4FF),
      const Color(0xFF0078FF),
    );
    _drawClayBox(
      canvas,
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(10.5, 40.5, 15, 14),
        const Radius.circular(4.5),
      ),
      const Color(0xFF4CCFFF),
      const Color(0xFF0078FF),
    );
    _drawClayBox(
      canvas,
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(38.5, 40.5, 15, 14),
        const Radius.circular(4.5),
      ),
      const Color(0xFF4CCFFF),
      const Color(0xFF0078FF),
    );
  }

  void _paintClearTrash(Canvas canvas) {
    // Soft ambient contact shadow beneath the 3D bin
    canvas.drawOval(
      const Rect.fromLTWH(16, 52.5, 32, 6.5),
      Paint()
        ..color = const Color(0xFFDF293D).withValues(alpha: 0.26)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3.2),
    );

    // Sculpted 3D coral-red bin body
    final bodyRRect = RRect.fromRectAndCorners(
      const Rect.fromLTWH(16.5, 23.5, 31, 31.5),
      topLeft: const Radius.circular(4.5),
      topRight: const Radius.circular(4.5),
      bottomLeft: const Radius.circular(10),
      bottomRight: const Radius.circular(10),
    );
    canvas.drawRRect(
      bodyRRect,
      _gradPaint(
        bodyRRect.outerRect,
        const Color(0xFFFF868E),
        const Color(0xFFDF293D),
      ),
    );

    // Specular highlight along left edge
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(18.5, 25.5, 5.2, 25.0),
        const Radius.circular(2.6),
      ),
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Colors.white.withValues(alpha: 0.38),
            Colors.white.withValues(alpha: 0.0),
          ],
        ).createShader(const Rect.fromLTWH(18.5, 25.5, 5.2, 25.0)),
    );

    // Recessed glossy white ribs
    final ribPaint = Paint()..color = Colors.white.withValues(alpha: 0.88);
    for (final x in const [24.0, 30.2, 36.4]) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(x, 30.0, 3.4, 18.5),
          const Radius.circular(1.7),
        ),
        ribPaint,
      );
    }

    // Articulated lid + handle with smooth hover tilt
    canvas.save();
    final liftY = -5.4 * hoverT;
    final tiltRad = -0.32 * hoverT;
    canvas.translate(14.0, 20.0 + liftY);
    canvas.rotate(tiltRad);
    canvas.translate(-14.0, -20.0);

    canvas.drawRRect(
      RRect.fromRectAndCorners(
        const Rect.fromLTWH(25.5, 9.5, 13.0, 6.0),
        topLeft: const Radius.circular(4),
        topRight: const Radius.circular(4),
      ),
      Paint()
        ..color = const Color(0xFFDF293D)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3.4,
    );

    final lidRRect = RRect.fromRectAndRadius(
      const Rect.fromLTWH(12.5, 14.8, 39.0, 6.8),
      const Radius.circular(3.4),
    );
    canvas.drawRRect(
      lidRRect,
      _gradPaint(
        lidRRect.outerRect,
        const Color(0xFFFFA5AC),
        const Color(0xFFE63044),
      ),
    );
    canvas.restore();
  }

  void _paintSoftwareUpdate(Canvas canvas) {
    _drawClayBox(
      canvas,
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(8, 8, 48, 48),
        const Radius.circular(16),
      ),
      const Color(0xFF9F63FF),
      const Color(0xFF5D26F2),
    );

    final arrowShift = 1.6 * math.sin(hoverT * math.pi);
    final p = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.stroke
      ..strokeWidth = 4.2
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    canvas.drawLine(
      Offset(32, 18.5 + arrowShift),
      Offset(32, 36.5 + arrowShift),
      p,
    );
    canvas.drawPath(
      Path()
        ..moveTo(24.5, 30.0 + arrowShift)
        ..lineTo(32, 37.5 + arrowShift)
        ..lineTo(39.5, 30.0 + arrowShift),
      p,
    );
    canvas.drawPath(
      Path()
        ..moveTo(20, 41.5)
        ..lineTo(20, 45.5)
        ..lineTo(44, 45.5)
        ..lineTo(44, 41.5),
      p,
    );
  }

  @override
  bool shouldRepaint(covariant _NitroIconPainter oldDelegate) =>
      oldDelegate.kind != kind ||
      oldDelegate.hoverT != hoverT ||
      oldDelegate.loopT != loopT ||
      oldDelegate.active != active ||
      oldDelegate.busy != busy ||
      oldDelegate.confirmed != confirmed ||
      oldDelegate.isDark != isDark ||
      oldDelegate.online != online;
}

/// Large 3D lavender printer illustration used in the calm "No print jobs yet"
/// state inside Recent Print Activity (animates gently when active printing).
class NitroEmptyPrinter3DIllustration extends StatefulWidget {
  const NitroEmptyPrinter3DIllustration({
    super.key,
    this.size = 104,
    this.isPrinting = false,
  });

  final double size;
  final bool isPrinting;

  @override
  State<NitroEmptyPrinter3DIllustration> createState() =>
      _NitroEmptyPrinter3DIllustrationState();
}

class _NitroEmptyPrinter3DIllustrationState
    extends State<NitroEmptyPrinter3DIllustration>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1200),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(covariant NitroEmptyPrinter3DIllustration oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.isPrinting != widget.isPrinting) _sync();
  }

  void _sync() {
    final reduced = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (widget.isPrinting && !reduced) {
      if (!_ctrl.isAnimating) _ctrl.repeat();
    } else {
      _ctrl.stop();
      _ctrl.value = 0;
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
            painter: _EmptyPrinterIllustrationPainter(
              progress: _ctrl.value,
              isPrinting: widget.isPrinting,
            ),
          ),
        ),
      ),
    );
  }
}

class _EmptyPrinterIllustrationPainter extends CustomPainter {
  const _EmptyPrinterIllustrationPainter({
    required this.progress,
    required this.isPrinting,
  });

  final double progress;
  final bool isPrinting;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 96.0, size.height / 96.0);

    // Soft lavender floor contact shadow
    canvas.drawOval(
      const Rect.fromLTWH(14, 72, 68, 12),
      Paint()
        ..color = const Color(0xFF7D88B9).withValues(alpha: 0.24)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5),
    );

    // Top paper stack
    final topPaperRect = RRect.fromRectAndRadius(
      const Rect.fromLTWH(28, 12, 40, 22),
      const Radius.circular(7),
    );
    canvas.drawRRect(
      topPaperRect,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Colors.white, Color(0xFFDFE4FB)],
        ).createShader(topPaperRect.outerRect),
    );

    // Lavender 3D Printer body
    final bodyRect = RRect.fromRectAndRadius(
      const Rect.fromLTWH(12, 29, 72, 36),
      const Radius.circular(14),
    );
    canvas.drawRRect(
      bodyRect.shift(const Offset(0, 4)),
      Paint()
        ..color = const Color(0xFF6B77F5).withValues(alpha: 0.26)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5),
    );
    canvas.drawRRect(
      bodyRect,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFFB5BFFF), Color(0xFF7884FA)],
        ).createShader(bodyRect.outerRect),
    );

    // Upper-left specular highlight on printer casing
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(17, 32, 44, 6),
        const Radius.circular(3),
      ),
      Paint()..color = Colors.white.withValues(alpha: 0.32),
    );

    // Recessed front paper output slot
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(23, 47, 50, 9),
        const Radius.circular(4.5),
      ),
      Paint()..color = const Color(0xFF5461DB).withValues(alpha: 0.45),
    );

    // Glowing bright green LED on right side
    canvas.drawCircle(
      const Offset(71, 41),
      6.0,
      Paint()
        ..color = const Color(0xFF00F279).withValues(alpha: 0.35)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3),
    );
    canvas.drawCircle(
      const Offset(71, 41),
      3.8,
      Paint()..color = const Color(0xFF00F279),
    );

    // Printed page emerging cleanly from slot
    final shift = isPrinting ? math.sin(progress * math.pi * 2) * 3.5 : 0.0;
    final outPaper = RRect.fromRectAndRadius(
      Rect.fromLTWH(28, 51 + shift, 40, 27),
      const Radius.circular(7),
    );
    canvas.drawRRect(
      outPaper.shift(const Offset(0, 3)),
      Paint()
        ..color = const Color(0xFF7D88B9).withValues(alpha: 0.25)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3),
    );
    canvas.drawRRect(
      outPaper,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Colors.white, Color(0xFFE3E7FC)],
        ).createShader(outPaper.outerRect),
    );

    // Two subtle text bars on output paper
    final barPaint = Paint()..color = const Color(0xFFB5BEEF);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(35, 60 + shift, 26, 3.8),
        const Radius.circular(1.9),
      ),
      barPaint,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(35, 67 + shift, 19, 3.8),
        const Radius.circular(1.9),
      ),
      barPaint,
    );

    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _EmptyPrinterIllustrationPainter oldDelegate) =>
      oldDelegate.progress != progress || oldDelegate.isPrinting != isPrinting;
}

/// Custom 3D shared-folder ecosystem illustration matching the Windows Shared Folders
/// reference card (monitor + dotted network links + golden share folder + shield + phone).
class NitroEmptyShare3DIllustration extends StatelessWidget {
  const NitroEmptyShare3DIllustration({super.key, this.width = 250});

  final double width;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return RepaintBoundary(
      child: SizedBox(
        width: width,
        height: width * 0.60,
        child: CustomPaint(
          painter: _EmptyShareIllustrationPainter(isDark: isDark),
        ),
      ),
    );
  }
}

class _EmptyShareIllustrationPainter extends CustomPainter {
  const _EmptyShareIllustrationPainter({required this.isDark});

  final bool isDark;

  Paint _grad(Rect rect, Color c1, Color c2) => Paint()
    ..shader = LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: [c1, c2],
    ).createShader(rect);

  void _drawDottedArc(
    Canvas canvas,
    Offset p0,
    Offset ctrl,
    Offset p1,
    Color color,
  ) {
    const steps = 11;
    final dotPaint = Paint()..color = color;
    for (var i = 1; i < steps; i++) {
      final t = i / steps;
      final inv = 1.0 - t;
      final x = inv * inv * p0.dx + 2 * inv * t * ctrl.dx + t * t * p1.dx;
      final y = inv * inv * p0.dy + 2 * inv * t * ctrl.dy + t * t * p1.dy;
      canvas.drawCircle(Offset(x, y), 1.65, dotPaint);
    }
  }

  void _drawSparkle(Canvas canvas, Offset center, double r, Color color) {
    final path = Path()
      ..moveTo(center.dx, center.dy - r)
      ..quadraticBezierTo(center.dx, center.dy, center.dx + r, center.dy)
      ..quadraticBezierTo(center.dx, center.dy, center.dx, center.dy + r)
      ..quadraticBezierTo(center.dx, center.dy, center.dx - r, center.dy)
      ..quadraticBezierTo(center.dx, center.dy, center.dx, center.dy - r)
      ..close();
    canvas.drawPath(path, Paint()..color = color);
  }

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 250.0, size.height / 150.0);

    final shadowTint =
        isDark ? Colors.black.withValues(alpha: 0.42) : const Color(0xFF7D88B9).withValues(alpha: 0.24);
    final floorPaint = Paint()
      ..color = shadowTint
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5.5);

    // Subtle floor shadows under monitor, central folder, and phone
    canvas.drawOval(const Rect.fromLTWH(20, 114, 42, 10), floorPaint);
    canvas.drawOval(const Rect.fromLTWH(82, 115, 86, 13), floorPaint);
    canvas.drawOval(const Rect.fromLTWH(187, 112, 34, 10), floorPaint);

    // Curved dotted connection arcs
    final arcColor = isDark
        ? const Color(0xFFB39DFF).withValues(alpha: 0.55)
        : const Color(0xFFB5A3FF);
    _drawDottedArc(
      canvas,
      const Offset(52, 74),
      const Offset(70, 56),
      const Offset(94, 58),
      arcColor,
    );
    _drawDottedArc(
      canvas,
      const Offset(156, 56),
      const Offset(180, 54),
      const Offset(196, 70),
      arcColor,
    );

    // Floating 4-point lavender sparkles
    final sparkleColor = isDark
        ? const Color(0xFFC2AFFF).withValues(alpha: 0.60)
        : const Color(0xFFC9B8FF);
    _drawSparkle(canvas, const Offset(82, 42), 5.2, sparkleColor);
    _drawSparkle(canvas, const Offset(171, 36), 5.8, sparkleColor);
    _drawSparkle(canvas, const Offset(185, 86), 3.8, sparkleColor);
    _drawSparkle(canvas, const Offset(66, 98), 3.5, sparkleColor);

    // 1. Left: 3D Blue Desktop Monitor
    canvas.save();
    canvas.translate(41, 92);
    canvas.rotate(-0.08);
    // Stand neck + base
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(-4.5, 11, 9, 9),
        const Radius.circular(3),
      ),
      _grad(
        const Rect.fromLTWH(-4.5, 11, 9, 9),
        const Color(0xFF42CEFF),
        const Color(0xFF0072F5),
      ),
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(-12, 18, 24, 5.5),
        const Radius.circular(2.75),
      ),
      _grad(
        const Rect.fromLTWH(-12, 18, 24, 5.5),
        const Color(0xFF5CE0FF),
        const Color(0xFF0078FF),
      ),
    );
    // Monitor frame
    final monRect = RRect.fromRectAndRadius(
      const Rect.fromLTWH(-21, -18, 42, 31),
      const Radius.circular(7),
    );
    canvas.drawRRect(
      monRect,
      _grad(
        monRect.outerRect,
        const Color(0xFF56D4FF),
        const Color(0xFF0072F5),
      ),
    );
    // Inner light screen
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(-17, -14, 34, 21.5),
        const Radius.circular(4.5),
      ),
      _grad(
        const Rect.fromLTWH(-17, -14, 34, 21.5),
        const Color(0xFFD9F3FF),
        const Color(0xFF7FD7FF),
      ),
    );
    canvas.restore();

    // 2. Center: Two Floating Documents inside Folder
    void drawDoc(double cx, double cy, double angle, Color lineTint) {
      canvas.save();
      canvas.translate(cx, cy);
      canvas.rotate(angle);
      final doc = RRect.fromRectAndRadius(
        const Rect.fromLTWH(-16, -24, 32, 42),
        const Radius.circular(6),
      );
      canvas.drawRRect(
        doc.shift(const Offset(0, 2)),
        Paint()
          ..color = const Color(0xFF8B96C8).withValues(alpha: 0.22)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2.5),
      );
      canvas.drawRRect(
        doc,
        _grad(
          doc.outerRect,
          Colors.white,
          const Color(0xFFE3E7FC),
        ),
      );
      final barPaint = Paint()..color = lineTint;
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          const Rect.fromLTWH(-10, -15, 19, 3.4),
          const Radius.circular(1.7),
        ),
        barPaint,
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          const Rect.fromLTWH(-10, -8.5, 14, 3.4),
          const Radius.circular(1.7),
        ),
        barPaint,
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          const Rect.fromLTWH(-10, -2, 17, 3.4),
          const Radius.circular(1.7),
        ),
        barPaint,
      );
      canvas.restore();
    }

    drawDoc(114, 41, -0.18, const Color(0xFFB5BEF5));
    drawDoc(136, 44, 0.14, const Color(0xFFC2C9FA));

    // 3. Center: Golden-Orange 3D Folder
    final backFolder = Path()
      ..moveTo(86, 51)
      ..quadraticBezierTo(86, 42, 95, 42)
      ..lineTo(110, 42)
      ..quadraticBezierTo(115, 42, 118, 47)
      ..lineTo(121, 51)
      ..lineTo(154, 51)
      ..quadraticBezierTo(163, 51, 163, 60)
      ..lineTo(163, 108)
      ..quadraticBezierTo(163, 118, 153, 118)
      ..lineTo(96, 118)
      ..quadraticBezierTo(86, 118, 86, 108)
      ..close();
    canvas.drawPath(
      backFolder.shift(const Offset(0, 3)),
      Paint()
        ..color = const Color(0xFFFF9200).withValues(alpha: 0.25)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4),
    );
    canvas.drawPath(
      backFolder,
      _grad(
        const Rect.fromLTWH(86, 42, 77, 76),
        const Color(0xFFFFDF66),
        const Color(0xFFFF9C0B),
      ),
    );

    // Front folder flap (tilted forward gently like open 3D folder)
    final frontFlap = Path()
      ..moveTo(88, 66)
      ..quadraticBezierTo(88, 57, 98, 57)
      ..lineTo(155, 57)
      ..quadraticBezierTo(165, 57, 164, 67)
      ..lineTo(160, 109)
      ..quadraticBezierTo(159, 118, 149, 118)
      ..lineTo(97, 118)
      ..quadraticBezierTo(88, 118, 88, 109)
      ..close();
    canvas.drawPath(
      frontFlap,
      _grad(
        const Rect.fromLTWH(88, 57, 76, 61),
        const Color(0xFFFFDA58),
        const Color(0xFFFF8F00),
      ),
    );
    // Specular rim on top of front flap
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(94, 60, 56, 4.5),
        const Radius.circular(2.25),
      ),
      Paint()..color = Colors.white.withValues(alpha: 0.32),
    );

    // White 3-node share glyph on front folder flap
    final shareStroke = Paint()
      ..color = Colors.white.withValues(alpha: 0.96)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3.2
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(const Offset(118, 88), const Offset(133, 79), shareStroke);
    canvas.drawLine(const Offset(118, 88), const Offset(133, 97), shareStroke);
    final shareNode = Paint()..color = Colors.white;
    canvas.drawCircle(const Offset(118, 88), 4.2, shareNode);
    canvas.drawCircle(const Offset(133, 79), 4.2, shareNode);
    canvas.drawCircle(const Offset(133, 97), 4.2, shareNode);

    // 4. Front-Right: 3D Mint-Emerald Security Shield with Checkmark
    final shieldPath = Path()
      ..moveTo(159, 86)
      ..lineTo(175, 92)
      ..lineTo(175, 104)
      ..cubicTo(175, 115, 168, 123, 159, 127)
      ..cubicTo(150, 123, 143, 115, 143, 104)
      ..lineTo(143, 92)
      ..close();
    canvas.drawPath(
      shieldPath.shift(const Offset(0, 2.5)),
      Paint()
        ..color = const Color(0xFF00B99C).withValues(alpha: 0.30)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3.5),
    );
    canvas.drawPath(
      shieldPath,
      _grad(
        const Rect.fromLTWH(143, 86, 32, 41),
        const Color(0xFF56F8D7),
        const Color(0xFF00B99C),
      ),
    );
    final checkPath = Path()
      ..moveTo(152, 106)
      ..lineTo(157, 111)
      ..lineTo(166.5, 100.5);
    canvas.drawPath(
      checkPath,
      Paint()
        ..color = Colors.white
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3.5
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );

    // 5. Right: 3D Purple Smartphone
    canvas.save();
    canvas.translate(205, 89);
    canvas.rotate(0.11);
    final phoneOuter = RRect.fromRectAndRadius(
      const Rect.fromLTWH(-14.5, -24, 29, 48),
      const Radius.circular(7.5),
    );
    canvas.drawRRect(
      phoneOuter,
      _grad(
        phoneOuter.outerRect,
        const Color(0xFFBD83FF),
        const Color(0xFF6B28F5),
      ),
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(-11, -19.5, 22, 37.5),
        const Radius.circular(4.5),
      ),
      _grad(
        const Rect.fromLTWH(-11, -19.5, 22, 37.5),
        const Color(0xFFF0E9FF),
        const Color(0xFFCBB6FF),
      ),
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(-4.5, -17, 9, 2.2),
        const Radius.circular(1.1),
      ),
      Paint()..color = const Color(0xFF8C59FF).withValues(alpha: 0.45),
    );
    canvas.drawCircle(
      const Offset(0, 20.5),
      1.8,
      Paint()..color = Colors.white.withValues(alpha: 0.85),
    );
    canvas.restore();

    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _EmptyShareIllustrationPainter oldDelegate) =>
      oldDelegate.isDark != isDark;
}

/// Service status badge pill with calm breathing glow around the green dot when running.
class NitroServiceStatusPill extends StatefulWidget {
  const NitroServiceStatusPill({
    super.key,
    required this.running,
    required this.label,
  });

  final bool running;
  final String label;

  @override
  State<NitroServiceStatusPill> createState() => _NitroServiceStatusPillState();
}

class _NitroServiceStatusPillState extends State<NitroServiceStatusPill>
    with SingleTickerProviderStateMixin {
  late final AnimationController _glowCtrl = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2200),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(covariant NitroServiceStatusPill oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.running != widget.running) _sync();
  }

  void _sync() {
    final reduced = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (widget.running && !reduced) {
      if (!_glowCtrl.isAnimating) _glowCtrl.repeat(reverse: true);
    } else {
      _glowCtrl.stop();
      _glowCtrl.value = 0;
    }
  }

  @override
  void dispose() {
    _glowCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final dotColor =
        widget.running ? const Color(0xFF00D99A) : const Color(0xFFFF6068);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 9),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1B2138) : const Color(0xFFEEF0FA),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: isDark
              ? const [Color(0xFF212842), Color(0xFF1B2138)]
              : const [Color(0xFFF6F7FE), Color(0xFFEEF0FA)],
        ),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(
          color: isDark
              ? Colors.white.withValues(alpha: 0.065)
              : Colors.white.withValues(alpha: 0.80),
          width: 0.9,
        ),
        boxShadow: isDark
            ? [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.32),
                  blurRadius: 10,
                  offset: const Offset(3, 4),
                ),
              ]
            : [
                BoxShadow(
                  color: const Color(0xFF737DAF).withValues(alpha: 0.18),
                  blurRadius: 14,
                  offset: const Offset(4, 6),
                ),
              ],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          AnimatedBuilder(
            animation: _glowCtrl,
            builder: (_, __) {
              final glowAlpha =
                  widget.running ? (0.30 + _glowCtrl.value * 0.40) : 0.25;
              final spread = widget.running ? (2.0 + _glowCtrl.value * 3.0) : 1.5;
              return Container(
                width: 10,
                height: 10,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: dotColor,
                  boxShadow: [
                    BoxShadow(
                      color: dotColor.withValues(alpha: glowAlpha),
                      blurRadius: 8,
                      spreadRadius: spread,
                    ),
                  ],
                ),
              );
            },
          ),
          const SizedBox(width: 9),
          Text(
            widget.label,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: isDark ? const Color(0xFFF1F5FF) : const Color(0xFF101B49),
            ),
          ),
        ],
      ),
    );
  }
}
