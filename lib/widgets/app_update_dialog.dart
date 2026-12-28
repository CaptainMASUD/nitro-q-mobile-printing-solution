import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../services/app_update_service.dart';
import 'nitro_mobile_artwork.dart';

Future<void> showWhatsNewDialog(
  BuildContext context, {
  required WhatsNewPayload payload,
  required bool isDesktop,
}) {
  return showDialog<void>(
    context: context,
    barrierDismissible: true,
    builder: (ctx) => _ReleaseDialogCard(
      badgeText: 'UPDATED · v${payload.version}',
      title: payload.title,
      summary: payload.summary,
      features: payload.features,
      isDesktop: isDesktop,
      icon: Icons.auto_awesome_rounded,
      iconWidget: const MobileHostClayIcon(
        kind: MobileHostIconKind.releaseUpdate,
        size: 42,
      ),
      accent: const Color(0xFF136DF2),
      primaryLabel: 'Got it',
      onPrimary: () => Navigator.of(ctx).pop(),
    ),
  );
}

Future<void> showUpdateAvailableDialog(
  BuildContext context, {
  required RemoteReleaseInfo release,
  required bool isDesktop,
  required VoidCallback onLater,
  ValueChanged<String>? onDownloadRequested,
}) {
  final downloadUrl = release.downloadUrlFor(isDesktop: isDesktop);
  final features = release.featuresFor(isDesktop: isDesktop);

  return showDialog<void>(
    context: context,
    barrierDismissible: true,
    builder: (ctx) => _ReleaseDialogCard(
      badgeText: 'NEW UPDATE · v${release.version}',
      title: release.title?.isNotEmpty == true
          ? release.title!
          : 'NitroQ v${release.version} is ready',
      summary: release.summary?.isNotEmpty == true
          ? release.summary!
          : 'A newer version of NitroQ is available with new improvements and fixes.',
      features: features,
      isDesktop: isDesktop,
      icon: Icons.system_update_alt_rounded,
      iconWidget: const MobileHostClayIcon(
        kind: MobileHostIconKind.systemUpdate,
        size: 42,
      ),
      accent: const Color(0xFF6638F6),
      secondaryLabel: 'Later',
      onSecondary: () {
        onLater();
        Navigator.of(ctx).pop();
      },
      primaryLabel: downloadUrl != null ? 'Copy Download Link' : 'View Update',
      onPrimary: () async {
        if (downloadUrl != null) {
          await Clipboard.setData(ClipboardData(text: downloadUrl));
          onDownloadRequested?.call(downloadUrl);
        }
        if (ctx.mounted) Navigator.of(ctx).pop();
      },
    ),
  );
}

class _ReleaseDialogCard extends StatelessWidget {
  const _ReleaseDialogCard({
    required this.badgeText,
    required this.title,
    required this.summary,
    required this.features,
    required this.isDesktop,
    required this.icon,
    this.iconWidget,
    required this.accent,
    required this.primaryLabel,
    required this.onPrimary,
    this.secondaryLabel,
    this.onSecondary,
  });

  final String badgeText;
  final String title;
  final String summary;
  final List<ReleaseFeature> features;
  final bool isDesktop;
  final IconData icon;
  final Widget? iconWidget;
  final Color accent;
  final String primaryLabel;
  final VoidCallback onPrimary;
  final String? secondaryLabel;
  final VoidCallback? onSecondary;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = isDark ? const Color(0xFF141B2D) : Colors.white;
    final ink = isDark ? const Color(0xFFF3F6FF) : const Color(0xFF0F1B3D);
    final muted = isDark ? const Color(0xFF9EB0D4) : const Color(0xFF4F6286);
    final cardFill = isDark
        ? Colors.white.withValues(alpha: 0.06)
        : const Color(0xFFF2F6FF);

    final mq = MediaQuery.of(context);
    final size = mq.size;
    final isLandscape = size.width > size.height;
    final isCompactHeight = size.height < 520;
    final verticalInset = isCompactHeight ? 12.0 : 24.0;
    final horizontalInset = isCompactHeight ? 16.0 : 20.0;
    final maxDialogHeight = (size.height -
            mq.viewInsets.bottom -
            mq.padding.vertical -
            verticalInset * 2)
        .clamp(160.0, size.height);
    final maxDialogWidth = isDesktop ? 520.0 : (isLandscape ? 540.0 : 420.0);
    final cardPadding = isCompactHeight
        ? const EdgeInsets.fromLTRB(20, 16, 20, 16)
        : const EdgeInsets.all(24);
    final iconSize = isCompactHeight ? 38.0 : 44.0;

