import 'dart:async';
import 'package:flutter/material.dart';
import '../models/print_host.dart';
import '../models/printer_device.dart';
import '../services/app_controller.dart';
import '../services/document_service.dart';
import '../services/windows_connector_service.dart';
import '../theme/app_theme.dart';
import '../utils/host_pairing_helper.dart';
import '../widgets/app_action_menu.dart';
import '../widgets/app_glass_popup.dart';
import '../widgets/app_loaders.dart';
import '../widgets/app_transitions.dart';
import '../widgets/app_ui_kit.dart';
import '../widgets/nitro_mobile_artwork.dart';
import '../widgets/shadcn_controls.dart';
import 'edit_print_host_screen.dart';
import 'host_files_screen.dart';

class PrintHostsScreen extends StatefulWidget {
  const PrintHostsScreen({
    super.key,
    required this.controller,
    this.initialBrowseHost,
    this.onPrintDocument,
  });

  final AppController controller;
  final PrintHost? initialBrowseHost;
  final Future<void> Function(SelectedDocument document)? onPrintDocument;

  @override
  State<PrintHostsScreen> createState() => _PrintHostsScreenState();
}

class _PrintHostsScreenState extends State<PrintHostsScreen> {
  final WindowsConnectorService _connector = const WindowsConnectorService();
  bool _discovering = false;
  final Map<String, bool> _busyHosts = {};
  final Map<String, String> _hostStatusOverride = {};

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_onControllerChange);
    if (widget.initialBrowseHost != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          _browseHostQueues(widget.initialBrowseHost!);
        }
      });
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onControllerChange);
    super.dispose();
  }

  void _onControllerChange() {
    if (mounted) setState(() {});
  }

  void _notify(String msg) {
    if (!mounted) return;
    showNitroToast(context, msg);
  }

  Future<void> _discoverHosts() async {
    if (_discovering) return;
    setState(() => _discovering = true);
    _notify('Scanning network for Windows PCs...');

    try {
      final discovered = await _connector.discoverLocalConnectors();
      if (!mounted) return;

      if (discovered.isEmpty) {
        _notify('No PCs found. Tap + to add manually.');
      } else {
        final healed = await widget.controller.reconcileDiscoveredHosts(discovered);
        int addedCount = 0;
        for (final host in discovered) {
          final alreadySaved = widget.controller.hosts.any(
            (h) =>
                (h.host.trim() == host.host.trim() && h.port == host.port) ||
                (host.certificateSha256.isNotEmpty &&
                    h.certificateSha256.toLowerCase() ==
                        host.certificateSha256.toLowerCase()),
          );
          if (!alreadySaved) {
            await widget.controller.saveHost(host);
            addedCount++;
          }
        }
        _notify(
          addedCount > 0
              ? 'Added $addedCount Windows PC${addedCount == 1 ? '' : 's'}'
              : (healed > 0
                  ? 'Updated IP for $healed PC${healed == 1 ? '' : 's'}'
                  : '${discovered.length} PC${discovered.length == 1 ? '' : 's'} up to date'),
        );
      }
    } catch (e) {
      _notify('Scan failed: $e');
    } finally {
      if (mounted) setState(() => _discovering = false);
    }
  }

  Future<void> _pairHost(PrintHost host) async {
    final paired = await HostPairingHelper.showPairDialog(
      context,
      controller: widget.controller,
      initialHost: host,
      connector: _connector,
    );
    if (paired == null || !mounted) return;
    final synced = await widget.controller.syncPrintersFromHost(paired);
    if (!mounted) return;
    if (synced.isNotEmpty) {
      _notify(
        'Paired ${paired.name} • ${synced.length} printer${synced.length == 1 ? '' : 's'} added',
      );
      return;
    }
    _notify('Paired ${paired.name}');
    if (paired.discoveredPrinters.isNotEmpty) {
      await _browseHostQueues(paired);
    }
  }

  Future<void> _pairViaCameraQr() async {
    final paired = await HostPairingHelper.scanAndPairWithCamera(
      context,
      controller: widget.controller,
      connector: _connector,
    );
    if (paired == null || !mounted) return;
    final synced = await widget.controller.syncPrintersFromHost(paired);
    if (!mounted) return;
    if (synced.isNotEmpty) {
      _notify(
        'Paired ${paired.name} • ${synced.length} printer${synced.length == 1 ? '' : 's'} added',
      );
      return;
    }
    _notify('Paired ${paired.name}');
    await _browseHostQueues(paired);
  }

  Future<void> _pairViaLinkDialog() async {
    await _pairViaCameraQr();
  }

  Future<void> _refreshAllHosts() async {
    final snapshot = List<PrintHost>.from(widget.controller.hosts);
    if (snapshot.isEmpty) {
      await _discoverHosts();
      return;
    }
    await Future.wait(snapshot.map((host) => _testHostHealth(host, quiet: true)));
    if (!mounted) return;
    final onlineCount = widget.controller.hosts
        .where((h) => h.status == HostHealthStatus.online)
        .length;
    _notify('$onlineCount of ${snapshot.length} PC${snapshot.length == 1 ? '' : 's'} online');
  }

  Future<void> _testHostHealth(PrintHost host, {bool quiet = false}) async {
    setState(() => _busyHosts[host.id] = true);
    try {
      final token = host.authToken.isNotEmpty
          ? host.authToken
          : await widget.controller.getHostAuthToken(host.id);

      final deviceId = await widget.controller.storage.getOrCreateInstallationId();
      final res = await _connector.checkStatus(
        host.host,
        host.port,
        authToken: token,
        deviceId: deviceId,
        secure: host.secure,
        certificateSha256: host.certificateSha256,
      );

      final newStatus = res.isOnline
          ? HostHealthStatus.online
          : res.isUnauthorized
              ? HostHealthStatus.unauthorized
              : HostHealthStatus.error;

      await widget.controller.updateHostStatus(
        host.id,
        newStatus,
        message: res.message,
        latencyMs: res.latencyMs,
        osInfo: res.osInfo,
        version: res.version,
        statusResult: res,
      );

      if (mounted) {
        setState(() {
          _hostStatusOverride[host.id] = res.message;
        });
      }

      if (!quiet) {
        _notify(
          res.isOnline
              ? '${host.name} online (${res.latencyMs ?? 0}ms)'
              : 'Offline: ${res.message}',
        );
      }
    } catch (e) {
      if (!quiet) _notify('Host check failed: $e');
    } finally {
      if (mounted) {
        setState(() => _busyHosts[host.id] = false);
      }
    }
  }

  Future<void> _browseHostQueues(PrintHost host) async {
    setState(() => _busyHosts[host.id] = true);
    List<WindowsPrinterInfo> printers = [];
    String? error;

    try {
      final token = host.authToken.isNotEmpty
          ? host.authToken
          : await widget.controller.getHostAuthToken(host.id);

      printers = await _connector.listPrinters(
        host.host,
        host.port,
        authToken: token,
        secure: host.secure,
        certificateSha256: host.certificateSha256,
      );

      await widget.controller.updateHostStatus(
        host.id,
        HostHealthStatus.online,
        discoveredPrinters: printers,
      );
    } catch (e) {
      error = e.toString().replaceFirst('Exception: ', '');
    } finally {
      if (mounted) {
        setState(() => _busyHosts[host.id] = false);
      }
    }

    if (!mounted) return;

    if (error != null) {
      _notify('Could not list printers on ${host.name}: $error');
      return;
    }

    await AppModal.showGlassBottomSheet<void>(
      context: context,
      builder: (sheetCtx) => StatefulBuilder(
        builder: (ctx, updateSheet) => SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 6, 20, 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(6),
                      decoration: BoxDecoration(
                        color: Theme.of(ctx).brightness == Brightness.dark
                            ? Colors.white.withValues(alpha: 0.08)
                            : const Color(0xFFE7EEFC),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: const MobilePrinterClayIcon(
                        kind: MobilePrinterIconKind.hosts,
                        size: 32,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Printer Queues on ${host.name}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          Text(
                            '${host.address} • ${host.siteLabel}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12,
                              color: Theme.of(context).colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                if (printers.isEmpty)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 28),
                    child: Center(
                      child: Text('No printer queues reported by this Windows host.'),
                    ),
                  )
                else ...[
                  Text(
                    'DISCOVERED PRINTER QUEUES (${printers.length})',
                    style: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 1.1,
                    ),
                  ),
                  const SizedBox(height: 10),
                  ConstrainedBox(
                    constraints: BoxConstraints(
                      maxHeight: MediaQuery.of(context).size.height * 0.45,
                    ),
                    child: ListView.separated(
                      shrinkWrap: true,
                      itemCount: printers.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 8),
                      itemBuilder: (ctx, i) {
                        final p = printers[i];
                        final isAlreadyAdded = widget.controller.printers.any(
                          (saved) =>
                              (saved.shareName.toLowerCase() == p.name.toLowerCase() ||
                                  saved.name.toLowerCase() == p.name.toLowerCase()) &&
                              saved.host == host.host,
                        );

                        return AppGlassTile(
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                          child: Row(
                            children: [
                              Container(
                                width: 42,
                                height: 42,
                                decoration: BoxDecoration(
                                  color: (p.isDefault ? const Color(0xFF0078D4) : Colors.grey)
                                      .withValues(alpha: 0.14),
                                  borderRadius: BorderRadius.circular(13),
                                ),
                                child: Center(
                                  child: MobilePrinterClayIcon(
                                    kind: MobilePrinterIconKind
                                        .printerDeviceWindows,
                                    size: 30,
                                    online: true,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        Flexible(
                                          child: Text(
                                            p.name,
                                            style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
                                          ),
                                        ),
                                        if (p.isDefault) ...[
                                          const SizedBox(width: 6),
                                          Container(
                                            padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                                            decoration: BoxDecoration(
                                              color: const Color(0xFF0078D4).withValues(alpha: 0.15),
                                              borderRadius: BorderRadius.circular(4),
                                            ),
                                            child: const Text(
                                              'Default',
                                              style: TextStyle(
                                                fontSize: 9,
                                                fontWeight: FontWeight.w800,
                                                color: Color(0xFF0078D4),
                                              ),
                                            ),
                                          ),
                                        ],
                                      ],
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      [
                                        p.status,
                                        if (p.activeJobs > 0) '${p.activeJobs} active',
                                        if (p.supportsColor != null)
                                          (p.supportsColor! ? 'Color' : 'Mono'),
                                        if (p.supportsDuplex == true) 'Duplex',
                                        if (p.hasPaperJam) 'Paper Jam',
                                        if (p.isPaperOut) 'Paper Empty',
                                        if (p.isNoToner)
                                          'Toner Empty'
                                        else if (p.isTonerLow)
                                          'Toner Low',
                                        if (p.driverName != null && p.driverName!.isNotEmpty)
                                          p.driverName!,
                                      ].join(' • '),
                                      style: TextStyle(
                                        fontSize: 11,
                                        color: (p.hasPaperJam || p.isPaperOut || p.isNoToner)
                                            ? AppColors.warning
                                            : Theme.of(context).colorScheme.onSurfaceVariant,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 8),
                              isAlreadyAdded
                                  ? Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                      decoration: BoxDecoration(
                                        color: const Color(0xFF10B981).withValues(alpha: 0.12),
                                        borderRadius: BorderRadius.circular(10),
                                      ),
                                      child: const Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Icon(Icons.check_rounded, size: 14, color: Color(0xFF10B981)),
                                          SizedBox(width: 4),
                                          Text('Added', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Color(0xFF10B981))),
                                        ],
                                      ),
                                    )
                                  : FilledButton(
                                      style: FilledButton.styleFrom(
                                        minimumSize: const Size(64, 36),
                                        padding: const EdgeInsets.symmetric(horizontal: 14),
                                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                                      ),
                                      onPressed: () async {
                                        final device = PrinterDevice(
                                          id: DateTime.now().microsecondsSinceEpoch.toString(),
                                          name: p.name,
                                          host: host.host,
                                          port: 445,
                                          type: PrinterType.smb,
                                          shareName: p.shareName ?? p.name,
                                          useConnector: true,
                                          connectorPort: host.port,
                                          connectorSecure: host.secure,
                                          connectorCertificateSha256: host.certificateSha256,
                                          hostId: host.id,
                                          authToken: host.authToken,
                                          groupName: host.siteLabel == 'Local Network' ? '' : host.siteLabel,
                                          capabilities: p.toCapabilities(),
                                        );
                                        await widget.controller.savePrinter(device);
                                        updateSheet(() {});
                                        _notify('Added "${p.name}" to Saved Printers.');
                                      },
                                      child: const Text('Add', style: TextStyle(fontSize: 12)),
                                    ),
                            ],
                          ),
                        );
                      },
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _editHostDialog({PrintHost? current}) async {
    final saved = await AppRoute.push<PrintHost>(
      context,
      EditPrintHostScreen(
        controller: widget.controller,
        current: current,
      ),
    );
    if (saved != null && mounted) {
      _notify('Saved host "${saved.name}".');
    }
  }

  Future<void> _deleteHost(PrintHost host) async {
    final linkedPrinters = widget.controller.getPrintersForHost(host.id);
    final confirmed = await AppModal.showSmoothDialog<bool>(
      context: context,
      builder: (_) => AppConfirmDialog(
        title: 'Remove Print Host?',
        message: linkedPrinters.isNotEmpty
            ? 'Removing "${host.name}" will unlink ${linkedPrinters.length} saved printer(s).'
            : 'Remove "${host.name}" (${host.address}) from print hosts?',
        confirmLabel: 'Remove',
        isDestructive: true,
      ),
    );

    if (confirmed == true && mounted) {
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        if (!mounted) return;
        await widget.controller.removeHost(host.id);
        _notify('Removed host "${host.name}".');
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final hosts = widget.controller.hosts;

    return Scaffold(
      appBar: AppBar(
        toolbarHeight: 64,
        titleSpacing: 0,
        title: const BrandedAppBarTitle(
          icon: Icons.dns_rounded,
          iconWidget: MobileHostClayIcon(
            kind: MobileHostIconKind.pcOnline,
            size: 26,
          ),
          title: 'Windows Print Hosts',
          subtitle: 'Connected PCs',
        ),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 6),
            child: Tooltip(
              message: 'Pair via QR / Link',
              child: _HostCircleActionButton(
                isDark: theme.brightness == Brightness.dark,
                onTap: _pairViaLinkDialog,
                child: const MobileAnimated3dQrIcon(size: 22),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(right: 14),
            child: Tooltip(
              message: 'Add Print Host',
              child: _HostCircleActionButton(
                isDark: theme.brightness == Brightness.dark,
                onTap: () => _editHostDialog(),
                child: Icon(
                  Icons.add_rounded,
                  size: 22,
                  color: colors.onSurface,
                ),
              ),
            ),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _refreshAllHosts,
        color: AppColors.brand,
        backgroundColor: AppColors.cardFill(theme.brightness == Brightness.dark),
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: EdgeInsets.fromLTRB(
            MediaQuery.sizeOf(context).width < 360 ? 14 : 18,
            8,
            MediaQuery.sizeOf(context).width < 360 ? 14 : 18,
            32,
          ),
          children: [
          SectionHeader(
            'CONNECTED PCs (${hosts.length})',
            trailing: TappableScale(
              scale: 0.96,
              child: Material(
                type: MaterialType.transparency,
                child: InkWell(
                  onTap: _discovering ? null : _discoverHosts,
                  borderRadius: BorderRadius.circular(999),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 11,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: theme.brightness == Brightness.dark
                            ? const [Color(0xFF212B49), Color(0xFF19223B)]
                            : const [Color(0xFFF7F9FF), Color(0xFFEEF2FB)],
                      ),
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(
                        color: AppColors.cardBorder(
                          theme.brightness == Brightness.dark,
                        ),
                        width: 0.9,
                      ),
                      boxShadow: AppColors.subtleShadows(
                        theme.brightness == Brightness.dark,
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        _discovering
                            ? const RadarPulseLoader(size: 16)
                            : const MobilePrinterClayIcon(
                                kind: MobilePrinterIconKind.radarScan,
                                size: 17,
                              ),
                        const SizedBox(width: 6),
                        Text(
                          _discovering ? 'Scanning...' : 'Find PCs',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: colors.onSurface,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
          if (hosts.length > 1) ...[
            Builder(
              builder: (context) {
                final onlineHosts = hosts
                    .where((h) => h.status == HostHealthStatus.online)
                    .length;
                final totalQueues = hosts.fold<int>(
                  0,
                  (sum, h) => sum + widget.controller.getPrintersForHost(h.id).length,
                );
                return Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 11,
                    ),
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: Theme.of(context).brightness == Brightness.dark
                            ? const [Color(0xFF212B49), Color(0xFF19223B)]
                            : const [Color(0xFFF7F9FF), Color(0xFFEEF2FB)],
                      ),
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(
                        color: AppColors.cardBorder(
                          Theme.of(context).brightness == Brightness.dark,
                        ),
                        width: 0.9,
                      ),
                      boxShadow: AppColors.subtleShadows(
                        Theme.of(context).brightness == Brightness.dark,
                      ),
                    ),
                    child: Row(
                      children: [
                        const MobilePrinterClayIcon(
                          kind: MobilePrinterIconKind.hosts,
                          size: 26,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            '$onlineHosts of ${hosts.length} online • $totalQueues printer${totalQueues == 1 ? '' : 's'}',
                            style: const TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ],
          const SizedBox(height: 6),
          if (hosts.isEmpty)
            HeroEmptyState(
              icon: Icons.desktop_windows_rounded,
              heroWidget: Container(
                width: 96,
                height: 96,
                decoration: BoxDecoration(
                  color: theme.brightness == Brightness.dark
                      ? Colors.white.withValues(alpha: 0.06)
                      : const Color(0xFFE7EEFC).withValues(alpha: 0.9),
                  borderRadius: BorderRadius.circular(30),
                  border: Border.all(
                    color: AppColors.cardBorder(
                      theme.brightness == Brightness.dark,
                    ),
                    width: 1.0,
                  ),
                ),
                child: const Center(
                  child: MobileHostClayIcon(
                    kind: MobileHostIconKind.pcOnline,
                    size: 60,
                  ),
                ),
              ),
              title: 'No Windows print hosts added yet',
              subtitle: 'Scan PC QR code or add manually.',
              action: Wrap(
                spacing: 10,
                runSpacing: 10,
                alignment: WrapAlignment.center,
                children: [
                  Container(
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [Color(0xFF0D56DF), Color(0xFF003EB8)],
                      ),
                      borderRadius: BorderRadius.circular(999),
                      boxShadow: [
                        BoxShadow(
                          color:
                              const Color(0xFF0040C0).withValues(alpha: 0.24),
                          blurRadius: 10,
                          offset: const Offset(0, 4),
                        ),
                      ],
                    ),
                    child: Material(
                      type: MaterialType.transparency,
                      child: InkWell(
                        borderRadius: BorderRadius.circular(999),
                        onTap: _pairViaCameraQr,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 11,
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Container(
                                width: 24,
                                height: 24,
                                decoration: BoxDecoration(
                                  color: Colors.white.withValues(alpha: 0.94),
                                  borderRadius: BorderRadius.circular(7),
                                ),
                                child: const Center(
                                  child: MobileAnimated3dQrIcon(size: 18),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Flexible(
                                child: FittedBox(
                                  fit: BoxFit.scaleDown,
                                  child: const Text(
                                    'Scan QR Code',
                                    maxLines: 1,
                                    softWrap: false,
                                    style: TextStyle(
                                      color: Colors.white,
                                      fontWeight: FontWeight.w700,
                                      fontSize: 13.5,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                  OutlinedButton.icon(
                    onPressed: () => _editHostDialog(),
                    style: OutlinedButton.styleFrom(
                      shape: const StadiumBorder(),
                    ),
                    icon: const Icon(Icons.add_rounded),
                    label: const Text('Add First Host'),
                  ),
                ],
              ),
            )
          else
            for (final host in hosts) _buildHostCard(host, colors, theme),
        ],
        ),
      ),
    );
  }

  static String? _friendlyOsLabel(String? rawOs) {
    if (rawOs == null) return null;
    final trimmed = rawOs.trim();
    if (trimmed.isEmpty) return null;
    final ntMatch = RegExp(r'Windows NT 10\.0\.(\d+)').firstMatch(trimmed);
    if (ntMatch != null) {
      final build = int.tryParse(ntMatch.group(1) ?? '') ?? 0;
      return build >= 22000 ? 'Windows 11' : 'Windows 10';
    }
    if (trimmed.contains('Windows')) return 'Windows PC';
    return trimmed;
  }

  Widget _buildHostCard(PrintHost host, ColorScheme colors, ThemeData theme) {
    final isBusy = _busyHosts[host.id] == true;
    final linkedPrinters = widget.controller.getPrintersForHost(host.id);
    final friendlyOs = _friendlyOsLabel(host.osInfo);
    final activeOnHost = linkedPrinters.fold<int>(
      0,
      (sum, p) => sum + (widget.controller.printerHealth[p.id]?.activeJobs ?? 0),
    );
    PrinterDevice? failoverBackup;
    if (host.status == HostHealthStatus.error) {
      for (final p in linkedPrinters) {
        failoverBackup = widget.controller.getBackupPrinterForOfflineHost(p);
        if (failoverBackup != null) break;
      }
    }

    final (statusColor, statusLabel) = switch (host.status) {
      HostHealthStatus.online => (
          AppColors.successDeep,
          'Online • ${host.latencyMs ?? 0}ms'
        ),
      HostHealthStatus.unauthorized => (
          const Color(0xFFB06000),
          'Needs Pairing'
        ),
      HostHealthStatus.error => (
          colors.error,
          'Offline'
        ),
      _ => (
          colors.outline,
          'Not Checked'
        ),
    };

    final hostIconKind = switch (host.status) {
      HostHealthStatus.online => MobileHostIconKind.pcOnline,
      HostHealthStatus.error => MobileHostIconKind.pcOffline,
      _ => MobileHostIconKind.pcPending,
    };

    final isDark = theme.brightness == Brightness.dark;
    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: isDark
              ? const [Color(0xFF212B49), Color(0xFF19223B)]
              : const [Color(0xFFF7F9FF), Color(0xFFEEF2FB)],
        ),
        borderRadius: BorderRadius.circular(26),
        border: Border.all(
          color: host.status == HostHealthStatus.online
              ? AppColors.success.withValues(alpha: 0.42)
              : AppColors.cardBorder(isDark),
          width: host.status == HostHealthStatus.online ? 1.25 : 0.9,
        ),
        boxShadow: AppColors.subtleShadows(isDark),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 50,
                height: 50,
                decoration: BoxDecoration(
                  color: isDark
                      ? Colors.white.withValues(alpha: 0.06)
                      : const Color(0xFFE7EEFC).withValues(alpha: 0.85),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                    color: AppColors.cardBorder(isDark),
                    width: 0.85,
                  ),
                ),
                child: Center(
                  child: MobileHostClayIcon(kind: hostIconKind, size: 34),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      host.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 16,
                        letterSpacing: -0.2,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${host.host} • ${host.siteLabel}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        color: colors.onSurfaceVariant,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 6),
              AppActionMenuButton<String>(
                menuTitle: host.name,
                menuSubtitle: '${host.host}:${host.port}',
                menuIcon: Icons.desktop_windows_rounded,
                menuIconWidget: MobileHostClayIcon(
                  kind: hostIconKind,
                  size: 22,
                ),
                menuAccent: statusColor,
                items: [
                  const AppActionMenuItem<String>(
                    value: 'edit',
                    label: 'Edit Host',
                    icon: Icons.tune_rounded,
                    customIcon: MobileSettingsClayIcon(
                      kind: MobileSettingsIconKind.windowsHosts,
                      size: 20,
                    ),
                    iconColor: AppColors.windowsBlue,
                  ),
                  if (host.authToken.isNotEmpty)
                    AppActionMenuItem<String>(
                      value: 'files',
                      label: host.hasFileAccess
                          ? 'Browse Shared Files'
                          : 'Shared Files (Locked)',
                      icon: host.hasFileAccess
                          ? Icons.folder_shared_rounded
                          : Icons.lock_outline_rounded,
                      customIcon: MobileSettingsClayIcon(
                        kind: host.hasFileAccess
                            ? MobileSettingsIconKind.formatsDoc
                            : MobileSettingsIconKind.privacyShield,
                        size: 20,
                      ),
                      iconColor: host.hasFileAccess
                          ? AppColors.windowsSky
                          : AppColors.indigoAccent,
                    ),
                  const AppActionMenuItem<String>(
                    value: 'pair',
                    label: 'Pair with Code',
                    icon: Icons.key_rounded,
                    customIcon: MobileHostClayIcon(
                      kind: MobileHostIconKind.pairingKey,
                      size: 20,
                    ),
                    iconColor: AppColors.brand,
                  ),
                  const AppActionMenuItem<String>(
                    value: 'delete',
                    label: 'Remove Host',
                    icon: Icons.delete_outline_rounded,
                    customIcon: MobileHostClayIcon(
                      kind: MobileHostIconKind.toastError,
                      size: 19,
                    ),
                    isDestructive: true,
                    showDividerBefore: true,
                  ),
                ],
                onSelected: (val) {
                  if (val == 'edit') {
                    _editHostDialog(current: host);
                  } else if (val == 'files') {
                    AppRoute.push<void>(
                      context,
                      HostFilesScreen(
                        controller: widget.controller,
                        initialHost: host,
                        onPrintDocument: widget.onPrintDocument,
                      ),
                    );
                  } else if (val == 'pair') {
                    _pairHost(host);
                  } else if (val == 'delete') {
                    _deleteHost(host);
                  }
                },
              ),
            ],
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 8,
                    height: 8,
                    decoration: BoxDecoration(color: statusColor, shape: BoxShape.circle),
                  ),
                  const SizedBox(width: 6),
                  Text(
                    statusLabel,
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: statusColor),
                  ),
                ],
              ),
              if (friendlyOs != null)
                Text(
                  '• $friendlyOs',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 12, color: colors.onSurfaceVariant),
                ),
              if (host.authToken.isNotEmpty)
                ShadBadge(
                  label: host.isBlocked
                      ? 'Blocked'
                      : host.permissionDisplayLabel,
                  accent: host.isBlocked
                      ? AppColors.danger
                      : host.hasFileAccess
                          ? AppColors.success
                          : AppColors.brand,
                ),
              if (activeOnHost > 0)
                ShadBadge(
                  label: '$activeOnHost active',
                  accent: AppColors.brand,
                ),
            ],
          ),
          if (failoverBackup != null) ...[
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
              decoration: BoxDecoration(
                color: AppColors.windowsBlue.withValues(alpha: isDark ? 0.14 : 0.08),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: AppColors.windowsBlue.withValues(alpha: 0.25),
                ),
              ),
              child: Row(
                children: [
                  const Icon(
                    Icons.swap_horiz_rounded,
                    size: 15,
                    color: AppColors.windowsBlue,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      'Backup ready on ${failoverBackup.host}: ${failoverBackup.name}',
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: colors.onSurface,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
          if (_hostStatusOverride[host.id] != null &&
              _hostStatusOverride[host.id]!.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              _hostStatusOverride[host.id]!,
              style: TextStyle(fontSize: 11, color: colors.onSurfaceVariant),
            ),
          ],
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: isDark ? AppColors.darkInputFill : AppColors.lightScaffold,
              borderRadius: BorderRadius.circular(14),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Flexible(
                      child: Text(
                        'PRINTERS (${linkedPrinters.length})',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w900,
                          letterSpacing: 0.9,
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                    ),
                    if (host.discoveredPrinters.isNotEmpty)
                      Text(
                        '${host.discoveredPrinters.length} available',
                        style: TextStyle(fontSize: 10.5, color: colors.outline),
                      ),
                  ],
                ),
                const SizedBox(height: 8),
                if (linkedPrinters.isEmpty)
                  Text(
                    'No printers linked yet',
                    style: TextStyle(fontSize: 11.5, color: colors.onSurfaceVariant),
                  )
                else
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final p in linkedPrinters)
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                          decoration: BoxDecoration(
                            color: isDark ? AppColors.darkCard : Colors.white,
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: AppColors.cardBorder(isDark)),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.print_rounded, size: 14, color: colors.primary),
                              const SizedBox(width: 6),
                              Flexible(
                                child: Text(
                                  p.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600),
                                ),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          if (host.authToken.isEmpty || host.status == HostHealthStatus.unauthorized) ...[
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: isBusy ? null : () => _pairHost(host),
                icon: isBusy
                    ? const InlineSpinner(size: 16, color: Colors.white)
                    : const Icon(Icons.key_rounded, size: 16),
                label: const Text('Pair PC with PIN / QR', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700)),
                style: FilledButton.styleFrom(
                  minimumSize: const Size(0, 42),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                ),
              ),
            ),
            const SizedBox(height: 8),
          ],
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: isBusy ? null : () => _testHostHealth(host),
                  icon: isBusy
                      ? const InlineSpinner(size: 16)
                      : const MobilePrinterClayIcon(
                          kind: MobilePrinterIconKind.radarScan,
                          size: 18,
                        ),
                  label: const FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text('Check Status', style: TextStyle(fontSize: 12)),
                  ),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(0, 42),
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: FilledButton.tonalIcon(
                  onPressed: isBusy ? null : () => _browseHostQueues(host),
                  icon: const MobilePrinterClayIcon(
                    kind: MobilePrinterIconKind.printerDeviceWindows,
                    size: 18,
                  ),
                  label: const FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text('View Printers', style: TextStyle(fontSize: 12)),
                  ),
                  style: FilledButton.styleFrom(
                    backgroundColor: isDark
                        ? Colors.white.withValues(alpha: 0.08)
                        : const Color(0xFFE5EDFF),
                    foregroundColor: isDark
                        ? AppColors.brandSky
                        : const Color(0xFF0D47C8),
                    minimumSize: const Size(0, 42),
                    padding: const EdgeInsets.symmetric(horizontal: 10),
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
    );
  }
}

class _HostCircleActionButton extends StatelessWidget {
  const _HostCircleActionButton({
    required this.isDark,
    required this.onTap,
    required this.child,
  });

  final bool isDark;
  final VoidCallback onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return TappableScale(
      scale: 0.92,
      child: Container(
        width: 40,
        height: 40,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: isDark
                ? const [Color(0xFF212B49), Color(0xFF19223B)]
                : const [Color(0xFFF7F9FF), Color(0xFFEEF2FB)],
          ),
          border: Border.all(
            color: AppColors.cardBorder(isDark),
            width: 0.9,
          ),
          boxShadow: AppColors.subtleShadows(isDark),
        ),
        child: Material(
          type: MaterialType.transparency,
          shape: const CircleBorder(),
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: onTap,
            child: Center(child: child),
          ),
        ),
      ),
    );
  }
}
