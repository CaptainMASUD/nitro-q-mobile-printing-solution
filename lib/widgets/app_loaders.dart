import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../theme/app_theme.dart';

/// Custom animated printer emblem with soft orbital arc and paper-feed motion.
///
/// Designed for startup loading, print job submission overlays, and pairing
/// handshakes so heavy operations never feel frozen.
class PrinterPulseLoader extends StatefulWidget {
  const PrinterPulseLoader({
    super.key,
    this.size = 76,
    this.color = AppColors.brand,
    this.icon = Icons.print_rounded,
  });

  final double size;
  final Color color;
  final IconData icon;

  @override
  State<PrinterPulseLoader> createState() => _PrinterPulseLoaderState();
}

class _PrinterPulseLoaderState extends State<PrinterPulseLoader>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1450),
    )..repeat();
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.size;
    return SizedBox(
      width: s,
      height: s,
      child: AnimatedBuilder(
        animation: _ctrl,
        builder: (context, _) {
          final t = _ctrl.value;
          final wave = (math.sin(t * 2 * math.pi) + 1) / 2;
          return Stack(
            alignment: Alignment.center,
            children: [
              // Outer expanding halo
              Transform.scale(
                scale: 0.88 + wave * 0.18,
                child: Container(
                  width: s,
                  height: s,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: widget.color.withValues(alpha: 0.09 + (1 - wave) * 0.08),
                  ),
                ),
              ),
              // Rotating gradient progress arc
              CustomPaint(
                size: Size.square(s * 0.9),
                painter: _OrbitArcPainter(
                  progress: t,
                  color: widget.color,
                  strokeWidth: (s * 0.055).clamp(2.5, 4.5),
                ),
              ),
              // Center rounded icon container
              Container(
                width: s * 0.64,
                height: s * 0.64,
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [
                      widget.color,
                      Color.lerp(widget.color, Colors.white, 0.25) ?? widget.color,
                    ],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                  borderRadius: BorderRadius.circular(s * 0.21),
                  boxShadow: [
                    BoxShadow(
                      color: widget.color.withValues(alpha: 0.3),
                      blurRadius: 12,
                      offset: const Offset(0, 4),
                    ),
                  ],
                ),
                child: Transform.translate(
                  offset: Offset(0, -1.5 + wave * 3.0),
                  child: Icon(
                    widget.icon,
                    color: Colors.white,
                    size: s * 0.34,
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

class _OrbitArcPainter extends CustomPainter {
  const _OrbitArcPainter({
    required this.progress,
    required this.color,
    required this.strokeWidth,
  });

  final double progress;
  final Color color;
  final double strokeWidth;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = (size.shortestSide - strokeWidth) / 2;
    final rect = Rect.fromCircle(center: center, radius: radius);

    final trackPaint = Paint()
      ..color = color.withValues(alpha: 0.14)
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth;
    canvas.drawCircle(center, radius, trackPaint);

    final sweepAngle = 1.55 + math.sin(progress * math.pi * 2) * 0.55;
    final startAngle = progress * math.pi * 2 - math.pi / 2;

    final arcPaint = Paint()
      ..shader = SweepGradient(
        startAngle: startAngle,
        endAngle: startAngle + sweepAngle,
        colors: [
          color.withValues(alpha: 0.1),
          color,
        ],
      ).createShader(rect)
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = strokeWidth;

    canvas.drawArc(rect, startAngle, sweepAngle, false, arcPaint);
  }

  @override
  bool shouldRepaint(covariant _OrbitArcPainter oldDelegate) =>
      oldDelegate.progress != progress || oldDelegate.color != color;
}

/// Concentric pulsing radar rings for Wi-Fi and Windows subnet discovery.
class RadarPulseLoader extends StatefulWidget {
  const RadarPulseLoader({
    super.key,
    this.size = 44,
    this.color = AppColors.brand,
    this.icon = Icons.radar_rounded,
  });

  final double size;
  final Color color;
  final IconData icon;

  @override
  State<RadarPulseLoader> createState() => _RadarPulseLoaderState();
}

class _RadarPulseLoaderState extends State<RadarPulseLoader>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1600),
    )..repeat();
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: widget.size,
      height: widget.size,
      child: AnimatedBuilder(
        animation: _ctrl,
        builder: (context, _) {
          return CustomPaint(
            painter: _RadarRingsPainter(
              progress: _ctrl.value,
              color: widget.color,
            ),
            child: Center(
              child: Container(
                width: widget.size * 0.46,
                height: widget.size * 0.46,
                decoration: BoxDecoration(
                  color: widget.color,
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  widget.icon,
                  color: Colors.white,
                  size: widget.size * 0.27,
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _RadarRingsPainter extends CustomPainter {
  const _RadarRingsPainter({
    required this.progress,
    required this.color,
  });

  final double progress;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final maxR = size.shortestSide / 2;

    for (var i = 0; i < 2; i++) {
      final phase = (progress + i * 0.5) % 1.0;
      final r = maxR * (0.35 + phase * 0.65);
      final alpha = (1.0 - phase) * 0.42;
      final paint = Paint()
        ..color = color.withValues(alpha: alpha)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.0;
      canvas.drawCircle(center, r, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _RadarRingsPainter oldDelegate) =>
      oldDelegate.progress != progress || oldDelegate.color != color;
}

/// Compact custom dot-wave loader for buttons and AppBar action icons.
///
/// Automatically picks up `color` or the enclosing `IconTheme` color so it is
/// never invisible on light or dark buttons/AppBars.
class InlineSpinner extends StatefulWidget {
  const InlineSpinner({
    super.key,
    this.size = 18,
    this.color,
  });

  final double size;
  final Color? color;

  @override
  State<InlineSpinner> createState() => _InlineSpinnerState();
}

class _InlineSpinnerState extends State<InlineSpinner>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 950),
    )..repeat();
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tint = widget.color ??
        IconTheme.of(context).color ??
        Theme.of(context).colorScheme.primary;
    final dotSize = (widget.size * 0.24).clamp(3.0, 6.0);

    return SizedBox(
      width: widget.size,
      height: widget.size,
      child: AnimatedBuilder(
        animation: _ctrl,
        builder: (context, _) {
          return Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: List.generate(3, (index) {
              final phase = (_ctrl.value * 2 * math.pi) - (index * 0.85);
              final lift = math.sin(phase);
              final scale = 0.72 + ((lift + 1) / 2) * 0.45;
              final opacity = 0.4 + ((lift + 1) / 2) * 0.6;
              return Transform.scale(
                scale: scale,
                child: Container(
                  width: dotSize,
                  height: dotSize,
                  decoration: BoxDecoration(
                    color: tint.withValues(alpha: opacity),
                    shape: BoxShape.circle,
                  ),
                ),
              );
            }),
          );
        },
      ),
    );
  }
}
