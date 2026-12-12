import 'package:flutter/material.dart';
import '../../models/print_host.dart';
import '../../models/printer_device.dart';
import '../../services/app_controller.dart';
import '../../services/document_service.dart';
import '../../theme/app_theme.dart';
import '../../widgets/app_loaders.dart';
import '../../widgets/app_transitions.dart';
import '../../widgets/app_ui_kit.dart';
import '../../widgets/feature_card.dart';

const _brand = AppColors.brand;

/// Printers & Devices tab managing saved Windows/IPP printers, QR pairing,
/// network scanning, live status badges, and direct print/test actions.
class PrintersTab extends StatelessWidget {
  const PrintersTab({
    super.key,
    required this.controller,
    required this.selected,
    required this.discovering,
    required this.discoveredHosts,
    required this.discoveredPrinters,
    required this.onRefreshStatuses,
    required this.onScanQr,
    required this.onScanNetwork,
    required this.onOpenPrintHosts,
    required this.onAddWindowsPrinter,
    required this.onAddIppPrinter,
    required this.onEditPrinter,
    required this.onCheckPrinter,
    required this.onPrintTestPage,
    required this.onPrintToDevice,
    required this.onDeletePrinter,
    required this.onPairDiscoveredHost,
    required this.onSaveDiscoveredIpp,
  });

  final AppController controller;
  final SelectedDocument? selected;
  final bool discovering;
  final List<PrintHost> discoveredHosts;
  final List<PrinterDevice> discoveredPrinters;
  final Future<void> Function() onRefreshStatuses;
  final VoidCallback onScanQr;
  final VoidCallback onScanNetwork;
  final VoidCallback onOpenPrintHosts;
  final VoidCallback onAddWindowsPrinter;
  final VoidCallback onAddIppPrinter;
  final void Function(PrinterDevice p) onEditPrinter;
  final void Function(PrinterDevice p) onCheckPrinter;
  final void Function(PrinterDevice p) onPrintTestPage;
  final void Function(PrinterDevice p) onPrintToDevice;
  final Future<void> Function(PrinterDevice p) onDeletePrinter;
  final Future<void> Function(PrintHost host) onPairDiscoveredHost;
  final void Function(PrinterDevice printer) onSaveDiscoveredIpp;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final saved = controller.printers;

