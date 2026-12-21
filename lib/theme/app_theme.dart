import 'package:flutter/material.dart';
import '../widgets/app_transitions.dart';

/// Shared color palette and surface tokens for Universal Print.
abstract final class AppColors {
  static const Color brand = Color(0xFF2E4CEE);
  static const Color brandSky = Color(0xFF5B73FF);
  static const Color windowsBlue = Color(0xFF0078D4);
  static const Color windowsSky = Color(0xFF2B88D8);
  static const Color indigoAccent = Color(0xFF6366F1);

  static const Color success = Color(0xFF10B981);
  static const Color successDeep = Color(0xFF137333);
  static const Color warning = Color(0xFFF59E0B);
  static const Color danger = Color(0xFFEF4444);

  static const Color lightScaffold = Color(0xFFF7F9FC);
  static const Color lightInputFill = Color(0xFFF1F5F9);
  static const Color lightNavIndicator = Color(0xFFE5E9FE);

  static const Color darkScaffold = Color(0xFF0B0F19);
  static const Color darkCard = Color(0xFF131926);
  static const Color darkDialog = Color(0xFF141B2D);
  static const Color darkInputFill = Color(0xFF182030);
  static const Color darkNav = Color(0xFF0F1422);
  static const Color darkNavIndicator = Color(0xFF263359);

  static Color cardFill(bool isDark) => isDark ? darkCard : Colors.white;

  static Color cardBorder(bool isDark) => isDark
      ? Colors.white.withValues(alpha: 0.08)
      : Colors.black.withValues(alpha: 0.06);

  static Color cardShadow(bool isDark) =>
      Colors.black.withValues(alpha: isDark ? 0.16 : 0.03);

  /// Lightweight shadow list that skips invisible blur passes in dark mode.
  static List<BoxShadow> subtleShadows(bool isDark) => isDark
      ? const []
      : [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.03),
            blurRadius: 5,
            offset: const Offset(0, 2),
          ),
        ];
}

const PageTransitionsTheme _snappyTransitions = PageTransitionsTheme(
  builders: {
    TargetPlatform.android: SnappyPageTransitionsBuilder(),
    TargetPlatform.iOS: SnappyPageTransitionsBuilder(),
    TargetPlatform.windows: SnappyPageTransitionsBuilder(),
    TargetPlatform.linux: SnappyPageTransitionsBuilder(),
    TargetPlatform.macOS: SnappyPageTransitionsBuilder(),
  },
);

/// Centralized light and dark themes for Universal Print.
abstract final class AppTheme {
  static ThemeData light() {
    final scheme = ColorScheme.fromSeed(
      seedColor: AppColors.brand,
      brightness: Brightness.light,
      surface: AppColors.lightScaffold,
    );

    return ThemeData(
      useMaterial3: true,
      fontFamily: 'PlusJakartaSans',
      colorScheme: scheme,
      scaffoldBackgroundColor: AppColors.lightScaffold,
      pageTransitionsTheme: _snappyTransitions,
      appBarTheme: const AppBarTheme(
        backgroundColor: AppColors.lightScaffold,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
      ),
      cardTheme: CardThemeData(
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: BorderSide(
            color: AppColors.cardBorder(false),
            width: 1,
          ),
        ),
        color: Colors.white,
      ),
      dialogTheme: DialogThemeData(
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(28),
          side: BorderSide(color: AppColors.cardBorder(false)),
        ),
        elevation: 0,
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
      ),
      bottomSheetTheme: const BottomSheetThemeData(
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
        ),
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
        showDragHandle: true,
      ),
      inputDecorationTheme: _buildInputTheme(isDark: false),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(0, 42),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          textStyle: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(0, 42),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          side: BorderSide(color: Colors.black.withValues(alpha: 0.12), width: 1.1),
          textStyle: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13.5),
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: Colors.white,
        elevation: 3,
        indicatorColor: AppColors.lightNavIndicator,
        height: 68,
        labelTextStyle: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: AppColors.brand,
            );
          }
          return const TextStyle(fontSize: 12, fontWeight: FontWeight.w500);
        }),
      ),
    );
  }

  static ThemeData dark() {
    final scheme = ColorScheme.fromSeed(
      seedColor: AppColors.brand,
      brightness: Brightness.dark,
      surface: AppColors.darkScaffold,
    );

    return ThemeData(
      useMaterial3: true,
      fontFamily: 'PlusJakartaSans',
      colorScheme: scheme,
      scaffoldBackgroundColor: AppColors.darkScaffold,
      pageTransitionsTheme: _snappyTransitions,
      appBarTheme: const AppBarTheme(
        backgroundColor: AppColors.darkScaffold,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
      ),
      cardTheme: CardThemeData(
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: BorderSide(
            color: AppColors.cardBorder(true),
            width: 1,
          ),
        ),
        color: AppColors.darkCard,
      ),
      dialogTheme: DialogThemeData(
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(28),
          side: BorderSide(color: AppColors.cardBorder(true)),
        ),
        elevation: 0,
        backgroundColor: AppColors.darkDialog,
        surfaceTintColor: Colors.transparent,
      ),
      bottomSheetTheme: const BottomSheetThemeData(
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
        ),
        backgroundColor: AppColors.darkDialog,
        surfaceTintColor: Colors.transparent,
        showDragHandle: true,
      ),
      inputDecorationTheme: _buildInputTheme(isDark: true),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(0, 42),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          textStyle: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(0, 42),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          side: BorderSide(color: Colors.white.withValues(alpha: 0.12), width: 1.1),
          textStyle: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13.5),
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: AppColors.darkNav,
        elevation: 3,
        indicatorColor: AppColors.darkNavIndicator,
        height: 68,
        labelTextStyle: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: Color(0xFF7E92FF),
            );
          }
          return const TextStyle(fontSize: 12, fontWeight: FontWeight.w500);
        }),
      ),
    );
  }

  static InputDecorationTheme _buildInputTheme({required bool isDark}) {
    final borderColor = isDark
        ? Colors.white.withValues(alpha: 0.10)
        : Colors.black.withValues(alpha: 0.09);
    final focusColor = isDark ? AppColors.brandSky : AppColors.brand;
    const radius = BorderRadius.all(Radius.circular(11));

    return InputDecorationTheme(
      isDense: true,
      filled: true,
      fillColor: isDark ? AppColors.darkInputFill : const Color(0xFFF3F6FB),
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      prefixIconConstraints: const BoxConstraints(minWidth: 36, minHeight: 36),
      suffixIconConstraints: const BoxConstraints(minWidth: 36, minHeight: 36),
      border: OutlineInputBorder(
        borderRadius: radius,
        borderSide: BorderSide(color: borderColor, width: 1),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: radius,
        borderSide: BorderSide(color: borderColor, width: 1),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: radius,
        borderSide: BorderSide(color: focusColor, width: 1.5),
      ),
      errorBorder: const OutlineInputBorder(
        borderRadius: radius,
        borderSide: BorderSide(color: AppColors.danger, width: 1),
      ),
      focusedErrorBorder: const OutlineInputBorder(
        borderRadius: radius,
        borderSide: BorderSide(color: AppColors.danger, width: 1.5),
      ),
      labelStyle: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w500),
      floatingLabelStyle: TextStyle(
        fontSize: 12,
        fontWeight: FontWeight.w700,
        color: focusColor,
      ),
      hintStyle: TextStyle(
        fontSize: 12.5,
        color: isDark ? Colors.white38 : const Color(0xFF94A3B8),
      ),
      errorStyle: const TextStyle(fontSize: 11, height: 1.15),
    );
  }
}
