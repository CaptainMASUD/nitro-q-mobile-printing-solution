import 'dart:async';
import 'package:flutter/material.dart';
import '../theme/app_theme.dart';
import '../utils/user_friendly_error.dart';
import '../widgets/app_loaders.dart';
import 'bridge/host_bridge.dart';
import 'models/host_models.dart';
import 'views/dashboard_view.dart';
import 'views/jobs_view.dart';
import 'views/network_view.dart';
import 'views/pairing_view.dart';
import 'views/printers_view.dart';
import 'views/security_view.dart';
import 'views/settings_view.dart';
import 'views/shares_view.dart';
import 'widgets/host_ui_widgets.dart';

class NitroQDesktopHostApp extends StatefulWidget {
  const NitroQDesktopHostApp({super.key, this.bridge});

  final HostBridge? bridge;

  @override
  State<NitroQDesktopHostApp> createState() => _NitroQDesktopHostAppState();
}

class _NitroQDesktopHostAppState extends State<NitroQDesktopHostApp> {
  late final HostBridge _bridge = widget.bridge ?? HostBridge();
  final ValueNotifier<bool> _darkMode = ValueNotifier<bool>(false);

  @override
  void dispose() {
    _darkMode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<bool>(
      valueListenable: _darkMode,
      builder: (context, isDark, _) {
        return MaterialApp(
          debugShowCheckedModeBanner: false,
          title: 'NitroQ — Windows Host & Agent Manager',
          themeMode: isDark ? ThemeMode.dark : ThemeMode.light,
          theme: AppTheme.light(),
          darkTheme: AppTheme.dark(),
          home: DesktopHostShell(
            bridge: _bridge,
            onDarkModeSynced: (v) {
              if (_darkMode.value != v) {
                _darkMode.value = v;
              }
            },
          ),
        );
      },
    );
  }
}

class DesktopHostShell extends StatefulWidget {
  const DesktopHostShell({
    super.key,
    required this.bridge,
    required this.onDarkModeSynced,
  });

  final HostBridge bridge;
  final ValueChanged<bool> onDarkModeSynced;

  @override
  State<DesktopHostShell> createState() => _DesktopHostShellState();
}

class _DesktopHostShellState extends State<DesktopHostShell> {
  int _selectedIndex = 0;
  HostSnapshot? _snapshot;
  String? _selectedIpOverride;
  String? _loadError;
  bool _loading = true;
  bool _refreshing = false;
  bool _serviceBusy = false;
  Timer? _pollTimer;

  static const _navItems = [
    (Icons.dashboard_rounded, 'Dashboard'),
    (Icons.print_rounded, 'Printers'),
    (Icons.folder_shared_rounded, 'Shared Folders'),
    (Icons.qr_code_2_rounded, 'Device Pairing'),
    (Icons.receipt_long_rounded, 'Jobs & History'),
    (Icons.lan_rounded, 'Network Info'),
    (Icons.settings_rounded, 'Settings'),
    (Icons.verified_user_rounded, 'Security & Access'),
  ];

  @override
  void initState() {
    super.initState();
    _loadSnapshot(initial: true);
    _pollTimer = Timer.periodic(
      const Duration(seconds: 5),
      (_) => _loadSnapshot(silent: true),
    );
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    super.dispose();
  }

  Future<void> _loadSnapshot({bool initial = false, bool silent = false}) async {
    if (!silent && mounted) {
      setState(() {
        if (initial) {
          _loading = true;
        } else {
          _refreshing = true;
        }
      });
    }

    try {
      final snap = await widget.bridge.fetchSnapshot(ip: _selectedIpOverride);
      if (!mounted) return;
      widget.onDarkModeSynced(snap.settings.darkMode);
      setState(() {
        _snapshot = snap;
        _loadError = null;
        _loading = false;
        _refreshing = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loadError = _formatHostError(e);
        _loading = false;
        _refreshing = false;
      });
    }
  }

  String _formatHostError(Object error) {
    if (error is HostBridgeException) return error.message;
    return UserFriendlyMessage.formatError(error.toString());
  }

