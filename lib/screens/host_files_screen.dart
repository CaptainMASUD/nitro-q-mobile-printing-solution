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
import '../widgets/nitro_mobile_artwork.dart';
import '../widgets/shadcn_controls.dart';

class HostFilesScreen extends StatefulWidget {
  const HostFilesScreen({
    super.key,
    required this.controller,
    this.initialHost,
    this.connector = const WindowsConnectorService(),
    this.onPrintDocument,
    this.onPreviewDocument,
  });

  final AppController controller;
  final PrintHost? initialHost;
  final WindowsConnectorService connector;
  final Future<void> Function(SelectedDocument document)? onPrintDocument;
  final Future<void> Function(SelectedDocument document)? onPreviewDocument;

  @override
  State<HostFilesScreen> createState() => _HostFilesScreenState();
}

class _HostFilesScreenState extends State<HostFilesScreen>
    with WidgetsBindingObserver {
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
  bool _biometricsEnabled = true;
  String? _sessionToken;
  String? _deviceId;
  String? _pinError;
  Timer? _inactivityTimer;
  final TextEditingController _pinCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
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
    _inactivityTimer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    widget.controller.removeListener(_onControllerChanged);
    _pinCtrl.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && mounted && _securityInitialized) {
      unawaited(_recheckSessionOnResume());
    }
  }

  Future<void> _recheckSessionOnResume() async {
    final host = _selectedHost;
    if (host == null || !_sessionUnlocked) return;
    final stillUnlocked =
        await widget.controller.fileSecurity.isHostFileSessionUnlocked(host);
    if (!stillUnlocked && mounted) {
      _inactivityTimer?.cancel();
      setState(() {
        _sessionUnlocked = false;
        _sessionToken = null;
        _shares = const [];
        _activeShare = null;
        _entries = const [];
        _pinError =
            'File access auto-locked after ${host.sessionTimeoutMinutes} min of inactivity.';
      });
    }
  }

  void _resetInactivityTimer(PrintHost host) {
    _inactivityTimer?.cancel();
    widget.controller.fileSecurity.recordActivity(host.id);
    final mins = host.sessionTimeoutMinutes.clamp(1, 1440);
    _inactivityTimer = Timer(Duration(minutes: mins), () {
      if (!mounted || !_sessionUnlocked) return;
      unawaited(_lockForInactivity(host));
    });
  }

  Future<void> _lockForInactivity(PrintHost host) async {
    await widget.controller.fileSecurity.lockHost(host.id);
    if (!mounted) return;
    setState(() {
      _sessionUnlocked = false;
      _sessionToken = null;
      _shares = const [];
      _activeShare = null;
      _entries = const [];
      _pinError =
          'File access auto-locked after ${host.sessionTimeoutMinutes} min of inactivity.';
    });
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
      final bioEnabled =
          await widget.controller.fileSecurity.isBiometricsEnabled();
      if (!mounted) return;
      setState(() {
        _deviceId = devId;
        _hasFilePin = hasPin;
        _biometricsAvailable = bioAvail;
        _biometricsEnabled = bioEnabled;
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
      _resetInactivityTimer(host);
      await _loadShares();
    } else {
      _inactivityTimer?.cancel();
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
      _resetInactivityTimer(host);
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
      _resetInactivityTimer(host);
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
      _resetInactivityTimer(_selectedHost ?? host);
      await _loadShares();
    } catch (e) {
      await _handleFileError(e);
    } finally {
      if (mounted) setState(() => _busyAction = false);
    }
  }

  Future<void> _lockNow() async {
    _inactivityTimer?.cancel();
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
      _resetInactivityTimer(host);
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
      _resetInactivityTimer(host);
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
      _resetInactivityTimer(host);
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

  bool _validateSupportedBeforeDownload(AgentFileItem item) {
    final ext = item.extension.trim().toLowerCase();
    if (ext == 'xls') {
      showNitroToast(
        context,
        'Old .xls Excel files cannot be opened directly. Save as .xlsx or PDF first.',
      );
      return false;
    }
    if (!DocumentService.acceptedExtensions.contains(ext)) {
      final label = ext.isEmpty ? 'this file' : '.$ext files';
      showNitroToast(
        context,
        'NitroQ cannot print $label yet. Supported: PDF, JPG, PNG, TXT, CSV, HTML, EML, DOC, DOCX, RTF, XLSX.',
      );
      return false;
    }
    return true;
  }

  Future<void> _downloadAndPrint(AgentFileItem item, {bool previewOnly = false}) async {
    final host = _selectedHost;
    final share = _activeShare;
    if (host == null || share == null) return;
    if (!_validateSupportedBeforeDownload(item)) return;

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
      if (previewOnly && widget.onPreviewDocument != null) {
        await widget.onPreviewDocument!(doc);
      } else if (widget.onPrintDocument != null) {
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
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final colors = theme.colorScheme;
    final hosts = _pairedHosts;
    final selected = _selectedHost;

    final filteredEntries = _entries.where((e) {
      if (_query.trim().isEmpty) return true;
      return e.name.toLowerCase().contains(_query.trim().toLowerCase());
    }).toList();

    return Scaffold(
      appBar: AppBar(
        toolbarHeight: 64,
        titleSpacing: 4,
        title: BrandedAppBarTitle(
          icon: Icons.folder_shared_rounded,
          iconWidget: const MobileFileClayIcon(
            kind: MobileFileIconKind.sharedFolder,
            size: 28,
          ),
          title: 'PC Shared Files',
          subtitle: selected == null
              ? 'Authorized Windows folders'
              : !selected.hasFileAccess
                  ? '${selected.name} • ${selected.permissionDisplayLabel}'
                  : _activeShare == null
                      ? selected.name
                      : _currentPath.isEmpty
                          ? _activeShare!
                          : '$_activeShare/$_currentPath',
        ),
        actions: [
          if (_sessionUnlocked && selected != null && selected.hasFileAccess) ...[
            if (_activeShare != null && _activeShareCanWrite) ...[
              Padding(
                padding: const EdgeInsets.only(right: 6),
                child: Tooltip(
                  message: 'New folder',
                  child: _FileCircleActionButton(
                    isDark: isDark,
                    onTap: _busyAction ? null : _createFolder,
                    child: const MobileFileClayIcon(
                      kind: MobileFileIconKind.newFolder,
                      size: 22,
                    ),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.only(right: 6),
                child: Tooltip(
                  message: 'Upload file to PC',
                  child: _FileCircleActionButton(
                    isDark: isDark,
                    onTap: _busyAction ? null : _uploadFile,
                    child: const MobileFileClayIcon(
                      kind: MobileFileIconKind.uploadFile,
                      size: 22,
                    ),
                  ),
                ),
              ),
            ],
            Padding(
              padding: const EdgeInsets.only(right: 14),
              child: Tooltip(
                message: 'Lock files now',
                child: _FileCircleActionButton(
                  isDark: isDark,
                  onTap: _lockNow,
                  child: const MobileFileClayIcon(
                    kind: MobileFileIconKind.fileLock,
                    size: 20,
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
      body: hosts.isEmpty
          ? _buildPairFirstView(colors, isDark)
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
                            final active = _selectedHost?.id == h.id;
                            return TappableScale(
                              child: GestureDetector(
                                onTap: () {
                                  setState(() => _selectedHost = h);
                                  _evaluateHostSecurityAndLoad();
                                },
                                child: AnimatedContainer(
                                  duration: const Duration(milliseconds: 160),
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 12, vertical: 7),
                                  decoration: BoxDecoration(
                                    color: active
                                        ? AppColors.brand
                                        : AppColors.cardFill(isDark),
                                    borderRadius: BorderRadius.circular(999),
                                    border: Border.all(
                                      color: active
                                          ? AppColors.brand
                                          : AppColors.cardBorder(isDark),
                                    ),
                                    boxShadow: AppColors.subtleShadows(isDark),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      MobileHostClayIcon(
                                        kind: h.hasFileAccess
                                            ? MobileHostIconKind.pcOnline
                                            : MobileHostIconKind.pcPending,
                                        size: 18,
                                      ),
                                      const SizedBox(width: 7),
                                      Text(
                                        h.name,
                                        style: TextStyle(
                                          fontSize: 12.2,
                                          fontWeight: FontWeight.w800,
                                          color: active
                                              ? Colors.white
                                              : colors.onSurface,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                    if (_activeShare != null && _sessionUnlocked) ...[
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                        child: Row(
                          children: [
                            TappableScale(
                              child: GestureDetector(
                                onTap: _navigateUp,
                                child: Container(
                                  height: 44,
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 13),
                                  decoration: BoxDecoration(
                                    color: AppColors.cardFill(isDark),
                                    borderRadius: BorderRadius.circular(14),
                                    border: Border.all(
                                        color: AppColors.cardBorder(isDark)),
                                    boxShadow: AppColors.subtleShadows(isDark),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(
                                        Icons.arrow_upward_rounded,
                                        size: 16,
                                        color: AppColors.brand,
                                      ),
                                      const SizedBox(width: 5),
                                      Text(
                                        _currentPath.isEmpty ? 'Shares' : 'Up',
                                        style: TextStyle(
                                          fontSize: 12.5,
                                          fontWeight: FontWeight.w800,
                                          color: colors.onSurface,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Container(
                                height: 44,
                                decoration: BoxDecoration(
                                  color: AppColors.cardFill(isDark),
                                  borderRadius: BorderRadius.circular(14),
                                  border: Border.all(
                                      color: AppColors.cardBorder(isDark)),
                                  boxShadow: AppColors.subtleShadows(isDark),
                                ),
                                child: TextField(
                                  onChanged: (v) => setState(() => _query = v),
                                  style: const TextStyle(
                                      fontSize: 13, fontWeight: FontWeight.w600),
                                  decoration: InputDecoration(
                                    hintText: 'Filter files or folders...',
                                    hintStyle: TextStyle(
                                      fontSize: 12.5,
                                      color: colors.onSurfaceVariant
                                          .withValues(alpha: 0.72),
                                    ),
                                    prefixIcon: Icon(
                                      Icons.search_rounded,
                                      size: 18,
                                      color: colors.onSurfaceVariant,
                                    ),
                                    border: InputBorder.none,
                                    enabledBorder: InputBorder.none,
                                    focusedBorder: InputBorder.none,
                                    contentPadding:
                                        const EdgeInsets.symmetric(vertical: 11),
                                    isDense: true,
                                  ),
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
                              ? _buildSecureAccessRequiredView(
                                  selected, colors, isDark)
                              : !_sessionUnlocked
                                  ? _buildPinUnlockView(
                                      selected, colors, isDark)
                                  : _loading
                                      ? const Center(
                                          child: PrinterPulseLoader(size: 56))
                                      : _error != null
                                          ? _buildErrorView(colors, isDark)
                                          : _activeShare == null
                                              ? _buildSharesList(
                                                  colors, isDark)
                                              : _buildEntriesList(
                                                  filteredEntries,
                                                  colors,
                                                  isDark),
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

  Widget _buildPairFirstView(ColorScheme colors, bool isDark) => Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 400),
            child: AppSurfaceCard(
              borderRadius: 28,
              padding: const EdgeInsets.fromLTRB(24, 28, 24, 24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _ClayIconPedestal(
                    accent: AppColors.brand,
                    isDark: isDark,
                    child: const MobileFileClayIcon(
                      kind: MobileFileIconKind.pcPairLock,
                      size: 54,
                    ),
                  ),
                  const SizedBox(height: 16),
                  const Text(
                    'Pair a Windows PC First',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Scan the Secure File Access QR on your Windows PC to open shared folders.',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 12.8,
                      color: colors.onSurfaceVariant,
                      height: 1.4,
                    ),
                  ),
                  const SizedBox(height: 20),
                  _FilePrimaryButton(
                    iconWidget: const MobileAnimated3dQrIcon(size: 20),
                    label: 'Scan QR Code',
                    onTap: _scanSecureFileQr,
                  ),
                ],
              ),
            ),
          ),
        ),
      );

  Widget _buildSecureAccessRequiredView(
      PrintHost? host, ColorScheme colors, bool isDark) {
    final reason = host == null
        ? 'Select a paired PC first.'
        : host.isBlocked
            ? 'Blocked by the Windows administrator.'
            : !host.fileSharingEnabled
                ? 'File sharing is turned off on "${host.name}". Normal printing still works.'
                : host.permissionLevel == 'PrintOnly'
                    ? '"${host.name}" is set to Print Only. Scan a Secure File Access QR on Windows to browse folders.'
                    : 'Access for "${host.name}" expired. Scan a new Secure File Access QR.';

    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 400),
          child: AppSurfaceCard(
            borderRadius: 28,
            padding: const EdgeInsets.fromLTRB(24, 28, 24, 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                _ClayIconPedestal(
                  accent: AppColors.success,
                  isDark: isDark,
                  child: const MobileFileClayIcon(
                    kind: MobileFileIconKind.securityShield,
                    size: 54,
                  ),
                ),
                const SizedBox(height: 16),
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
                    fontSize: 12.8,
                    color: colors.onSurfaceVariant,
                    height: 1.45,
                  ),
                ),
                if (host == null || !host.isBlocked) ...[
                  const SizedBox(height: 20),
                  _FilePrimaryButton(
                    iconWidget: const MobileAnimated3dQrIcon(size: 20),
                    label: 'Scan Secure File Access QR',
                    onTap: _scanSecureFileQr,
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildPinUnlockView(
      PrintHost host, ColorScheme colors, bool isDark) {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 380),
          child: AppSurfaceCard(
            borderRadius: 28,
            padding: const EdgeInsets.fromLTRB(22, 26, 22, 22),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                _ClayIconPedestal(
                  accent: AppColors.brand,
                  isDark: isDark,
                  child: const MobileFileClayIcon(
                    kind: MobileFileIconKind.fileLock,
                    size: 52,
                  ),
                ),
                const SizedBox(height: 14),
                Text(
                  _hasFilePin ? 'Unlock Shared Files' : 'Set File Access PIN',
                  style: const TextStyle(
                      fontSize: 18, fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 6),
                Text(
                  _hasFilePin
                      ? 'Auto-locks after ${host.sessionTimeoutMinutes} min • Printing never asks for PIN'
                      : 'Create a 4–8 digit PIN to protect folders on ${host.name}.',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 12.3,
                    color: colors.onSurfaceVariant,
                    height: 1.4,
                  ),
                ),
                const SizedBox(height: 16),
                if (_hasFilePin)
                  Container(
                    decoration: BoxDecoration(
                      color: isDark
                          ? AppColors.darkInputFill
                          : AppColors.lightInputFill,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: AppColors.cardBorder(isDark)),
                    ),
                    child: TextField(
                      controller: _pinCtrl,
                      keyboardType: TextInputType.number,
                      obscureText: true,
                      maxLength: 8,
                      onSubmitted: (_) => _unlockWithPin(),
                      decoration: const InputDecoration(
                        labelText: 'File Access PIN',
                        counterText: '',
                        prefixIcon: Icon(Icons.pin_rounded, size: 19),
                        border: InputBorder.none,
                        enabledBorder: InputBorder.none,
                        focusedBorder: InputBorder.none,
                        contentPadding:
                            EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                      ),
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
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
                const SizedBox(height: 16),
                _FilePrimaryButton(
                  icon:
                      _hasFilePin ? Icons.lock_open_rounded : Icons.pin_rounded,
                  label: _hasFilePin ? 'Unlock with PIN' : 'Create File PIN',
                  onTap: _unlockWithPin,
                ),
                if (_hasFilePin && _biometricsAvailable && _biometricsEnabled) ...[
                  const SizedBox(height: 10),
                  TappableScale(
                    child: SizedBox(
                      width: double.infinity,
                      child: OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(vertical: 13),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(999),
                          ),
                        ),
                        onPressed: _unlockWithBiometrics,
                        icon: const Icon(Icons.fingerprint_rounded, size: 19),
                        label: const Text(
                          'Unlock with Biometrics',
                          style: TextStyle(fontWeight: FontWeight.w700),
                        ),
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
  }

  Widget _buildErrorView(ColorScheme colors, bool isDark) => Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 380),
            child: AppSurfaceCard(
              borderRadius: 28,
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _ClayIconPedestal(
                    accent: AppColors.danger,
                    isDark: isDark,
                    child: const MobileFileClayIcon(
                      kind: MobileFileIconKind.offlineError,
                      size: 50,
                    ),
                  ),
                  const SizedBox(height: 14),
                  Text(
                    _error!,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 13,
                      color: colors.onSurfaceVariant,
                      height: 1.4,
                    ),
                  ),
                  const SizedBox(height: 18),
                  _FilePrimaryButton(
                    icon: Icons.refresh_rounded,
                    label: 'Retry',
                    onTap: _activeShare == null
                        ? _loadShares
                        : () =>
                            _openDirectoryByName(_activeShare!, _currentPath),
                  ),
                ],
              ),
            ),
          ),
        ),
      );

  Widget _buildSharesList(ColorScheme colors, bool isDark) {
    if (_shares.isEmpty) {
      return RefreshIndicator(
        onRefresh: _loadShares,
        color: AppColors.brand,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(24),
          children: [
            const SizedBox(height: 40),
            AppSurfaceCard(
              borderRadius: 28,
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _ClayIconPedestal(
                    accent: AppColors.brand,
                    isDark: isDark,
                    child: const MobileFileClayIcon(
                      kind: MobileFileIconKind.emptyFolder,
                      size: 52,
                    ),
                  ),
                  const SizedBox(height: 14),
                  const Text(
                    'No Authorized Folders Yet',
                    style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Share a folder in NitroQ Host on Windows, then pull down to refresh.',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 12.5,
                      color: colors.onSurfaceVariant,
                      height: 1.4,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      );
    }

    return RefreshIndicator(
      onRefresh: _loadShares,
      color: AppColors.brand,
      backgroundColor: AppColors.cardFill(isDark),
      child: ListView.separated(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 28),
        itemCount: _shares.length,
        separatorBuilder: (_, __) => const SizedBox(height: 10),
        itemBuilder: (context, i) {
          final share = _shares[i];
          final writable =
              share.canWrite && (_selectedHost?.canWriteFiles ?? false);
          return TappableScale(
            child: GestureDetector(
              onTap: () => _openDirectory(share),
              child: AppSurfaceCard(
                borderRadius: 22,
                padding: const EdgeInsets.all(15),
                child: Row(
                  children: [
                    Container(
                      width: 48,
                      height: 48,
                      decoration: BoxDecoration(
                        color: (writable
                                ? AppColors.brand
                                : const Color(0xFFFF9200))
                            .withValues(alpha: isDark ? 0.16 : 0.10),
                        borderRadius: BorderRadius.circular(15),
                      ),
                      alignment: Alignment.center,
                      child: MobileFileClayIcon(
                        kind: writable
                            ? MobileFileIconKind.folderReadWrite
                            : MobileFileIconKind.sharedFolder,
                        size: 34,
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
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 15.5,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              ShadBadge(
                                label: writable ? 'Read & Write' : 'Read Only',
                                accent: writable
                                    ? AppColors.brand
                                    : AppColors.success,
                              ),
                            ],
                          ),
                          if (share.description.isNotEmpty) ...[
                            const SizedBox(height: 3),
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
                        ],
                      ),
                    ),
                    const SizedBox(width: 6),
                    Icon(
                      Icons.chevron_right_rounded,
                      color: colors.onSurfaceVariant,
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildEntriesList(
      List<AgentFileItem> items, ColorScheme colors, bool isDark) {
    if (items.isEmpty) {
      return RefreshIndicator(
        onRefresh: () => _openDirectoryByName(_activeShare!, _currentPath),
        color: AppColors.brand,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(24),
          children: [
            const SizedBox(height: 40),
            AppSurfaceCard(
              borderRadius: 28,
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _ClayIconPedestal(
                    accent: AppColors.brand,
                    isDark: isDark,
                    child: const MobileFileClayIcon(
                      kind: MobileFileIconKind.emptyFolder,
                      size: 50,
                    ),
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    'This folder is empty.',
                    style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800),
                  ),
                  if (_activeShareCanWrite) ...[
                    const SizedBox(height: 16),
                    _FilePrimaryButton(
                      iconWidget: const MobileFileClayIcon(
                        kind: MobileFileIconKind.uploadFile,
                        size: 20,
                      ),
                      label: 'Upload File to PC',
                      onTap: _uploadFile,
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      );
    }

    return RefreshIndicator(
      onRefresh: () => _openDirectoryByName(_activeShare!, _currentPath),
      color: AppColors.brand,
      backgroundColor: AppColors.cardFill(isDark),
      child: ListView.separated(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 26),
        itemCount: items.length,
        separatorBuilder: (_, __) => const SizedBox(height: 8),
        itemBuilder: (context, i) {
          final item = items[i];
          return TappableScale(
            child: GestureDetector(
              onTap: item.isDirectory
                  ? () => _openDirectoryByName(_activeShare!, item.relativePath)
                  : () => _downloadAndPrint(item),
              child: AppSurfaceCard(
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                borderRadius: 18,
                child: Row(
                  children: [
                    if (item.isDirectory)
                      const MobileFileClayIcon(
                        kind: MobileFileIconKind.sharedFolder,
                        size: 38,
                      )
                    else
                      MobileDocTypeBadge(
                        fileName: item.name,
                        size: 38,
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
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            item.isDirectory
                                ? 'Folder'
                                : _fmtSize(item.sizeBytes),
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w600,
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
                          if (!item.isDirectory) ...[
                            if (widget.onPreviewDocument != null)
                              const AppActionMenuItem(
                                value: 'preview',
                                label: 'Preview File',
                                icon: Icons.visibility_rounded,
                                iconColor: AppColors.brandSky,
                              ),
                            const AppActionMenuItem(
                              value: 'print',
                              label: 'Print Document',
                              icon: Icons.print_rounded,
                              iconColor: AppColors.brand,
                            ),
                            const AppActionMenuItem(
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
                            _openDirectoryByName(
                                _activeShare!, item.relativePath);
                          }
                          if (choice == 'preview') {
                            _downloadAndPrint(item, previewOnly: true);
                          }
                          if (choice == 'print') _downloadAndPrint(item);
                          if (choice == 'save') _downloadAndSave(item);
                          if (choice == 'rename') _renameEntry(item);
                          if (choice == 'delete') _deleteEntry(item);
                        },
                      )
                    else
                      Icon(
                        Icons.chevron_right_rounded,
                        size: 20,
                        color: colors.onSurfaceVariant,
                      ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _FileCircleActionButton extends StatelessWidget {
  const _FileCircleActionButton({
    required this.isDark,
    required this.onTap,
    required this.child,
  });

  final bool isDark;
  final VoidCallback? onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return TappableScale(
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          width: 40,
          height: 40,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: AppColors.cardFill(isDark),
            border: Border.all(color: AppColors.cardBorder(isDark)),
            boxShadow: AppColors.subtleShadows(isDark),
          ),
          alignment: Alignment.center,
          child: Opacity(
            opacity: onTap == null ? 0.45 : 1.0,
            child: child,
          ),
        ),
      ),
    );
  }
}

class _ClayIconPedestal extends StatelessWidget {
  const _ClayIconPedestal({
    required this.accent,
    required this.isDark,
    required this.child,
  });

  final Color accent;
  final bool isDark;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 78,
      height: 78,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: isDark
              ? [
                  accent.withValues(alpha: 0.22),
                  accent.withValues(alpha: 0.08),
                ]
              : [
                  accent.withValues(alpha: 0.14),
                  accent.withValues(alpha: 0.04),
                ],
        ),
        border: Border.all(
          color: isDark
              ? Colors.white.withValues(alpha: 0.10)
              : Colors.white.withValues(alpha: 0.85),
        ),
      ),
      alignment: Alignment.center,
      child: child,
    );
  }
}

class _FilePrimaryButton extends StatelessWidget {
  const _FilePrimaryButton({
    required this.label,
    required this.onTap,
    this.icon,
    this.iconWidget,
  });

  final String label;
  final VoidCallback onTap;
  final IconData? icon;
  final Widget? iconWidget;

  @override
  Widget build(BuildContext context) {
    return TappableScale(
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          width: double.infinity,
          height: 48,
          padding: const EdgeInsets.symmetric(horizontal: 18),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(999),
            gradient: const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [Color(0xFF3282FF), Color(0xFF1745DF)],
            ),
            boxShadow: [
              BoxShadow(
                color: const Color(0xFF1745DF).withValues(alpha: 0.26),
                blurRadius: 12,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          alignment: Alignment.center,
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (iconWidget != null)
                  iconWidget!
                else if (icon != null)
                  Icon(icon, size: 18, color: Colors.white),
                if (iconWidget != null || icon != null)
                  const SizedBox(width: 8),
                Text(
                  label,
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
                    color: Colors.white,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
