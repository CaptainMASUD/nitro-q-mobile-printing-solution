import 'package:flutter/material.dart';
import 'app_glass_popup.dart';

/// Fast, GPU-light horizontal slide + fade route transition that avoids
/// Android's heavy full-screen zoom scaling pass during form navigation.
class SnappyPageTransitionsBuilder extends PageTransitionsBuilder {
  const SnappyPageTransitionsBuilder();

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    final curved = CurvedAnimation(
      parent: animation,
      curve: Curves.easeOutCubic,
      reverseCurve: Curves.easeInCubic,
    );

    final offsetAnim = Tween<Offset>(
      begin: const Offset(0.06, 0),
      end: Offset.zero,
    ).animate(curved);

    return FadeTransition(
      opacity: curved,
      child: SlideTransition(
        position: offsetAnim,
        child: RepaintBoundary(child: child),
      ),
    );
  }
}

/// Navigation helpers with crisp 210ms open / 170ms close microinteractions.
abstract final class AppRoute {
  static Future<T?> push<T>(BuildContext context, Widget page) {
    return Navigator.of(context).push<T>(
      PageRouteBuilder<T>(
        transitionDuration: const Duration(milliseconds: 210),
        reverseTransitionDuration: const Duration(milliseconds: 170),
        pageBuilder: (context, animation, secondaryAnimation) => page,
        transitionsBuilder: (context, animation, secondaryAnimation, child) {
          final curved = CurvedAnimation(
            parent: animation,
            curve: Curves.easeOutCubic,
            reverseCurve: Curves.easeInCubic,
          );
          final slide = Tween<Offset>(
            begin: const Offset(0.07, 0),
            end: Offset.zero,
          ).animate(curved);

          return FadeTransition(
            opacity: curved,
            child: SlideTransition(
              position: slide,
              child: RepaintBoundary(child: child),
            ),
          );
        },
      ),
    );
  }
}

/// Snappy dialog & bottom-sheet animations with soft scale+fade microinteractions.
abstract final class AppModal {
  static const AnimationStyle sheetAnimationStyle = AnimationStyle(
    duration: Duration(milliseconds: 220),
    reverseDuration: Duration(milliseconds: 170),
  );

  static Future<T?> showSmoothDialog<T>({
    required BuildContext context,
    required WidgetBuilder builder,
    bool barrierDismissible = true,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return showGeneralDialog<T>(
      context: context,
      barrierDismissible: barrierDismissible,
      barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
      barrierColor: Colors.black.withValues(alpha: isDark ? 0.50 : 0.28),
      transitionDuration: const Duration(milliseconds: 190),
      pageBuilder: (ctx, animation, secondaryAnimation) => builder(ctx),
      transitionBuilder: (ctx, animation, secondaryAnimation, child) {
        final curved = CurvedAnimation(
          parent: animation,
          curve: Curves.easeOutCubic,
          reverseCurve: Curves.easeInCubic,
        );
        final scale = Tween<double>(begin: 0.94, end: 1.0).animate(curved);

        return FadeTransition(
          opacity: curved,
          child: ScaleTransition(
            scale: scale,
            child: RepaintBoundary(child: child),
          ),
        );
      },
    );
  }

  /// Presents a custom frosted glassmorphism bottom sheet with sleek minimal
  /// top handle and smooth animation.
  static Future<T?> showGlassBottomSheet<T>({
    required BuildContext context,
    required WidgetBuilder builder,
    bool isScrollControlled = true,
    bool showHandle = true,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return showModalBottomSheet<T>(
      context: context,
      isScrollControlled: isScrollControlled,
      showDragHandle: false,
      elevation: 0,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black.withValues(alpha: isDark ? 0.52 : 0.28),
      sheetAnimationStyle: sheetAnimationStyle,
      builder: (sheetCtx) {
        final colors = Theme.of(sheetCtx).colorScheme;
        return Padding(
          padding: EdgeInsets.only(
            top: MediaQuery.paddingOf(sheetCtx).top + 12,
          ),
          child: AppGlassSurface(
            borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
            isSheet: true,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (showHandle)
                  Padding(
                    padding: const EdgeInsets.only(top: 10, bottom: 6),
                    child: Container(
                      width: 36,
                      height: 4,
                      decoration: BoxDecoration(
                        color: colors.onSurface.withValues(
                          alpha: isDark ? 0.26 : 0.16,
                        ),
                        borderRadius: BorderRadius.circular(99),
                      ),
                    ),
                  ),
                Flexible(child: builder(sheetCtx)),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// Lightweight tactile press microinteraction (`0.97` GPU transform scale).
class TappableScale extends StatefulWidget {
  const TappableScale({
    super.key,
    required this.child,
    this.scale = 0.97,
  });

  final Widget child;
  final double scale;

  @override
  State<TappableScale> createState() => _TappableScaleState();
}

class _TappableScaleState extends State<TappableScale> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (_) {
        if (!_pressed && mounted) setState(() => _pressed = true);
      },
      onPointerUp: (_) {
        if (_pressed && mounted) setState(() => _pressed = false);
      },
      onPointerCancel: (_) {
        if (_pressed && mounted) setState(() => _pressed = false);
      },
      child: AnimatedScale(
        scale: _pressed ? widget.scale : 1.0,
        duration: Duration(milliseconds: _pressed ? 80 : 140),
        curve: Curves.easeOutCubic,
        child: widget.child,
      ),
    );
  }
}

/// Runs expensive I/O (such as Android Keystore reads) right after the route's
/// enter transition completes so opening a screen never drops frames.
void runAfterTransition(BuildContext context, VoidCallback action) {
  WidgetsBinding.instance.addPostFrameCallback((_) {
    if (!context.mounted) return;
    final anim = ModalRoute.of(context)?.animation;
    if (anim == null || anim.isCompleted) {
      action();
      return;
    }
    void listener(AnimationStatus status) {
      if (status == AnimationStatus.completed) {
        anim.removeStatusListener(listener);
        if (context.mounted) action();
      }
    }

    anim.addStatusListener(listener);
  });
}
