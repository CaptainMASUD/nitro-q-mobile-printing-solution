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
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg),
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 4),
      ),
    );
  }

  Future<void> _discoverHosts() async {
    if (_discovering) return;
    setState(() => _discovering = true);
    _notify('Listening for Windows Print Connector announcements on this network...');

    try {
      final discovered = await _connector.discoverLocalConnectors();
      if (!mounted) return;

      if (discovered.isEmpty) {
        _notify('No Windows Print Connectors discovered automatically. Tap "+" to add manually.');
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
              ? 'Found and added $addedCount new Windows print host(s)!'
              : (healed > 0
                  ? 'Updated IP address for $healed paired host(s) automatically.'
                  : 'Scan complete. All ${discovered.length} discovered host(s) are already added.'),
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
        'Paired ${paired.name} • Auto-added ${synced.length} printer(s): ${synced.first.name}',
      );
      return;
    }
    _notify('Paired securely with ${paired.name}.');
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
        'Paired ${paired.name} • Auto-added ${synced.length} printer(s): ${synced.first.name}',
      );
      return;
    }
    _notify('Paired securely with ${paired.name}!');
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
    _notify('$onlineCount of ${snapshot.length} Windows PC(s) online.');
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
              ? '${host.name} is ONLINE (${res.latencyMs ?? 0}ms)'
              : 'Check failed: ${res.message}',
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
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        gradient: const LinearGradient(
                          colors: [Color(0xFF0078D4), Color(0xFF2B88D8)],
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                        ),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: const Icon(Icons.print_rounded, color: Colors.white, size: 22),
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
                                width: 40,
                                height: 40,
                                decoration: BoxDecoration(
                                  color: (p.isDefault ? const Color(0xFF0078D4) : Colors.grey)
                                      .withValues(alpha: 0.14),
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: Icon(
                                  Icons.print_outlined,
                                  color: p.isDefault ? const Color(0xFF0078D4) : Colors.grey,
                                  size: 20,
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
          title: 'Windows Print Hosts',
          subtitle: 'Connected PCs',
          gradient: [AppColors.windowsBlue, AppColors.windowsSky],
        ),
        actions: [
          if (hosts.length > 1)
            IconButton(
              tooltip: 'Refresh All Hosts',
              icon: const Icon(Icons.sync_rounded),
              onPressed: _refreshAllHosts,
            ),
          IconButton(
            tooltip: 'Pair via QR / Link',
            icon: const Icon(Icons.qr_code_scanner_rounded),
            onPressed: _pairViaLinkDialog,
          ),
          IconButton(
            tooltip: 'Add Print Host',
            icon: const Icon(Icons.add_rounded),
            onPressed: () => _editHostDialog(),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _refreshAllHosts,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(18, 8, 18, 32),
          children: [
          SectionHeader(
            'CONNECTED PCs (${hosts.length})',
            trailing: Wrap(
              spacing: 4,
              runSpacing: 4,
              alignment: WrapAlignment.end,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (hosts.isNotEmpty)
                  TextButton.icon(
                    onPressed: _refreshAllHosts,
                    style: TextButton.styleFrom(
                      minimumSize: const Size(0, 34),
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    icon: const Icon(Icons.refresh_rounded, size: 15),
                    label: const Text(
                      'Check All',
                      style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                    ),
                  ),
                TextButton.icon(
                  onPressed: _discovering ? null : _discoverHosts,
                  style: TextButton.styleFrom(
                    minimumSize: const Size(0, 34),
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  icon: _discovering
                      ? const InlineSpinner(size: 14)
                      : const Icon(Icons.radar_rounded, size: 16),
                  label: Text(
                    _discovering ? 'Scanning...' : 'Find PCs',
                    style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                  ),
                ),
              ],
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
                  child: AppGlassTile(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                    child: Row(
                      children: [
                        const Icon(
                          Icons.hub_rounded,
                          size: 18,
                          color: AppColors.windowsBlue,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            '$onlineHosts of ${hosts.length} hosts online • $totalQueues linked printer${totalQueues == 1 ? '' : 's'}',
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
              badgeIcon: Icons.qr_code_scanner_rounded,
              badgeColor: AppColors.brand,
              color: AppColors.windowsBlue,
              title: 'No Windows print hosts added yet',
              subtitle: 'Scan the QR code from NitroQ Host on your PC, or add a host manually.',
              action: Wrap(
                spacing: 10,
                runSpacing: 10,
                alignment: WrapAlignment.center,
                children: [
                  FilledButton.icon(
                    onPressed: _pairViaCameraQr,
                    icon: const Icon(Icons.qr_code_scanner_rounded),
                    label: const Text('Scan QR Code'),
                  ),
                  OutlinedButton.icon(
                    onPressed: () => _editHostDialog(),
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

    final isDark = theme.brightness == Brightness.dark;
    return AppSurfaceCard(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.all(16),
      borderColor: host.status == HostHealthStatus.online
          ? AppColors.success.withValues(alpha: 0.35)
          : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [
                      statusColor.withValues(alpha: 0.18),
                      statusColor.withValues(alpha: 0.08),
                    ],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: statusColor.withValues(alpha: 0.25)),
                ),
                child: Icon(Icons.desktop_windows_rounded, color: statusColor, size: 24),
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
                      style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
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
                menuAccent: statusColor,
                items: [
                  const AppActionMenuItem<String>(
                    value: 'edit',
                    label: 'Edit Host',
                    icon: Icons.tune_rounded,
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
                      iconColor: host.hasFileAccess
                          ? AppColors.windowsSky
                          : AppColors.indigoAccent,
                    ),
                  const AppActionMenuItem<String>(
                    value: 'pair',
                    label: 'Pair with Code',
                    icon: Icons.key_rounded,
                    iconColor: AppColors.brand,
                  ),
                  const AppActionMenuItem<String>(
                    value: 'delete',
                    label: 'Remove Host',
                    icon: Icons.delete_outline_rounded,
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
            runSpacing: 4,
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
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                  decoration: BoxDecoration(
                    color: (host.isBlocked
                            ? AppColors.danger
                            : host.hasFileAccess
                                ? AppColors.success
                                : AppColors.brand)
                        .withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    host.isBlocked
                        ? 'Blocked'
                        : host.permissionDisplayLabel,
                    style: TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w800,
                      color: host.isBlocked
                          ? AppColors.danger
                          : host.hasFileAccess
                              ? AppColors.success
                              : AppColors.brand,
                    ),
                  ),
                ),
              if (activeOnHost > 0)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                  decoration: BoxDecoration(
                    color: AppColors.brand.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    '$activeOnHost active job${activeOnHost == 1 ? '' : 's'}',
                    style: const TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w800,
                      color: AppColors.brand,
                    ),
                  ),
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
                    'No printers linked yet. Tap View Printers to add.',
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
                      : const Icon(Icons.network_check_rounded, size: 16),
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
                  icon: const Icon(Icons.print_rounded, size: 16),
                  label: const FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text('View Printers', style: TextStyle(fontSize: 12)),
                  ),
                  style: FilledButton.styleFrom(
                    minimumSize: const Size(0, 42),
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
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
