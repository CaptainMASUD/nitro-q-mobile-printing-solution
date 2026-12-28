import 'package:flutter/material.dart';
import '../widgets/app_transitions.dart';

/// Shared color palette and surface tokens matching the NitroQ Logo
/// (Deep Indigo + Electric Sky/Cobalt Blue) and Desktop soft-neumorphic elevation.
abstract final class AppColors {
  static const Color brand = Color(0xFF1E4EEB);
  static const Color brandSky = Color(0xFF38A4FF);
  static const Color windowsBlue = Color(0xFF0078D4);
  static const Color windowsSky = Color(0xFF2B9BFF);
  static const Color indigoAccent = Color(0xFF1D3B9E);

  static const Color success = Color(0xFF10B981);
  static const Color successDeep = Color(0xFF137333);
  static const Color warning = Color(0xFFF59E0B);
  static const Color danger = Color(0xFFEF4444);

  static const Color lightScaffold = Color(0xFFECF0FA);
  static const Color lightSurface = Color(0xFFEEF2FB);
  static const Color lightSurfaceRaised = Color(0xFFF6F8FE);
  static const Color lightTextPrimary = Color(0xFF0B1536);
  static const Color lightTextSecondary = Color(0xFF44527A);
  static const Color lightInputFill = Color(0xFFE7ECF8);
  static const Color lightNavIndicator = Color(0xFFDFEAFF);

  static const Color darkScaffold = Color(0xFF111728);
  static const Color darkCard = Color(0xFF19223B);
  static const Color darkDialog = Color(0xFF1B243F);
  static const Color darkInputFill = Color(0xFF131A2E);
  static const Color darkNav = Color(0xFF121A32);
  static const Color darkNavIndicator = Color(0xFF1D2D57);

  static Color cardFill(bool isDark) =>
      isDark ? darkCard : lightSurfaceRaised;

  static Color cardBorder(bool isDark) => isDark
      ? Colors.white.withValues(alpha: 0.07)
      : Colors.white.withValues(alpha: 0.82);

  static Color cardShadow(bool isDark) => isDark
      ? const Color(0xFF040712).withValues(alpha: 0.28)
      : const Color(0xFF6B7AA8).withValues(alpha: 0.16);

