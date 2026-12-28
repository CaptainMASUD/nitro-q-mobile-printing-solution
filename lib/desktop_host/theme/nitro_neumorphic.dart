import 'package:flutter/material.dart';

import '../../theme/app_theme.dart';

/// Soft Neumorphism color palette matching the NitroQ Desktop reference design.
abstract final class NitroNeuColors {
  // Light neumorphic palette
  static const Color lightBg = Color(0xFFEBEDF8);
  static const Color lightBgBottom = Color(0xFFE7E9F6);
  static const Color lightSurface = Color(0xFFEEF0FA);
  static const Color lightSurfaceRaised = Color(0xFFF5F6FE);
  static const Color lightTextPrimary = Color(0xFF101B46);
  static const Color lightTextSecondary = Color(0xFF48547B);

  // Dark neumorphic palette (preserves dark mode smoothly)
  static const Color darkBg = Color(0xFF131727);
  static const Color darkBgBottom = Color(0xFF0E1220);
  static const Color darkSurface = Color(0xFF1B2138);
  static const Color darkSurfaceRaised = Color(0xFF212842);
  static const Color darkTextPrimary = Color(0xFFF1F5FF);
  static const Color darkTextSecondary = Color(0xFFA0AEC8);

  // Brand & accent palette
  static const Color primaryPurple = Color(0xFF773BFF);
  static const Color lightPurple = Color(0xFFB783FF);
  static const Color gradPurpleStart = Color(0xFFBD83FF);
  static const Color gradPurpleEnd = Color(0xFF6625F6);
  static const Color success = Color(0xFF00D99A);
  static const Color danger = Color(0xFFFF6068);
  static const Color blue = Color(0xFF149BFF);
  static const Color orange = Color(0xFFFFAC12);

  static Color bg(bool isDark) => isDark ? darkBg : lightBg;
  static Color surface(bool isDark) => isDark ? darkSurface : lightSurface;
  static Color surfaceRaised(bool isDark) =>
      isDark ? darkSurfaceRaised : lightSurfaceRaised;
  static Color textPrimary(bool isDark) =>
      isDark ? darkTextPrimary : lightTextPrimary;
  static Color textSecondary(bool isDark) =>
      isDark ? darkTextSecondary : lightTextSecondary;

  static List<BoxShadow> cardShadows(bool isDark, {bool hovered = false}) {
    if (isDark) {
      return [
        BoxShadow(
          color: const Color(0xFF040712).withValues(alpha: hovered ? 0.44 : 0.32),
          blurRadius: hovered ? 18 : 14,
          offset: Offset(hovered ? 6 : 4, hovered ? 9 : 6),
        ),
      ];
    }
    // Clean soft lower-right neumorphic lift without blurry white outer halo.
    return [
      BoxShadow(
        color: const Color(0xFF737DAF).withValues(alpha: hovered ? 0.26 : 0.20),
        blurRadius: hovered ? 24 : 18,
        offset: Offset(hovered ? 9 : 7, hovered ? 12 : 9),
      ),
      BoxShadow(
        color: const Color(0xFF737DAF).withValues(alpha: hovered ? 0.10 : 0.07),
        blurRadius: 6,
        offset: const Offset(2, 3),
      ),
    ];
  }

  static List<BoxShadow> buttonShadows(bool isDark, {bool hovered = false}) {
    if (isDark) {
      return [
        BoxShadow(
          color: const Color(0xFF040712).withValues(alpha: hovered ? 0.38 : 0.26),
          blurRadius: hovered ? 12 : 9,
          offset: Offset(3, hovered ? 6 : 4),
        ),
      ];
    }
    return [
      BoxShadow(
        color: const Color(0xFF737DAF).withValues(alpha: hovered ? 0.25 : 0.19),
        blurRadius: hovered ? 17 : 13,
        offset: Offset(hovered ? 6 : 4.5, hovered ? 9 : 6.5),
      ),
      BoxShadow(
        color: const Color(0xFF737DAF).withValues(alpha: hovered ? 0.09 : 0.06),
        blurRadius: 4,
        offset: const Offset(1.5, 2),
      ),
    ];
  }

