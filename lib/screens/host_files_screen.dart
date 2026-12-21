import 'dart:async';
import 'dart:typed_data';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import '../models/print_host.dart';
import '../services/app_controller.dart';
import '../services/document_service.dart';
import '../services/windows_connector_service.dart';
import '../theme/app_theme.dart';
import '../utils/host_pairing_helper.dart';
import '../utils/user_friendly_error.dart';
import '../widgets/app_action_menu.dart';
import '../widgets/app_glass_popup.dart';
import '../widgets/app_loaders.dart';
import '../widgets/app_transitions.dart';
import '../widgets/app_ui_kit.dart';

class HostFilesScreen extends StatefulWidget {
  const HostFilesScreen({
    super.key,
    required this.controller,
    this.initialHost,
    this.connector = const WindowsConnectorService(),
    this.onPrintDocument,
  });

  final AppController controller;
  final PrintHost? initialHost;
  final WindowsConnectorService connector;
  final Future<void> Function(SelectedDocument document)? onPrintDocument;

  @override
  State<HostFilesScreen> createState() => _HostFilesScreenState();
}

class _HostFilesScreenState extends State<HostFilesScreen> {
  PrintHost? _selectedHost;
  List<AgentShareFolder> _shares = const [];
  String? _activeShare;
  bool _activeShareCanWrite = false;
  String _currentPath = '';
  List<AgentFileItem> _entries = const [];
  String _query = '';
  bool _loading = false;
  bool _busyAction = false;
  String? _error;

