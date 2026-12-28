import 'package:flutter/material.dart';
import '../theme/app_theme.dart';
import 'app_glass_popup.dart';
import 'app_loaders.dart';
import 'nitro_mobile_artwork.dart';

/// Unified section header used consistently across tabs and settings forms.
class SectionHeader extends StatelessWidget {
  const SectionHeader(
    this.title, {
    super.key,
    this.trailing,
  });

  final String title;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final label = Text(
      title,
      style: TextStyle(
        fontSize: 11.5,
        fontWeight: FontWeight.w800,
        letterSpacing: 1.05,
        color: colors.onSurfaceVariant,
      ),
    );

    if (trailing == null) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 10, left: 2),
        child: label,
      );
    }

    return Padding(
      padding: const EdgeInsets.only(bottom: 10, left: 2),
      child: SizedBox(
        width: double.infinity,
        child: Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 8,
          runSpacing: 4,
          children: [
            label,
            trailing!,
          ],
        ),
      ),
    );
  }
}

/// Unified crisp surface card respecting light and dark surface tokens.
class AppSurfaceCard extends StatelessWidget {
  const AppSurfaceCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.borderRadius = 20,
    this.borderColor,
    this.margin,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final double borderRadius;
  final Color? borderColor;
  final EdgeInsetsGeometry? margin;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final colors = Theme.of(context).colorScheme;
    final hasNeu = Theme.of(context).brightness == Brightness.light
        ? (colors.surface == const Color(0xFFEEF0FA) ||
            colors.surface == const Color(0xFFEEF0FC))
        : colors.surface == const Color(0xFF1B2138);

    if (hasNeu) {
      final radius = borderRadius < 24 ? 26.0 : borderRadius;
      return Container(
        margin: margin,
        padding: padding,
        decoration: BoxDecoration(
          color: colors.surface,
          borderRadius: BorderRadius.circular(radius),
          border: Border.all(
            color: borderColor ??
                (isDark
                    ? Colors.white.withValues(alpha: 0.065)
                    : Colors.white.withValues(alpha: 0.80)),
            width: 0.9,
          ),
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: isDark
                ? const [
                    Color(0xFF212842),
                    Color(0xFF1B2138),
                  ]
                : const [
                    Color(0xFFF6F7FE),
                    Color(0xFFEEF0FA),
                  ],
          ),
          boxShadow: isDark
              ? [
                  BoxShadow(
                    color: const Color(0xFF040712).withValues(alpha: 0.32),
                    blurRadius: 14,
                    offset: const Offset(4, 6),
                  ),
                ]
              : [
                  BoxShadow(
                    color: const Color(0xFF737DAF).withValues(alpha: 0.19),
                    blurRadius: 18,
                    offset: const Offset(7, 9),
                  ),
                  BoxShadow(
                    color: const Color(0xFF737DAF).withValues(alpha: 0.07),
                    blurRadius: 6,
                    offset: const Offset(2, 3),
                  ),
                ],
        ),
        child: child,
      );
    }

    return Container(
      margin: margin,
      padding: padding,
      decoration: BoxDecoration(
        color: AppColors.cardFill(isDark),
        borderRadius: BorderRadius.circular(borderRadius < 22 ? 22 : borderRadius),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: isDark
              ? const [Color(0xFF212842), Color(0xFF1B2138)]
              : const [Color(0xFFF6F7FE), Color(0xFFEEF0FA)],
        ),
        border: Border.all(
          color: borderColor ?? AppColors.cardBorder(isDark),
          width: 0.9,
        ),
        boxShadow: AppColors.subtleShadows(isDark),
      ),
      child: child,
    );
  }
}

