import 'dart:async';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import '../services/app_update_service.dart';
import '../utils/user_friendly_error.dart';
import '../widgets/app_loaders.dart';
import '../widgets/app_update_dialog.dart';
import 'bridge/host_bridge.dart';
import 'models/host_models.dart';
import 'theme/nitro_neumorphic.dart';
import 'views/dashboard_view.dart';
import 'views/jobs_view.dart';
import 'views/network_view.dart';
import 'views/pairing_view.dart';
import 'views/printers_view.dart';
import 'views/security_view.dart';
import 'views/settings_view.dart';
import 'views/shares_view.dart';
import 'widgets/host_connect_printer_dialog.dart';
import 'widgets/host_print_dialog.dart';
import 'widgets/nitro_3d_icons.dart';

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
          title: 'NitroQ — Desktop Print Host',
          themeMode: isDark ? ThemeMode.dark : ThemeMode.light,
          theme: NitroNeuTheme.light(),
          darkTheme: NitroNeuTheme.dark(),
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
  bool _printDialogOpen = false;
  bool _dragHovering = false;
  final AppUpdateService _updateService = AppUpdateService();
  Timer? _pollTimer;
  Timer? _updateCheckTimer;
  StreamSubscription<bool>? _dragSub;
  StreamSubscription<({String fileName, int sizeBytes, Uint8List bytes})>?
      _dropSub;
  StreamSubscription<String>? _dropErrSub;

  static const _navItems = [
    (NitroIconKind.dashboard, 'Dashboard'),
    (NitroIconKind.printers, 'Printers'),
    (NitroIconKind.sharedFolders, 'Shared Folders'),
    (NitroIconKind.connectPhone, 'Connect Phone'),
    (NitroIconKind.printQueueSheet, 'Print Queue'),
    (NitroIconKind.wifi, 'Wi-Fi & Security'),
    (NitroIconKind.settingsSlate, 'Settings'),
    (NitroIconKind.security, 'Security & Access'),
  ];

  @override
  void initState() {
    super.initState();
    _loadSnapshot(initial: true);
    _pollTimer = Timer.periodic(
      const Duration(seconds: 5),
      (_) => _loadSnapshot(silent: true),
    );
    _dragSub = widget.bridge.combinedDragActiveStream.listen((active) {
      if (!mounted || _printDialogOpen) return;
      if (_dragHovering != active) {
        setState(() => _dragHovering = active);
      }
    });
    _dropSub = widget.bridge.droppedFileStream.listen((drop) {
      if (!mounted) return;
      setState(() => _dragHovering = false);
      if (!_printDialogOpen) {
        _openPrintDialog(
          fileName: drop.fileName,
          bytes: drop.bytes,
          sizeBytes: drop.sizeBytes,
        );
      }
    });
    _dropErrSub = widget.bridge.dropErrorStream.listen((msg) {
      if (!mounted || _printDialogOpen) return;
      setState(() => _dragHovering = false);
      _toast(msg, isError: true);
    });
    if (widget.bridge.isAttached) {
      _updateCheckTimer = Timer(
        const Duration(milliseconds: 1100),
        () => unawaited(_checkDesktopUpdatesAndWhatsNew()),
      );
    }
  }

  Future<void> _checkDesktopUpdatesAndWhatsNew() async {
    if (!widget.bridge.isAttached || !mounted) return;

    final whatsNew = await _updateService.getPendingWhatsNew(isDesktop: true);
    if (whatsNew != null && mounted) {
      await showWhatsNewDialog(context, payload: whatsNew, isDesktop: true);
      await _updateService.markWhatsNewSeen();
      return;
    }

    final remote = await _updateService.checkForUpdate();
    if (remote != null && mounted) {
      await showUpdateAvailableDialog(
        context,
        release: remote,
        isDesktop: true,
        onLater: () => unawaited(_updateService.dismissRemoteVersion(remote)),
        onDownloadRequested: (_) => _toast(
          'Installer link copied. Open it in your browser to update NitroQ Host to v${remote.version}.',
        ),
      );
    }
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    _updateCheckTimer?.cancel();
    _dragSub?.cancel();
    _dropSub?.cancel();
    _dropErrSub?.cancel();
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

  Future<void> _openPrintDialog({
    String? printerName,
    String? filePath,
    String? fileName,
    Uint8List? bytes,
    int sizeBytes = 0,
  }) async {
    final snap = _snapshot;
    if (snap == null) return;
    _printDialogOpen = true;
    try {
      final res = await showHostPrintSetupDialog(
        context,
        bridge: widget.bridge,
        printers: snap.printers,
        initialPrinterName: printerName,
        initialFilePath: filePath,
        initialFileName: fileName,
        initialBytes: bytes,
        initialSizeBytes: sizeBytes,
      );
      if (res == null || !mounted) return;
      await _loadSnapshot(silent: true);
      _toast(res.message);
    } finally {
      _printDialogOpen = false;
      _dragHovering = false;
    }
  }

  String _formatHostError(Object error) {
    if (error is HostBridgeException) return error.message;
    return UserFriendlyMessage.formatError(error.toString());
  }

  void _toast(String message, {bool isError = false}) {
    if (!mounted) return;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final accent = isError ? NitroNeuColors.danger : NitroNeuColors.success;
    final screenW = MediaQuery.sizeOf(context).width;
    final toastWidth = (screenW - 48).clamp(260.0, 520.0);

    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          behavior: SnackBarBehavior.floating,
          backgroundColor: Colors.transparent,
          elevation: 0,
          width: toastWidth,
          padding: EdgeInsets.zero,
          duration: Duration(seconds: isError ? 4 : 3),
          content: NitroNeuCard(
            borderRadius: 999,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            child: Row(
              children: [
                Container(
                  width: 32,
                  height: 32,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: accent.withValues(alpha: isDark ? 0.22 : 0.14),
                  ),
                  child: Center(
                    child: NitroAnimatedIcon(
                      kind: isError
                          ? NitroIconKind.stop
                          : NitroIconKind.security,
                      size: 19,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    message,
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: NitroNeuColors.textPrimary(isDark),
                      fontWeight: FontWeight.w700,
                      fontSize: 13,
                      height: 1.3,
                    ),
                  ),
                ),
              ],
            ),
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
              ClipRRect(
                borderRadius: BorderRadius.circular(22),
                child: Image.asset(
                  'assets/logos/nitroq_logo_starting.png',
                  width: 92,
                  height: 92,
                  fit: BoxFit.contain,
                  errorBuilder: (_, __, ___) => const SizedBox.shrink(),
                ),
              ),
              const SizedBox(height: 14),
              Container(
                padding: isDark
                    ? const EdgeInsets.symmetric(horizontal: 12, vertical: 6)
                    : EdgeInsets.zero,
                decoration: isDark
                    ? BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.94),
                        borderRadius: BorderRadius.circular(12),
                      )
                    : null,
                child: Image.asset(
                  'assets/logos/nitroq_logo_inside.png',
                  height: 28,
                  fit: BoxFit.contain,
                  semanticLabel: 'NitroQ',
                ),
              ),
              const SizedBox(height: 18),
              const PrinterPulseLoader(size: 56),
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
                    Container(
                      padding: isDark
                          ? const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 4,
                            )
                          : EdgeInsets.zero,
                      decoration: isDark
                          ? BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.94),
                              borderRadius: BorderRadius.circular(10),
                            )
                          : null,
                      child: Image.asset(
                        'assets/logos/nitroq_logo_inside.png',
                        height: 26,
                        fit: BoxFit.contain,
                      ),
                    ),
                    const SizedBox(height: 16),
                    const NitroAnimatedIcon(
                      kind: NitroIconKind.stop,
                      size: 44,
                    ),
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
                    NitroNeuPillButton(
                      onPressed: () => _loadSnapshot(initial: true),
                      leading: const NitroAnimatedIcon(
                        kind: NitroIconKind.refresh,
                        size: 17,
                      ),
                      label: 'Retry Connection',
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
        final compactHeight = constraints.maxHeight < 680;
        final activeJobs = snap.jobs.where((j) => j.isActive).length;
        final anyPrinterReady = snap.printers.any((p) => p.isOnline);

        return Scaffold(
          body: Stack(
            children: [
              DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: isDark
                        ? const [NitroNeuColors.darkBg, NitroNeuColors.darkBgBottom]
                        : const [
                            NitroNeuColors.lightBg,
                            NitroNeuColors.lightBgBottom,
                          ],
                  ),
                ),
                child: Row(
              children: [
                // Floating Vertical Neumorphic Sidebar (~86px reference silhouette)
                Padding(
                  padding: EdgeInsets.fromLTRB(
                    20,
                    compactHeight ? 12 : 22,
                    0,
                    compactHeight ? 12 : 22,
                  ),
                  child: SizedBox(
                    width: 86,
                    child: NitroNeuCard(
                      borderRadius: 32,
                      padding: EdgeInsets.symmetric(
                        vertical: compactHeight ? 12 : 20,
                      ),
                      child: LayoutBuilder(
                        builder: (context, sidebarBox) {
                          return SingleChildScrollView(
                            child: ConstrainedBox(
                              constraints: BoxConstraints(
                                minHeight: sidebarBox.maxHeight,
                              ),
                              child: Column(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceEvenly,
                                children: List.generate(_navItems.length, (idx) {
                                  final item = _navItems[idx];
                                  final active = _selectedIndex == idx;
                                  final busy = (item.$1 ==
                                              NitroIconKind.printQueueSheet ||
                                          item.$1 == NitroIconKind.printers) &&
                                      activeJobs > 0;
                                  final online = item.$1 == NitroIconKind.wifi
                                      ? snap.isAgentResponding
                                      : (item.$1 == NitroIconKind.printers
                                          ? anyPrinterReady
                                          : true);
                                  return Padding(
                                    padding: EdgeInsets.symmetric(
                                      vertical: compactHeight ? 3 : 4,
                                    ),
                                    child: _NeuSidebarNavItem(
                                      kind: item.$1,
                                      label: item.$2,
                                      active: active,
                                      busy: busy,
                                      online: online,
                                      isDark: isDark,
                                      onTap: () =>
                                          setState(() => _selectedIndex = idx),
                                    ),
                                  );
                                }),
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                  ),
                ),

                // Main Content Area
                Expanded(
                  child: Column(
                    children: [
                      // Exact Header Bar: NitroQ Pill | Title ... Refresh, Theme, Settings
                      Padding(
                        padding: const EdgeInsets.fromLTRB(26, 20, 28, 8),
                        child: Row(
                          children: [
                            _NeuBrandPill(
                              isDark: isDark,
                              onTap: () => setState(() => _selectedIndex = 0),
                            ),
                            Padding(
                              padding:
                                  const EdgeInsets.symmetric(horizontal: 16),
                              child: Container(
                                width: 1.5,
                                height: 22,
                                decoration: BoxDecoration(
                                  color: NitroNeuColors.textSecondary(isDark)
                                      .withValues(alpha: 0.25),
                                  borderRadius: BorderRadius.circular(1),
                                ),
                              ),
                            ),
                            Expanded(
                              child: Text(
                                _navItems[_selectedIndex].$2,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 21,
                                  fontWeight: FontWeight.w600,
                                  letterSpacing: -0.4,
                                  color: NitroNeuColors.textPrimary(isDark),
                                ),
                              ),
                            ),
                            if (_selectedIndex != 0) ...[
                              NitroPrimaryGradientButton(
                                onPressed: () => _openPrintDialog(),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 18,
                                  vertical: 10,
                                ),
                                icon: NitroAnimatedIcon(
                                  kind: NitroIconKind.printDocumentWhite,
                                  size: 17,
                                  isDark: isDark,
                                ),
                                label: 'Print document',
                              ),
                              const SizedBox(width: 12),
                            ],
                            NitroNeuCircleButton(
                              tooltip: 'Refresh All',
                              onPressed:
                                  _refreshing ? null : () => _loadSnapshot(),
                              child: NitroAnimatedIcon(
                                kind: NitroIconKind.refresh,
                                size: 21,
                                busy: _refreshing,
                                isDark: isDark,
                              ),
                            ),
                            const SizedBox(width: 12),
                            NitroNeuCircleButton(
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
                                  _toast(_formatHostError(e), isError: true);
                                }
                              },
                              child: NitroAnimatedIcon(
                                kind: NitroIconKind.themeToggle,
                                size: 22,
                                isDark: snap.settings.darkMode,
                              ),
                            ),
                            const SizedBox(width: 12),
                            NitroNeuCircleButton(
                              tooltip: 'Settings',
                              isActive: _selectedIndex == 6,
                              onPressed: () =>
                                  setState(() => _selectedIndex = 6),
                              child: NitroAnimatedIcon(
                                kind: NitroIconKind.settingsPurple,
                                size: 21,
                                active: _selectedIndex == 6,
                                isDark: isDark,
                              ),
                            ),
                          ],
                        ),
                      ),

                      // Active View with gentle fade + 8px vertical slide
                      Expanded(
                        child: NitroAnimatedPageSwitch(
                          index: _selectedIndex,
                          children: [
                          HostDashboardView(
                            snapshot: snap,
                            serviceBusy: _serviceBusy,
                            onNavigate: (i) =>
                                setState(() => _selectedIndex = i),
                            onPrintDocument: () => _openPrintDialog(),
                            onStartService: () => _runServiceAction(
                                'Start service', widget.bridge.startService),
                            onStopService: () => _runServiceAction(
                                'Stop service', widget.bridge.stopService),
                            onRestartService: () => _runServiceAction(
                                'Restart service', widget.bridge.restartService),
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
                            peerHosts: snap.peerHosts,
                            onRefresh: () => _loadSnapshot(),
                            onSyncPeerHosts: () async {
                              try {
                                await widget.bridge.syncPeerHosts();
                                await _loadSnapshot(silent: true);
                                _toast('Synced printers from connected Server PCs.');
                              } catch (e) {
                                _toast(_formatHostError(e), isError: true);
                              }
                            },
                            onDisconnectPeerHost: (hostId) async {
                              try {
                                await widget.bridge.disconnectPeerHost(hostId);
                                await _loadSnapshot(silent: true);
                                _toast('Disconnected Server PC.');
                              } catch (e) {
                                _toast(_formatHostError(e), isError: true);
                              }
                            },
                            onConnectPrinter: () async {
                              final msg = await showHostConnectPrinterDialog(
                                context,
                                bridge: widget.bridge,
                              );
                              if (msg == null || !mounted) return;
                              await _loadSnapshot(silent: true);
                              _toast(msg);
                            },
                            onPrintTestPage: (name) async {
                              try {
                                final matched = snap.printers
                                    .where((p) => p.name == name)
                                    .firstOrNull;
                                final msg = await widget.bridge.printTestPage(
                                  name,
                                  remoteHostId: matched?.remoteHostId,
                                );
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
                            onPrintPdfFile: (name) =>
                                _openPrintDialog(printerName: name),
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
                            onRemovePrinter: (name) async {
                              try {
                                await widget.bridge.removePrinter(name);
                                await _loadSnapshot(silent: true);
                                _toast('Removed "$name".');
                              } catch (e) {
                                _toast(_formatHostError(e), isError: true);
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
                                _toast('Shared folder "$name" created.');
                              } catch (e) {
                                _toast(_formatHostError(e),
                                    isError: true);
                              }
                            },
                            onRemoveShare: (name) async {
                              try {
                                await widget.bridge.removeShare(name);
                                await _loadSnapshot(silent: true);
                                _toast('Removed shared folder "$name".');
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
                            onPrintFile: ({
                              required String fullPath,
                              required String fileName,
                              required int sizeBytes,
                            }) =>
                                _openPrintDialog(
                              filePath: fullPath,
                              fileName: fileName,
                              sizeBytes: sizeBytes,
                            ),
                            onManageMobileAccess: () =>
                                setState(() => _selectedIndex = 7),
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
                            onPrintFile: ({
                              required String fullPath,
                              required String fileName,
                              required int sizeBytes,
                            }) =>
                                _openPrintDialog(
                              filePath: fullPath,
                              fileName: fileName,
                              sizeBytes: sizeBytes,
                            ),
                            onOpenExplorer: (path) async {
                              try {
                                await widget.bridge.openFolder(path);
                              } catch (e) {
                                _toast(_formatHostError(e), isError: true);
                              }
                            },
                            onRemoveWindowsShare: (shareName) async {
                              try {
                                await widget.bridge.removeShare(shareName);
                                await _loadSnapshot(silent: true);
                                _toast(
                                  'Stopped Windows network sharing for "$shareName".',
                                );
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
              ),
              if (_dragHovering && !_printDialogOpen)
                Positioned.fill(
                  child: IgnorePointer(
                    child: Container(
                      color: NitroNeuColors.primaryPurple.withValues(
                        alpha: isDark ? 0.18 : 0.10,
                      ),
                      alignment: Alignment.center,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 28,
                          vertical: 20,
                        ),
                        decoration: BoxDecoration(
                          color: NitroNeuColors.surface(isDark),
                          borderRadius: BorderRadius.circular(22),
                          border: Border.all(
                            color: NitroNeuColors.primaryPurple,
                            width: 1.8,
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withValues(alpha: 0.16),
                              blurRadius: 20,
                              offset: const Offset(0, 8),
                            ),
                          ],
                        ),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.file_upload_outlined,
                              size: 42,
                              color: NitroNeuColors.primaryPurple,
                            ),
                            const SizedBox(height: 10),
                            Text(
                              'Drop file to print',
                              style: TextStyle(
                                fontSize: 17,
                                fontWeight: FontWeight.w800,
                                color: NitroNeuColors.textPrimary(isDark),
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              'PDF, Photos, Word, Excel & Text',
                              style: TextStyle(
                                fontSize: 12.5,
                                color: NitroNeuColors.textSecondary(isDark),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

class _NeuBrandPill extends StatefulWidget {
  const _NeuBrandPill({required this.isDark, required this.onTap});

  final bool isDark;
  final VoidCallback onTap;

  @override
  State<_NeuBrandPill> createState() => _NeuBrandPillState();
}

class _NeuBrandPillState extends State<_NeuBrandPill> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 7),
          decoration: BoxDecoration(
            color: widget.isDark
                ? Colors.white.withValues(alpha: 0.95)
                : NitroNeuColors.surface(false),
            gradient: widget.isDark
                ? null
                : const LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [Color(0xFFF6F7FE), Color(0xFFEEF0FA)],
                  ),
            borderRadius: BorderRadius.circular(999),
            border: Border.all(
              color: NitroNeuColors.edgeHighlight(widget.isDark),
              width: 0.9,
            ),
            boxShadow:
                NitroNeuColors.buttonShadows(widget.isDark, hovered: _hovered),
          ),
          child: Image.asset(
            'assets/logos/nitroq_logo_inside.png',
            height: 32,
            fit: BoxFit.contain,
            filterQuality: FilterQuality.high,
            semanticLabel: 'NitroQ',
            errorBuilder: (_, __, ___) => Text(
              'NitroQ',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w800,
                fontStyle: FontStyle.italic,
                letterSpacing: -0.4,
                color: NitroNeuColors.textPrimary(false),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _NeuSidebarNavItem extends StatefulWidget {
  const _NeuSidebarNavItem({
    required this.kind,
    required this.label,
    required this.active,
    required this.busy,
    required this.online,
    required this.isDark,
    required this.onTap,
  });

  final NitroIconKind kind;
  final String label;
  final bool active;
  final bool busy;
  final bool online;
  final bool isDark;
  final VoidCallback onTap;

  @override
  State<_NeuSidebarNavItem> createState() => _NeuSidebarNavItemState();
}

class _NeuSidebarNavItemState extends State<_NeuSidebarNavItem> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: widget.label,
      waitDuration: const Duration(milliseconds: 220),
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onTap,
          child: SizedBox(
            width: 56,
            height: 50,
            child: Center(
              child: NitroAnimatedIcon(
                kind: widget.kind,
                size: 36,
                hovered: _hovered,
                active: widget.active,
                busy: widget.busy,
                online: widget.online,
                isDark: widget.isDark,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
