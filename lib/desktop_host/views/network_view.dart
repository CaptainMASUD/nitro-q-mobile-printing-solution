import 'package:flutter/material.dart';
import '../../theme/app_theme.dart';
import '../../widgets/app_ui_kit.dart';
import '../models/host_models.dart';
import '../theme/nitro_neumorphic.dart';
import '../widgets/host_ui_widgets.dart';
import '../widgets/nitro_3d_icons.dart';

class HostNetworkView extends StatelessWidget {
  const HostNetworkView({
    super.key,
    required this.connectionInfo,
    required this.adapters,
    required this.onRefresh,
    required this.onCopyText,
    required this.onUseForQr,
  });

  final HostConnectionSummary connectionInfo;
  final List<NetworkAdapterItem> adapters;
  final VoidCallback onRefresh;
  final ValueChanged<String> onCopyText;
  final ValueChanged<String> onUseForQr;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;

    return ListView(
      padding: const EdgeInsets.fromLTRB(24, 20, 24, 28),
      children: [
        Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Wi-Fi & Connection Info',
                    style: TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.4,
                      color: colors.onSurface,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    'See the Wi-Fi, Hotspot, and Ethernet addresses your phone can use to find this PC.',
                    style: TextStyle(
                      fontSize: 13,
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            NitroNeuPillButton(
              onPressed: onRefresh,
              leading: const NitroAnimatedIcon(
                kind: NitroIconKind.refresh,
                size: 17,
              ),
              label: 'Refresh Network',
            ),
          ],
        ),
        const SizedBox(height: 18),

        // TLS Fingerprint & Endpoint Security Card
        AppSurfaceCard(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SectionHeader('CONNECTION & SECURITY DETAILS'),
              Wrap(
                spacing: 12,
                runSpacing: 12,
                children: [
                  _SecurityPill(
                    iconWidget: const NitroAnimatedIcon(
                      kind: NitroIconKind.security,
                      size: 26,
                    ),
                    label: 'Encrypted Print Port',
                    value: '${connectionInfo.httpsPort} (Wi-Fi & LAN)',
                    color: AppColors.brand,
                  ),
                  _SecurityPill(
                    iconWidget: const NitroAnimatedIcon(
                      kind: NitroIconKind.wifi,
                      size: 26,
                      online: true,
                    ),
                    label: 'Auto-Discovery Port',
                    value: '${connectionInfo.discoveryPort} (Local Network)',
                    color: AppColors.success,
                  ),
                  const _SecurityPill(
                    iconWidget: NitroAnimatedIcon(
                      kind: NitroIconKind.pairedDevices,
                      size: 26,
                    ),
                    label: 'Saved Passwords',
                    value: 'Protected by Windows',
                    color: AppColors.windowsBlue,
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Text(
                'PC Verification Code',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: colors.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 6),
              Row(
                children: [
                  Expanded(
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 11,
                      ),
                      decoration: BoxDecoration(
                        color: colors.surfaceContainerHighest
                            .withValues(alpha: 0.42),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: SelectableText(
                          connectionInfo.certificateSha256,
                          maxLines: 1,
                          style: const TextStyle(
                            fontSize: 12,
                            fontFamily: 'monospace',
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  NitroNeuPillButton(
                    onPressed: () =>
                        onCopyText(connectionInfo.certificateSha256),
                    leading: const NitroAnimatedIcon(
                      kind: NitroIconKind.copy,
                      size: 16,
                    ),
                    label: 'Copy',
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 20),

        SectionHeader('WI-FI & NETWORK CONNECTIONS (${adapters.length})'),
        ...adapters.map((a) => Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: AppSurfaceCard(
                padding: const EdgeInsets.all(16),
                borderColor: a.isPreferred
                    ? AppColors.brand.withValues(alpha: 0.35)
                    : null,
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: (a.isPreferred
                                ? AppColors.brand
                                : AppColors.windowsBlue)
                            .withValues(alpha: 0.10),
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(
                          color: Colors.white.withValues(
                            alpha: Theme.of(context).brightness ==
                                    Brightness.dark
                                ? 0.08
                                : 0.85,
                          ),
                        ),
                      ),
                      child: NitroAnimatedIcon(
                        kind: a.adapterType == 'Ethernet'
                            ? NitroIconKind.systemShares
                            : NitroIconKind.wifi,
                        size: 30,
                        online: true,
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Wrap(
                            spacing: 8,
                            runSpacing: 4,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              Text(
                                a.ipAddress,
                                style: const TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                              HostStatusBadge(
                                label: a.adapterType,
                                color: AppColors.indigoAccent,
                              ),
                              if (a.isPreferred)
                                const HostStatusBadge(
                                  label: 'Recommended Wi-Fi',
                                  color: AppColors.success,
                                ),
                              if (a.isVirtual)
                                const HostStatusBadge(
                                  label: 'Virtual',
                                  color: AppColors.warning,
                                ),
                            ],
                          ),
                          const SizedBox(height: 4),
                          Text(
                            '${a.name} — ${a.description}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12,
                              color: colors.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 10),
                    NitroNeuPillButton(
                      onPressed: () => onCopyText(a.ipAddress),
                      leading: const NitroAnimatedIcon(
                        kind: NitroIconKind.copy,
                        size: 16,
                      ),
                      label: 'Copy IP',
                    ),
                    const SizedBox(width: 10),
                    NitroPrimaryGradientButton(
                      onPressed: () => onUseForQr(a.ipAddress),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 10,
                      ),
                      icon: Container(
                        padding: const EdgeInsets.all(2.5),
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.94),
                          borderRadius: BorderRadius.circular(7),
                        ),
                        child: const NitroAnimatedIcon(
                          kind: NitroIconKind.connectPhone,
                          size: 15,
                        ),
                      ),
                      label: 'Use in QR',
                    ),
                  ],
                ),
              ),
            )),
      ],
    );
  }
}

class _SecurityPill extends StatelessWidget {
  const _SecurityPill({
    required this.iconWidget,
    required this.label,
    required this.value,
    required this.color,
  });

  final Widget iconWidget;
  final String label;
  final String value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: color.withValues(alpha: isDark ? 0.14 : 0.09),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: Colors.white.withValues(alpha: isDark ? 0.09 : 0.86),
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          iconWidget,
          const SizedBox(width: 10),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  color: colors.onSurfaceVariant,
                ),
              ),
              Text(
                value,
                style: const TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
