import 'package:flutter/material.dart';
import '../../models/print_host.dart';
import '../../models/printer_device.dart';
import '../../models/printer_health.dart';
import '../../services/app_controller.dart';
import '../../services/document_service.dart';
import '../../theme/app_theme.dart';
import '../../widgets/app_action_menu.dart';
import '../../widgets/app_glass_popup.dart';
import '../../widgets/app_loaders.dart';
import '../../widgets/app_transitions.dart';
import '../../widgets/app_ui_kit.dart';
import '../../widgets/feature_card.dart';
import '../../widgets/nitro_mobile_artwork.dart';

const _brand = AppColors.brand;

/// Printers & Devices tab managing saved Windows/IPP printers, QR pairing,
/// network scanning, live status badges, supplies, groups, and direct print/test actions.
class PrintersTab extends StatefulWidget {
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
  State<PrintersTab> createState() => _PrintersTabState();
}

class _PrintersTabState extends State<PrintersTab> {
  String _activeFilter = 'All';

  AppController get controller => widget.controller;
  SelectedDocument? get selected => widget.selected;
  bool get discovering => widget.discovering;
  List<PrintHost> get discoveredHosts => widget.discoveredHosts;
  List<PrinterDevice> get discoveredPrinters => widget.discoveredPrinters;
  Future<void> Function() get onRefreshStatuses => widget.onRefreshStatuses;
  VoidCallback get onScanQr => widget.onScanQr;
  VoidCallback get onScanNetwork => widget.onScanNetwork;
  VoidCallback get onOpenPrintHosts => widget.onOpenPrintHosts;
  VoidCallback get onAddWindowsPrinter => widget.onAddWindowsPrinter;
  VoidCallback get onAddIppPrinter => widget.onAddIppPrinter;
  void Function(PrinterDevice p) get onEditPrinter => widget.onEditPrinter;
  void Function(PrinterDevice p) get onCheckPrinter => widget.onCheckPrinter;
  void Function(PrinterDevice p) get onPrintTestPage => widget.onPrintTestPage;
  void Function(PrinterDevice p) get onPrintToDevice => widget.onPrintToDevice;
  Future<void> Function(PrinterDevice p) get onDeletePrinter => widget.onDeletePrinter;
  Future<void> Function(PrintHost host) get onPairDiscoveredHost => widget.onPairDiscoveredHost;
  void Function(PrinterDevice printer) get onSaveDiscoveredIpp => widget.onSaveDiscoveredIpp;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final saved = controller.sortedPrinters;
    final groups = controller.printerGroups;
    final filterOptions = <String>[
      'All',
      if (saved.any((p) => p.isFavorite)) 'Favorites',
      'Ready',
      if (saved.any((p) =>
          controller.printerOnlineStatus[p.id] == false ||
          controller.printerHealth[p.id]?.hasWarning == true))
        'Issues',
      ...groups,
    ];
    final activeFilter =
        filterOptions.contains(_activeFilter) ? _activeFilter : 'All';
    final visiblePrinters = saved.where((p) {
      final health = controller.printerHealth[p.id];
      final online = controller.printerOnlineStatus[p.id];
      return switch (activeFilter) {
        'All' => true,
        'Favorites' => p.isFavorite,
        'Ready' => online != false && health?.hasCriticalFault != true,
        'Issues' => online == false || health?.hasWarning == true,
        _ => p.groupName.trim() == activeFilter,
      };
    }).toList();
    final unpairedHosts = discoveredHosts
        .where((h) => !controller.hosts.any((savedHost) =>
            (h.certificateSha256.isNotEmpty &&
                savedHost.certificateSha256.toLowerCase() ==
                    h.certificateSha256.toLowerCase()) ||
            (savedHost.host.trim().toLowerCase() ==
                    h.host.trim().toLowerCase() &&
                savedHost.port == h.port)))
        .toList();
    final unsavedIpp = discoveredPrinters
        .where((dp) => !saved.any((s) =>
            s.isIpp &&
            s.host.trim().toLowerCase() == dp.host.trim().toLowerCase() &&
            s.port == dp.port))
        .toList();