/// Branded AppBar title with rounded gradient icon badge and subtitle.
class BrandedAppBarTitle extends StatelessWidget {
  const BrandedAppBarTitle({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
    this.iconWidget,
    this.gradient = const [AppColors.brand, AppColors.brandSky],
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final Widget? iconWidget;
  final List<Color> gradient;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Row(
      children: [
        iconWidget != null
            ? Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: isDark
                      ? Colors.white.withValues(alpha: 0.06)
                      : const Color(0xFFE7EEFC).withValues(alpha: 0.9),
                  borderRadius: BorderRadius.circular(13),
                  border: Border.all(
                    color: AppColors.cardBorder(isDark),
                    width: 0.85,
                  ),
                ),
                child: Center(child: iconWidget!),
              )
            : Container(
                padding: const EdgeInsets.all(8.5),
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: gradient,
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                  borderRadius: BorderRadius.circular(12),
                  boxShadow: [
                    BoxShadow(
                      color: gradient.first.withValues(alpha: 0.3),
                      blurRadius: 8,
                      offset: const Offset(0, 2),
                    ),
                  ],
                ),
                child: Icon(icon, color: Colors.white, size: 19),
              ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontWeight: FontWeight.w900,
                  fontSize: 16,
                  letterSpacing: -0.2,
                ),
              ),
              const SizedBox(height: 1.5),
              Text(
                subtitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 11,
                  color: colors.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Oversized layered icon emblem (`size`: 68–108px) with soft radial halo and
/// optional floating status badge for empty states, modals, and status banners.
class HeroIconBadge extends StatelessWidget {
  const HeroIconBadge({
    super.key,
    required this.icon,
    this.size = 92,
    this.color = AppColors.brand,
    this.badgeIcon,
    this.badgeColor,
  });

  final IconData icon;
  final double size;
  final Color color;
  final IconData? badgeIcon;
  final Color? badgeColor;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final coreSize = size * 0.72;
    final iconSize = size * 0.44;
    final badgeBox = size * 0.30;

    return SizedBox(
      width: size,
      height: size,
      child: Stack(
        clipBehavior: Clip.none,
        alignment: Alignment.center,
        children: [
          Container(
            width: size,
            height: size,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: RadialGradient(
                colors: [
                  color.withValues(alpha: isDark ? 0.24 : 0.16),
                  color.withValues(alpha: 0.0),
                ],
              ),
            ),
          ),
          Container(
            width: coreSize,
            height: coreSize,
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: [
                  color.withValues(alpha: isDark ? 0.28 : 0.16),
                  color.withValues(alpha: isDark ? 0.12 : 0.06),
                ],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              borderRadius: BorderRadius.circular(coreSize * 0.32),
              border: Border.all(
                color: color.withValues(alpha: isDark ? 0.35 : 0.22),
                width: 1.4,
              ),
            ),
            child: Icon(
              icon,
              size: iconSize,
              color: color,
            ),
          ),
          if (badgeIcon != null)
            Positioned(
              right: size * 0.06,
              bottom: size * 0.06,
              child: Container(
                width: badgeBox,
                height: badgeBox,
                decoration: BoxDecoration(
                  color: badgeColor ?? color,
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: isDark ? AppColors.darkCard : Colors.white,
                    width: 2.5,
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: (badgeColor ?? color).withValues(alpha: 0.35),
                      blurRadius: 6,
                      offset: const Offset(0, 2),
                    ),
                  ],
                ),
                child: Icon(
                  badgeIcon,
                  color: Colors.white,
                  size: badgeBox * 0.56,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Large illustrated empty state card with giant layered icon, concise copy,
/// and optional call-to-action button(s).
class HeroEmptyState extends StatelessWidget {
  const HeroEmptyState({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
    this.color = AppColors.brand,
    this.badgeIcon,
    this.badgeColor,
    this.heroWidget,
    this.action,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final Color color;
  final IconData? badgeIcon;
  final Color? badgeColor;
  final Widget? heroWidget;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return AppSurfaceCard(
      padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 30),
      child: Column(
        children: [
          heroWidget ??
              HeroIconBadge(
                icon: icon,
                size: 96,
                color: color,
                badgeIcon: badgeIcon,
                badgeColor: badgeColor,
              ),
          const SizedBox(height: 16),
          Text(
            title,
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontWeight: FontWeight.w800,
              fontSize: 16,
              letterSpacing: -0.2,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            subtitle,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 13,
              height: 1.4,
              color: colors.onSurfaceVariant,
            ),
          ),
          if (action != null) ...[
            const SizedBox(height: 18),
            action!,
          ],
        ],
      ),
    );
  }
}

/// Modal backdrop showing our custom animated printer loader during long tasks
/// such as PDF preparation, spooler submission, or test-page rendering.
class PrintingProgressOverlay extends StatelessWidget {
  const PrintingProgressOverlay({
    super.key,
    required this.visible,
    required this.title,
    required this.subtitle,
  });

  final bool visible;
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    if (!visible) return const SizedBox.shrink();
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final colors = Theme.of(context).colorScheme;

    return Positioned.fill(
      child: ColoredBox(
        color: Colors.black.withValues(alpha: isDark ? 0.52 : 0.28),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 320),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: AppGlassSurface(
                borderRadius: BorderRadius.circular(28),
                padding: const EdgeInsets.fromLTRB(24, 24, 24, 20),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const PrinterPulseLoader(size: 80),
                    const SizedBox(height: 18),
                    Text(
                      title,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 16,
                        letterSpacing: -0.2,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      subtitle,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 12.5,
                        height: 1.35,
                        color: colors.onSurfaceVariant,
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

/// Shows a clean soft-neumorphic status toast with a 3D illustrative icon.
void showNitroToast(BuildContext context, String message) {
  final messenger = ScaffoldMessenger.maybeOf(context);
  if (messenger == null) return;
  final isDark = Theme.of(context).brightness == Brightness.dark;
  final colors = Theme.of(context).colorScheme;
  final msgLower = message.toLowerCase();

  final (MobileHostIconKind kind, Color accent) = () {
    if (msgLower.contains('success') ||
        msgLower.contains('accepted') ||
        msgLower.contains('verified') ||
        msgLower.contains('online') ||
        msgLower.contains('saved') ||
        msgLower.contains('paired') ||
        msgLower.contains('added') ||
        msgLower.contains('updated')) {
      return (MobileHostIconKind.toastSuccess, AppColors.success);
    }
    if (msgLower.contains('unverified') ||
        msgLower.contains('time') ||
        msgLower.contains('wait') ||
        msgLower.contains('warning') ||
        msgLower.contains('scanning') ||
        msgLower.contains('checking')) {
      return (MobileHostIconKind.toastWarning, AppColors.warning);
    }
    if (msgLower.contains('fail') ||
        msgLower.contains('error') ||
        msgLower.contains('refused') ||
        msgLower.contains('denied') ||
        msgLower.contains('unreachable') ||
        msgLower.contains('offline') ||
        msgLower.contains('removed')) {
      return (MobileHostIconKind.toastError, AppColors.danger);
    }
    return (MobileHostIconKind.toastInfo, AppColors.brand);
  }();

  messenger.hideCurrentSnackBar();
  messenger.showSnackBar(
    SnackBar(
      behavior: SnackBarBehavior.floating,
      elevation: 0,
      backgroundColor: Colors.transparent,
      padding: EdgeInsets.zero,
      margin: const EdgeInsets.fromLTRB(16, 0, 16, 18),
      duration: const Duration(seconds: 4),
      content: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: isDark
                ? const [Color(0xFF212B49), Color(0xFF19223B)]
                : const [Color(0xFFF7F9FF), Color(0xFFEEF2FB)],
          ),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: accent.withValues(alpha: isDark ? 0.45 : 0.35),
            width: 1.1,
          ),
          boxShadow: AppColors.subtleShadows(isDark),
        ),
        child: Row(
          children: [
            MobileHostClayIcon(kind: kind, size: 28),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                message,
                style: TextStyle(
                  color: colors.onSurface,
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  height: 1.3,
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}
