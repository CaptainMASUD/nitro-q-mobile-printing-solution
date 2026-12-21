import 'package:flutter/material.dart';
import '../../theme/app_theme.dart';
import '../../widgets/app_ui_kit.dart';
import '../models/host_models.dart';
import '../widgets/host_ui_widgets.dart';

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
            OutlinedButton.icon(
              onPressed: onRefresh,
              icon: const Icon(Icons.refresh_rounded, size: 17),
              label: const Text('Refresh Network'),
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
                    icon: Icons.https_rounded,
                    label: 'Encrypted Print Port',
                    value: '${connectionInfo.httpsPort} (Wi-Fi & LAN)',
                    color: AppColors.brand,
                  ),
                  _SecurityPill(
                    icon: Icons.wifi_find_rounded,
                    label: 'Auto-Discovery Port',
                    value: '${connectionInfo.discoveryPort} (Local Network)',
                    color: AppColors.success,
                  ),
                  _SecurityPill(
                    icon: Icons.verified_user_rounded,
                    label: 'Saved Passwords',
                    value: 'Protected by Windows',
                    color: AppColors.windowsBlue,
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Text(
                'PC Security Fingerprint (SHA-256)',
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
                          horizontal: 14, vertical: 11),
                      decoration: BoxDecoration(
                        color: colors.surfaceContainerHighest
                            .withValues(alpha: 0.45),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: SelectableText(
                        connectionInfo.certificateSha256,
                        style: const TextStyle(
                          fontSize: 12.5,
                          fontFamily: 'monospace',
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  OutlinedButton.icon(
                    onPressed: () =>
                        onCopyText(connectionInfo.certificateSha256),
                    icon: const Icon(Icons.copy_rounded, size: 16),
                    label: const Text('Copy'),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 20),

        SectionHeader('WI-FI & NETWORK CONNECTIONS (${adapters.length})'),
        ...adapters.map((a) => Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: AppSurfaceCard(
                padding: const EdgeInsets.all(16),
                borderColor: a.isPreferred
                    ? AppColors.brand.withValues(alpha: 0.35)
                    : null,
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(11),
                      decoration: BoxDecoration(
                        color: (a.isPreferred
                                ? AppColors.brand
                                : AppColors.windowsBlue)
                            .withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Icon(
                        a.adapterType == 'Wi-Fi'
                            ? Icons.wifi_rounded
                            : a.adapterType == 'Mobile Hotspot'
                                ? Icons.wifi_tethering_rounded
                                : Icons.lan_rounded,
                        color: a.isPreferred
                            ? AppColors.brand
                            : AppColors.windowsBlue,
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
                    const SizedBox(width: 8),
                    OutlinedButton.icon(
                      onPressed: () => onCopyText(a.ipAddress),
                      icon: const Icon(Icons.copy_rounded, size: 15),
                      label: const Text('Copy IP'),
                    ),
                    const SizedBox(width: 8),
                    FilledButton.tonalIcon(
                      onPressed: () => onUseForQr(a.ipAddress),
                      icon: const Icon(Icons.qr_code_2_rounded, size: 16),
                      label: const Text('Use in QR'),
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
    required this.icon,
    required this.label,
    required this.value,
    required this.color,
  });

  final IconData icon;
  final String label;
  final String value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: color.withValues(alpha: 0.22)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 18, color: color),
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