    return RefreshIndicator(
      onRefresh: onRefreshStatuses,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: EdgeInsets.fromLTRB(
          MediaQuery.sizeOf(context).width < 360 ? 14 : 20,
          10,
          MediaQuery.sizeOf(context).width < 360 ? 14 : 20,
          118,
        ),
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
                              fontWeight: FontWeight.w800,
                              letterSpacing: -0.5,
                              color: colors.onSurface,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 9,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: isDark
                                ? _brand.withValues(alpha: 0.28)
                                : const Color(0xFFDFEAFF),
                            borderRadius: BorderRadius.circular(999),
                            border: Border.all(
                              color: AppColors.cardBorder(isDark),
                              width: 0.9,
                            ),
                          ),
                          child: Text(
                            '${saved.length}',
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w800,
                              color: isDark ? AppColors.brandSky : _brand,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 3),
                    Text(
                      'Your PC and Wi-Fi printers',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: colors.onSurfaceVariant,
                        fontSize: 13,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              TappableScale(
                scale: 0.95,
                child: Container(
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [Color(0xFF0D56DF), Color(0xFF003EB8)],
                    ),
                    borderRadius: BorderRadius.circular(999),
                    boxShadow: [
                      BoxShadow(
                        color: const Color(0xFF0040C0).withValues(alpha: 0.26),
                        blurRadius: 12,
                        offset: const Offset(0, 5),
                      ),
                    ],
                  ),
                  child: Material(
                    type: MaterialType.transparency,
                    child: InkWell(
                      borderRadius: BorderRadius.circular(999),
                      onTap: onScanQr,
                      child: const Padding(
                        padding:
                            EdgeInsets.symmetric(horizontal: 13, vertical: 10),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            MobileButtonClayBadge(
                              child: MobileHostClayIcon(
                                kind: MobileHostIconKind.qrScan,
                                size: 15,
                              ),
                            ),
                            SizedBox(width: 7),
                            Text(
                              'Scan QR',
                              maxLines: 1,
                              softWrap: false,
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w700,
                                color: Colors.white,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),
          Row(
            children: [
              Expanded(
                child: _buildActionCard(
                  leadingIcon: const MobilePrinterClayIcon(
                    kind: MobilePrinterIconKind.windowsPc,
                    size: 32,
                  ),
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
                  leadingIcon: const MobilePrinterClayIcon(
                    kind: MobilePrinterIconKind.hosts,
                    size: 32,
                  ),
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
                  leadingIcon: const MobilePrinterClayIcon(
                    kind: MobilePrinterIconKind.wifiPrinter,
                    size: 32,
                  ),
                  title: 'Add IPP',
                  subtitle: 'Wi-Fi printer',
                  onTap: onAddIppPrinter,
                  isDark: isDark,
                  colors: colors,
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          TappableScale(
            scale: 0.985,
            child: Container(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: isDark
                      ? const [Color(0xFF212B49), Color(0xFF19223B)]
                      : const [Color(0xFFF7F9FF), Color(0xFFEEF2FB)],
                ),
                borderRadius: BorderRadius.circular(24),
                border: Border.all(
                  color: discovering
                      ? _brand.withValues(alpha: 0.42)
                      : AppColors.cardBorder(isDark),
                  width: discovering ? 1.3 : 0.9,
                ),
                boxShadow: AppColors.subtleShadows(isDark),
              ),
              child: Material(
                type: MaterialType.transparency,
                child: InkWell(
                  onTap: discovering ? null : onScanNetwork,
                  borderRadius: BorderRadius.circular(24),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 15,
                      vertical: 13,
                    ),
                    child: Row(
                      children: [
                        discovering
                            ? const RadarPulseLoader(size: 38)
                            : const MobilePrinterClayIcon(
                                kind: MobilePrinterIconKind.radarScan,
                                size: 38,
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
                                style: TextStyle(
                                  fontWeight: FontWeight.w800,
                                  fontSize: 13.5,
                                  color: colors.onSurface,
                                ),
                              ),
                              const SizedBox(height: 1.5),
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
                            horizontal: 11,
                            vertical: 6,
                          ),
                          decoration: BoxDecoration(
                            color: isDark
                                ? _brand.withValues(alpha: 0.28)
                                : const Color(0xFFDFEAFF),
                            borderRadius: BorderRadius.circular(999),
                            border: Border.all(
                              color: AppColors.cardBorder(isDark),
                              width: 0.8,
                            ),
                          ),
                          child: Text(
                            discovering ? 'Live' : 'Scan',
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w800,
                              color: isDark ? AppColors.brandSky : _brand,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 22),
          SectionHeader('SAVED PRINTERS (${saved.length})'),
          if (saved.isNotEmpty) ...[
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                for (final label in filterOptions)
                  () {
                    final selectedChip = activeFilter == label;
                    final isIssues = label == 'Issues';
                    return FilterChip(
                      selected: selectedChip,
                      showCheckmark: false,
                      label: Text(
                        label,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: selectedChip
                              ? Colors.white
                              : (isIssues ? AppColors.warning : null),
                        ),
                      ),
                      selectedColor: isIssues ? AppColors.warning : _brand,
                      backgroundColor: isDark
                          ? const Color(0xFF19223B)
                          : const Color(0xFFF6F8FE),
                      shape: const StadiumBorder(),
                      side: BorderSide(
                        color: selectedChip
                            ? Colors.transparent
                            : AppColors.cardBorder(isDark),
                        width: 0.9,
                      ),
                      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      visualDensity: VisualDensity.compact,
                      onSelected: (_) => setState(() => _activeFilter = label),
                    );
                  }(),
              ],
            ),
            const SizedBox(height: 12),
          ],
          if (saved.isEmpty)
            HeroEmptyState(
              icon: Icons.print_rounded,
              badgeIcon: Icons.qr_code_scanner_rounded,
              badgeColor: AppColors.windowsBlue,
              color: _brand,
              heroWidget: const MobileEmptyPrinterArtwork(size: 112),
              title: 'No printers added yet',
              subtitle:
                  'Scan your PC QR code or search Wi-Fi to add a printer.',
              action: Wrap(
                spacing: 10,
                runSpacing: 10,
                alignment: WrapAlignment.center,
                children: [
                  FilledButton.icon(
                    onPressed: onScanQr,
                    icon: const MobileButtonClayBadge(
                      child: MobileHostClayIcon(
                        kind: MobileHostIconKind.qrScan,
                        size: 15,
                      ),
                    ),
                    label: const Text('Scan PC QR'),
                  ),
                  OutlinedButton.icon(
                    onPressed: discovering ? null : onScanNetwork,
                    icon: const MobilePrinterClayIcon(
                      kind: MobilePrinterIconKind.radarScan,
                      size: 20,
                    ),
                    label: const Text('Find Nearby'),
                  ),
                ],
              ),
            )
          else if (visiblePrinters.isEmpty)
            AppGlassTile(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 16),
              child: Row(
                children: [
                  Icon(Icons.filter_list_off_rounded,
                      size: 18, color: colors.onSurfaceVariant),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'No printers in "$activeFilter".',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ),
                  TextButton(
                    onPressed: () => setState(() => _activeFilter = 'All'),
                    child: const Text('Show All'),
                  ),
                ],
              ),
            ),
          for (final p in visiblePrinters) ...[
            _buildSavedPrinterCard(context, p, isDark, colors),
            const SizedBox(height: 12),
          ],
          if (unpairedHosts.isNotEmpty) ...[
            const SizedBox(height: 8),
            SectionHeader('NEARBY WINDOWS PCs (${unpairedHosts.length})'),
            for (final h in unpairedHosts) ...[
              FeatureCard(
                icon: Icons.desktop_windows_rounded,
                leadingWidget: const MobilePrinterClayIcon(
                  kind: MobilePrinterIconKind.windowsPc,
                  size: 28,
                ),
                title: h.name,
                subtitle: '${h.host} • Tap to pair',
                onTap: () => onPairDiscoveredHost(h),
                tint: AppColors.windowsBlue,
              ),
              const SizedBox(height: 9),
            ],
          ],
          if (unsavedIpp.isNotEmpty) ...[
            const SizedBox(height: 8),
            SectionHeader('FOUND ON WI-FI (${unsavedIpp.length})'),
            for (final printer in unsavedIpp) ...[
              FeatureCard(
                icon: Icons.wifi_rounded,
                leadingWidget: const MobilePrinterClayIcon(
                  kind: MobilePrinterIconKind.wifiPrinter,
                  size: 28,
                ),
                title: printer.name,
                subtitle: '${printer.host} • Tap to add & ready',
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
    required Widget leadingIcon,
    required String title,
    required String subtitle,
    required VoidCallback onTap,
    required bool isDark,
    required ColorScheme colors,
  }) {
    return TappableScale(
      scale: 0.95,
      child: Container(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: isDark
                ? const [Color(0xFF212B49), Color(0xFF19223B)]
                : const [Color(0xFFF7F9FF), Color(0xFFEEF2FB)],
          ),
          borderRadius: BorderRadius.circular(24),
          border: Border.all(
            color: AppColors.cardBorder(isDark),
            width: 0.9,
          ),
          boxShadow: AppColors.subtleShadows(isDark),
        ),
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(24),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 8),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 46,
                    height: 46,
                    decoration: BoxDecoration(
                      color: isDark
                          ? Colors.white.withValues(alpha: 0.06)
                          : const Color(0xFFE7EEFC).withValues(alpha: 0.8),
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(
                        color: AppColors.cardBorder(isDark),
                        width: 0.8,
                      ),
                    ),
                    child: Center(child: leadingIcon),
                  ),
                  const SizedBox(height: 9),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      title,
                      style: TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 12,
                        color: colors.onSurface,
                      ),
                      maxLines: 1,
                    ),
                  ),
                  const SizedBox(height: 2),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      subtitle,
                      style: TextStyle(
                        color: colors.onSurfaceVariant,
                        fontSize: 10.5,
                        fontWeight: FontWeight.w500,
                      ),
                      maxLines: 1,
                    ),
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
    final health = controller.printerHealth[p.id];
    final caps = health?.capabilities ?? p.capabilities;
    final backupPrinter = isOnline == false
        ? controller.getBackupPrinterForOfflineHost(p)
        : null;
    final sourceLabel = p.isIpp
        ? 'Wi-Fi • ${p.host}'
        : (linkedHost != null
            ? '${linkedHost.name} • ${p.host}'
            : 'Windows PC • ${p.host}');

    return Container(
      decoration: BoxDecoration(
        color: AppColors.cardFill(isDark),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: isDark
              ? const [Color(0xFF212B49), Color(0xFF19223B)]
              : const [Color(0xFFF7F9FF), Color(0xFFEEF2FB)],
        ),
        borderRadius: BorderRadius.circular(26),
        border: Border.all(
          color: isDefault
              ? AppColors.success.withValues(alpha: 0.45)
              : AppColors.cardBorder(isDark),
          width: isDefault ? 1.3 : 0.9,
        ),
        boxShadow: AppColors.subtleShadows(isDark),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Material(
            color: Colors.transparent,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(26)),
            child: InkWell(
              borderRadius:
                  const BorderRadius.vertical(top: Radius.circular(26)),
              onTap: () => onEditPrinter(p),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 10, 14),
                child: Row(
                  children: [
                    Container(
                      width: 54,
                      height: 54,
                      decoration: BoxDecoration(
                        color: isDark
                            ? Colors.white.withValues(alpha: 0.06)
                            : const Color(0xFFE7EEFC).withValues(alpha: 0.85),
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(
                          color: AppColors.cardBorder(isDark),
                          width: 0.9,
                        ),
                      ),
                      child: Center(
                        child: MobilePrinterClayIcon(
                          kind: p.isIpp
                              ? MobilePrinterIconKind.printerDeviceIpp
                              : MobilePrinterIconKind.printerDeviceWindows,
                          size: 40,
                          online: isOnline != false,
                        ),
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
                                              ? (health?.hasCriticalFault == true
                                                  ? AppColors.warning
                                                  : AppColors.success)
                                              : colors.error,
                                          shape: BoxShape.circle,
                                        ),
                                      ),
                                      const SizedBox(width: 4),
                                      Flexible(
                                        child: Text(
                                          isOnline
                                              ? (statusLabel?.isNotEmpty == true
                                                  ? statusLabel!
                                                  : 'Online')
                                              : 'Offline',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: 10,
                                            fontWeight: FontWeight.w800,
                                            color: isOnline
                                                ? (health?.hasCriticalFault == true
                                                    ? AppColors.warning
                                                    : AppColors.success)
                                                : colors.error,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              if (health != null && health.activeJobs > 0)
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 7,
                                    vertical: 2,
                                  ),
                                  decoration: BoxDecoration(
                                    color: _brand.withValues(alpha: 0.12),
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  child: Text(
                                    '${health.activeJobs} active',
                                    style: const TextStyle(
                                      fontSize: 10,
                                      fontWeight: FontWeight.w800,
                                      color: _brand,
                                    ),
                                  ),
                                ),
                              if (p.groupName.trim().isNotEmpty)
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 7,
                                    vertical: 2,
                                  ),
                                  decoration: BoxDecoration(
                                    color: colors.surfaceContainerHighest
                                        .withValues(alpha: isDark ? 0.45 : 0.7),
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  child: Text(
                                    p.groupName.trim(),
                                    style: TextStyle(
                                      fontSize: 10,
                                      fontWeight: FontWeight.w700,
                                      color: colors.onSurfaceVariant,
                                    ),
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
                          if (caps != null && caps.summaryLine.isNotEmpty) ...[
                            const SizedBox(height: 5),
                            Text(
                              caps.summaryLine,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                                color: colors.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: 'Favorite',
                      onPressed: () => controller.toggleFavorite(p),
                      visualDensity: VisualDensity.compact,
                      constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                      padding: EdgeInsets.zero,
                      style: IconButton.styleFrom(
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                      icon: Icon(
                        p.isFavorite
                            ? Icons.star_rounded
                            : Icons.star_outline_rounded,
                        color:
                            p.isFavorite ? AppColors.warning : colors.outline,
                        size: 20,
                      ),
                    ),
                    const SizedBox(width: 4),
                    AppActionMenuButton<String>(
                      compact: true,
                      tooltip: 'More options',
                      menuTitle: p.name,
                      menuSubtitle: p.isIpp
                          ? 'IPP • ${p.host}:${p.port}'
                          : 'Windows • ${p.host}',
                      menuIcon:
                          p.isIpp ? Icons.wifi_rounded : Icons.print_rounded,
                      menuAccent: p.isIpp ? _brand : AppColors.windowsBlue,
                      items: buildPrinterMenuItems(isDefault: isDefault),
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
                    ),
                  ],
                ),
              ),
            ),
          ),
          if (health != null && health.hasWarning) ...[
            _buildHealthAlertBanner(health, isDark),
          ],
          if (health != null && health.supplies.isNotEmpty) ...[
            _buildSupplyStrip(health.supplies, isDark, colors),
          ],
          if (backupPrinter != null) ...[
            _buildFailoverHint(backupPrinter, isDark, colors),
          ],
          Divider(
            height: 1,
            thickness: 1,
            color: isDark
                ? Colors.white.withValues(alpha: 0.07)
                : const Color(0xFFDDE5F6),
          ),
          Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              children: [
                if (selected != null) ...[
                  Container(
                    height: 44,
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [Color(0xFF0D56DF), Color(0xFF003EB8)],
                      ),
                      borderRadius: BorderRadius.circular(999),
                      boxShadow: [
                        BoxShadow(
                          color: const Color(0xFF0040C0).withValues(alpha: 0.24),
                          blurRadius: 10,
                          offset: const Offset(0, 4),
                        ),
                      ],
                    ),
                    child: Material(
                      type: MaterialType.transparency,
                      child: InkWell(
                        borderRadius: BorderRadius.circular(999),
                        onTap: () => onPrintToDevice(p),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 16),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              MobileButtonClayBadge(
                                child: MobilePrinterClayIcon(
                                  kind: p.isIpp
                                      ? MobilePrinterIconKind.printerDeviceIpp
                                      : MobilePrinterIconKind
                                          .printerDeviceWindows,
                                  size: 15,
                                  online: isOnline != false,
                                ),
                              ),
                              const SizedBox(width: 8),
                              Flexible(
                                child: Text(
                                  'Print "${selected!.name}"',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontWeight: FontWeight.w800,
                                    fontSize: 13,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 9),
                ],
                Row(
                  children: [
                    Expanded(
                      child: FilledButton.tonalIcon(
                        onPressed: () => onCheckPrinter(p),
                        icon: const MobilePrinterClayIcon(
                          kind: MobilePrinterIconKind.radarScan,
                          size: 18,
                        ),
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
                          backgroundColor: isDark
                              ? Colors.white.withValues(alpha: 0.08)
                              : const Color(0xFFE5EDFF),
                          foregroundColor: isDark
                              ? AppColors.brandSky
                              : const Color(0xFF0D47C8),
                          minimumSize: const Size.fromHeight(40),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: FilledButton.tonalIcon(
                        onPressed: () => onPrintTestPage(p),
                        icon: MobilePrinterClayIcon(
                          kind: p.isIpp
                              ? MobilePrinterIconKind.printerDeviceIpp
                              : MobilePrinterIconKind.printerDeviceWindows,
                          size: 18,
                        ),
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
                          backgroundColor: isDark
                              ? Colors.white.withValues(alpha: 0.08)
                              : const Color(0xFFE5EDFF),
                          foregroundColor: isDark
                              ? AppColors.brandSky
                              : const Color(0xFF0D47C8),
                          minimumSize: const Size.fromHeight(40),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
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

  Widget _buildHealthAlertBanner(PrinterLiveHealth health, bool isDark) {
    final isCrit = health.hasCriticalFault;
    final accent = isCrit ? AppColors.danger : AppColors.warning;
    final message =
        health.primaryAlertMessage ?? health.faultMessages.join(' • ');
    return Container(
      margin: const EdgeInsets.fromLTRB(14, 0, 14, 10),
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
      decoration: BoxDecoration(
        color: accent.withValues(alpha: isDark ? 0.16 : 0.09),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: accent.withValues(alpha: 0.35)),
      ),
      child: Row(
        children: [
          Icon(
            isCrit ? Icons.error_outline_rounded : Icons.warning_amber_rounded,
            color: accent,
            size: 16,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              message,
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
                color: isDark
                    ? Colors.white.withValues(alpha: 0.92)
                    : (isCrit
                        ? const Color(0xFF991B1B)
                        : const Color(0xFF92400E)),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSupplyStrip(
    List<SupplyLevel> supplies,
    bool isDark,
    ColorScheme colors,
  ) {
    final items = supplies.take(4).toList();
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 0, 14, 10),
      child: Wrap(
        spacing: 8,
        runSpacing: 6,
        children: [
          for (final s in items)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
              decoration: BoxDecoration(
                color: isDark
                    ? Colors.white.withValues(alpha: 0.06)
                    : const Color(0xFFE9EFFB),
                borderRadius: BorderRadius.circular(999),
                border: Border.all(
                  color: s.isEmpty
                      ? AppColors.danger.withValues(alpha: 0.45)
                      : (s.isLow
                          ? AppColors.warning.withValues(alpha: 0.45)
                          : AppColors.cardBorder(isDark)),
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 8,
                    height: 8,
                    decoration: BoxDecoration(
                      color: _supplyColor(s, colors),
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Text(
                    s.levelPercent != null
                        ? '${s.name} ${s.levelPercent}%'
                        : '${s.name}: ${s.stateNote ?? 'Status'}',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: s.isEmpty
                          ? AppColors.danger
                          : (s.isLow ? AppColors.warning : colors.onSurface),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Color _supplyColor(SupplyLevel s, ColorScheme colors) {
    final hex = s.colorHex?.replaceFirst('#', '').trim() ?? '';
    if (hex.length == 6) {
      final parsed = int.tryParse('FF$hex', radix: 16);
      if (parsed != null) return Color(parsed);
    }
    if (s.isEmpty) return AppColors.danger;
    if (s.isLow) return AppColors.warning;
    return colors.primary;
  }

  Widget _buildFailoverHint(
    PrinterDevice backup,
    bool isDark,
    ColorScheme colors,
  ) {
    return Container(
      margin: const EdgeInsets.fromLTRB(14, 0, 14, 10),
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
      decoration: BoxDecoration(
        color: AppColors.windowsBlue.withValues(alpha: isDark ? 0.14 : 0.08),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: AppColors.windowsBlue.withValues(alpha: 0.28),
        ),
      ),
      child: Row(
        children: [
          const Icon(
            Icons.swap_horiz_rounded,
            size: 16,
            color: AppColors.windowsBlue,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              'Backup online on ${backup.host}: ${backup.name}',
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
                color: colors.onSurface,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
