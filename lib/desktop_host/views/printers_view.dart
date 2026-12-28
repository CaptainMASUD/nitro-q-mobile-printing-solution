import 'package:flutter/material.dart';
import '../../theme/app_theme.dart';
import '../../widgets/app_action_menu.dart';
import '../../widgets/app_glass_popup.dart';
import '../../widgets/app_transitions.dart';
import '../../widgets/app_ui_kit.dart';
import '../models/host_models.dart';
import '../theme/nitro_neumorphic.dart';
import '../widgets/host_ui_widgets.dart';
import '../widgets/nitro_3d_icons.dart';

class HostPrintersView extends StatefulWidget {
  const HostPrintersView({
    super.key,
    required this.printers,
    this.peerHosts = const [],
    required this.onRefresh,
    this.onSyncPeerHosts,
    this.onDisconnectPeerHost,
    this.onConnectPrinter,
    required this.onPrintTestPage,
    required this.onSetDefault,
    required this.onOpenQueue,
    this.onPrintPdfFile,
    this.onToggleShare,
    this.onRemovePrinter,
  });

  final List<HostPrinterItem> printers;
  final List<HostPeerConnection> peerHosts;
  final VoidCallback onRefresh;
  final Future<void> Function()? onSyncPeerHosts;
  final Future<void> Function(String hostId)? onDisconnectPeerHost;
  final VoidCallback? onConnectPrinter;
  final ValueChanged<String> onPrintTestPage;
  final ValueChanged<String> onSetDefault;
  final ValueChanged<String> onOpenQueue;
  final ValueChanged<String>? onPrintPdfFile;
  final void Function(HostPrinterItem printer, bool shared)? onToggleShare;
  final Future<void> Function(String printerName)? onRemovePrinter;

  @override
  State<HostPrintersView> createState() => _HostPrintersViewState();
}

class _HostPrintersViewState extends State<HostPrintersView> {
  String _filter = 'All';
  String _query = '';