    return Dialog(
      backgroundColor: bg,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(26)),
      insetPadding: EdgeInsets.symmetric(
        horizontal: horizontalInset,
        vertical: verticalInset,
      ),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: maxDialogWidth,
          maxHeight: maxDialogHeight,
        ),
        child: Padding(
          padding: cardPadding,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Flexible(
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          if (iconWidget != null)
                            SizedBox(
                              width: iconSize,
                              height: iconSize,
                              child: Center(child: iconWidget),
                            )
                          else
                            Container(
                              width: iconSize,
                              height: iconSize,
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(
                                  isCompactHeight ? 12 : 14,
                                ),
                                gradient: LinearGradient(
                                  colors: [accent, const Color(0xFF7B42FB)],
                                  begin: Alignment.topLeft,
                                  end: Alignment.bottomRight,
                                ),
                              ),
                              child: Icon(
                                icon,
                                color: Colors.white,
                                size: isCompactHeight ? 20 : 22,
                              ),
                            ),
                          const SizedBox(width: 12),
                          Flexible(
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 11,
                                vertical: 5,
                              ),
                              decoration: BoxDecoration(
                                color: accent.withValues(alpha: 0.12),
                                borderRadius: BorderRadius.circular(100),
                              ),
                              child: Text(
                                badgeText,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: 0.6,
                                  color: accent,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                      SizedBox(height: isCompactHeight ? 12 : 16),
                      Text(
                        title,
                        style: TextStyle(
                          fontSize: isCompactHeight ? 18.5 : 21,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -0.4,
                          color: ink,
                        ),
                      ),
                      if (summary.isNotEmpty) ...[
                        const SizedBox(height: 6),
                        Text(
                          summary,
                          style: TextStyle(
                            fontSize: 13.5,
                            height: 1.45,
                            color: muted,
                          ),
                        ),
                      ],
                      if (features.isNotEmpty) ...[
                        SizedBox(height: isCompactHeight ? 12 : 16),
                        for (final f in features)
                          Container(
                            width: double.infinity,
                            margin: const EdgeInsets.only(bottom: 10),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 12,
                            ),
                            decoration: BoxDecoration(
                              color: cardFill,
                              borderRadius: BorderRadius.circular(16),
                              border: Border.all(
                                color: isDark
                                    ? Colors.white.withValues(alpha: 0.08)
                                    : const Color(0xFFDDE7FA),
                              ),
                            ),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Padding(
                                  padding: const EdgeInsets.only(top: 2),
                                  child: Icon(
                                    Icons.check_circle_rounded,
                                    size: 18,
                                    color: accent,
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        f.title,
                                        style: TextStyle(
                                          fontSize: 13.5,
                                          fontWeight: FontWeight.w700,
                                          color: ink,
                                        ),
                                      ),
                                      if (f.description.isNotEmpty) ...[
                                        const SizedBox(height: 2),
                                        Text(
                                          f.description,
                                          style: TextStyle(
                                            fontSize: 12.2,
                                            height: 1.4,
                                            color: muted,
                                          ),
                                        ),
                                      ],
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                      ],
                    ],
                  ),
                ),
              ),
              SizedBox(height: isCompactHeight ? 12 : 18),
              Wrap(
                alignment: WrapAlignment.end,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 8,
                runSpacing: 8,
                children: [
                  if (secondaryLabel != null && onSecondary != null)
                    TextButton(
                      onPressed: onSecondary,
                      child: Text(secondaryLabel!),
                    ),
                  FilledButton(
                    onPressed: onPrimary,
                    style: FilledButton.styleFrom(
                      backgroundColor: accent,
                      foregroundColor: Colors.white,
                      padding: EdgeInsets.symmetric(
                        horizontal: 20,
                        vertical: isCompactHeight ? 10 : 12,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(100),
                      ),
                    ),
                    child: Text(
                      primaryLabel,
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
