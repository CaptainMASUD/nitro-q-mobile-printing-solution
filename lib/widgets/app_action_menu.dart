import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../theme/app_theme.dart';
import 'app_glass_popup.dart';
import 'app_transitions.dart';

/// Descriptor for one option inside [AppActionMenuButton]'s custom popover menu.
class AppActionMenuItem<T> {
  const AppActionMenuItem({
    required this.value,
    required this.label,
    required this.icon,
    this.customIcon,
    this.iconColor,
    this.isDestructive = false,
    this.isActive = false,
    this.showDividerBefore = false,
  });

  final T value;
  final String label;
  final IconData icon;
  final Widget? customIcon;
  final Color? iconColor;
  final bool isDestructive;
  final bool isActive;
  final bool showDividerBefore;
}

/// Reusable set of printer card actions shared between Home and Printers tabs.
List<AppActionMenuItem<String>> buildPrinterMenuItems({
  required bool isDefault,
}) {
  return [
    AppActionMenuItem<String>(
      value: 'default',
      label: isDefault ? 'Default printer' : 'Set as default',
      icon: Icons.verified_rounded,
      iconColor: AppColors.success,
      isActive: isDefault,
    ),
    const AppActionMenuItem<String>(
      value: 'edit',
      label: 'Edit settings',
      icon: Icons.tune_rounded,
      iconColor: AppColors.brand,
    ),
    const AppActionMenuItem<String>(
      value: 'test_page',
      label: 'Print test page',
      icon: Icons.print_rounded,
      iconColor: AppColors.indigoAccent,
    ),
    const AppActionMenuItem<String>(
      value: 'delete',
      label: 'Remove printer',
      icon: Icons.delete_outline_rounded,
      isDestructive: true,
      showDividerBefore: true,
    ),
  ];
}

bool _isActionMenuNeu(BuildContext context) {
  final surface = Theme.of(context).colorScheme.surface;
  return Theme.of(context).brightness == Brightness.light
      ? (surface == const Color(0xFFEEF0FA) ||
          surface == const Color(0xFFEEF0FC))
      : surface == const Color(0xFF1B2138);
}

/// Custom-styled three-dot trigger button that opens a smooth floating popover
/// action menu aligned to the button and styled to match Universal Print cards.
class AppActionMenuButton<T> extends StatelessWidget {
  const AppActionMenuButton({
    super.key,
    required this.items,
    required this.onSelected,
    this.menuTitle,
    this.menuSubtitle,
    this.menuIcon,
    this.menuIconWidget,
    this.menuAccent = AppColors.brand,
    this.tooltip = 'More options',
    this.compact = false,
  });

  final List<AppActionMenuItem<T>> items;
  final ValueChanged<T> onSelected;
  final String? menuTitle;
  final String? menuSubtitle;
  final IconData? menuIcon;
  final Widget? menuIconWidget;
  final Color menuAccent;
  final String tooltip;
  final bool compact;

  Future<void> _openMenu(BuildContext buttonContext) async {
    final box = buttonContext.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize) return;
    final topLeft = box.localToGlobal(Offset.zero);
    final anchorRect = topLeft & box.size;