  List<HostPrinterItem> get _filtered {
    return widget.printers.where((p) {
      if (_filter == 'NitroQ PC' && !p.isRemoteHostPrinter) return false;
      if (_filter == 'USB' && p.printerType.toLowerCase() != 'usb') return false;
      if (_filter == 'Network' && p.printerType.toLowerCase() != 'network') {
        return false;
      }
      if (_filter == 'Shared' && !p.isShared) return false;
      if (_filter == 'Attention' && !p.hasWarning) return false;
      if (_query.trim().isNotEmpty) {
        final q = _query.trim().toLowerCase();
        return p.name.toLowerCase().contains(q) ||
            p.driverName.toLowerCase().contains(q) ||
            p.portName.toLowerCase().contains(q) ||
            (p.remoteHostName?.toLowerCase().contains(q) ?? false);
      }
      return true;
    }).toList();
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final items = _filtered;

    return ListView(
      padding: const EdgeInsets.fromLTRB(24, 20, 24, 28),
      children: [
        Wrap(
          spacing: 12,
          runSpacing: 12,
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Printers & Queues',
                  style: TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.4,
                    color: colors.onSurface,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  'USB and network printers installed on this PC and ready for wireless printing.',
                  style: TextStyle(
                    fontSize: 13,
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ],
            ),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                SizedBox(
                  width: 220,
                  child: TextField(
                    onChanged: (v) => setState(() => _query = v),
                    style: const TextStyle(fontSize: 13),
                    decoration: const InputDecoration(
                      hintText: 'Search printers...',
                      prefixIcon: Icon(Icons.search_rounded, size: 17),
                      contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                      isDense: true,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                NitroNeuPillButton(
                  onPressed: widget.onRefresh,
                  leading: const NitroAnimatedIcon(
                    kind: NitroIconKind.refresh,
                    size: 16,
                  ),
                  label: 'Refresh',
                ),
                if (widget.onConnectPrinter != null) ...[
                  const SizedBox(width: 8),
                  NitroPrimaryGradientButton(
                    onPressed: widget.onConnectPrinter,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 18,
                      vertical: 10,
                    ),
                    icon: const Icon(
                      Icons.add_rounded,
                      size: 18,
                      color: Colors.white,
                    ),
                    label: 'Connect Printer',
                  ),
                ],
              ],
            ),
          ],
        ),
        const SizedBox(height: 14),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            'All',
            if (widget.peerHosts.isNotEmpty ||
                widget.printers.any((p) => p.isRemoteHostPrinter))
              'NitroQ PC',
            'USB',
            'Network',
            'Shared',
            'Attention',
          ].map((f) {
            final selected = _filter == f;
            return ChoiceChip(
              label: Text(f),
              selected: selected,
              onSelected: (_) => setState(() => _filter = f),
            );
          }).toList(),
        ),
        if (widget.peerHosts.isNotEmpty) ...[
          const SizedBox(height: 16),
          AppSurfaceCard(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const NitroAnimatedIcon(
                      kind: NitroIconKind.pairedDevices,
                      size: 24,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'Connected Server PCs (${widget.peerHosts.length})',
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w800,
                          color: colors.onSurface,
                        ),
                      ),
                    ),
                    if (widget.onSyncPeerHosts != null)
                      NitroNeuPillButton(
                        onPressed: widget.onSyncPeerHosts,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 8,
                        ),
                        leading: const NitroAnimatedIcon(
                          kind: NitroIconKind.refresh,
                          size: 15,
                        ),
                        label: 'Sync Printers',
                      ),
                  ],
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 10,
                  runSpacing: 8,
                  children: widget.peerHosts.map((peer) {
                    final badgeColor =
                        peer.isOnline ? AppColors.success : AppColors.warning;
                    return Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: Theme.of(context).brightness == Brightness.dark
                            ? const Color(0xFF171C30)
                            : const Color(0xFFE5E8F7),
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
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            width: 8,
                            height: 8,
                            decoration: BoxDecoration(
                              color: badgeColor,
                              shape: BoxShape.circle,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            '${peer.machineName} (${peer.hostIp}) • ${peer.printerCount} printer${peer.printerCount == 1 ? '' : 's'}',
                            style: const TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          if (widget.onDisconnectPeerHost != null) ...[
                            const SizedBox(width: 6),
                            InkWell(
                              borderRadius: BorderRadius.circular(999),
                              onTap: () async {
                                final ok = await AppModal.showSmoothDialog<bool>(
                                  context: context,
                                  builder: (_) => AppConfirmDialog(
                                    title: 'Disconnect ${peer.machineName}?',
                                    message:
                                        'This PC will no longer see printers shared via NitroQ from ${peer.machineName}.',
                                    confirmLabel: 'Disconnect',
                                    isDestructive: true,
                                    icon: Icons.link_off_rounded,
                                  ),
                                );
                                if (ok == true) {
                                  await widget.onDisconnectPeerHost!(
                                    peer.hostId,
                                  );
                                }
                              },
                              child: Icon(
                                Icons.close_rounded,
                                size: 16,
                                color: colors.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ],
                      ),
                    );
                  }).toList(),
                ),
              ],
            ),
          ),
        ],
        const SizedBox(height: 18),
        if (items.isEmpty)
          AppSurfaceCard(
            padding: const EdgeInsets.symmetric(vertical: 42, horizontal: 20),
            child: Column(
              children: [
                const NitroEmptyPrinter3DIllustration(size: 88),
                const SizedBox(height: 10),
                Text(
                  'No printers matched the selected filter',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: colors.onSurface,
                  ),
                ),
              ],
            ),
          )
        else
          ...items.map((p) => Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: _PrinterCard(
                  printer: p,
                  onPrintTestPage: () => widget.onPrintTestPage(p.name),
                  onSetDefault: () => widget.onSetDefault(p.name),
                  onOpenQueue: () => widget.onOpenQueue(p.name),
                  onPrintPdfFile: widget.onPrintPdfFile == null
                      ? null
                      : () => widget.onPrintPdfFile!(p.name),
                  onToggleShare: widget.onToggleShare == null
                      ? null
                      : (shared) => widget.onToggleShare!(p, shared),
                  onRemovePrinter: widget.onRemovePrinter == null ||
                          p.isRemoteHostPrinter ||
                          _isBuiltInVirtual(p.name)
                      ? null
                      : () async {
                          final ok = await AppModal.showSmoothDialog<bool>(
                            context: context,
                            builder: (_) => AppConfirmDialog(
                              title: 'Remove Printer?',
                              message:
                                  'Disconnect "${p.name}" from this computer?',
                              confirmLabel: 'Remove',
                              isDestructive: true,
                              icon: Icons.print_disabled_rounded,
                            ),
                          );
                          if (ok == true) {
                            await widget.onRemovePrinter!(p.name);
                          }
                        },
                ),
              )),
      ],
    );
  }
  bool _isBuiltInVirtual(String name) {
    final lower = name.trim().toLowerCase();
    return lower.contains('microsoft print to pdf') ||
        lower.contains('microsoft xps') ||
        lower == 'fax' ||
        lower.startsWith('onenote');
  }
}

