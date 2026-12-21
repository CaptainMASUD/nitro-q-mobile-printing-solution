import 'package:flutter/material.dart';
import '../../theme/app_theme.dart';
import '../../widgets/app_glass_popup.dart';
import '../../widgets/app_transitions.dart';
import '../../widgets/app_ui_kit.dart';
import '../models/host_models.dart';
import '../widgets/host_ui_widgets.dart';

class HostPairingView extends StatelessWidget {
  const HostPairingView({
    super.key,
    required this.pairing,
    required this.adapters,
    required this.onSelectIp,
    required this.onRotatePin,
    required this.onRevokeDevice,
    required this.onCopyText,
    this.onOpenSecurity,
  });

  final HostPairingState pairing;
  final List<NetworkAdapterItem> adapters;
  final ValueChanged<String> onSelectIp;
  final VoidCallback onRotatePin;
  final Future<void> Function(String deviceId) onRevokeDevice;
  final ValueChanged<String> onCopyText;
  final VoidCallback? onOpenSecurity;

  Future<void> _confirmRevoke(
    BuildContext context,
    HostPairedDevice device,
  ) async {
    final confirmed = await AppModal.showSmoothDialog<bool>(
      context: context,
      builder: (_) => AppConfirmDialog(
        title: 'Revoke Device Access?',
        message:
            'Remove pairing token for "${device.deviceName}" (${device.remoteIp})? The phone will need to re-pair using a PIN or QR code.',
        confirmLabel: 'Revoke Access',
        isDestructive: true,
        icon: Icons.phonelink_erase_rounded,
      ),
    );
    if (confirmed == true) {
      await onRevokeDevice(device.deviceId);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;

    return ListView(
      padding: const EdgeInsets.fromLTRB(24, 20, 24, 28),
      children: [
        Text(
          'Connect a Phone or Tablet',
          style: TextStyle(
            fontSize: 22,
            fontWeight: FontWeight.w800,
            letterSpacing: -0.4,
            color: colors.onSurface,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          'Scan this QR code in the NitroQ mobile app or enter the 8-digit PIN to connect your phone for printing.',
          style: TextStyle(fontSize: 13, color: colors.onSurfaceVariant),
        ),
        const SizedBox(height: 18),

        AppSurfaceCard(
          padding: const EdgeInsets.all(22),
          child: Wrap(
            spacing: 28,
            runSpacing: 20,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              HostQrPreview(
                base64Png: pairing.qrPngBase64,
                size: 210,
              ),
              ConstrainedBox(
                constraints: const BoxConstraints(minWidth: 280, maxWidth: 520),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            'PRINTER PAIRING PIN (PRINT ONLY)',
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 1.0,
                              color: colors.onSurfaceVariant,
                            ),
                          ),
                        ),
                        if (onOpenSecurity != null)
                          TextButton.icon(
                            onPressed: onOpenSecurity,
                            icon: const Icon(Icons.verified_user_rounded, size: 16),
                            label: const Text('Folder Access'),
                          ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 12,
                      runSpacing: 10,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        InkWell(
                          onTap: () => onCopyText(pairing.activePairingCode),
                          borderRadius: BorderRadius.circular(16),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 18, vertical: 12),
                            decoration: BoxDecoration(
                              color: AppColors.brand.withValues(alpha: 0.09),
                              borderRadius: BorderRadius.circular(16),
                              border: Border.all(
                                  color:
                                      AppColors.brand.withValues(alpha: 0.25)),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  formatSpacedPin(pairing.activePairingCode),
                                  style: const TextStyle(
                                    fontSize: 28,
                                    fontWeight: FontWeight.w900,
                                    letterSpacing: 2.2,
                                    color: AppColors.brand,
                                  ),
                                ),
                                const SizedBox(width: 12),
                                const Icon(Icons.copy_rounded,
                                    size: 18, color: AppColors.brand),
                              ],
                            ),
                          ),
                        ),
                        FilledButton.icon(
                          onPressed: onRotatePin,
                          icon: const Icon(Icons.refresh_rounded, size: 17),
                          label: const Text('New PIN'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 18),
                    Text(
                      'CHOOSE WI-FI OR HOTSPOT ADDRESS',
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 1.0,
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: adapters.map((a) {
                        final selected = a.ipAddress == pairing.selectedIp;
                        return ChoiceChip(
                          avatar: Icon(
                            a.adapterType == 'Wi-Fi'
                                ? Icons.wifi_rounded
                                : a.adapterType == 'Mobile Hotspot'
                                    ? Icons.wifi_tethering_rounded
                                    : Icons.lan_rounded,
                            size: 16,
                          ),
                          label: Text('${a.adapterType} • ${a.ipAddress}'),
                          selected: selected,
                          onSelected: (_) => onSelectIp(a.ipAddress),
                        );
                      }).toList(),
                    ),
                    const SizedBox(height: 14),
                    Row(
                      children: [
                        Expanded(
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 12, vertical: 10),
                            decoration: BoxDecoration(
                              color: colors.surfaceContainerHighest
                                  .withValues(alpha: 0.45),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Text(
                              pairing.pairingPayload.isEmpty
                                  ? 'Waiting for Agent discovery info...'
                                  : pairing.pairingPayload,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 11.5,
                                fontFamily: 'monospace',
                                color: colors.onSurfaceVariant,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        OutlinedButton.icon(
                          onPressed: pairing.pairingPayload.isEmpty
                              ? null
                              : () => onCopyText(pairing.pairingPayload),
                          icon: const Icon(Icons.link_rounded, size: 16),
                          label: const Text('Copy Link'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 22),

        SectionHeader(
          'PAIRED MOBILE & CLIENT DEVICES (${pairing.pairedDevices.length})',
        ),
        if (pairing.pairedDevices.isEmpty)
          AppSurfaceCard(
            padding: const EdgeInsets.symmetric(vertical: 36, horizontal: 20),
            child: Column(
              children: [
                Icon(Icons.devices_other_rounded,
                    size: 40, color: colors.onSurfaceVariant),
                const SizedBox(height: 8),
                const Text(
                  'No devices paired yet',
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 4),
                Text(
                  'Open NitroQ on your Android device and scan the QR code above.',
                  style: TextStyle(color: colors.onSurfaceVariant),
                ),
              ],
            ),
          )
        else
          ...pairing.pairedDevices.map((d) => Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: AppSurfaceCard(
                  padding: const EdgeInsets.all(16),
                  child: Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: AppColors.success.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: const Icon(
                          Icons.smartphone_rounded,
                          color: AppColors.success,
                        ),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              d.deviceName,
                              style: const TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            const SizedBox(height: 3),
                            Text(
                              'Last IP: ${d.remoteIp.isEmpty ? "Unknown" : d.remoteIp}  •  Paired: ${formatHostDateTime(d.pairedAt)}  •  Last Used: ${formatHostDateTime(d.lastUsedAt)}',
                              style: TextStyle(
                                fontSize: 12,
                                color: colors.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 12),
                      OutlinedButton.icon(
                        onPressed: () => _confirmRevoke(context, d),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: AppColors.danger,
                          side: BorderSide(
                              color: AppColors.danger.withValues(alpha: 0.45)),
                        ),
                        icon: const Icon(Icons.block_rounded, size: 16),
                        label: const Text('Revoke'),
                      ),
                    ],
                  ),
                ),
              )),
      ],
    );
  }
}