  /// Clean soft lower-right neumorphic elevation with zero outer white fog.
  static List<BoxShadow> subtleShadows(bool isDark) => isDark
      ? [
          BoxShadow(
            color: const Color(0xFF040712).withValues(alpha: 0.28),
            blurRadius: 12,
            offset: const Offset(3, 5),
          ),
        ]
      : [
          BoxShadow(
            color: const Color(0xFF6B7AA8).withValues(alpha: 0.16),
            blurRadius: 16,
            offset: const Offset(5, 8),
          ),
          BoxShadow(
            color: const Color(0xFF6B7AA8).withValues(alpha: 0.06),
            blurRadius: 5,
            offset: const Offset(1.5, 2.5),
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

/// Centralized light and dark themes for NitroQ.
abstract final class AppTheme {
  static ThemeData light() {
    const scheme = ColorScheme.light(
      primary: AppColors.brand,
      onPrimary: Colors.white,
      secondary: AppColors.windowsBlue,
      onSecondary: Colors.white,
      surface: Color(0xFFF0F3FC),
      onSurface: AppColors.lightTextPrimary,
      onSurfaceVariant: AppColors.lightTextSecondary,
      surfaceContainerHighest: Color(0xFFE0E7F7),
      outline: Color(0xFFC8D3EC),
      outlineVariant: Color(0xFFD4DDF3),
      error: AppColors.danger,
      onError: Colors.white,
    );

    return ThemeData(
      useMaterial3: true,
      fontFamily: 'PlusJakartaSans',
      colorScheme: scheme,
      scaffoldBackgroundColor: AppColors.lightScaffold,
      pageTransitionsTheme: _snappyTransitions,
      appBarTheme: const AppBarTheme(
        backgroundColor: AppColors.lightScaffold,
        foregroundColor: AppColors.lightTextPrimary,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
      ),
      cardTheme: CardThemeData(
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(24),
          side: BorderSide(
            color: AppColors.cardBorder(false),
            width: 0.9,
          ),
        ),
        color: AppColors.lightSurfaceRaised,
      ),
      dialogTheme: DialogThemeData(
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(28),
          side: BorderSide(color: AppColors.cardBorder(false), width: 0.9),
        ),
        elevation: 0,
        backgroundColor: AppColors.lightSurface,
        surfaceTintColor: Colors.transparent,
      ),
      bottomSheetTheme: const BottomSheetThemeData(
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
        ),
        backgroundColor: AppColors.lightSurface,
        surfaceTintColor: Colors.transparent,
        showDragHandle: true,
      ),
      inputDecorationTheme: _buildInputTheme(isDark: false),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: AppColors.brand,
          foregroundColor: Colors.white,
          minimumSize: const Size(0, 42),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          textStyle: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          backgroundColor: AppColors.lightSurfaceRaised,
          foregroundColor: AppColors.lightTextPrimary,
          minimumSize: const Size(0, 42),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          side: const BorderSide(color: Color(0xFFD0DBF2), width: 1.0),
          textStyle: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13.5),
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: AppColors.darkNav,
        elevation: 0,
        indicatorColor: AppColors.darkNavIndicator,
        height: 68,
        labelTextStyle: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: AppColors.brandSky,
            );
          }
          return const TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w500,
            color: Color(0xFFC7D0E6),
          );
        }),
      ),
    );
  }

  static ThemeData dark() {
    const scheme = ColorScheme.dark(
      primary: AppColors.brandSky,
      onPrimary: Color(0xFF0A1228),
      secondary: AppColors.windowsBlue,
      onSecondary: Colors.white,
      surface: Color(0xFF1A233C),
      onSurface: Color(0xFFF1F5FF),
      onSurfaceVariant: Color(0xFFA0B0D0),
      surfaceContainerHighest: Color(0xFF212C4A),
      outline: Color(0xFF334168),
      outlineVariant: Color(0xFF283457),
      error: AppColors.danger,
      onError: Colors.white,
    );

    return ThemeData(
      useMaterial3: true,
      fontFamily: 'PlusJakartaSans',
      colorScheme: scheme,
      scaffoldBackgroundColor: AppColors.darkScaffold,
      pageTransitionsTheme: _snappyTransitions,
      appBarTheme: const AppBarTheme(
        backgroundColor: AppColors.darkScaffold,
        foregroundColor: Color(0xFFF1F5FF),
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
      ),
      cardTheme: CardThemeData(
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(24),
          side: BorderSide(
            color: AppColors.cardBorder(true),
            width: 0.9,
          ),
        ),
        color: AppColors.darkCard,
      ),
      dialogTheme: DialogThemeData(
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(28),
          side: BorderSide(color: AppColors.cardBorder(true), width: 0.9),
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
          backgroundColor: AppColors.brand,
          foregroundColor: Colors.white,
          minimumSize: const Size(0, 42),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          textStyle: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          backgroundColor: AppColors.darkCard,
          foregroundColor: const Color(0xFFF1F5FF),
          minimumSize: const Size(0, 42),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          side: BorderSide(color: Colors.white.withValues(alpha: 0.12), width: 1.0),
          textStyle: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13.5),
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: AppColors.darkNav,
        elevation: 0,
        indicatorColor: AppColors.darkNavIndicator,
        height: 68,
        labelTextStyle: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: AppColors.brandSky,
            );
          }
          return const TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w500,
            color: Color(0xFFA0AEC8),
          );
        }),
      ),
    );
  }

  static InputDecorationTheme _buildInputTheme({required bool isDark}) {
    final borderColor = isDark
        ? Colors.white.withValues(alpha: 0.12)
        : const Color(0xFFCED8F0);
    final focusColor = isDark ? AppColors.brandSky : AppColors.brand;
    const radius = BorderRadius.all(Radius.circular(12));

    return InputDecorationTheme(
      isDense: true,
      filled: true,
      fillColor: isDark ? const Color(0xFF13192D) : const Color(0xFFF8FAFF),
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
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
        borderSide: BorderSide(color: focusColor, width: 1.75),
      ),
      errorBorder: const OutlineInputBorder(
        borderRadius: radius,
        borderSide: BorderSide(color: AppColors.danger, width: 1),
      ),
      focusedErrorBorder: const OutlineInputBorder(
        borderRadius: radius,
        borderSide: BorderSide(color: AppColors.danger, width: 1.75),
      ),
      labelStyle: TextStyle(
        fontSize: 12.5,
        color: isDark ? const Color(0xFF94A3B8) : const Color(0xFF475569),
      ),
      hintStyle: TextStyle(
        fontSize: 12.5,
        color: isDark ? const Color(0xFF64748B) : const Color(0xFF94A3B8),
      ),
    );
  }
}