class _PrinterCard extends StatelessWidget {
  const _PrinterCard({
    required this.printer,
    required this.onPrintTestPage,
    required this.onSetDefault,
    required this.onOpenQueue,
    this.onPrintPdfFile,
    this.onToggleShare,
    this.onRemovePrinter,
  });

  final HostPrinterItem printer;
  final VoidCallback onPrintTestPage;
  final VoidCallback onSetDefault;
  final VoidCallback onOpenQueue;
  final VoidCallback? onPrintPdfFile;
  final ValueChanged<bool>? onToggleShare;
  final VoidCallback? onRemovePrinter;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final statusColor = printer.hasWarning
        ? (printer.isOnline ? AppColors.warning : AppColors.danger)
        : AppColors.success;

    return AppSurfaceCard(
      padding: const EdgeInsets.all(18),
      borderColor: printer.isDefault
          ? AppColors.brand.withValues(alpha: 0.35)
          : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: Theme.of(context).brightness == Brightness.dark
                      ? Colors.white.withValues(alpha: 0.08)
                      : Colors.white.withValues(alpha: 0.72),
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(
                    color: Colors.white.withValues(
                      alpha: Theme.of(context).brightness == Brightness.dark
                          ? 0.09
                          : 0.9,
                    ),
                  ),
                ),
                child: NitroAnimatedIcon(
                  kind: NitroIconKind.printers,
                  size: 34,
                  online: printer.isOnline,
                  busy: printer.activeJobs > 0,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          printer.name,
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        if (printer.isDefault)
                          const HostStatusBadge(
                            label: 'Default',
                            color: AppColors.brand,
                            icon: Icons.star_rounded,
                          ),
                        HostStatusBadge(
                          label: printer.isOnline ? printer.status : 'Offline',
                          color: statusColor,
                          icon: printer.isOnline
                              ? Icons.check_circle_rounded
                              : Icons.cloud_off_rounded,
                        ),
                        HostStatusBadge(
                          label: printer.printerType,
                          color: printer.isRemoteHostPrinter
                              ? NitroNeuColors.primaryPurple
                              : AppColors.indigoAccent,
                        ),
                        if (printer.isRemoteHostPrinter &&
                            printer.remoteHostName != null)
                          HostStatusBadge(
                            label: 'Via ${printer.remoteHostName}',
                            color: AppColors.windowsBlue,
                            icon: Icons.desktop_windows_rounded,
                          ),
                        if (printer.isShared)
                          HostStatusBadge(
                            label: 'Shared (${printer.shareName})',
                            color: AppColors.windowsBlue,
                          ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      printer.isRemoteHostPrinter
                          ? 'Server PC: ${printer.remoteHostName ?? ""} (${printer.remoteHostIp ?? ""})  •  Driver: ${printer.driverName}'
                          : 'Driver: ${printer.driverName}  •  Port: ${printer.portName}',
                      style: TextStyle(
                        fontSize: 12.5,
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        if (printer.supportsColor != null)
                          _MiniChip(
                            label:
                                printer.supportsColor! ? 'Color' : 'Monochrome',
                          ),
                        if (printer.supportsDuplex == true)
                          const _MiniChip(label: 'Two-Sided Printing'),
                        if (printer.activeJobs > 0)
                          _MiniChip(label: '${printer.activeJobs} active job(s)'),
                        if (printer.inkTonerStatus != null &&
                            printer.inkTonerStatus!.isNotEmpty)
                          _MiniChip(label: printer.inkTonerStatus!),
                        if (printer.hasPaperJam)
                          const HostStatusBadge(
                            label: 'Paper Jam',
                            color: AppColors.danger,
                            icon: Icons.warning_amber_rounded,
                          ),
                        if (printer.isPaperOut)
                          const HostStatusBadge(
                            label: 'Paper Empty',
                            color: AppColors.warning,
                            icon: Icons.layers_clear_rounded,
                          ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (onPrintPdfFile != null) ...[
                    NitroPrimaryGradientButton(
                      onPressed: onPrintPdfFile,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 10,
                      ),
                      icon: const NitroAnimatedIcon(
                        kind: NitroIconKind.printDocumentWhite,
                        size: 16,
                      ),
                      label: 'Print File',
                    ),
                    const SizedBox(width: 8),
                  ],
                  NitroNeuPillButton(
                    onPressed: onPrintTestPage,
                    leading: const NitroAnimatedIcon(
                      kind: NitroIconKind.printers,
                      size: 16,
                    ),
                    label: 'Test Print',
                  ),
                  const SizedBox(width: 8),
                  AppActionMenuButton<String>(
                    tooltip: 'More printer actions',
                    items: [
                      if (onPrintPdfFile != null)
                        const AppActionMenuItem(
                          value: 'print_pdf',
                          label: 'Print Document or Photo...',
                          icon: Icons.print_rounded,
                          iconColor: AppColors.brand,
                        ),
                      if (onToggleShare != null && !printer.isRemoteHostPrinter)
                        AppActionMenuItem(
                          value: 'toggle_share',
                          label: printer.isShared
                              ? 'Disable Network Sharing'
                              : 'Share Printer on Network',
                          icon: printer.isShared
                              ? Icons.link_off_rounded
                              : Icons.share_rounded,
                          iconColor: AppColors.windowsBlue,
                        ),
                      if (!printer.isDefault && !printer.isRemoteHostPrinter)
                        const AppActionMenuItem(
                          value: 'default',
                          label: 'Set as Default Printer',
                          icon: Icons.star_rounded,
                          iconColor: AppColors.brand,
                        ),
                      if (!printer.isRemoteHostPrinter)
                        const AppActionMenuItem(
                          value: 'queue',
                          label: 'Open Windows Print Queue',
                          icon: Icons.open_in_new_rounded,
                        ),
                      if (onRemovePrinter != null)
                        const AppActionMenuItem(
                          value: 'remove',
                          label: 'Remove Printer',
                          icon: Icons.delete_outline_rounded,
                          iconColor: AppColors.danger,
                        ),
                    ],
                    onSelected: (value) {
                      if (value == 'print_pdf') onPrintPdfFile?.call();
                      if (value == 'toggle_share') {
                        onToggleShare?.call(!printer.isShared);
                      }
                      if (value == 'default') onSetDefault();
                      if (value == 'queue') onOpenQueue();
                      if (value == 'remove') onRemovePrinter?.call();
                    },
                  ),
                ],
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _MiniChip extends StatelessWidget {
  const _MiniChip({required this.label});
  final String label;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF171C30) : const Color(0xFFE5E8F7),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(
          color: Colors.white.withValues(alpha: isDark ? 0.08 : 0.85),
        ),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 11.5,
          fontWeight: FontWeight.w600,
          color: colors.onSurfaceVariant,
        ),
      ),
    );
  }
}