  bool _sessionUnlocked = false;
  bool _securityInitialized = false;
  bool _hasFilePin = false;
  bool _biometricsAvailable = false;
  String? _sessionToken;
  String? _deviceId;
  String? _pinError;
  final TextEditingController _pinCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_onControllerChanged);
    final hosts = _pairedHosts;
    if (widget.initialHost != null) {
      _selectedHost =
          widget.controller.getHost(widget.initialHost!.id) ?? widget.initialHost;
    } else if (hosts.isNotEmpty) {
      _selectedHost = hosts.first;
    }
    _initSecurityAndLoad();
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onControllerChanged);
    _pinCtrl.dispose();
    super.dispose();
  }

  void _onControllerChanged() {
    if (!mounted) return;
    final current = _selectedHost;
    if (current != null) {
      final refreshed = widget.controller.getHost(current.id);
      if (refreshed != null) {
        final lostAccess = current.hasFileAccess && !refreshed.hasFileAccess;
        setState(() {
          _selectedHost = refreshed;
          if (!refreshed.hasFileAccess) {
            _sessionUnlocked = false;
            _shares = const [];
            _activeShare = null;
            _entries = const [];
          }
        });
        if (lostAccess) {
          unawaited(widget.controller.fileSecurity.lockHost(refreshed.id));
        }
      }
    }
  }

  List<PrintHost> get _pairedHosts =>
      widget.controller.hosts.where((h) => h.authToken.isNotEmpty).toList();

  Future<void> _initSecurityAndLoad() async {
    try {
      final devId = await widget.controller.storage.getOrCreateInstallationId();
      final hasPin = await widget.controller.fileSecurity.hasFilePin();
      final bioAvail =
          await widget.controller.fileSecurity.isBiometricsAvailable();
      if (!mounted) return;
      setState(() {
        _deviceId = devId;
        _hasFilePin = hasPin;
        _biometricsAvailable = bioAvail;
        _securityInitialized = true;
      });
      await _evaluateHostSecurityAndLoad();
    } catch (_) {
      if (mounted) setState(() => _securityInitialized = true);
    }
  }

  Future<void> _evaluateHostSecurityAndLoad() async {
    final host = _selectedHost;
    if (host == null) return;

    if (!host.hasFileAccess) {
      await widget.controller.fileSecurity.lockHost(host.id);
      if (!mounted) return;
      setState(() {
        _sessionUnlocked = false;
        _sessionToken = null;
        _shares = const [];
        _activeShare = null;
        _entries = const [];
        _error = null;
      });
      return;
    }

    final unlocked =
        await widget.controller.fileSecurity.isHostFileSessionUnlocked(host);
    final tok =
        unlocked ? await widget.controller.storage.getFileSessionToken(host.id) : null;
    if (!mounted) return;
    setState(() {
      _sessionUnlocked = unlocked && tok != null && tok.isNotEmpty;
      _sessionToken = tok;
      _pinError = null;
    });

    if (_sessionUnlocked) {
      await _loadShares();
    }
  }

  void _toast(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(content: Text(message), behavior: SnackBarBehavior.floating),
      );
  }

  Future<void> _handleFileError(Object error) async {
    if (error is FileAccessSecurityException && _selectedHost != null) {
      final host = _selectedHost!;
      await widget.controller.fileSecurity.lockHost(host.id);
      if (error.code == 'FILE_ACCESS_REQUIRED' ||
          error.code == 'FILE_SHARING_DISABLED' ||
          error.code == 'DEVICE_BLOCKED') {
        await widget.controller.downgradeHostToPrintOnly(
          host.id,
          blocked: error.code == 'DEVICE_BLOCKED',
        );
      }
      if (!mounted) return;
      setState(() {
        _selectedHost = widget.controller.getHost(host.id) ?? host;
        _sessionUnlocked = false;
        _sessionToken = null;
        _shares = const [];
        _activeShare = null;
        _entries = const [];
        _loading = false;
        _error = null;
        _pinError = error.message;
      });
      _toast(error.message);
      return;
    }

    if (!mounted) return;
    setState(() {
      _error = UserFriendlyMessage.formatError(error.toString());
      _loading = false;
    });
  }

  Future<void> _loadShares() async {
    final host = _selectedHost;
    if (host == null || !host.hasFileAccess || !_sessionUnlocked) return;
    setState(() {
      _loading = true;
      _error = null;
      _activeShare = null;
      _activeShareCanWrite = false;
      _currentPath = '';
      _entries = const [];
    });
    try {
      final shares = await widget.connector.fetchSharedFolders(
        host,
        sessionToken: _sessionToken,
        deviceId: _deviceId ?? host.deviceId,
      );
      widget.controller.fileSecurity.recordActivity(host.id);
      if (!mounted) return;
      setState(() {
        _shares = shares;
        _loading = false;
      });
    } catch (e) {
      await _handleFileError(e);
    }
  }

  Future<void> _openDirectory(AgentShareFolder share, [String path = '']) async {
    final host = _selectedHost;
    if (host == null || !host.hasFileAccess || !_sessionUnlocked) return;
    setState(() {
      _loading = true;
      _error = null;
      _activeShare = share.name;
      _activeShareCanWrite = host.canWriteFiles && share.canWrite;
      _currentPath = path;
    });
    try {
      final items = await widget.connector.listSharedFiles(
        host,
        share: share.name,
        path: path,
        sessionToken: _sessionToken,
        deviceId: _deviceId ?? host.deviceId,
      );
      widget.controller.fileSecurity.recordActivity(host.id);
      if (!mounted) return;
      setState(() {
        _entries = items;
        _loading = false;
      });
    } catch (e) {
      await _handleFileError(e);
    }
  }

  Future<void> _openDirectoryByName(String shareName, [String path = '']) async {
    final match = _shares.firstWhere(
      (s) => s.name == shareName,
      orElse: () => AgentShareFolder(
        name: shareName,
        description: '',
        path: '',
        canWrite: _activeShareCanWrite,
      ),
    );
    await _openDirectory(match, path);
  }

  void _navigateUp() {
    if (_activeShare == null) return;
    if (_currentPath.isEmpty) {
      _loadShares();
      return;
    }
    final parts = _currentPath.split('/')..removeWhere((e) => e.isEmpty);
    if (parts.length <= 1) {
      _openDirectoryByName(_activeShare!, '');
    } else {
      parts.removeLast();
      _openDirectoryByName(_activeShare!, parts.join('/'));
    }
  }

  Future<void> _unlockWithPin() async {
    final host = _selectedHost;
    if (host == null || !host.hasFileAccess) return;

    if (!_hasFilePin) {
      final created = await HostPairingHelper.promptSetFilePin(
        context,
        widget.controller,
        host: host,
      );
      if (!created || !mounted) return;
      setState(() => _hasFilePin = true);
      final bioKey =
          await widget.controller.fileSecurity.getBiometricUnlockKey();
      await _finishAgentSessionUnlock(host, biometricKey: bioKey);
      return;
    }

    final enteredPin = _pinCtrl.text.trim();
    final check = await widget.controller.fileSecurity.verifyFilePin(enteredPin);
    if (!check.success) {
      if (!mounted) return;
      setState(() => _pinError = check.message ?? 'Incorrect File PIN.');
      return;
    }
    _pinCtrl.clear();
    await _finishAgentSessionUnlock(host, filePin: enteredPin);
  }

  Future<void> _unlockWithBiometrics() async {
    final host = _selectedHost;
    if (host == null || !host.hasFileAccess) return;
    final ok = await widget.controller.fileSecurity.authenticateWithBiometrics(
      title: 'Unlock ${host.name} Files',
      subtitle: 'Authenticate to browse authorized NitroQ folders',
    );
    if (!ok) {
      if (mounted) {
        setState(() => _pinError = 'Biometric check failed. Enter File PIN.');
      }
      return;
    }
    final bioKey = await widget.controller.fileSecurity.getBiometricUnlockKey();
    await _finishAgentSessionUnlock(host, biometricKey: bioKey);
  }

  Future<void> _finishAgentSessionUnlock(
    PrintHost host, {
    String? filePin,
    String? biometricKey,
  }) async {
    setState(() {
      _busyAction = true;
      _pinError = null;
    });
    try {
      final unlock = await widget.connector.unlockFileSession(
        host,
        deviceId: _deviceId ?? host.deviceId,
        filePin: filePin,
        biometricKey: biometricKey,
      );
      if (unlock.fileSessionToken == null || unlock.fileSessionToken!.isEmpty) {
        throw Exception('Windows host did not issue a valid file session token.');
      }
      await widget.controller.fileSecurity
          .markUnlocked(host.id, unlock.fileSessionToken!);
      await widget.controller.saveHost(
        host.copyWith(
          permissionLevel: unlock.permissionLevel,
          fileSharingEnabled: unlock.fileSharingEnabled,
          fileAccessExpiresAt: unlock.fileAccessExpiresAtUtc,
          clearFileAccessExpiresAt: unlock.fileAccessExpiresAtUtc == null,
          sessionTimeoutMinutes: unlock.sessionTimeoutMinutes,
        ),
      );
      if (!mounted) return;
      setState(() {
        _selectedHost = widget.controller.getHost(host.id) ?? host;
        _sessionUnlocked = true;
        _sessionToken = unlock.fileSessionToken;
      });
      await _loadShares();
    } catch (e) {
      await _handleFileError(e);
    } finally {
      if (mounted) setState(() => _busyAction = false);
    }
  }

  Future<void> _lockNow() async {
    final host = _selectedHost;
    if (host == null) return;
    await widget.connector.lockFileSession(
      host,
      deviceId: _deviceId ?? host.deviceId,
    );
    await widget.controller.fileSecurity.lockHost(host.id);
    if (!mounted) return;
    setState(() {
      _sessionUnlocked = false;
      _sessionToken = null;
      _shares = const [];
      _activeShare = null;
      _entries = const [];
    });
    _toast('PC file access locked.');
  }

  Future<void> _scanSecureFileQr() async {
    final updated = await HostPairingHelper.scanAndPairWithCamera(
      context,
      controller: widget.controller,
      connector: widget.connector,
    );
    if (updated == null || !mounted) return;
    final hasPin = await widget.controller.fileSecurity.hasFilePin();
    setState(() {
      _selectedHost = updated;
      _hasFilePin = hasPin;
    });
    await _evaluateHostSecurityAndLoad();
  }

  Future<void> _uploadFile() async {
    final host = _selectedHost;
    final share = _activeShare;
    if (host == null || share == null || !_activeShareCanWrite) return;

    final picked = await FilePicker.platform.pickFiles(withData: true);
    if (picked == null || picked.files.isEmpty) return;
    final file = picked.files.single;
    final bytes = file.bytes;
    if (bytes == null) {
      _toast('Could not read file bytes from device storage.');
      return;
    }

    setState(() => _busyAction = true);
    try {
      final uploaded = await widget.connector.uploadSharedFile(
        host,
        share: share,
        path: _currentPath,
        fileName: file.name,
        bytes: bytes,
        sessionToken: _sessionToken,
        deviceId: _deviceId ?? host.deviceId,
      );
      widget.controller.fileSecurity.recordActivity(host.id);
      _toast('Uploaded "${uploaded.name}" to $share.');
      await _openDirectoryByName(share, _currentPath);
    } catch (e) {
      await _handleFileError(e);
    } finally {
      if (mounted) setState(() => _busyAction = false);
    }
  }

  Future<void> _createFolder() async {
    final host = _selectedHost;
    final share = _activeShare;
    if (host == null || share == null || !_activeShareCanWrite) return;

    final ctrl = TextEditingController();
    final name = await AppModal.showSmoothDialog<String>(
      context: context,
      builder: (ctx) => AppGlassDialog(
        title: 'Create Folder',
        subtitle: _currentPath.isEmpty ? share : '$share/$_currentPath',
        icon: Icons.create_new_folder_rounded,
        accentColor: AppColors.windowsBlue,
        content: TextField(
          controller: ctrl,
          autofocus: true,
          decoration: const InputDecoration(
            labelText: 'Folder name',
            hintText: 'e.g. Invoices',
          ),
        ),
        actions: Row(
          children: [
            Expanded(
              child: OutlinedButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Cancel'),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              flex: 2,
              child: FilledButton(
                onPressed: () {
                  final v = ctrl.text.trim();
                  if (v.isNotEmpty) Navigator.pop(ctx, v);
                },
                child: const Text('Create'),
              ),
            ),
          ],
        ),
      ),
    );
    unawaited(Future<void>.delayed(const Duration(milliseconds: 350), ctrl.dispose));
    if (name == null || name.isEmpty) return;

    setState(() => _busyAction = true);
    try {
      await widget.connector.createSharedFolder(
        host,
        share: share,
        path: _currentPath,
        folderName: name,
        sessionToken: _sessionToken,
        deviceId: _deviceId ?? host.deviceId,
      );
      widget.controller.fileSecurity.recordActivity(host.id);
      _toast('Created folder "$name".');
      await _openDirectoryByName(share, _currentPath);
    } catch (e) {
      await _handleFileError(e);
    } finally {
      if (mounted) setState(() => _busyAction = false);
    }
  }

  Future<void> _downloadAndSave(AgentFileItem item) async {
    final host = _selectedHost;
    final share = _activeShare;
    if (host == null || share == null) return;

    setState(() => _busyAction = true);
    try {
      final Uint8List bytes = await widget.connector.downloadSharedFile(
        host,
        share: share,
        path: item.relativePath,
        sessionToken: _sessionToken,
        deviceId: _deviceId ?? host.deviceId,
      );
      widget.controller.fileSecurity.recordActivity(host.id);
      if (!mounted) return;
      final savedPath = await FilePicker.platform.saveFile(
        dialogTitle: 'Save ${item.name}',
        fileName: item.name,
        bytes: bytes,
      );
      if (savedPath != null && savedPath.isNotEmpty) {
        _toast('Saved "${item.name}".');
      } else {
        _toast('Downloaded "${item.name}" (${_fmtSize(bytes.length)}).');
      }
    } catch (e) {
      await _handleFileError(e);
    } finally {
      if (mounted) setState(() => _busyAction = false);
    }
  }

  Future<void> _downloadAndPrint(AgentFileItem item) async {
    final host = _selectedHost;
    final share = _activeShare;
    if (host == null || share == null) return;

    setState(() => _busyAction = true);
    try {
      final bytes = await widget.connector.downloadSharedFile(
        host,
        share: share,
        path: item.relativePath,
        sessionToken: _sessionToken,
        deviceId: _deviceId ?? host.deviceId,
      );
      widget.controller.fileSecurity.recordActivity(host.id);
      if (!mounted) return;
      final doc = SelectedDocument(name: item.name, bytes: bytes);
      if (widget.onPrintDocument != null) {
        Navigator.of(context).pop();
        await widget.onPrintDocument!(doc);
      } else {
        Navigator.of(context).pop(doc);
      }
    } catch (e) {
      await _handleFileError(e);
    } finally {
      if (mounted) setState(() => _busyAction = false);
    }
  }

  Future<void> _renameEntry(AgentFileItem item) async {
    final host = _selectedHost;
    final share = _activeShare;
    if (host == null || share == null || !_activeShareCanWrite) return;

    final ctrl = TextEditingController(text: item.name);
    final newName = await AppModal.showSmoothDialog<String>(
      context: context,
      builder: (ctx) => AppGlassDialog(
        title: item.isDirectory ? 'Rename Folder' : 'Rename File',
        subtitle: item.name,
        icon: Icons.drive_file_rename_outline_rounded,
        accentColor: AppColors.brand,
        content: TextField(
          controller: ctrl,
          autofocus: true,
          decoration: const InputDecoration(
            labelText: 'New name',
          ),
        ),
        actions: Row(
          children: [
            Expanded(
              child: OutlinedButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Cancel'),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              flex: 2,
              child: FilledButton(
                onPressed: () {
                  final v = ctrl.text.trim();
                  if (v.isNotEmpty && v != item.name) Navigator.pop(ctx, v);
                },
                child: const Text('Rename'),
              ),
            ),
          ],
        ),
      ),
    );
    unawaited(Future<void>.delayed(const Duration(milliseconds: 350), ctrl.dispose));
    if (newName == null || newName.isEmpty) return;

    setState(() => _busyAction = true);
    try {
      await widget.connector.renameSharedEntry(
        host,
        share: share,
        path: item.relativePath,
        newName: newName,
        sessionToken: _sessionToken,
        deviceId: _deviceId ?? host.deviceId,
      );
      widget.controller.fileSecurity.recordActivity(host.id);
      _toast('Renamed to "$newName".');
      await _openDirectoryByName(share, _currentPath);
    } catch (e) {
      await _handleFileError(e);
    } finally {
      if (mounted) setState(() => _busyAction = false);
    }
  }

  Future<void> _deleteEntry(AgentFileItem item) async {
    final host = _selectedHost;
    final share = _activeShare;
    if (host == null || share == null || !_activeShareCanWrite) return;

    final confirmed = await AppModal.showSmoothDialog<bool>(
      context: context,
      builder: (_) => AppConfirmDialog(
        title: item.isDirectory ? 'Delete Folder?' : 'Delete File?',
        message: item.isDirectory
            ? 'Permanently delete folder "${item.name}" and everything inside it from the Windows PC?'
            : 'Permanently delete "${item.name}" from the Windows PC?',
        confirmLabel: 'Delete',
        isDestructive: true,
        icon: Icons.delete_outline_rounded,
      ),
    );
    if (confirmed != true) return;

    setState(() => _busyAction = true);
    try {
      await widget.connector.deleteSharedEntry(
        host,
        share: share,
        path: item.relativePath,
        sessionToken: _sessionToken,
        deviceId: _deviceId ?? host.deviceId,
      );
      widget.controller.fileSecurity.recordActivity(host.id);
      _toast('Deleted "${item.name}".');
      await _openDirectoryByName(share, _currentPath);
    } catch (e) {
      await _handleFileError(e);
    } finally {
      if (mounted) setState(() => _busyAction = false);
    }
  }

  static String _fmtSize(int bytes) {
    if (bytes <= 0) return '0 B';
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final hosts = _pairedHosts;
    final selected = _selectedHost;

    final filteredEntries = _entries.where((e) {
      if (_query.trim().isEmpty) return true;
      return e.name.toLowerCase().contains(_query.trim().toLowerCase());
    }).toList();

    return Scaffold(
      appBar: AppBar(
        titleSpacing: 4,
        title: BrandedAppBarTitle(
          icon: Icons.folder_shared_rounded,
          title: 'PC Shared Files',
          subtitle: selected == null
              ? 'Authorized Windows folders'
              : !selected.hasFileAccess
                  ? '${selected.name} • ${selected.permissionDisplayLabel}'
                  : _activeShare == null
                      ? '${selected.name} • ${selected.permissionDisplayLabel}'
                      : _currentPath.isEmpty
                          ? _activeShare!
                          : '$_activeShare/$_currentPath',
          gradient: const [AppColors.windowsBlue, AppColors.windowsSky],
        ),
        actions: [
          if (_sessionUnlocked && selected != null && selected.hasFileAccess) ...[
            if (_activeShare != null && _activeShareCanWrite) ...[
              IconButton(
                tooltip: 'New folder',
                onPressed: _busyAction ? null : _createFolder,
                icon: const Icon(Icons.create_new_folder_outlined),
              ),
              IconButton(
                tooltip: 'Upload file to PC',
                onPressed: _busyAction ? null : _uploadFile,
                icon: const Icon(Icons.upload_file_rounded),
              ),
            ],
            IconButton(
              tooltip: 'Lock files now',
              onPressed: _lockNow,
              icon: const Icon(Icons.lock_outline_rounded),
            ),
            IconButton(
              tooltip: 'Refresh',
              onPressed: _loading
                  ? null
                  : () {
                      if (_activeShare == null) {
                        _loadShares();
                      } else {
                        _openDirectoryByName(_activeShare!, _currentPath);
                      }
                    },
              icon: const Icon(Icons.refresh_rounded),
            ),
          ],
        ],
      ),
      body: hosts.isEmpty
          ? _buildPairFirstView(colors)
          : Stack(
              children: [
                Column(
                  children: [
                    if (hosts.length > 1)
                      SizedBox(
                        height: 46,
                        child: ListView.separated(
                          padding: const EdgeInsets.symmetric(horizontal: 16),
                          scrollDirection: Axis.horizontal,
                          itemCount: hosts.length,
                          separatorBuilder: (_, __) => const SizedBox(width: 8),
                          itemBuilder: (_, i) {
                            final h = hosts[i];
                            return ChoiceChip(
                              label: Text('${h.name} (${h.permissionDisplayLabel})'),
                              selected: _selectedHost?.id == h.id,
                              onSelected: (_) {
                                setState(() => _selectedHost = h);
                                _evaluateHostSecurityAndLoad();
                              },
                            );
                          },
                        ),
                      ),
                    if (_activeShare != null && _sessionUnlocked) ...[
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 8, 16, 6),
                        child: Row(
                          children: [
                            OutlinedButton.icon(
                              onPressed: _navigateUp,
                              icon: const Icon(Icons.arrow_upward_rounded, size: 16),
                              label: Text(_currentPath.isEmpty ? 'Shares' : 'Up'),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: TextField(
                                onChanged: (v) => setState(() => _query = v),
                                decoration: const InputDecoration(
                                  hintText: 'Filter files or folders...',
                                  prefixIcon: Icon(Icons.search_rounded, size: 17),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                    Expanded(
                      child: !_securityInitialized
                          ? const Center(child: PrinterPulseLoader(size: 56))
                          : (selected == null || !selected.hasFileAccess)
                              ? _buildSecureAccessRequiredView(selected, colors)
                              : !_sessionUnlocked
                                  ? _buildPinUnlockView(selected, colors)
                                  : _loading
                                      ? const Center(
                                          child: PrinterPulseLoader(size: 56))
                                      : _error != null
                                          ? _buildErrorView(colors)
                                          : _activeShare == null
                                              ? _buildSharesList(colors)
                                              : _buildEntriesList(
                                                  filteredEntries, colors),
                    ),
                  ],
                ),
                if (_busyAction)
                  Container(
                    color: Colors.black26,
                    child: const Center(child: PrinterPulseLoader(size: 58)),
                  ),
              ],
            ),
    );
  }

  Widget _buildPairFirstView(ColorScheme colors) => Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: AppSurfaceCard(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(
                  Icons.phonelink_lock_rounded,
                  size: 46,
                  color: AppColors.windowsBlue,
                ),
                const SizedBox(height: 12),
                const Text(
                  'Pair a Windows PC First',
                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 6),
                Text(
                  'Scan the Standard Printer QR for printing or the Secure File Access QR for authorized folders.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: colors.onSurfaceVariant),
                ),
                const SizedBox(height: 16),
                FilledButton.icon(
                  onPressed: _scanSecureFileQr,
                  icon: const Icon(Icons.qr_code_scanner_rounded),
                  label: const Text('Scan QR Code'),
                ),
              ],
            ),
          ),
        ),
      );

  Widget _buildSecureAccessRequiredView(PrintHost? host, ColorScheme colors) {
    final reason = host == null
        ? 'Select a Windows host first.'
        : host.isBlocked
            ? 'This device has been blocked by the Windows administrator.'
            : !host.fileSharingEnabled
                ? 'File sharing is turned OFF on "${host.name}". Normal printing still works.'
                : host.permissionLevel == 'PrintOnly'
                    ? '"${host.name}" is paired with Print Only permission. To access shared folders, scan a single-use Secure File Access QR generated by the Windows Administrator.'
                    : 'File access authorization for "${host.name}" has expired.';

    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: AppSurfaceCard(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: AppColors.indigoAccent.withValues(alpha: 0.12),
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  Icons.verified_user_rounded,
                  size: 38,
                  color: AppColors.indigoAccent,
                ),
              ),
              const SizedBox(height: 14),
              const Text(
                'Secure File Access Required',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 8),
              Text(
                reason,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 13,
                  color: colors.onSurfaceVariant,
                  height: 1.45,
                ),
              ),
              const SizedBox(height: 18),
              if (host == null || !host.isBlocked)
                FilledButton.icon(
                  onPressed: _scanSecureFileQr,
                  icon: const Icon(Icons.qr_code_scanner_rounded),
                  label: const Text('Scan Secure File Access QR'),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildPinUnlockView(PrintHost host, ColorScheme colors) {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 380),
          child: AppSurfaceCard(
            padding: const EdgeInsets.all(22),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: AppColors.brand.withValues(alpha: 0.12),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(
                    Icons.lock_rounded,
                    size: 34,
                    color: AppColors.brand,
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  _hasFilePin ? 'Unlock Shared Files' : 'Set File Access PIN',
                  style: const TextStyle(
                      fontSize: 17.5, fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 6),
                Text(
                  _hasFilePin
                      ? 'Auto-locks after ${host.sessionTimeoutMinutes} min of inactivity. Normal printing never requires this PIN.'
                      : 'Create a 4–8 digit File Access PIN to unlock authorized folders on ${host.name}.',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 12.5, color: colors.onSurfaceVariant),
                ),
                const SizedBox(height: 16),
                if (_hasFilePin)
                  TextField(
                    controller: _pinCtrl,
                    keyboardType: TextInputType.number,
                    obscureText: true,
                    maxLength: 8,
                    onSubmitted: (_) => _unlockWithPin(),
                    decoration: const InputDecoration(
                      labelText: 'File Access PIN',
                      counterText: '',
                      prefixIcon: Icon(Icons.pin_rounded),
                    ),
                  ),
                if (_pinError != null) ...[
                  const SizedBox(height: 8),
                  Text(
                    _pinError!,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      color: AppColors.danger,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
                const SizedBox(height: 14),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: _unlockWithPin,
                    icon: Icon(
                      _hasFilePin ? Icons.lock_open_rounded : Icons.pin_rounded,
                      size: 17,
                    ),
                    label: Text(
                        _hasFilePin ? 'Unlock with PIN' : 'Create File PIN'),
                  ),
                ),
                if (_hasFilePin && _biometricsAvailable) ...[
                  const SizedBox(height: 10),
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      onPressed: _unlockWithBiometrics,
                      icon: const Icon(Icons.fingerprint_rounded, size: 19),
                      label: const Text('Unlock with Biometrics'),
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

  Widget _buildErrorView(ColorScheme colors) => Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: AppSurfaceCard(
            padding: const EdgeInsets.all(20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.cloud_off_rounded,
                    size: 38, color: AppColors.danger),
                const SizedBox(height: 10),
                Text(
                  _error!,
                  textAlign: TextAlign.center,
                  style: TextStyle(color: colors.onSurfaceVariant),
                ),
                const SizedBox(height: 14),
                FilledButton.icon(
                  onPressed: _activeShare == null
                      ? _loadShares
                      : () => _openDirectoryByName(_activeShare!, _currentPath),
                  icon: const Icon(Icons.refresh_rounded, size: 17),
                  label: const Text('Retry'),
                ),
              ],
            ),
          ),
        ),
      );

  Widget _buildSharesList(ColorScheme colors) {
    if (_shares.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: AppSurfaceCard(
            padding: const EdgeInsets.all(22),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.folder_off_rounded,
                    size: 40, color: AppColors.windowsBlue),
                const SizedBox(height: 10),
                const Text(
                  'No Authorized Folders Assigned',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 6),
                Text(
                  'Add folders for this device under Security & Access Control in NitroQ Host on Windows, then tap Refresh.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: colors.onSurfaceVariant),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return RefreshIndicator(
      onRefresh: _loadShares,
      child: ListView.separated(
        padding: const EdgeInsets.all(16),
        itemCount: _shares.length,
        separatorBuilder: (_, __) => const SizedBox(height: 10),
        itemBuilder: (context, i) {
          final share = _shares[i];
          return InkWell(
            onTap: () => _openDirectory(share),
            borderRadius: BorderRadius.circular(18),
            child: AppSurfaceCard(
              padding: const EdgeInsets.all(15),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(11),
                    decoration: BoxDecoration(
                      color: AppColors.windowsBlue.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: const Icon(
                      Icons.folder_shared_rounded,
                      color: AppColors.windowsBlue,
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                share.name,
                                style: const TextStyle(
                                  fontSize: 15.5,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 8, vertical: 3),
                              decoration: BoxDecoration(
                                color: (share.canWrite &&
                                            (_selectedHost?.canWriteFiles ??
                                                false)
                                        ? AppColors.indigoAccent
                                        : AppColors.success)
                                    .withValues(alpha: 0.12),
                                borderRadius: BorderRadius.circular(999),
                              ),
                              child: Text(
                                share.canWrite &&
                                        (_selectedHost?.canWriteFiles ?? false)
                                    ? 'Read & Write'
                                    : 'Read Only',
                                style: TextStyle(
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w700,
                                  color: share.canWrite &&
                                          (_selectedHost?.canWriteFiles ??
                                              false)
                                      ? AppColors.indigoAccent
                                      : AppColors.success,
                                ),
                              ),
                            ),
                          ],
                        ),
                        if (share.description.isNotEmpty)
                          Text(
                            share.description,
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
                  const Icon(Icons.chevron_right_rounded),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildEntriesList(List<AgentFileItem> items, ColorScheme colors) {
    if (items.isEmpty) {
      return Center(
        child: Text(
          'This folder is empty.',
          style: TextStyle(
            color: colors.onSurfaceVariant,
            fontWeight: FontWeight.w600,
          ),
        ),
      );
    }

    return RefreshIndicator(
      onRefresh: () => _openDirectoryByName(_activeShare!, _currentPath),
      child: ListView.separated(
        padding: const EdgeInsets.fromLTRB(16, 6, 16, 20),
        itemCount: items.length,
        separatorBuilder: (_, __) => const SizedBox(height: 8),
        itemBuilder: (context, i) {
          final item = items[i];
          return InkWell(
            onTap: item.isDirectory
                ? () => _openDirectoryByName(_activeShare!, item.relativePath)
                : () => _downloadAndPrint(item),
            borderRadius: BorderRadius.circular(16),
            child: AppSurfaceCard(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              borderRadius: 16,
              child: Row(
                children: [
                  Icon(
                    item.isDirectory
                        ? Icons.folder_rounded
                        : (item.extension == 'pdf'
                            ? Icons.picture_as_pdf_rounded
                            : Icons.insert_drive_file_rounded),
                    color: item.isDirectory
                        ? AppColors.windowsBlue
                        : (item.extension == 'pdf'
                            ? AppColors.danger
                            : AppColors.brand),
                    size: 24,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          item.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          item.isDirectory
                              ? 'Folder'
                              : _fmtSize(item.sizeBytes),
                          style: TextStyle(
                            fontSize: 11.5,
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (!item.isDirectory || _activeShareCanWrite)
                    AppActionMenuButton<String>(
                      items: [
                        if (item.isDirectory)
                          const AppActionMenuItem(
                            value: 'open',
                            label: 'Open Folder',
                            icon: Icons.folder_open_rounded,
                            iconColor: AppColors.windowsBlue,
                          ),
                        if (!item.isDirectory) ...const [
                          AppActionMenuItem(
                            value: 'print',
                            label: 'Print Document',
                            icon: Icons.print_rounded,
                            iconColor: AppColors.brand,
                          ),
                          AppActionMenuItem(
                            value: 'save',
                            label: 'Download / Save Copy',
                            icon: Icons.download_rounded,
                            iconColor: AppColors.windowsBlue,
                          ),
                        ],
                        if (_activeShareCanWrite) ...const [
                          AppActionMenuItem(
                            value: 'rename',
                            label: 'Rename',
                            icon: Icons.drive_file_rename_outline_rounded,
                          ),
                          AppActionMenuItem(
                            value: 'delete',
                            label: 'Delete',
                            icon: Icons.delete_outline_rounded,
                            isDestructive: true,
                          ),
                        ],
                      ],
                      onSelected: (choice) {
                        if (choice == 'open') {
                          _openDirectoryByName(_activeShare!, item.relativePath);
                        }
                        if (choice == 'print') _downloadAndPrint(item);
                        if (choice == 'save') _downloadAndSave(item);
                        if (choice == 'rename') _renameEntry(item);
                        if (choice == 'delete') _deleteEntry(item);
                      },
                    )
                  else
                    const Icon(Icons.chevron_right_rounded, size: 20),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}