  static Color edgeHighlight(bool isDark) => isDark
      ? Colors.white.withValues(alpha: 0.065)
      : Colors.white.withValues(alpha: 0.80);
}

/// Theme extension detected by shared UI cards (like [AppSurfaceCard]) when running
/// inside the Desktop Host app so every secondary view adopts soft neumorphism
/// without altering Mobile theme behavior.
class NitroNeuSurfaceTheme extends ThemeExtension<NitroNeuSurfaceTheme> {
  const NitroNeuSurfaceTheme({required this.enabled});

  final bool enabled;

  @override
  NitroNeuSurfaceTheme copyWith({bool? enabled}) =>
      NitroNeuSurfaceTheme(enabled: enabled ?? this.enabled);

  @override
  NitroNeuSurfaceTheme lerp(ThemeExtension<NitroNeuSurfaceTheme>? other, double t) =>
      this;
}

abstract final class NitroNeuTheme {
  static ThemeData light() {
    final base = AppTheme.light();
    const scheme = ColorScheme.light(
      primary: NitroNeuColors.primaryPurple,
      onPrimary: Colors.white,
      secondary: NitroNeuColors.blue,
      onSecondary: Colors.white,
      surface: NitroNeuColors.lightSurface,
      onSurface: NitroNeuColors.lightTextPrimary,
      onSurfaceVariant: NitroNeuColors.lightTextSecondary,
      surfaceContainerHighest: Color(0xFFE1E5F6),
      outline: Color(0xFFCBD2EC),
      outlineVariant: Color(0xFFD5DCF3),
      error: NitroNeuColors.danger,
      onError: Colors.white,
    );

    return base.copyWith(
      colorScheme: scheme,
      canvasColor: NitroNeuColors.lightSurface,
      scaffoldBackgroundColor: NitroNeuColors.lightBg,
      extensions: const [NitroNeuSurfaceTheme(enabled: true)],
      dividerColor: const Color(0xFFD2D8EF),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: NitroNeuColors.primaryPurple,
          foregroundColor: Colors.white,
          minimumSize: const Size(0, 40),
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
          shape: const StadiumBorder(),
          textStyle: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          backgroundColor: NitroNeuColors.lightSurface,
          foregroundColor: NitroNeuColors.lightTextPrimary,
          minimumSize: const Size(0, 40),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          shape: const StadiumBorder(),
          side: const BorderSide(color: Color(0xFFD3DAF1), width: 1.1),
          textStyle: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: NitroNeuColors.primaryPurple,
          shape: const StadiumBorder(),
          textStyle: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
        ),
      ),
      chipTheme: base.chipTheme.copyWith(
        backgroundColor: const Color(0xFFE7EAF8),
        selectedColor: const Color(0xFFE6DEFF),
        secondarySelectedColor: const Color(0xFFE6DEFF),
        checkmarkColor: NitroNeuColors.primaryPurple,
        showCheckmark: false,
        shape: const StadiumBorder(),
        side: const BorderSide(
          color: Color(0xFFD4DBF2),
          width: 1.0,
        ),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        labelStyle: const TextStyle(
          color: NitroNeuColors.lightTextPrimary,
          fontWeight: FontWeight.w600,
          fontSize: 12.5,
        ),
        secondaryLabelStyle: const TextStyle(
          color: NitroNeuColors.primaryPurple,
          fontWeight: FontWeight.w700,
          fontSize: 12.5,
        ),
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith(
          (states) => Colors.white,
        ),
        trackColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected)
              ? NitroNeuColors.primaryPurple
              : const Color(0xFFCED5EE),
        ),
        trackOutlineColor: WidgetStateProperty.resolveWith(
          (states) => Colors.white.withValues(alpha: 0.75),
        ),
      ),
      checkboxTheme: CheckboxThemeData(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
        side: const BorderSide(color: Color(0xFF9EA9CF), width: 1.4),
        fillColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected)
              ? NitroNeuColors.primaryPurple
              : const Color(0xFFE6E9F7),
        ),
        checkColor: WidgetStateProperty.all(Colors.white),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: NitroNeuColors.lightSurface,
        surfaceTintColor: Colors.transparent,
        elevation: 8,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(22),
          side: BorderSide(color: Colors.white.withValues(alpha: 0.92), width: 1.2),
        ),
      ),
      dropdownMenuTheme: DropdownMenuThemeData(
        menuStyle: MenuStyle(
          backgroundColor: WidgetStateProperty.all(NitroNeuColors.lightSurface),
          surfaceTintColor: WidgetStateProperty.all(Colors.transparent),
          shape: WidgetStateProperty.all(
            RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(20),
              side: BorderSide(
                color: Colors.white.withValues(alpha: 0.92),
                width: 1.2,
              ),
            ),
          ),
        ),
      ),
      dialogTheme: base.dialogTheme.copyWith(
        backgroundColor: NitroNeuColors.lightSurface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
      ),
      datePickerTheme: DatePickerThemeData(
        backgroundColor: NitroNeuColors.lightSurface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
        headerBackgroundColor: NitroNeuColors.lightBg,
        headerForegroundColor: NitroNeuColors.lightTextPrimary,
        todayBorder: const BorderSide(color: NitroNeuColors.primaryPurple),
      ),
      timePickerTheme: TimePickerThemeData(
        backgroundColor: NitroNeuColors.lightSurface,
        dialBackgroundColor: const Color(0xFFE4E7F6),
        hourMinuteColor: const Color(0xFFE4E7F6),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
      ),
      scrollbarTheme: ScrollbarThemeData(
        radius: const Radius.circular(99),
        thickness: WidgetStateProperty.all(7),
        thumbColor: WidgetStateProperty.all(
          const Color(0xFF9EA9CE).withValues(alpha: 0.55),
        ),
      ),
      inputDecorationTheme: base.inputDecorationTheme.copyWith(
        isDense: true,
        filled: true,
        fillColor: const Color(0xFFF8F9FD),
        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: const BorderSide(color: Color(0xFFD0D7EE), width: 1.0),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: const BorderSide(color: Color(0xFFD0D7EE), width: 1.0),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: const BorderSide(
            color: NitroNeuColors.primaryPurple,
            width: 1.75,
          ),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: const BorderSide(color: NitroNeuColors.danger, width: 1.0),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: const BorderSide(color: NitroNeuColors.danger, width: 1.75),
        ),
        hintStyle: const TextStyle(
          fontSize: 13,
          color: Color(0xFF838EB0),
          fontWeight: FontWeight.w500,
        ),
        labelStyle: const TextStyle(
          fontSize: 12.5,
          color: NitroNeuColors.lightTextSecondary,
          fontWeight: FontWeight.w600,
        ),
        floatingLabelStyle: const TextStyle(
          fontSize: 12,
          color: NitroNeuColors.primaryPurple,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }

  static ThemeData dark() {
    final base = AppTheme.dark();
    const scheme = ColorScheme.dark(
      primary: NitroNeuColors.lightPurple,
      onPrimary: Color(0xFF0E1220),
      secondary: NitroNeuColors.blue,
      onSecondary: Colors.white,
      surface: NitroNeuColors.darkSurface,
      onSurface: NitroNeuColors.darkTextPrimary,
      onSurfaceVariant: NitroNeuColors.darkTextSecondary,
      surfaceContainerHighest: Color(0xFF232A45),
      outline: Color(0xFF343E63),
      outlineVariant: Color(0xFF293252),
      error: NitroNeuColors.danger,
      onError: Colors.white,
    );

    return base.copyWith(
      colorScheme: scheme,
      canvasColor: NitroNeuColors.darkSurface,
      scaffoldBackgroundColor: NitroNeuColors.darkBg,
      extensions: const [NitroNeuSurfaceTheme(enabled: true)],
      dividerColor: const Color(0xFF2B3454),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: NitroNeuColors.primaryPurple,
          foregroundColor: Colors.white,
          minimumSize: const Size(0, 40),
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
          shape: const StadiumBorder(),
          textStyle: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          backgroundColor: NitroNeuColors.darkSurface,
          foregroundColor: NitroNeuColors.darkTextPrimary,
          minimumSize: const Size(0, 40),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          shape: const StadiumBorder(),
          side: BorderSide(color: Colors.white.withValues(alpha: 0.09), width: 1.1),
          textStyle: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: NitroNeuColors.lightPurple,
          shape: const StadiumBorder(),
          textStyle: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
        ),
      ),
      chipTheme: base.chipTheme.copyWith(
        backgroundColor: const Color(0xFF171C30),
        selectedColor: NitroNeuColors.primaryPurple.withValues(alpha: 0.28),
        secondarySelectedColor:
            NitroNeuColors.primaryPurple.withValues(alpha: 0.28),
        checkmarkColor: NitroNeuColors.lightPurple,
        showCheckmark: false,
        shape: const StadiumBorder(),
        side: BorderSide(
          color: Colors.white.withValues(alpha: 0.08),
          width: 1.0,
        ),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        labelStyle: const TextStyle(
          color: NitroNeuColors.darkTextPrimary,
          fontWeight: FontWeight.w600,
          fontSize: 12.5,
        ),
        secondaryLabelStyle: const TextStyle(
          color: NitroNeuColors.lightPurple,
          fontWeight: FontWeight.w700,
          fontSize: 12.5,
        ),
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith(
          (states) => Colors.white,
        ),
        trackColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected)
              ? NitroNeuColors.primaryPurple
              : const Color(0xFF28314E),
        ),
        trackOutlineColor: WidgetStateProperty.resolveWith(
          (states) => Colors.white.withValues(alpha: 0.09),
        ),
      ),
      checkboxTheme: CheckboxThemeData(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
        side: const BorderSide(color: Color(0xFF56638F), width: 1.4),
        fillColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected)
              ? NitroNeuColors.primaryPurple
              : const Color(0xFF171C30),
        ),
        checkColor: WidgetStateProperty.all(Colors.white),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: NitroNeuColors.darkSurface,
        surfaceTintColor: Colors.transparent,
        elevation: 10,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(22),
          side: BorderSide(color: Colors.white.withValues(alpha: 0.09), width: 1.1),
        ),
      ),
      dropdownMenuTheme: DropdownMenuThemeData(
        menuStyle: MenuStyle(
          backgroundColor: WidgetStateProperty.all(NitroNeuColors.darkSurface),
          surfaceTintColor: WidgetStateProperty.all(Colors.transparent),
          shape: WidgetStateProperty.all(
            RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(20),
              side: BorderSide(
                color: Colors.white.withValues(alpha: 0.09),
                width: 1.1,
              ),
            ),
          ),
        ),
      ),
      dialogTheme: base.dialogTheme.copyWith(
        backgroundColor: NitroNeuColors.darkSurface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
      ),
      datePickerTheme: DatePickerThemeData(
        backgroundColor: NitroNeuColors.darkSurface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
        headerBackgroundColor: NitroNeuColors.darkBg,
        headerForegroundColor: NitroNeuColors.darkTextPrimary,
        todayBorder: const BorderSide(color: NitroNeuColors.lightPurple),
      ),
      timePickerTheme: TimePickerThemeData(
        backgroundColor: NitroNeuColors.darkSurface,
        dialBackgroundColor: const Color(0xFF161B2E),
        hourMinuteColor: const Color(0xFF161B2E),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
      ),
      scrollbarTheme: ScrollbarThemeData(
        radius: const Radius.circular(99),
        thickness: WidgetStateProperty.all(7),
        thumbColor: WidgetStateProperty.all(
          Colors.white.withValues(alpha: 0.16),
        ),
      ),
      inputDecorationTheme: base.inputDecorationTheme.copyWith(
        isDense: true,
        filled: true,
        fillColor: const Color(0xFF131829),
        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: BorderSide(color: Colors.white.withValues(alpha: 0.12)),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: BorderSide(color: Colors.white.withValues(alpha: 0.12)),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: const BorderSide(
            color: NitroNeuColors.lightPurple,
            width: 1.75,
          ),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: const BorderSide(color: NitroNeuColors.danger, width: 1.0),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: const BorderSide(color: NitroNeuColors.danger, width: 1.75),
        ),
        hintStyle: const TextStyle(
          fontSize: 13,
          color: Color(0xFF7582A8),
          fontWeight: FontWeight.w500,
        ),
        labelStyle: const TextStyle(
          fontSize: 12.5,
          color: NitroNeuColors.darkTextSecondary,
          fontWeight: FontWeight.w600,
        ),
        floatingLabelStyle: const TextStyle(
          fontSize: 12,
          color: NitroNeuColors.lightPurple,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

/// Custom-painted inset shadow overlay for concave pressed neumorphic pills & wells.
class _NeuInsetPainter extends CustomPainter {
  const _NeuInsetPainter({
    required this.borderRadius,
    required this.isDark,
  });

  final double borderRadius;
  final bool isDark;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final rrect = RRect.fromRectAndRadius(rect, Radius.circular(borderRadius));

    canvas.save();
    canvas.clipRRect(rrect);

    final darkShadow = Paint()
      ..color = isDark
          ? Colors.black.withValues(alpha: 0.55)
          : const Color(0xFF737DAF).withValues(alpha: 0.28)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5);
    final darkPath = Path()
      ..addRect(rect.inflate(14))
      ..addRRect(rrect.shift(const Offset(3.5, 3.5)))
      ..fillType = PathFillType.evenOdd;
    canvas.drawPath(darkPath, darkShadow);

    final lightHighlight = Paint()
      ..color = isDark
          ? Colors.white.withValues(alpha: 0.06)
          : Colors.white.withValues(alpha: 0.92)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5);
    final lightPath = Path()
      ..addRect(rect.inflate(14))
      ..addRRect(rrect.shift(const Offset(-3.5, -3.5)))
      ..fillType = PathFillType.evenOdd;
    canvas.drawPath(lightPath, lightHighlight);

    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _NeuInsetPainter oldDelegate) =>
      oldDelegate.borderRadius != borderRadius || oldDelegate.isDark != isDark;
}

