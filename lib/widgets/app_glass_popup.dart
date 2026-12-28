import 'dart:ui';
import 'package:flutter/material.dart';
import '../theme/app_theme.dart';

bool _isDesktopNeu(BuildContext context) {
  final surface = Theme.of(context).colorScheme.surface;
  return Theme.of(context).brightness == Brightness.light
      ? (surface == const Color(0xFFEEF0FA) ||
          surface == const Color(0xFFEEF0FC))
      : surface == const Color(0xFF1B2138);
}

/// Performance-conscious frosted glassmorphism container wrapped in a
/// [RepaintBoundary] so child interactions do not re-blur the backdrop.
class AppGlassSurface extends StatelessWidget {
  const AppGlassSurface({
    super.key,
    required this.child,
    this.borderRadius = const BorderRadius.all(Radius.circular(26)),
    this.blurSigma = 14.0,
    this.padding,
    this.showShadow = true,
    this.isSheet = false,
  });

  final Widget child;
  final BorderRadius borderRadius;
  final double blurSigma;
  final EdgeInsetsGeometry? padding;
  final bool showShadow;
  final bool isSheet;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    if (_isDesktopNeu(context)) {
      return RepaintBoundary(
        child: Container(
          decoration: BoxDecoration(
            borderRadius: borderRadius,
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: isDark
                  ? const [Color(0xFF212842), Color(0xFF1B2138)]
                  : const [Color(0xFFF6F7FE), Color(0xFFEEF0FA)],
            ),
            border: Border.all(
              color: isDark
                  ? Colors.white.withValues(alpha: 0.08)
                  : Colors.white.withValues(alpha: 0.80),
              width: 0.9,
            ),
            boxShadow: showShadow
                ? [
                    BoxShadow(
                      color: isDark
                          ? Colors.black.withValues(alpha: 0.42)
                          : const Color(0xFF5D679A).withValues(alpha: 0.22),
                      blurRadius: 24,
                      offset: const Offset(0, 10),
                    ),
                  ]
                : null,
          ),
          child: ClipRRect(
            borderRadius: borderRadius,
            child: Material(
              type: MaterialType.transparency,
              child: padding != null
                  ? Padding(padding: padding!, child: child)
                  : child,
            ),
          ),
        ),
      );
    }

    final gradientColors = isDark
        ? [
            const Color(0xFF1A2236).withValues(alpha: 0.88),
            const Color(0xFF101726).withValues(alpha: 0.80),
          ]
        : [
            Colors.white.withValues(alpha: 0.90),
            const Color(0xFFF4F7FD).withValues(alpha: 0.82),
          ];
    final rimColor = isDark
        ? Colors.white.withValues(alpha: 0.14)
        : Colors.white.withValues(alpha: 0.86);

    return RepaintBoundary(
      child: Container(
        decoration: BoxDecoration(
          borderRadius: borderRadius,
          boxShadow: showShadow
              ? [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: isDark ? 0.44 : 0.14),
                    blurRadius: isSheet ? 26 : 30,
                    offset: isSheet ? const Offset(0, -6) : const Offset(0, 14),
                  ),
                  BoxShadow(
                    color: Colors.black.withValues(alpha: isDark ? 0.16 : 0.04),
                    blurRadius: 8,
                    offset: const Offset(0, 2),
                  ),
                ]
              : null,
        ),
        child: ClipRRect(
          borderRadius: borderRadius,
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: blurSigma, sigmaY: blurSigma),
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: gradientColors,
                ),
                borderRadius: borderRadius,
                border: Border.all(color: rimColor, width: 1.15),
              ),
              child: Material(
                type: MaterialType.transparency,
                child: padding != null
                    ? Padding(padding: padding!, child: child)
                    : child,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Inner translucent panel for cards or key-value sections inside glass popups.
class AppGlassTile extends StatelessWidget {
  const AppGlassTile({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(14),
    this.borderRadius = 16,
    this.tintColor,
    this.borderColor,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final double borderRadius;
  final Color? tintColor;
  final Color? borderColor;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    if (_isDesktopNeu(context)) {
      final radius = borderRadius < 18 ? 18.0 : borderRadius;
      return Container(
        width: double.infinity,
        padding: padding,
        decoration: BoxDecoration(
          color: tintColor ??
              (isDark ? const Color(0xFF161B2E) : const Color(0xFFE5E8F7)),
          borderRadius: BorderRadius.circular(radius),
          border: Border.all(
            color: borderColor ??
                Colors.white.withValues(alpha: isDark ? 0.08 : 0.86),
            width: 1.05,
          ),
        ),
        child: child,
      );
    }
    return Container(
      width: double.infinity,
      padding: padding,
      decoration: BoxDecoration(
        color: tintColor ??
            (isDark
                ? Colors.white.withValues(alpha: 0.055)
                : Colors.white.withValues(alpha: 0.62)),
        borderRadius: BorderRadius.circular(borderRadius),
        border: Border.all(
          color: borderColor ??
              (isDark
                  ? Colors.white.withValues(alpha: 0.10)
                  : Colors.black.withValues(alpha: 0.06)),
        ),
      ),
      child: child,
    );
  }
}

/// Custom minimal glassmorphism dialog replacing stock [AlertDialog]s.
class AppGlassDialog extends StatelessWidget {
  const AppGlassDialog({
    super.key,
    this.title,
    this.subtitle,
    this.icon,
    this.iconWidget,
    this.accentColor = AppColors.brand,
    this.headerTrailing,
    required this.content,
    this.actions,
    this.maxWidth = 420,
    this.padding = const EdgeInsets.fromLTRB(20, 20, 20, 18),
  });

  final String? title;
  final String? subtitle;
  final IconData? icon;
  final Widget? iconWidget;
  final Color accentColor;
  final Widget? headerTrailing;
  final Widget content;
  final Widget? actions;
  final double maxWidth;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final neu = _isDesktopNeu(context);
    final mq = MediaQuery.of(context);
    final maxH = (mq.size.height - mq.viewInsets.bottom - 48)
        .clamp(180.0, mq.size.height);

    return Dialog(
      backgroundColor: Colors.transparent,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 20),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxWidth, maxHeight: maxH),
        child: AppGlassSurface(
          borderRadius: BorderRadius.circular(neu ? 28 : 26),
          padding: padding,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (title != null || icon != null || iconWidget != null) ...[
                Row(
                  children: [
                    if (iconWidget != null || icon != null) ...[
                      Container(
                        width: 44,
                        height: 44,
                        decoration: BoxDecoration(
                          color: isDark
                              ? Colors.white.withValues(alpha: 0.06)
                              : const Color(0xFFE7EEFC).withValues(alpha: 0.85),
                          borderRadius: BorderRadius.circular(15),
                          border: Border.all(
                            color: AppColors.cardBorder(isDark),
                            width: 0.85,
                          ),
                        ),
                        child: Center(
                          child: iconWidget ??
                              Icon(icon, color: accentColor, size: 20),
                        ),
                      ),
                      const SizedBox(width: 12),
                    ],
                    if (title != null)
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              title!,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontWeight: FontWeight.w800,
                                fontSize: 17,
                                letterSpacing: -0.25,
                              ),
                            ),
                            if (subtitle != null &&
                                subtitle!.trim().isNotEmpty) ...[
                              const SizedBox(height: 2),
                              Text(
                                subtitle!,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 12,
                                  color: colors.onSurfaceVariant,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    if (headerTrailing != null) headerTrailing!,
                  ],
                ),
                const SizedBox(height: 16),
              ],
              Flexible(child: content),
              if (actions != null) ...[
                const SizedBox(height: 18),
                actions!,
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Minimal reusable confirmation dialog rendered inside [AppGlassDialog].
class AppConfirmDialog extends StatelessWidget {
  const AppConfirmDialog({
    super.key,
    required this.title,
    required this.message,
    required this.confirmLabel,
    this.cancelLabel = 'Cancel',
    this.icon,
    this.iconWidget,
    this.accentColor,
    this.isDestructive = false,
    this.extraContent,
  });

  final String title;
  final String message;
  final String confirmLabel;
  final String cancelLabel;
  final IconData? icon;
  final Widget? iconWidget;
  final Color? accentColor;
  final bool isDestructive;
  final Widget? extraContent;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final resolvedAccent =
        accentColor ?? (isDestructive ? AppColors.danger : AppColors.brand);

    return AppGlassDialog(
      title: title,
      icon: icon ??
          (isDestructive
              ? Icons.delete_outline_rounded
              : Icons.help_outline_rounded),
      iconWidget: iconWidget,
      accentColor: resolvedAccent,
      maxWidth: 380,
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              message,
              style: TextStyle(
                fontSize: 13.5,
                height: 1.45,
                color: colors.onSurfaceVariant,
              ),
            ),
            if (extraContent != null) ...[
              const SizedBox(height: 12),
              extraContent!,
            ],
          ],
        ),
      ),
      actions: Builder(
        builder: (ctx) {
          final neu = _isDesktopNeu(ctx);
          final useGradient = neu && !isDestructive;
          return Row(
            children: [
              Expanded(
                flex: 2,
                child: OutlinedButton(
                  onPressed: () => Navigator.pop(ctx, false),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(0, 44),
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    shape: neu
                        ? const StadiumBorder()
                        : RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(13),
                          ),
                  ),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      cancelLabel,
                      maxLines: 1,
                      softWrap: false,
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                flex: 3,
                child: useGradient
                    ? Container(
                        height: 44,
                        decoration: ShapeDecoration(
                          shape: const StadiumBorder(),
                          gradient: const LinearGradient(
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                            colors: [Color(0xFFBD83FF), Color(0xFF6625F6)],
                          ),
                          shadows: [
                            BoxShadow(
                              color: const Color(0xFF783BFF)
                                  .withValues(alpha: 0.22),
                              blurRadius: 10,
                              offset: const Offset(0, 4),
                            ),
                          ],
                        ),
                        child: Material(
                          type: MaterialType.transparency,
                          shape: const StadiumBorder(),
                          child: InkWell(
                            customBorder: const StadiumBorder(),
                            onTap: () => Navigator.pop(ctx, true),
                            child: Padding(
                              padding:
                                  const EdgeInsets.symmetric(horizontal: 14),
                              child: Center(
                                child: FittedBox(
                                  fit: BoxFit.scaleDown,
                                  child: Text(
                                    confirmLabel,
                                    maxLines: 1,
                                    softWrap: false,
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      )
                    : FilledButton(
                        onPressed: () => Navigator.pop(ctx, true),
                        style: FilledButton.styleFrom(
                          backgroundColor: isDestructive
                              ? (neu
                                  ? const Color(0xFFFF6068)
                                  : AppColors.danger)
                              : resolvedAccent,
                          minimumSize: const Size(0, 44),
                          padding: const EdgeInsets.symmetric(horizontal: 14),
                          shape: neu
                              ? const StadiumBorder()
                              : RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(13),
                                ),
                        ),
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            confirmLabel,
                            maxLines: 1,
                            softWrap: false,
                            style: const TextStyle(fontWeight: FontWeight.w800),
                          ),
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