  void _toast(String message, {bool isError = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          behavior: SnackBarBehavior.floating,
          backgroundColor:
              isError ? AppColors.danger : const Color(0xFF0F172A),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
          content: Row(
            children: [
              Icon(
                isError ? Icons.error_outline_rounded : Icons.check_circle_rounded,
                color: Colors.white,
                size: 18,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  message,
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        ),
      );
  }

  Future<void> _runServiceAction(
    String label,
    Future<void> Function() action,
  ) async {
    setState(() => _serviceBusy = true);
    try {
      await action();
      await _loadSnapshot(silent: true);
      _toast('$label succeeded.');
    } catch (e) {
      _toast(_formatHostError(e), isError: true);
    } finally {
      if (mounted) setState(() => _serviceBusy = false);
    }
  }

  Future<void> _copyText(String text) async {
    try {
      await widget.bridge.copyText(text);
      _toast('Copied to clipboard.');
    } catch (e) {
      _toast(_formatHostError(e), isError: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final colors = Theme.of(context).colorScheme;

    if (_loading) {
      return Scaffold(
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Image.asset(
                'assets/logos/nitroq_logo_inside.png',
                height: 54,
                fit: BoxFit.contain,
              ),
              const SizedBox(height: 18),
              const PrinterPulseLoader(size: 62),
              const SizedBox(height: 12),
              Text(
                'Starting NitroQ...',
                style: TextStyle(
                  color: colors.onSurfaceVariant,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      );
    }

    final snap = _snapshot;
    if (snap == null) {
      return Scaffold(
        body: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 460),
            child: Card(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.error_outline_rounded,
                        size: 44, color: AppColors.danger),
                    const SizedBox(height: 12),
                    const Text(
                      'Background Service Unavailable',
                      style:
                          TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      _loadError ?? 'Unable to reach the NitroQ Windows background service.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: colors.onSurfaceVariant),
                    ),
                    const SizedBox(height: 18),
                    FilledButton.icon(
                      onPressed: () => _loadSnapshot(initial: true),
                      icon: const Icon(Icons.refresh_rounded, size: 17),
                      label: const Text('Retry Connection'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final compactSidebar = constraints.maxWidth < 940;
        final sidebarWidth = compactSidebar ? 84.0 : 244.0;

        return Scaffold(
          body: Row(
            children: [
              // Left Navigation Sidebar
              Container(
                width: sidebarWidth,
                decoration: BoxDecoration(
                  color: isDark ? AppColors.darkNav : Colors.white,
                  border: Border(
                    right: BorderSide(color: AppColors.cardBorder(isDark)),
                  ),
                ),
                child: Column(
                  children: [
                    Padding(
                      padding: EdgeInsets.fromLTRB(
                        compactSidebar ? 12 : 18,
                        20,
                        compactSidebar ? 12 : 18,
                        14,
                      ),
                      child: compactSidebar
                          ? ClipRRect(
                              borderRadius: BorderRadius.circular(12),
                              child: Image.asset(
                                'assets/logos/nitroq_logo_starting.png',
                                height: 38,
                                fit: BoxFit.contain,
                              ),
                            )
                          : Row(
                              children: [
                                Expanded(
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 10, vertical: 7),
                                    decoration: BoxDecoration(
                                      color: isDark
                                          ? Colors.white.withValues(alpha: 0.94)
                                          : AppColors.lightInputFill,
                                      borderRadius: BorderRadius.circular(13),
                                    ),
                                    child: Image.asset(
                                      'assets/logos/nitroq_logo_inside.png',
                                      height: 28,
                                      fit: BoxFit.contain,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                    ),
                    if (!compactSidebar)
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 20),
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: Text(
                            'WINDOWS DESKTOP HOST',
                            style: TextStyle(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 1.0,
                              color: colors.onSurfaceVariant,
                            ),
                          ),
                        ),
                      ),
                    const SizedBox(height: 10),
                    Expanded(
                      child: ListView.builder(
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                        itemCount: _navItems.length,
                        itemBuilder: (context, idx) {
                          final item = _navItems[idx];
                          final active = _selectedIndex == idx;
                          return Padding(
                            padding: const EdgeInsets.only(bottom: 4),
                            child: Tooltip(
                              message: compactSidebar ? item.$2 : '',
                              child: InkWell(
                                borderRadius: BorderRadius.circular(14),
                                onTap: () =>
                                    setState(() => _selectedIndex = idx),
                                child: AnimatedContainer(
                                  duration: const Duration(milliseconds: 160),
                                  padding: EdgeInsets.symmetric(
                                    horizontal: compactSidebar ? 0 : 14,
                                    vertical: 11,
                                  ),
                                  decoration: BoxDecoration(
                                    color: active
                                        ? (isDark
                                            ? AppColors.darkNavIndicator
                                            : AppColors.lightNavIndicator)
                                        : Colors.transparent,
                                    borderRadius: BorderRadius.circular(14),
                                  ),
                                  child: Row(
                                    mainAxisAlignment: compactSidebar
                                        ? MainAxisAlignment.center
                                        : MainAxisAlignment.start,
                                    children: [
                                      Icon(
                                        item.$1,
                                        size: 20,
                                        color: active
                                            ? AppColors.brand
                                            : colors.onSurfaceVariant,
                                      ),
                                      if (!compactSidebar) ...[
                                        const SizedBox(width: 12),
                                        Expanded(
                                          child: Text(
                                            item.$2,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              fontSize: 13.5,
                                              fontWeight: active
                                                  ? FontWeight.w800
                                                  : FontWeight.w600,
                                              color: active
                                                  ? AppColors.brand
                                                  : colors.onSurface,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                    ),

                    // Bottom Agent Status Tile
                    Padding(
                      padding: const EdgeInsets.all(12),
                      child: Container(
                        padding: EdgeInsets.all(compactSidebar ? 8 : 12),
                        decoration: BoxDecoration(
                          color: colors.surfaceContainerHighest
                              .withValues(alpha: 0.42),
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(
                            color: AppColors.cardBorder(isDark),
                          ),
                        ),
                        child: compactSidebar
                            ? IconButton(
                                tooltip: snap.isServiceRunning
                                    ? 'Agent Running — Stop'
                                    : 'Agent Stopped — Start',
                                onPressed: _serviceBusy
                                    ? null
                                    : () => _runServiceAction(
                                          snap.isServiceRunning
                                              ? 'Stop service'
                                              : 'Start service',
                                          snap.isServiceRunning
                                              ? widget.bridge.stopService
                                              : widget.bridge.startService,
                                        ),
                                icon: Icon(
                                  snap.isServiceRunning
                                      ? Icons.check_circle_rounded
                                      : Icons.play_circle_fill_rounded,
                                  color: snap.isServiceRunning
                                      ? AppColors.success
                                      : AppColors.warning,
                                ),
                              )
                            : Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Container(
                                        width: 8,
                                        height: 8,
                                        decoration: BoxDecoration(
                                          shape: BoxShape.circle,
                                          color: snap.isServiceRunning
                                              ? AppColors.success
                                              : AppColors.danger,
                                        ),
                                      ),
                                      const SizedBox(width: 7),
                                      Expanded(
                                        child: Text(
                                          'Service: ${snap.serviceStatus}',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            fontSize: 12,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 8),
                                  SizedBox(
                                    width: double.infinity,
                                    child: OutlinedButton(
                                      onPressed: _serviceBusy
                                          ? null
                                          : () => _runServiceAction(
                                                snap.isServiceRunning
                                                    ? 'Stop service'
                                                    : 'Start service',
                                                snap.isServiceRunning
                                                    ? widget.bridge.stopService
                                                    : widget.bridge.startService,
                                              ),
                                      style: OutlinedButton.styleFrom(
                                        padding: const EdgeInsets.symmetric(
                                            vertical: 8),
                                        textStyle: const TextStyle(
                                          fontSize: 12,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                      child: Text(snap.isServiceRunning
                                          ? 'Stop Service'
                                          : 'Start Service'),
                                    ),
                                  ),
                                ],
                              ),
                      ),
                    ),
                  ],
                ),
              ),

              // Main Content Area
              Expanded(
                child: Column(
                  children: [
                    // Sleek Header Strip
                    Container(
                      height: 60,
                      padding: const EdgeInsets.symmetric(horizontal: 24),
                      decoration: BoxDecoration(
                        color: isDark ? AppColors.darkNav : Colors.white,
                        border: Border(
                          bottom: BorderSide(
                            color: AppColors.cardBorder(isDark),
                          ),
                        ),
                      ),
                      child: Row(
                        children: [
                          Text(
                            _navItems[_selectedIndex].$2,
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w800,
                              color: colors.onSurface,
                            ),
                          ),
                          const Spacer(),
                          HostStatusBadge(
                            label: 'This PC: ${snap.pairing.selectedIp}',
                            color: AppColors.brand,
                            icon: Icons.lan_rounded,
                          ),
                          const SizedBox(width: 8),
                          HostStatusBadge(
                            label: snap.isAgentResponding
                                ? 'Ready'
                                : snap.serviceStatus,
                            color: snap.isAgentResponding
                                ? AppColors.success
                                : AppColors.warning,
                          ),
                          const SizedBox(width: 8),
                          IconButton(
                            tooltip: snap.settings.darkMode
                                ? 'Switch to Light Mode'
                                : 'Switch to Dark Mode',
                            onPressed: () async {
                              try {
                                await widget.bridge.saveSettings(
                                  startWithWindows:
                                      snap.settings.startWithWindows,
                                  minimizeToTrayOnClose:
                                      snap.settings.minimizeToTrayOnClose,
                                  startMinimized: snap.settings.startMinimized,
                                  darkMode: !snap.settings.darkMode,
                                );
                                await _loadSnapshot(silent: true);
                              } catch (e) {
                                _toast(_formatHostError(e),
                                    isError: true);
                              }
                            },
                            icon: Icon(
                              snap.settings.darkMode
                                  ? Icons.light_mode_rounded
                                  : Icons.dark_mode_rounded,
                              size: 20,
                            ),
                          ),
                          IconButton(
                            tooltip: 'Refresh All',
                            onPressed:
                                _refreshing ? null : () => _loadSnapshot(),
                            icon: _refreshing
                                ? const SizedBox(
                                    width: 18,
                                    height: 18,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2.2,
                                    ),
                                  )
                                : const Icon(Icons.refresh_rounded, size: 20),
                          ),
                        ],
                      ),
                    ),

                    // Active View
                    Expanded(
                      child: IndexedStack(
                        index: _selectedIndex,
                        children: [
                          HostDashboardView(
                            snapshot: snap,
                            serviceBusy: _serviceBusy,
                            onNavigate: (i) =>
                                setState(() => _selectedIndex = i),
                            onStartService: () => _runServiceAction(
                                'Start Agent', widget.bridge.startService),
                            onStopService: () => _runServiceAction(
                                'Stop Agent', widget.bridge.stopService),
                            onRestartService: () => _runServiceAction(
                                'Restart Agent', widget.bridge.restartService),
                            onRotatePin: () async {
                              try {
                                await widget.bridge.rotatePairingCode(
                                    ip: _selectedIpOverride);
                                await _loadSnapshot(silent: true);
                                _toast('Generated new 8-digit pairing PIN.');
                              } catch (e) {
                                _toast(_formatHostError(e),
                                    isError: true);
                              }
                            },
                            onCopyText: _copyText,
                            onRefresh: () => _loadSnapshot(),
                          ),
                          HostPrintersView(
                            printers: snap.printers,
                            onRefresh: () => _loadSnapshot(),
                            onPrintTestPage: (name) async {
                              try {
                                final msg =
                                    await widget.bridge.printTestPage(name);
                                await _loadSnapshot(silent: true);
                                _toast(msg);
                              } catch (e) {
                                _toast(_formatHostError(e),
                                    isError: true);
                              }
                            },
                            onSetDefault: (name) async {
                              try {
                                await widget.bridge.setDefaultPrinter(name);
                                await _loadSnapshot(silent: true);
                                _toast('"$name" is now the default printer.');
                              } catch (e) {
                                _toast(_formatHostError(e),
                                    isError: true);
                              }
                            },
                            onOpenQueue: (name) async {
                              try {
                                await widget.bridge.openPrintQueue(name);
                              } catch (e) {
                                _toast(_formatHostError(e),
                                    isError: true);
                              }
                            },
                            onPrintPdfFile: (name) async {
                              try {
                                final picked =
                                    await widget.bridge.pickPrintFile();
                                if (picked == null) return;
                                final msg = await widget.bridge.printLocalFile(
                                  printerName: name,
                                  filePath: picked.path,
                                );
                                await _loadSnapshot(silent: true);
                                _toast(msg);
                              } catch (e) {
                                _toast(_formatHostError(e),
                                    isError: true);
                              }
                            },
                            onToggleShare: (printer, shared) async {
                              try {
                                await widget.bridge.togglePrinterShare(
                                  printerName: printer.name,
                                  shared: shared,
                                  shareName: printer.shareName,
                                );
                                await _loadSnapshot(silent: true);
                                _toast(
                                  shared
                                      ? '"${printer.name}" is now shared on the network.'
                                      : 'Stopped sharing "${printer.name}".',
                                );
                              } catch (e) {
                                _toast(_formatHostError(e),
                                    isError: true);
                              }
                            },
                          ),
                          HostSharesView(
                            shares: snap.sharedFolders,
                            onRefresh: () => _loadSnapshot(),
                            onPickFolder: widget.bridge.pickFolder,
                            onCreateShare: ({
                              required String name,
                              required String path,
                              required String description,
                              required String accessLevel,
                              required String grantee,
                            }) async {
                              try {
                                await widget.bridge.createShare(
                                  name: name,
                                  path: path,
                                  description: description,
                                  accessLevel: accessLevel,
                                  grantee: grantee,
                                );
                                await _loadSnapshot(silent: true);
                                _toast('Created SMB share "$name".');
                              } catch (e) {
                                _toast(_formatHostError(e),
                                    isError: true);
                              }
                            },
                            onRemoveShare: (name) async {
                              try {
                                await widget.bridge.removeShare(name);
                                await _loadSnapshot(silent: true);
                                _toast('Removed SMB share "$name".');
                              } catch (e) {
                                _toast(_formatHostError(e),
                                    isError: true);
                              }
                            },
                            onOpenFolder: (path) async {
                              try {
                                await widget.bridge.openFolder(path);
                              } catch (e) {
                                _toast(_formatHostError(e),
                                    isError: true);
                              }
                            },
                            onListFolderEntries: (root, sub) => widget.bridge
                                .listLocalFolderEntries(
                                    rootPath: root, subPath: sub),
                          ),
                          HostPairingView(
                            pairing: snap.pairing,
                            adapters: snap.adapters,
                            onSelectIp: (ip) {
                              _selectedIpOverride = ip;
                              _loadSnapshot();
                            },
                            onRotatePin: () async {
                              try {
                                await widget.bridge.rotatePairingCode(
                                    ip: _selectedIpOverride);
                                await _loadSnapshot(silent: true);
                                _toast('Generated new 8-digit pairing PIN.');
                              } catch (e) {
                                _toast(_formatHostError(e),
                                    isError: true);
                              }
                            },
                            onRevokeDevice: (id) async {
                              try {
                                await widget.bridge.revokeDevice(id);
                                await _loadSnapshot(silent: true);
                                _toast('Device pairing access revoked.');
                              } catch (e) {
                                _toast(_formatHostError(e),
                                    isError: true);
                              }
                            },
                            onCopyText: _copyText,
                            onOpenSecurity: () =>
                                setState(() => _selectedIndex = 7),
                          ),
                          HostJobsView(
                            jobs: snap.jobs,
                            onRefresh: () => _loadSnapshot(),
                            onPauseJob: (id) async {
                              try {
                                await widget.bridge.pauseJob(id);
                                await _loadSnapshot(silent: true);
                                _toast('Print job paused.');
                              } catch (e) {
                                _toast(_formatHostError(e),
                                    isError: true);
                              }
                            },
                            onResumeJob: (id) async {
                              try {
                                await widget.bridge.resumeJob(id);
                                await _loadSnapshot(silent: true);
                                _toast('Print job resumed.');
                              } catch (e) {
                                _toast(_formatHostError(e),
                                    isError: true);
                              }
                            },
                            onCancelJob: (id) async {
                              try {
                                await widget.bridge.cancelJob(id);
                                await _loadSnapshot(silent: true);
                                _toast('Print job cancelled.');
                              } catch (e) {
                                _toast(_formatHostError(e),
                                    isError: true);
                              }
                            },
                            onClearHistory: () async {
                              try {
                                await widget.bridge.clearJobs();
                                await _loadSnapshot(silent: true);
                                _toast('Print history cleared.');
                              } catch (e) {
                                _toast(_formatHostError(e),
                                    isError: true);
                              }
                            },
                          ),
                          HostNetworkView(
                            connectionInfo: snap.connectionInfo,
                            adapters: snap.adapters,
                            onRefresh: () => _loadSnapshot(),
                            onCopyText: _copyText,
                            onUseForQr: (ip) {
                              setState(() {
                                _selectedIpOverride = ip;
                                _selectedIndex = 3;
                              });
                              _loadSnapshot();
                              _toast('QR code updated for $ip');
                            },
                          ),
                          HostSettingsView(
                            settings: snap.settings,
                            serviceStatus: snap.serviceStatus,
                            onSaveSettings: ({
                              required bool startWithWindows,
                              required bool minimizeToTrayOnClose,
                              required bool startMinimized,
                              required bool darkMode,
                              String? updateManifestUrl,
                            }) async {
                              try {
                                await widget.bridge.saveSettings(
                                  startWithWindows: startWithWindows,
                                  minimizeToTrayOnClose: minimizeToTrayOnClose,
                                  startMinimized: startMinimized,
                                  darkMode: darkMode,
                                  updateManifestUrl: updateManifestUrl,
                                );
                                await _loadSnapshot(silent: true);
                                _toast('Host settings saved.');
                              } catch (e) {
                                _toast(_formatHostError(e),
                                    isError: true);
                              }
                            },
                            onRestartService: () => _runServiceAction(
                                'Restart Agent', widget.bridge.restartService),
                            onLoadLogs: widget.bridge.fetchLogs,
                            onCheckForUpdates: (url) =>
                                widget.bridge.checkForUpdates(manifestUrl: url),
                            onInstallUpdate: (url, sha256) async {
                              try {
                                await widget.bridge.downloadAndLaunchUpdate(
                                  installerUrl: url,
                                  sha256: sha256,
                                );
                                _toast(
                                  'Verified installer downloaded and launched.',
                                );
                              } catch (e) {
                                _toast(_formatHostError(e), isError: true);
                              }
                            },
                          ),
                          HostSecurityView(
                            snapshot: snap,
                            onToggleMasterSharing: (enabled) async {
                              try {
                                await widget.bridge
                                    .setFileSharingEnabled(enabled);
                                await _loadSnapshot(silent: true);
                                _toast(
                                  enabled
                                      ? 'Master file sharing enabled.'
                                      : 'Master file sharing disabled; sessions locked.',
                                );
                              } catch (e) {
                                _toast(_formatHostError(e), isError: true);
                              }
                            },
                            onSetDeviceLimit: (maxDevices) async {
                              try {
                                await widget.bridge
                                    .setFileDeviceLimit(maxDevices);
                                await _loadSnapshot(silent: true);
                                _toast(
                                  'Updated file-sharing device limit to ${maxDevices ?? "Unlimited"}.',
                                );
                              } catch (e) {
                                _toast(_formatHostError(e), isError: true);
                              }
                            },
                            onSetSessionTimeout: (minutes) async {
                              try {
                                await widget.bridge.setSessionTimeout(minutes);
                                await _loadSnapshot(silent: true);
                                _toast(
                                  'Mobile file inactivity lock set to $minutes minutes.',
                                );
                              } catch (e) {
                                _toast(_formatHostError(e), isError: true);
                              }
                            },
                            onGenerateSecureQr: ({
                              String? targetDeviceId,
                              required String permissionLevel,
                              int? accessDurationHours,
                            }) async {
                              try {
                                final issued =
                                    await widget.bridge.generateSecureFileQr(
                                  targetDeviceId: targetDeviceId,
                                  permissionLevel: permissionLevel,
                                  accessDurationHours: accessDurationHours,
                                  ip: _selectedIpOverride,
                                );
                                await _loadSnapshot(silent: true);
                                _toast(
                                  'Generated single-use 60s Secure File Access QR.',
                                );
                                return issued;
                              } catch (e) {
                                _toast(_formatHostError(e), isError: true);
                                return null;
                              }
                            },
                            onSetDevicePermission: (
                              deviceId,
                              level, {
                              allowedFolderIds,
                              fileAccessExpiresAtUtc,
                            }) async {
                              try {
                                await widget.bridge.setDevicePermission(
                                  deviceId: deviceId,
                                  permissionLevel: level,
                                  allowedFolderIds: allowedFolderIds,
                                  fileAccessExpiresAtUtc:
                                      fileAccessExpiresAtUtc,
                                );
                                await _loadSnapshot(silent: true);
                                _toast('Updated phone access settings.');
                              } catch (e) {
                                _toast(_formatHostError(e), isError: true);
                              }
                            },
                            onRevokeFileAccess: (deviceId) async {
                              try {
                                await widget.bridge.revokeFileAccess(deviceId);
                                await _loadSnapshot(silent: true);
                                _toast(
                                  'File access revoked. Normal printer pairing preserved.',
                                );
                              } catch (e) {
                                _toast(_formatHostError(e), isError: true);
                              }
                            },
                            onSetDeviceBlocked: (deviceId, blocked) async {
                              try {
                                await widget.bridge
                                    .setDeviceBlocked(deviceId, blocked);
                                await _loadSnapshot(silent: true);
                                _toast(
                                  blocked
                                      ? 'Device blocked.'
                                      : 'Device unblocked.',
                                );
                              } catch (e) {
                                _toast(_formatHostError(e), isError: true);
                              }
                            },
                            onRevokeFullDevice: (deviceId) async {
                              try {
                                await widget.bridge.revokeDevice(deviceId);
                                await _loadSnapshot(silent: true);
                                _toast('Full device pairing removed.');
                              } catch (e) {
                                _toast(_formatHostError(e), isError: true);
                              }
                            },
                            onPickFolder: widget.bridge.pickFolder,
                            onSaveAuthorizedFolder: ({
                              String? id,
                              required String name,
                              required String path,
                              required String accessMode,
                              List<String> allowedDeviceIds = const [],
                            }) async {
                              try {
                                await widget.bridge.saveAuthorizedFolder(
                                  id: id,
                                  name: name,
                                  path: path,
                                  accessMode: accessMode,
                                  allowedDeviceIds: allowedDeviceIds,
                                );
                                await _loadSnapshot(silent: true);
                                _toast('Saved authorized folder "$name".');
                              } catch (e) {
                                _toast(_formatHostError(e), isError: true);
                              }
                            },
                            onRemoveAuthorizedFolder: (folderId) async {
                              try {
                                await widget.bridge
                                    .removeAuthorizedFolder(folderId);
                                await _loadSnapshot(silent: true);
                                _toast('Removed authorized folder.');
                              } catch (e) {
                                _toast(_formatHostError(e), isError: true);
                              }
                            },
                            onClearAudit: () async {
                              try {
                                await widget.bridge.clearSecurityAudit();
                                await _loadSnapshot(silent: true);
                                _toast('Security audit logs cleared.');
                              } catch (e) {
                                _toast(_formatHostError(e), isError: true);
                              }
                            },
                            onCopyText: _copyText,
                            onRefresh: () => _loadSnapshot(),
                            onListFolderEntries: (root, sub) => widget.bridge
                                .listLocalFolderEntries(
                                    rootPath: root, subPath: sub),
                            onOpenExplorer: (path) async {
                              try {
                                await widget.bridge.openFolder(path);
                              } catch (e) {
                                _toast(_formatHostError(e), isError: true);
                              }
                            },
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