/// Raised soft neumorphic card with optional hover elevation and interactive builder.
class NitroNeuCard extends StatefulWidget {
  const NitroNeuCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(22),
    this.borderRadius = 28,
    this.onTap,
    this.surfaceColor,
    this.interactive = false,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final double borderRadius;
  final VoidCallback? onTap;
  final Color? surfaceColor;
  final bool interactive;

  @override
  State<NitroNeuCard> createState() => _NitroNeuCardState();
}

class _NitroNeuCardState extends State<NitroNeuCard> {
  bool _hovered = false;
  bool _pressed = false;

  bool get _canInteract => widget.onTap != null || widget.interactive;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final reducedMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final bg = widget.surfaceColor ?? NitroNeuColors.surface(isDark);
    final duration =
        reducedMotion ? Duration.zero : const Duration(milliseconds: 200);

    final double translateY =
        (!reducedMotion && _canInteract && _hovered && !_pressed) ? -3.0 : 0.0;

    final Widget card = AnimatedContainer(
      duration: duration,
      curve: Curves.easeOutCubic,
      transform: Matrix4.translationValues(0, translateY, 0),
      padding: widget.padding,
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(widget.borderRadius),
        border: Border.all(
          color: NitroNeuColors.edgeHighlight(isDark),
          width: 0.9,
        ),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: isDark
              ? [
                  Color.lerp(bg, Colors.white, 0.025)!,
                  Color.lerp(bg, Colors.black, 0.05)!,
                ]
              : [
                  const Color(0xFFF6F7FE),
                  bg,
                ],
        ),
        boxShadow: NitroNeuColors.cardShadows(
          isDark,
          hovered: _canInteract && _hovered,
        ),
      ),
      child: widget.child,
    );

    if (!_canInteract) return card;

    return MouseRegion(
      cursor: widget.onTap != null
          ? SystemMouseCursors.click
          : SystemMouseCursors.basic,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() {
        _hovered = false;
        _pressed = false;
      }),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: widget.onTap != null ? (_) => setState(() => _pressed = true) : null,
        onTapUp: widget.onTap != null ? (_) => setState(() => _pressed = false) : null,
        onTapCancel: widget.onTap != null ? () => setState(() => _pressed = false) : null,
        onTap: widget.onTap,
        child: card,
      ),
    );
  }
}

