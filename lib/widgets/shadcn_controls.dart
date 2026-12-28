import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Single selectable option displayed inside a [ShadSelect] popover.
class ShadSelectItem<T> {
  const ShadSelectItem({
    required this.value,
    required this.label,
    this.subtitle,
    this.icon,
    this.iconWidget,
  });

  final T value;
  final String label;
  final String? subtitle;
  final IconData? icon;
  final Widget? iconWidget;
}

/// Custom shadcn/ui-styled Select dropdown with crisp 1px borders, focus ring,
/// anchored floating popover card, hover highlights, and selected checkmarks.
class ShadSelect<T> extends StatefulWidget {
  const ShadSelect({
    super.key,
    required this.value,
    required this.items,
    required this.onChanged,
    this.label,
    this.hint,
    this.prefixIcon,
    this.prefixWidget,
    this.isExpanded = false,
    this.enabled = true,
    this.compact = false,
    this.showSubtitleInTrigger = false,
    this.borderRadius = 10,
    this.maxMenuWidth,
  });

  final T value;
  final List<ShadSelectItem<T>> items;
  final ValueChanged<T>? onChanged;
  final String? label;
  final String? hint;
  final IconData? prefixIcon;
  final Widget? prefixWidget;
  final bool isExpanded;
  final bool enabled;
  final bool compact;
  final bool showSubtitleInTrigger;
  final double borderRadius;
  final double? maxMenuWidth;

  @override
  State<ShadSelect<T>> createState() => _ShadSelectState<T>();
}

class _ShadSelectState<T> extends State<ShadSelect<T>> {
  bool _hovered = false;
  bool _open = false;

  ShadSelectItem<T>? get _selectedItem {
    for (final item in widget.items) {
      if (item.value == widget.value) return item;
    }
    return null;
  }

  Future<void> _openPopover() async {
    if (!widget.enabled || widget.onChanged == null || widget.items.isEmpty) {
      return;
    }
    final box = context.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize) return;
    final offset = box.localToGlobal(Offset.zero);
    final anchorRect = offset & box.size;

    setState(() => _open = true);
    var hasPick = false;
    late T pickedValue;

    try {
      await Navigator.of(context).push<void>(
        _ShadSelectPopoverRoute<T>(
          anchorRect: anchorRect,
          items: widget.items,
          selectedValue: widget.value,
          maxMenuWidth: widget.maxMenuWidth,
          onPick: (v) {
            hasPick = true;
            pickedValue = v;
          },
        ),
      );
    } finally {
      if (mounted) {
        setState(() => _open = false);
      }
    }