    return RefreshIndicator(
      onRefresh: onRefreshStatuses,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 32),
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            'Printers & devices',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.headlineSmall?.copyWith(
                              fontWeight: FontWeight.w900,
                              letterSpacing: -0.5,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color:
                                _brand.withValues(alpha: isDark ? 0.25 : 0.1),
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(
                              color: _brand.withValues(alpha: 0.25),
                            ),
                          ),
                          child: Text(
                            '${saved.length}',
                            style: const TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w900,
                              color: _brand,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 3),
                    Text(
                      'Your PC and Wi-Fi printers',
                      style: TextStyle(
                        color: colors.onSurfaceVariant,
                        fontSize: 13,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              FilledButton.tonalIcon(
                onPressed: onScanQr,
                style: FilledButton.styleFrom(
                  minimumSize: const Size(0, 42),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
                icon: const Icon(Icons.qr_code_scanner_rounded, size: 18),
                label: const Text(
                  'Scan QR',
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800),
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),

          Row(
            children: [
              Expanded(
                child: _buildActionCard(
                  icon: Icons.desktop_windows_rounded,
                  iconGradient: const [
                    AppColors.windowsBlue,
                    AppColors.windowsSky,
                  ],
                  title: 'Add Windows',
                  subtitle: 'PC printer',
                  onTap: onAddWindowsPrinter,
                  isDark: isDark,
                  colors: colors,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _buildActionCard(
                  icon: Icons.dns_rounded,
                  iconGradient: const [
                    AppColors.indigoAccent,
                    Color(0xFF818CF8),
                  ],
                  title: controller.hosts.isEmpty
                      ? 'Print Hosts'
                      : 'Hosts (${controller.hosts.length})',
                  subtitle: 'Saved PCs',
                  onTap: onOpenPrintHosts,
                  isDark: isDark,
                  colors: colors,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _buildActionCard(
                  icon: Icons.wifi_rounded,
                  iconGradient: const [_brand, AppColors.brandSky],
                  title: 'Add IPP',
                  subtitle: 'Wi-Fi printer',
                  onTap: onAddIppPrinter,
                  isDark: isDark,
                  colors: colors,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),

          Material(
            color: Colors.transparent,
            child: Ink(
              decoration: BoxDecoration(
                color: isDark ? AppColors.darkCard : Colors.white,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(
                  color: discovering
                      ? _brand.withValues(alpha: 0.35)
                      : AppColors.cardBorder(isDark),
                ),
                boxShadow: [
                  BoxShadow(
                    color: AppColors.cardShadow(isDark),
                    blurRadius: 10,
                    offset: const Offset(0, 3),
                  ),
                ],
              ),
              child: InkWell(
                onTap: discovering ? null : onScanNetwork,
                borderRadius: BorderRadius.circular(18),
                child: Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                  child: Row(
                    children: [
                      discovering
                          ? const RadarPulseLoader(size: 34)
                          : Container(
                              width: 34,
                              height: 34,
                              decoration: BoxDecoration(
                                color: _brand.withValues(alpha: 0.1),
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: const Icon(
                                Icons.radar_rounded,
                                size: 19,
                                color: _brand,
                              ),
                            ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              discovering
                                  ? 'Searching your Wi-Fi...'
                                  : 'Find nearby printers',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontWeight: FontWeight.w800,
                                fontSize: 13.5,
                              ),
                            ),
                            Text(
                              discovering
                                  ? 'Looking for Windows PCs & Wi-Fi printers'
                                  : 'Scan local network automatically',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 11.5,
                                color: colors.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 5,
                        ),
                        decoration: BoxDecoration(
                          color:
                              _brand.withValues(alpha: isDark ? 0.22 : 0.1),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Text(
                          discovering ? 'Live' : 'Scan',
                          style: const TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w800,
                            color: _brand,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 22),

          SectionHeader('SAVED PRINTERS (${saved.length})'),
          if (saved.isEmpty)
            HeroEmptyState(
              icon: Icons.print_rounded,
              badgeIcon: Icons.qr_code_scanner_rounded,
              badgeColor: AppColors.windowsBlue,
              color: _brand,
              title: 'No printers added yet',
              subtitle: 'Scan your PC QR code or search Wi-Fi to add a printer.',
              action: Wrap(
                spacing: 10,
                runSpacing: 10,
                alignment: WrapAlignment.center,
                children: [
                  FilledButton.icon(
                    onPressed: onScanQr,
                    icon: const Icon(Icons.qr_code_scanner_rounded, size: 18),
                    label: const Text('Scan PC QR'),
                  ),
                  OutlinedButton.icon(
                    onPressed: discovering ? null : onScanNetwork,
                    icon: const Icon(Icons.radar_rounded, size: 18),
                    label: const Text('Find Nearby'),
                  ),
                ],
              ),
            ),
          for (final p in saved) ...[
            _buildSavedPrinterCard(context, p, isDark, colors),
            const SizedBox(height: 12),
          ],
          if (discoveredHosts.isNotEmpty) ...[
            const SizedBox(height: 8),
            SectionHeader('NEARBY WINDOWS PCs (${discoveredHosts.length})'),
            for (final h in discoveredHosts) ...[
              FeatureCard(
                icon: Icons.desktop_windows_rounded,
                title: h.name,
                subtitle: '${h.host} • Tap to pair',
                onTap: () => onPairDiscoveredHost(h),
                tint: AppColors.windowsBlue,
              ),
              const SizedBox(height: 9),
            ],
          ],
          if (discoveredPrinters.isNotEmpty) ...[
            const SizedBox(height: 8),
            SectionHeader('FOUND ON WI-FI (${discoveredPrinters.length})'),
            for (final printer in discoveredPrinters) ...[
              FeatureCard(
                icon: Icons.wifi_rounded,
                title: printer.name,
                subtitle: '${printer.host} • Tap to save',
                onTap: () => onSaveDiscoveredIpp(printer),
                tint: AppColors.success,
              ),
              const SizedBox(height: 9),
            ],
          ],
        ],
      ),
    );
  }

  Widget _buildActionCard({
    required IconData icon,
    required List<Color> iconGradient,
    required String title,
    required String subtitle,
    required VoidCallback onTap,
    required bool isDark,
    required ColorScheme colors,
  }) {
    return TappableScale(
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(18),
        child: Ink(
          decoration: BoxDecoration(
            color: isDark ? const Color(0xFF151C2C) : Colors.white,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
              color: isDark
                  ? Colors.white.withValues(alpha: 0.08)
                  : const Color(0xFFE2E8F0),
              width: 1,
            ),
            boxShadow: AppColors.subtleShadows(isDark),
          ),
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(18),
            child: Padding(
              padding:
                  const EdgeInsets.symmetric(vertical: 14, horizontal: 10),
              child: Column(
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        colors: iconGradient,
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                      ),
                      borderRadius: BorderRadius.circular(12),
                      boxShadow: [
                        BoxShadow(
                          color: iconGradient.first.withValues(alpha: 0.3),
                          blurRadius: 6,
                          offset: const Offset(0, 2),
                        ),
                      ],
                    ),
                    child: Icon(icon, color: Colors.white, size: 20),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    title,
                    style: const TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 12,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: TextStyle(
                      color: colors.onSurfaceVariant,
                      fontSize: 10.5,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildSavedPrinterCard(
    BuildContext context,
    PrinterDevice p,
    bool isDark,
    ColorScheme colors,
  ) {
    final isDefault = p.id == controller.defaultPrinterId;
    final linkedHost = p.hostId != null ? controller.getHost(p.hostId!) : null;
    final isOnline = controller.printerOnlineStatus[p.id];
    final statusLabel = controller.printerStatusLabel[p.id];
    final sourceLabel = p.isIpp
        ? 'Wi-Fi • ${p.host}'
        : (linkedHost != null
            ? '${linkedHost.name} • ${p.host}'
            : 'Windows PC • ${p.host}');

    return Container(
      decoration: BoxDecoration(
        color: AppColors.cardFill(isDark),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(
          color: isDefault
              ? AppColors.success.withValues(alpha: 0.45)
              : AppColors.cardBorder(isDark),
          width: isDefault ? 1.4 : 1,
        ),
        boxShadow: [
          BoxShadow(
            color: AppColors.cardShadow(isDark),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Material(
            color: Colors.transparent,
            borderRadius:
                const BorderRadius.vertical(top: Radius.circular(22)),
            child: InkWell(
              borderRadius:
                  const BorderRadius.vertical(top: Radius.circular(22)),
              onTap: () => onEditPrinter(p),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 10, 14),
                child: Row(
                  children: [
                    Container(
                      width: 52,
                      height: 52,
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          colors: p.isIpp
                              ? [_brand, AppColors.brandSky]
                              : [AppColors.windowsBlue, AppColors.windowsSky],
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                        ),
                        borderRadius: BorderRadius.circular(15),
                        boxShadow: [
                          BoxShadow(
                            color: (p.isIpp ? _brand : AppColors.windowsBlue)
                                .withValues(alpha: 0.28),
                            blurRadius: 10,
                            offset: const Offset(0, 3),
                          ),
                        ],
                      ),
                      child: Icon(
                        p.isIpp
                            ? Icons.print_rounded
                            : Icons.desktop_windows_rounded,
                        color: Colors.white,
                        size: 25,
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            p.name,
                            style: const TextStyle(
                              fontWeight: FontWeight.w800,
                              fontSize: 16,
                              letterSpacing: -0.2,
                            ),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                          const SizedBox(height: 5),
                          Wrap(
                            spacing: 8,
                            runSpacing: 4,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              if (isDefault)
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 7,
                                    vertical: 2,
                                  ),
                                  decoration: BoxDecoration(
                                    color: AppColors.success
                                        .withValues(alpha: 0.14),
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  child: const Text(
                                    'Default',
                                    style: TextStyle(
                                      fontSize: 10,
                                      fontWeight: FontWeight.w800,
                                      color: AppColors.success,
                                    ),
                                  ),
                                ),
                              if (isOnline != null)
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 7,
                                    vertical: 2,
                                  ),
                                  decoration: BoxDecoration(
                                    color: (isOnline
                                            ? AppColors.success
                                            : colors.error)
                                        .withValues(alpha: 0.12),
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Container(
                                        width: 6,
                                        height: 6,
                                        decoration: BoxDecoration(
                                          color: isOnline
                                              ? AppColors.success
                                              : colors.error,
                                          shape: BoxShape.circle,
                                        ),
                                      ),
                                      const SizedBox(width: 4),
                                      Text(
                                        isOnline
                                            ? (statusLabel?.isNotEmpty == true
                                                ? statusLabel!
                                                : 'Online')
                                            : 'Offline',
                                        style: TextStyle(
                                          fontSize: 10,
                                          fontWeight: FontWeight.w800,
                                          color: isOnline
                                              ? AppColors.success
                                              : colors.error,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              Text(
                                sourceLabel,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 12.5,
                                  color: colors.onSurfaceVariant,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: 'Favorite',
                      onPressed: () => controller.toggleFavorite(p),
                      visualDensity: VisualDensity.compact,
                      icon: Icon(
                        p.isFavorite
                            ? Icons.star_rounded
                            : Icons.star_outline_rounded,
                        color:
                            p.isFavorite ? AppColors.warning : colors.outline,
                        size: 22,
                      ),
                    ),
                    PopupMenuButton<String>(
                      tooltip: 'More options',
                      icon: Icon(
                        Icons.more_vert_rounded,
                        color: colors.onSurfaceVariant,
                        size: 20,
                      ),
                      onSelected: (choice) {
                        switch (choice) {
                          case 'default':
                            controller.setDefaultPrinter(p.id);
                            break;
                          case 'edit':
                            onEditPrinter(p);
                            break;
                          case 'test_page':
                            onPrintTestPage(p);
                            break;
                          case 'delete':
                            onDeletePrinter(p);
                            break;
                        }
                      },
                      itemBuilder: (_) => [
                        const PopupMenuItem(
                          value: 'default',
                          child: Row(
                            children: [
                              Icon(
                                Icons.check_circle_outline_rounded,
                                size: 18,
                              ),
                              SizedBox(width: 10),
                              Text('Set as default'),
                            ],
                          ),
                        ),
                        const PopupMenuItem(
                          value: 'edit',
                          child: Row(
                            children: [
                              Icon(Icons.edit_outlined, size: 18),
                              SizedBox(width: 10),
                              Text('Edit printer'),
                            ],
                          ),
                        ),
                        const PopupMenuItem(
                          value: 'test_page',
                          child: Row(
                            children: [
                              Icon(Icons.print_outlined, size: 18),
                              SizedBox(width: 10),
                              Text('Print test page'),
                            ],
                          ),
                        ),
                        PopupMenuItem(
                          value: 'delete',
                          child: Row(
                            children: [
                              Icon(
                                Icons.delete_outline_rounded,
                                size: 18,
                                color: colors.error,
                              ),
                              const SizedBox(width: 10),
                              Text(
                                'Remove printer',
                                style: TextStyle(color: colors.error),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),

          Divider(
            height: 1,
            thickness: 1,
            color: isDark
                ? Colors.white.withValues(alpha: 0.06)
                : const Color(0xFFF1F5F9),
          ),

          Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              children: [
                if (selected != null) ...[
                  FilledButton.icon(
                    onPressed: () => onPrintToDevice(p),
                    style: FilledButton.styleFrom(
                      backgroundColor: _brand,
                      foregroundColor: Colors.white,
                      minimumSize: const Size.fromHeight(42),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    icon: const Icon(Icons.print_rounded, size: 18),
                    label: Text(
                      'Print "${selected!.name}"',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 13,
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                ],
                Row(
                  children: [
                    Expanded(
                      child: FilledButton.tonalIcon(
                        onPressed: () => onCheckPrinter(p),
                        icon: const Icon(Icons.network_check_rounded, size: 16),
                        label: const FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            'Check',
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        style: FilledButton.styleFrom(
                          minimumSize: const Size.fromHeight(40),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: FilledButton.tonalIcon(
                        onPressed: () => onPrintTestPage(p),
                        icon: const Icon(Icons.print_outlined, size: 16),
                        label: const FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            'Test Page',
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        style: FilledButton.styleFrom(
                          minimumSize: const Size.fromHeight(40),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