/// Concave / recessed soft neumorphic well (used for PIN box, QR frame background, etc.).
class NitroNeuWell extends StatelessWidget {
  const NitroNeuWell({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
    this.borderRadius = 22,
    this.onTap,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final double borderRadius;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final body = CustomPaint(
      painter: _NeuInsetPainter(borderRadius: borderRadius, isDark: isDark),
      child: Container(
        padding: padding,
        decoration: BoxDecoration(
          color: isDark
              ? const Color(0xFF151A2E).withValues(alpha: 0.72)
              : const Color(0xFFE7E9F7).withValues(alpha: 0.85),
          borderRadius: BorderRadius.circular(borderRadius),
          border: Border.all(
            color: Colors.white.withValues(alpha: isDark ? 0.05 : 0.72),
            width: 0.9,
          ),
        ),
        child: child,
      ),
    );
    if (onTap == null) return body;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: body,
      ),
    );
  }
}

/// Raised pill button with soft hover elevation and true inset pressed depth.
class NitroNeuPillButton extends StatefulWidget {
  const NitroNeuPillButton({
    super.key,
    required this.onPressed,
    required this.label,
    this.leading,
    this.padding = const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
    this.textStyle,
  });

  final VoidCallback? onPressed;
  final String label;
  final Widget? leading;
  final EdgeInsetsGeometry padding;
  final TextStyle? textStyle;