    if (hasPick && mounted) {
      widget.onChanged?.call(pickedValue);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final active = widget.enabled && widget.onChanged != null;
    final selected = _selectedItem;

    final fillColor = !active
        ? (isDark ? const Color(0xFF141827) : const Color(0xFFECEFF7))
        : (isDark ? const Color(0xFF131829) : const Color(0xFFFAFBFD));

    final borderColor = _open
        ? colors.primary
        : _hovered && active
            ? (isDark
                ? Colors.white.withValues(alpha: 0.24)
                : const Color(0xFFA7B2D3))
            : (isDark
                ? Colors.white.withValues(alpha: 0.12)
                : const Color(0xFFD0D7EE));

    final textColor = !active
        ? colors.onSurfaceVariant.withValues(alpha: 0.65)
        : (selected != null ? colors.onSurface : colors.onSurfaceVariant);

    final trigger = MouseRegion(
      cursor: active ? SystemMouseCursors.click : SystemMouseCursors.basic,
      onEnter: active ? (_) => setState(() => _hovered = true) : null,
      onExit: active ? (_) => setState(() => _hovered = false) : null,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: active ? _openPopover : null,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 140),
          curve: Curves.easeOutCubic,
          constraints: BoxConstraints(
            minHeight: widget.compact ? 36 : 42,
            minWidth: widget.isExpanded ? double.infinity : 0,
          ),
          padding: EdgeInsets.symmetric(
            horizontal: widget.compact ? 11 : 12,
            vertical: widget.compact ? 7 : 9,
          ),
          decoration: BoxDecoration(
            color: fillColor,
            borderRadius: BorderRadius.circular(widget.borderRadius),
            border: Border.all(
              color: borderColor,
              width: _open ? 1.5 : 1.0,
            ),
            boxShadow: _open
                ? [
                    BoxShadow(
                      color: colors.primary.withValues(alpha: 0.16),
                      spreadRadius: 2.5,
                      blurRadius: 0,
                    ),
                  ]
                : const [],
          ),
          child: Row(
            mainAxisSize:
                widget.isExpanded ? MainAxisSize.max : MainAxisSize.min,
            children: [
              if (widget.prefixWidget != null) ...[
                widget.prefixWidget!,
                const SizedBox(width: 9),
              ] else if (widget.prefixIcon != null) ...[
                Icon(
                  widget.prefixIcon,
                  size: 17,
                  color: _open ? colors.primary : colors.onSurfaceVariant,
                ),
                const SizedBox(width: 9),
              ],
              if (widget.isExpanded)
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        selected?.label ?? widget.hint ?? 'Select...',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: widget.compact ? 12.5 : 13,
                          fontWeight: FontWeight.w700,
                          color: textColor,
                        ),
                      ),
                      if (widget.showSubtitleInTrigger &&
                          selected?.subtitle != null &&
                          selected!.subtitle!.trim().isNotEmpty) ...[
                        const SizedBox(height: 1.5),
                        Text(
                          selected.subtitle!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w500,
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ],
                  ),
                )
              else
                Flexible(
                  child: Text(
                    selected?.label ?? widget.hint ?? 'Select...',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: widget.compact ? 12.5 : 13,
                      fontWeight: FontWeight.w600,
                      color: textColor,
                    ),
                  ),
                ),
              const SizedBox(width: 8),
              Icon(
                Icons.unfold_more_rounded,
                size: 17,
                color: colors.onSurfaceVariant.withValues(alpha: 0.8),
              ),
            ],
          ),
        ),
      ),
    );

    if (widget.label == null || widget.label!.trim().isEmpty) {
      return trigger;
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 2, bottom: 5),
          child: Text(
            widget.label!,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: _open ? colors.primary : colors.onSurfaceVariant,
            ),
          ),
        ),
        trigger,
      ],
    );
  }
}

class _ShadSelectPopoverRoute<T> extends PopupRoute<void> {
  _ShadSelectPopoverRoute({
    required this.anchorRect,
    required this.items,
    required this.selectedValue,
    required this.onPick,
    this.maxMenuWidth,
  });

  final Rect anchorRect;
  final List<ShadSelectItem<T>> items;
  final T selectedValue;
  final ValueChanged<T> onPick;
  final double? maxMenuWidth;

  @override
  Color? get barrierColor => Colors.transparent;

  @override
  bool get barrierDismissible => true;

  @override
  String? get barrierLabel => 'Dismiss dropdown';

  @override
  Duration get transitionDuration => const Duration(milliseconds: 145);