    final chosen = await Navigator.of(buttonContext).push<T>(
      _ActionMenuPopupRoute<T>(
        anchorRect: anchorRect,
        items: items,
        menuTitle: menuTitle,
        menuSubtitle: menuSubtitle,
        menuIcon: menuIcon,
        menuIconWidget: menuIconWidget,
        menuAccent: menuAccent,
      ),
    );
    if (chosen != null) {
      onSelected(chosen);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final neu = _isActionMenuNeu(context);
    final size = compact ? 30.0 : 34.0;
    final radius = compact ? 9.5 : 11.0;

    if (neu) {
      final neuSize = compact ? 32.0 : 36.0;
      return TappableScale(
        scale: 0.92,
        child: Tooltip(
          message: tooltip,
          child: Builder(
            builder: (btnCtx) => DecoratedBox(
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: isDark
                      ? const [Color(0xFF212842), Color(0xFF1B2138)]
                      : const [Color(0xFFF6F7FE), Color(0xFFEEF0FA)],
                ),
                border: Border.all(
                  color: isDark
                      ? Colors.white.withValues(alpha: 0.065)
                      : Colors.white.withValues(alpha: 0.80),
                  width: 0.9,
                ),
                boxShadow: isDark
                    ? [
                        BoxShadow(
                          color: const Color(0xFF040712).withValues(alpha: 0.34),
                          blurRadius: 9,
                          offset: const Offset(3, 4),
                        ),
                      ]
                    : [
                        BoxShadow(
                          color: const Color(0xFF737DAF).withValues(alpha: 0.19),
                          blurRadius: 12,
                          offset: const Offset(4, 6),
                        ),
                      ],
              ),
              child: Material(
                type: MaterialType.transparency,
                shape: const CircleBorder(),
                child: InkWell(
                  customBorder: const CircleBorder(),
                  onTap: () => _openMenu(btnCtx),
                  child: SizedBox(
                    width: neuSize,
                    height: neuSize,
                    child: Icon(
                      Icons.more_vert_rounded,
                      size: compact ? 18 : 19,
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }

    return TappableScale(
      scale: 0.92,
      child: Tooltip(
        message: tooltip,
        child: Builder(
          builder: (btnCtx) => Material(
            color: isDark
                ? Colors.white.withValues(alpha: 0.055)
                : const Color(0xFFF1F5F9),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(radius),
              side: BorderSide(color: AppColors.cardBorder(isDark)),
            ),
            child: InkWell(
              borderRadius: BorderRadius.circular(radius),
              onTap: () => _openMenu(btnCtx),
              child: SizedBox(
                width: size,
                height: size,
                child: Icon(
                  Icons.more_vert_rounded,
                  size: compact ? 18 : 19,
                  color: colors.onSurfaceVariant,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ActionMenuPopupRoute<T> extends PopupRoute<T> {
  _ActionMenuPopupRoute({
    required this.anchorRect,
    required this.items,
    required this.menuAccent,
    this.menuTitle,
    this.menuSubtitle,
    this.menuIcon,
    this.menuIconWidget,
  });

  final Rect anchorRect;
  final List<AppActionMenuItem<T>> items;
  final String? menuTitle;
  final String? menuSubtitle;
  final IconData? menuIcon;
  final Widget? menuIconWidget;
  final Color menuAccent;

  @override
  Color? get barrierColor => Colors.black.withValues(alpha: 0.16);

  @override
  bool get barrierDismissible => true;

  @override
  String? get barrierLabel => 'Dismiss menu';

  @override
  Duration get transitionDuration => const Duration(milliseconds: 165);

  @override
  Duration get reverseTransitionDuration => const Duration(milliseconds: 120);

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) {
    final mq = MediaQuery.of(context);
    final screenSize = mq.size;
    final safePadding = mq.padding;
    final opensAbove = (screenSize.height - safePadding.bottom - anchorRect.bottom) <
        220;

    final maxMenuWidth = math.min(258.0, screenSize.width - 28.0);
    final maxMenuHeight = math.max(
      140.0,
      screenSize.height - safePadding.top - safePadding.bottom - 28.0,
    );

    final curved = CurvedAnimation(
      parent: animation,
      curve: Curves.easeOutCubic,
      reverseCurve: Curves.easeInCubic,
    );

    return SafeArea(
      child: CustomSingleChildLayout(
        delegate: _ActionMenuPositionDelegate(
          anchorRect: anchorRect,
          safePadding: safePadding,
          preferAbove: opensAbove,
        ),
        child: FadeTransition(
          opacity: curved,
          child: ScaleTransition(
            scale: Tween<double>(begin: 0.92, end: 1.0).animate(curved),
            alignment: opensAbove ? Alignment.bottomRight : Alignment.topRight,
            child: ConstrainedBox(
              constraints: BoxConstraints(
                minWidth: math.min(212.0, maxMenuWidth),
                maxWidth: maxMenuWidth,
                maxHeight: maxMenuHeight,
              ),
              child: _ActionMenuCard<T>(
                items: items,
                menuTitle: menuTitle,
                menuSubtitle: menuSubtitle,
                menuIcon: menuIcon,
                menuIconWidget: menuIconWidget,
                menuAccent: menuAccent,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ActionMenuPositionDelegate extends SingleChildLayoutDelegate {
  _ActionMenuPositionDelegate({
    required this.anchorRect,
    required this.safePadding,
    required this.preferAbove,
  });

  final Rect anchorRect;
  final EdgeInsets safePadding;
  final bool preferAbove;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) =>
      constraints.loosen();

  @override
  Offset getPositionForChild(Size size, Size childSize) {
    const edgeMargin = 14.0;
    const gap = 8.0;

    final maxLeft =
        math.max(edgeMargin, size.width - childSize.width - edgeMargin);
    final left = (anchorRect.right - safePadding.left - childSize.width)
        .clamp(edgeMargin, maxLeft);

    final minTop = edgeMargin;
    final maxTop = math.max(minTop, size.height - childSize.height - edgeMargin);

    final aboveTop = anchorRect.top - safePadding.top - gap - childSize.height;
    final belowTop = anchorRect.bottom - safePadding.top + gap;

    double top;
    if (preferAbove && aboveTop >= minTop) {
      top = aboveTop;
    } else if (belowTop <= maxTop) {
      top = belowTop;
    } else if (aboveTop >= minTop) {
      top = aboveTop;
    } else {
      top = belowTop.clamp(minTop, maxTop);
    }

    return Offset(left, top);
  }

  @override
  bool shouldRelayout(covariant _ActionMenuPositionDelegate oldDelegate) =>
      anchorRect != oldDelegate.anchorRect ||
      safePadding != oldDelegate.safePadding ||
      preferAbove != oldDelegate.preferAbove;
}

class _ActionMenuCard<T> extends StatelessWidget {
  const _ActionMenuCard({
    required this.items,
    required this.menuAccent,
    this.menuTitle,
    this.menuSubtitle,
    this.menuIcon,
    this.menuIconWidget,
  });

  final List<AppActionMenuItem<T>> items;
  final String? menuTitle;
  final String? menuSubtitle;
  final IconData? menuIcon;
  final Widget? menuIconWidget;
  final Color menuAccent;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final neu = _isActionMenuNeu(context);

    return AppGlassSurface(
      borderRadius: BorderRadius.circular(neu ? 24 : 20),
      blurSigma: 14,
      child: SingleChildScrollView(
        padding: const EdgeInsets.only(bottom: 8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (menuTitle != null && menuTitle!.trim().isNotEmpty) ...[
              Container(
                padding: const EdgeInsets.fromLTRB(14, 12, 14, 10),
                color: neu
                    ? (isDark
                        ? Colors.white.withValues(alpha: 0.03)
                        : Colors.white.withValues(alpha: 0.35))
                    : (isDark
                        ? Colors.white.withValues(alpha: 0.04)
                        : Colors.white.withValues(alpha: 0.45)),
                child: Row(
                  children: [
                    if (menuIconWidget != null || menuIcon != null) ...[
                      Container(
                        width: 34,
                        height: 34,
                        decoration: BoxDecoration(
                          color: isDark
                              ? Colors.white.withValues(alpha: 0.06)
                              : const Color(0xFFE7EEFC).withValues(alpha: 0.85),
                          borderRadius: BorderRadius.circular(11),
                          border: Border.all(
                            color: AppColors.cardBorder(isDark),
                            width: 0.8,
                          ),
                        ),
                        child: Center(
                          child: menuIconWidget ??
                              Icon(menuIcon, size: 16, color: menuAccent),
                        ),
                      ),
                      const SizedBox(width: 9),
                    ],
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            menuTitle!,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontWeight: FontWeight.w800,
                              fontSize: 12.5,
                              letterSpacing: -0.1,
                            ),
                          ),
                          if (menuSubtitle != null &&
                              menuSubtitle!.trim().isNotEmpty)
                            Text(
                              menuSubtitle!,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 10.5,
                                color: colors.onSurfaceVariant,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              Divider(
                height: 1,
                thickness: 1,
                color: isDark
                    ? Colors.white.withValues(alpha: 0.08)
                    : Colors.black.withValues(alpha: 0.06),
              ),
            ],
            const SizedBox(height: 5),
            for (final item in items) ...[
              if (item.showDividerBefore)
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 4,
                  ),
                  child: Divider(
                    height: 1,
                    thickness: 1,
                    color: isDark
                        ? Colors.white.withValues(alpha: 0.08)
                        : Colors.black.withValues(alpha: 0.06),
                  ),
                ),
              _ActionMenuRow<T>(item: item),
            ],
          ],
        ),
      ),
    );
  }
}

class _ActionMenuRow<T> extends StatelessWidget {
  const _ActionMenuRow({required this.item});

  final AppActionMenuItem<T> item;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final neu = _isActionMenuNeu(context);
    final accent = item.isDestructive
        ? (neu ? const Color(0xFFFF6068) : AppColors.danger)
        : (item.iconColor ?? AppColors.brand);
    final rowRadius = neu ? 16.0 : 13.0;

    return Padding(
      padding: EdgeInsets.symmetric(horizontal: neu ? 8 : 6, vertical: 2),
      child: Material(
        color: item.isActive
            ? accent.withValues(alpha: isDark ? 0.14 : 0.09)
            : Colors.transparent,
        borderRadius: BorderRadius.circular(rowRadius),
        child: InkWell(
          borderRadius: BorderRadius.circular(rowRadius),
          hoverColor: accent.withValues(alpha: isDark ? 0.10 : 0.06),
          splashColor: accent.withValues(alpha: 0.14),
          highlightColor: accent.withValues(alpha: 0.08),
          onTap: () => Navigator.of(context).pop(item.value),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            child: Row(
              children: [
                Container(
                  width: 32,
                  height: 32,
                  decoration: BoxDecoration(
                    color: item.customIcon != null
                        ? (isDark
                            ? Colors.white.withValues(alpha: 0.06)
                            : const Color(0xFFE7EEFC).withValues(alpha: 0.85))
                        : accent.withValues(alpha: isDark ? 0.2 : 0.11),
                    borderRadius: BorderRadius.circular(neu ? 12 : 10),
                  ),
                  child: Center(
                    child: item.customIcon ??
                        Icon(item.icon, size: 17, color: accent),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    item.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: (item.isDestructive || item.isActive)
                          ? FontWeight.w700
                          : FontWeight.w600,
                      color: item.isDestructive
                          ? AppColors.danger
                          : colors.onSurface,
                    ),
                  ),
                ),
                if (item.isActive) ...[
                  const SizedBox(width: 8),
                  Container(
                    width: 20,
                    height: 20,
                    decoration: BoxDecoration(
                      color: AppColors.success.withValues(
                        alpha: isDark ? 0.22 : 0.14,
                      ),
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(
                      Icons.check_rounded,
                      size: 13,
                      color: AppColors.success,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