  @override
  State<NitroNeuPillButton> createState() => _NitroNeuPillButtonState();
}

class _NitroNeuPillButtonState extends State<NitroNeuPillButton> {
  bool _hovered = false;
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final reduced = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final enabled = widget.onPressed != null;
    final scale = reduced || !enabled
        ? 1.0
        : _pressed
            ? 0.97
            : _hovered
                ? 1.02
                : 1.0;

    return MouseRegion(
      cursor: enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
      onEnter: enabled ? (_) => setState(() => _hovered = true) : null,
      onExit: enabled
          ? (_) => setState(() {
                _hovered = false;
                _pressed = false;
              })
          : null,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: enabled ? (_) => setState(() => _pressed = true) : null,
        onTapUp: enabled ? (_) => setState(() => _pressed = false) : null,
        onTapCancel: enabled ? () => setState(() => _pressed = false) : null,
        onTap: widget.onPressed,
        child: AnimatedScale(
          scale: scale,
          duration: reduced
              ? Duration.zero
              : Duration(milliseconds: _pressed ? 115 : 190),
          curve: Curves.easeOutCubic,
          child: Opacity(
            opacity: enabled ? 1.0 : 0.55,
            child: CustomPaint(
              painter: _pressed
                  ? _NeuInsetPainter(borderRadius: 999, isDark: isDark)
                  : null,
              child: AnimatedContainer(
                duration: reduced
                    ? Duration.zero
                    : const Duration(milliseconds: 160),
                padding: widget.padding,
                decoration: BoxDecoration(
                  color: _pressed
                      ? (isDark
                          ? const Color(0xFF171C30)
                          : const Color(0xFFE5E8F7))
                      : NitroNeuColors.surface(isDark),
                  gradient: _pressed
                      ? null
                      : LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: isDark
                              ? const [Color(0xFF212842), Color(0xFF1B2138)]
                              : const [Color(0xFFF6F7FE), Color(0xFFEEF0FA)],
                        ),
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(
                    color: NitroNeuColors.edgeHighlight(isDark),
                    width: 0.9,
                  ),
                  boxShadow: _pressed
                      ? const []
                      : NitroNeuColors.buttonShadows(isDark, hovered: _hovered),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (widget.leading != null) ...[
                      widget.leading!,
                      const SizedBox(width: 9),
                    ],
                    Text(
                      widget.label,
                      style: widget.textStyle ??
                          TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w700,
                            color: NitroNeuColors.textPrimary(isDark),
                          ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Exact purple gradient primary CTA pill button matching `Print document`.
class NitroPrimaryGradientButton extends StatefulWidget {
  const NitroPrimaryGradientButton({
    super.key,
    required this.onPressed,
    required this.label,
    required this.icon,
    this.padding = const EdgeInsets.symmetric(horizontal: 24, vertical: 13),
  });

  final VoidCallback? onPressed;
  final String label;
  final Widget icon;
  final EdgeInsetsGeometry padding;

  @override
  State<NitroPrimaryGradientButton> createState() =>
      _NitroPrimaryGradientButtonState();
}

class _NitroPrimaryGradientButtonState
    extends State<NitroPrimaryGradientButton> {
  bool _hovered = false;
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final reduced = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final enabled = widget.onPressed != null;
    final scale = reduced || !enabled
        ? 1.0
        : _pressed
            ? 0.97
            : _hovered
                ? 1.02
                : 1.0;

    return MouseRegion(
      cursor: enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
      onEnter: enabled ? (_) => setState(() => _hovered = true) : null,
      onExit: enabled
          ? (_) => setState(() {
                _hovered = false;
                _pressed = false;
              })
          : null,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: enabled ? (_) => setState(() => _pressed = true) : null,
        onTapUp: enabled ? (_) => setState(() => _pressed = false) : null,
        onTapCancel: enabled ? () => setState(() => _pressed = false) : null,
        onTap: widget.onPressed,
        child: AnimatedScale(
          scale: scale,
          duration: reduced
              ? Duration.zero
              : Duration(milliseconds: _pressed ? 115 : 190),
          curve: Curves.easeOutCubic,
          child: AnimatedContainer(
            duration:
                reduced ? Duration.zero : const Duration(milliseconds: 180),
            padding: widget.padding,
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  NitroNeuColors.gradPurpleStart,
                  NitroNeuColors.gradPurpleEnd,
                ],
              ),
              borderRadius: BorderRadius.circular(999),
              border: Border.all(
                color: Colors.white.withValues(alpha: isDark ? 0.16 : 0.28),
                width: 0.9,
              ),
              boxShadow: [
                BoxShadow(
                  color: NitroNeuColors.primaryPurple
                      .withValues(alpha: _hovered ? 0.34 : 0.24),
                  blurRadius: _hovered ? 18 : 14,
                  offset: Offset(0, _hovered ? 8 : 6),
                ),
              ],
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                widget.icon,
                const SizedBox(width: 9),
                Text(
                  widget.label,
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: Colors.white,
                    letterSpacing: -0.1,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Circular floating neumorphic icon button (header actions & compact controls).
class NitroNeuCircleButton extends StatefulWidget {
  const NitroNeuCircleButton({
    super.key,
    required this.onPressed,
    required this.tooltip,
    required this.child,
    this.size = 44,
    this.isActive = false,
  });

  final VoidCallback? onPressed;
  final String tooltip;
  final Widget child;
  final double size;
  final bool isActive;

  @override
  State<NitroNeuCircleButton> createState() => _NitroNeuCircleButtonState();
}

class _NitroNeuCircleButtonState extends State<NitroNeuCircleButton> {
  bool _hovered = false;
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final reduced = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final enabled = widget.onPressed != null;
    final scale = reduced || !enabled
        ? 1.0
        : _pressed
            ? 0.94
            : _hovered
                ? 1.04
                : 1.0;

    return Tooltip(
      message: widget.tooltip,
      child: MouseRegion(
        cursor: enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
        onEnter: enabled ? (_) => setState(() => _hovered = true) : null,
        onExit: enabled
            ? (_) => setState(() {
                  _hovered = false;
                  _pressed = false;
                })
            : null,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: enabled ? (_) => setState(() => _pressed = true) : null,
          onTapUp: enabled ? (_) => setState(() => _pressed = false) : null,
          onTapCancel: enabled ? () => setState(() => _pressed = false) : null,
          onTap: widget.onPressed,
          child: AnimatedScale(
            scale: scale,
            duration: reduced
                ? Duration.zero
                : Duration(milliseconds: _pressed ? 110 : 185),
            curve: Curves.easeOutCubic,
            child: CustomPaint(
              painter: (_pressed || widget.isActive)
                  ? _NeuInsetPainter(
                      borderRadius: widget.size / 2,
                      isDark: isDark,
                    )
                  : null,
              child: AnimatedContainer(
                duration: reduced
                    ? Duration.zero
                    : const Duration(milliseconds: 170),
                width: widget.size,
                height: widget.size,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: (_pressed || widget.isActive)
                      ? (isDark
                          ? const Color(0xFF171C30)
                          : const Color(0xFFE5E8F7))
                      : NitroNeuColors.surface(isDark),
                  gradient: (_pressed || widget.isActive)
                      ? null
                      : LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: isDark
                              ? const [Color(0xFF212842), Color(0xFF1B2138)]
                              : const [Color(0xFFF6F7FE), Color(0xFFEEF0FA)],
                        ),
                  border: Border.all(
                    color: NitroNeuColors.edgeHighlight(isDark),
                    width: 0.9,
                  ),
                  boxShadow: (_pressed || widget.isActive)
                      ? const []
                      : NitroNeuColors.buttonShadows(isDark, hovered: _hovered),
                ),
                alignment: Alignment.center,
                child: widget.child,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Smooth cross-fade + 8px vertical slide transition for switching desktop views.
class NitroAnimatedPageSwitch extends StatelessWidget {
  const NitroAnimatedPageSwitch({
    super.key,
    required this.index,
    required this.children,
  });

  final int index;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final reduced = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    return AnimatedSwitcher(
      duration: reduced ? Duration.zero : const Duration(milliseconds: 260),
      switchInCurve: Curves.easeOutCubic,
      switchOutCurve: Curves.easeInCubic,
      layoutBuilder: (currentChild, previousChildren) {
        return Stack(
          fit: StackFit.expand,
          alignment: Alignment.topCenter,
          children: <Widget>[
            ...previousChildren,
            if (currentChild != null) currentChild,
          ],
        );
      },
      transitionBuilder: (child, anim) {
        if (reduced) return child;
        final slide = Tween<Offset>(
          begin: const Offset(0, 0.015),
          end: Offset.zero,
        ).animate(anim);
        return FadeTransition(
          opacity: anim,
          child: SlideTransition(position: slide, child: child),
        );
      },
      child: KeyedSubtree(
        key: ValueKey<int>(index),
        child: children[index],
      ),
    );
  }
}
