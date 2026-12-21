import 'package:flutter/material.dart';
import '../../theme/app_theme.dart';
import '../../widgets/app_action_menu.dart';
import '../../widgets/app_ui_kit.dart';
import '../models/host_models.dart';
import '../widgets/host_ui_widgets.dart';

class HostPrintersView extends StatefulWidget {
  const HostPrintersView({
    super.key,
    required this.printers,
    required this.onRefresh,
    required this.onPrintTestPage,
    required this.onSetDefault,
    required this.onOpenQueue,
    this.onPrintPdfFile,
    this.onToggleShare,
  });

  final List<HostPrinterItem> printers;
  final VoidCallback onRefresh;
  final ValueChanged<String> onPrintTestPage;
  final ValueChanged<String> onSetDefault;
  final ValueChanged<String> onOpenQueue;
  final ValueChanged<String>? onPrintPdfFile;
  final void Function(HostPrinterItem printer, bool shared)? onToggleShare;

  @override
  State<HostPrintersView> createState() => _HostPrintersViewState();
}

class _HostPrintersViewState extends State<HostPrintersView> {
  String _filter = 'All';
  String _query = '';

  List<HostPrinterItem> get _filtered {
    return widget.printers.where((p) {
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
            p.portName.toLowerCase().contains(q);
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
                OutlinedButton.icon(
                  onPressed: widget.onRefresh,
                  icon: const Icon(Icons.refresh_rounded, size: 17),
                  label: const Text('Refresh'),
                ),
              ],
            ),
          ],
        ),
        const SizedBox(height: 14),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: ['All', 'USB', 'Network', 'Shared', 'Attention'].map((f) {
            final selected = _filter == f;
            return ChoiceChip(
              label: Text(f),
              selected: selected,
              onSelected: (_) => setState(() => _filter = f),
            );
          }).toList(),
        ),
        const SizedBox(height: 18),
        if (items.isEmpty)
          AppSurfaceCard(
            padding: const EdgeInsets.symmetric(vertical: 42, horizontal: 20),
            child: Column(
              children: [
                Icon(Icons.print_disabled_rounded,
                    size: 42, color: colors.onSurfaceVariant),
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
                ),
              )),
      ],
    );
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
  });

  final HostPrinterItem printer;
  final VoidCallback onPrintTestPage;
  final VoidCallback onSetDefault;
  final VoidCallback onOpenQueue;
  final VoidCallback? onPrintPdfFile;
  final ValueChanged<bool>? onToggleShare;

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
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: (printer.isDefault
                          ? AppColors.brand
                          : AppColors.windowsBlue)
                      .withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(15),
                ),
                child: Icon(
                  printer.printerType.toLowerCase() == 'usb'
                      ? Icons.usb_rounded
                      : Icons.print_rounded,
                  size: 24,
                  color: printer.isDefault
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
                          color: AppColors.indigoAccent,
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
                      'Driver: ${printer.driverName}  •  Port: ${printer.portName}',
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
                          const _MiniChip(label: 'Duplex'),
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
                  FilledButton.icon(
                    onPressed: onPrintTestPage,
                    icon: const Icon(Icons.description_rounded, size: 16),
                    label: const Text('Test Print'),
                  ),
                  const SizedBox(width: 8),
                  AppActionMenuButton<String>(
                    tooltip: 'Printer options',
                    items: [
                      if (onPrintPdfFile != null)
                        const AppActionMenuItem(
                          value: 'print_pdf',
                          label: 'Print PDF File from PC...',
                          icon: Icons.picture_as_pdf_rounded,
                          iconColor: AppColors.brand,
                        ),
                      if (onToggleShare != null)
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
                      if (!printer.isDefault)
                        const AppActionMenuItem(
                          value: 'default',
                          label: 'Set as Default Printer',
                          icon: Icons.star_rounded,
                          iconColor: AppColors.brand,
                        ),
                      const AppActionMenuItem(
                        value: 'queue',
                        label: 'Open Windows Print Queue',
                        icon: Icons.open_in_new_rounded,
                      ),
                    ],
                    onSelected: (value) {
                      if (value == 'print_pdf') onPrintPdfFile?.call();
                      if (value == 'toggle_share') {
                        onToggleShare?.call(!printer.isShared);
                      }
                      if (value == 'default') onSetDefault();
                      if (value == 'queue') onOpenQueue();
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
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3.5),
      decoration: BoxDecoration(
        color: colors.surfaceContainerHighest.withValues(alpha: 0.55),
        borderRadius: BorderRadius.circular(8),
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