  @override
  Duration get reverseTransitionDuration => const Duration(milliseconds: 110);

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) {
    final mq = MediaQuery.of(context);
    final screen = mq.size;
    final pad = mq.padding;
    final spaceBelow = screen.height - pad.bottom - anchorRect.bottom - 12;
    final spaceAbove = anchorRect.top - pad.top - 12;
    final opensAbove = spaceBelow < 180 && spaceAbove > spaceBelow;

    final maxH = math.min(
      280.0,
      math.max(120.0, opensAbove ? spaceAbove : spaceBelow),
    );
    final width = math.min(
      screen.width - 24.0,
      math.max(anchorRect.width, maxMenuWidth ?? 190.0),
    );

    final curved = CurvedAnimation(
      parent: animation,
      curve: Curves.easeOutCubic,
      reverseCurve: Curves.easeInCubic,
    );

    return SafeArea(
      child: CustomSingleChildLayout(
        delegate: _ShadSelectPositionDelegate(
          anchorRect: anchorRect,
          screenSize: screen,
          safePadding: pad,
          opensAbove: opensAbove,
        ),
        child: FadeTransition(
          opacity: curved,
          child: ScaleTransition(
            scale: Tween<double>(begin: 0.96, end: 1.0).animate(curved),
            alignment:
                opensAbove ? Alignment.bottomCenter : Alignment.topCenter,
            child: ConstrainedBox(
              constraints: BoxConstraints(
                minWidth: math.min(anchorRect.width, screen.width - 24),
                maxWidth: width,
                maxHeight: maxH,
              ),
              child: _ShadSelectPopoverCard<T>(
                items: items,
                selectedValue: selectedValue,
                onPick: (v) {
                  onPick(v);
                  Navigator.of(context).pop();
                },
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ShadSelectPositionDelegate extends SingleChildLayoutDelegate {
  const _ShadSelectPositionDelegate({
    required this.anchorRect,
    required this.screenSize,
    required this.safePadding,
    required this.opensAbove,
  });

  final Rect anchorRect;
  final Size screenSize;
  final EdgeInsets safePadding;
  final bool opensAbove;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) =>
      constraints.loosen();

  @override
  Offset getPositionForChild(Size size, Size childSize) {
    final minX = safePadding.left + 12.0;
    final maxX = math.max(minX, screenSize.width - safePadding.right - childSize.width - 12.0);
    final x = anchorRect.left.clamp(minX, maxX);

    final desiredY = opensAbove
        ? anchorRect.top - childSize.height - 6.0
        : anchorRect.bottom + 6.0;
    final minY = safePadding.top + 8.0;
    final maxY = math.max(minY, screenSize.height - safePadding.bottom - childSize.height - 8.0);
    final y = desiredY.clamp(minY, maxY);

    return Offset(x, y);
  }

  @override
  bool shouldRelayout(covariant _ShadSelectPositionDelegate old) =>
      anchorRect != old.anchorRect ||
      screenSize != old.screenSize ||
      opensAbove != old.opensAbove;
}

class _ShadSelectPopoverCard<T> extends StatelessWidget {
  const _ShadSelectPopoverCard({
    required this.items,
    required this.selectedValue,
    required this.onPick,
  });

  final List<ShadSelectItem<T>> items;
  final T selectedValue;
  final ValueChanged<T> onPick;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;

    return Container(
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF192036) : Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: isDark
              ? Colors.white.withValues(alpha: 0.12)
              : const Color(0xFFD5DCF0),
          width: 1.0,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.42 : 0.10),
            blurRadius: 18,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Material(
        type: MaterialType.transparency,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(12),
          child: ListView.builder(
            shrinkWrap: true,
            padding: const EdgeInsets.all(5),
            itemCount: items.length,
            itemBuilder: (_, idx) {
              final item = items[idx];
              final isSelected = item.value == selectedValue;
              return _ShadSelectRow<T>(
                item: item,
                isSelected: isSelected,
                isDark: isDark,
                colors: colors,
                onTap: () => onPick(item.value),
              );
            },
          ),
        ),
      ),
    );
  }
}

class _ShadSelectRow<T> extends StatefulWidget {
  const _ShadSelectRow({
    required this.item,
    required this.isSelected,
    required this.isDark,
    required this.colors,
    required this.onTap,
  });

  final ShadSelectItem<T> item;
  final bool isSelected;
  final bool isDark;
  final ColorScheme colors;
  final VoidCallback onTap;

  @override
  State<_ShadSelectRow<T>> createState() => _ShadSelectRowState<T>();
}

class _ShadSelectRowState<T> extends State<_ShadSelectRow<T>> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final bg = widget.isSelected
        ? widget.colors.primary.withValues(alpha: widget.isDark ? 0.20 : 0.09)
        : (_hovered
            ? (widget.isDark
                ? Colors.white.withValues(alpha: 0.06)
                : const Color(0xFFF1F4FC))
            : Colors.transparent);

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: widget.onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(8),
          ),
          child: Row(
            children: [
              if (widget.item.iconWidget != null) ...[
                widget.item.iconWidget!,
                const SizedBox(width: 9),
              ] else if (widget.item.icon != null) ...[
                Icon(
                  widget.item.icon,
                  size: 16,
                  color: widget.isSelected
                      ? widget.colors.primary
                      : widget.colors.onSurfaceVariant,
                ),
                const SizedBox(width: 8),
              ],
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      widget.item.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: widget.isSelected
                            ? FontWeight.w700
                            : FontWeight.w500,
                        color: widget.isSelected
                            ? widget.colors.primary
                            : widget.colors.onSurface,
                      ),
                    ),
                    if (widget.item.subtitle != null &&
                        widget.item.subtitle!.trim().isNotEmpty)
                      Text(
                        widget.item.subtitle!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11,
                          color: widget.colors.onSurfaceVariant,
                        ),
                      ),
                  ],
                ),
              ),
              if (widget.isSelected) ...[
                const SizedBox(width: 8),
                Icon(
                  Icons.check_rounded,
                  size: 16,
                  color: widget.colors.primary,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Clean shadcn/ui-styled toggle switch with crisp pill track, focus/active
/// elevation, and smooth thumb transition.
class ShadSwitch extends StatefulWidget {
  const ShadSwitch({
    super.key,
    required this.value,
    required this.onChanged,
    this.semanticsLabel,
  });

  final bool value;
  final ValueChanged<bool>? onChanged;
  final String? semanticsLabel;

  @override
  State<ShadSwitch> createState() => _ShadSwitchState();
}

class _ShadSwitchState extends State<ShadSwitch> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final enabled = widget.onChanged != null;

    final trackColor = widget.value
        ? colors.primary
        : (_hovered && enabled
            ? (isDark ? const Color(0xFF283354) : const Color(0xFFD5DDF2))
            : (isDark ? const Color(0xFF1E2744) : const Color(0xFFE0E7F6)));

    final borderColor = widget.value
        ? colors.primary
        : (isDark
            ? Colors.white.withValues(alpha: 0.14)
            : const Color(0xFFC3CEE9));

    return Semantics(
      toggled: widget.value,
      enabled: enabled,
      label: widget.semanticsLabel,
      child: MouseRegion(
        cursor: enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
        onEnter: enabled ? (_) => setState(() => _hovered = true) : null,
        onExit: enabled ? (_) => setState(() => _hovered = false) : null,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: enabled ? () => widget.onChanged!(!widget.value) : null,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 160),
            curve: Curves.easeOutCubic,
            width: 44,
            height: 24,
            padding: const EdgeInsets.all(2.5),
            decoration: BoxDecoration(
              color: trackColor,
              borderRadius: BorderRadius.circular(999),
              border: Border.all(color: borderColor, width: 1.0),
              boxShadow: widget.value
                  ? [
                      BoxShadow(
                        color: colors.primary.withValues(alpha: 0.28),
                        blurRadius: 8,
                        offset: const Offset(0, 2),
                      ),
                    ]
                  : const [],
            ),
            child: AnimatedAlign(
              duration: const Duration(milliseconds: 160),
              curve: Curves.easeOutCubic,
              alignment:
                  widget.value ? Alignment.centerRight : Alignment.centerLeft,
              child: Container(
                width: 17,
                height: 17,
                decoration: BoxDecoration(
                  color: Colors.white,
                  shape: BoxShape.circle,
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.18),
                      blurRadius: 4,
                      offset: const Offset(0, 1.5),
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

/// Crisp shadcn/ui badge pill for status tags and compact counts.
class ShadBadge extends StatelessWidget {
  const ShadBadge({
    super.key,
    required this.label,
    this.accent,
    this.icon,
  });

  final String label;
  final Color? accent;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final tone = accent ?? colors.primary;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3.5),
      decoration: BoxDecoration(
        color: tone.withValues(alpha: isDark ? 0.18 : 0.10),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(
          color: tone.withValues(alpha: isDark ? 0.36 : 0.22),
          width: 0.9,
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 12, color: tone),
            const SizedBox(width: 4),
          ],
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: tone,
            ),
          ),
        ],
      ),
    );
  }
}
