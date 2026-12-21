import 'package:flutter/material.dart';
import '../../theme/app_theme.dart';
import '../../widgets/app_ui_kit.dart';
import '../models/host_models.dart';

class HostSettingsView extends StatefulWidget {
  const HostSettingsView({
    super.key,
    required this.settings,
    required this.serviceStatus,
    required this.onSaveSettings,
    required this.onRestartService,
    this.onLoadLogs,
    this.onCheckForUpdates,
    this.onInstallUpdate,
  });

  final HostSettingsData settings;
  final String serviceStatus;
  final Future<void> Function({
    required bool startWithWindows,
    required bool minimizeToTrayOnClose,
    required bool startMinimized,
    required bool darkMode,
    String? updateManifestUrl,
  }) onSaveSettings;
  final VoidCallback onRestartService;
  final Future<List<String>> Function()? onLoadLogs;
  final Future<HostUpdateCheckResult> Function(String manifestUrl)?
      onCheckForUpdates;
  final Future<void> Function(String installerUrl, String sha256)?
      onInstallUpdate;

  @override
  State<HostSettingsView> createState() => _HostSettingsViewState();
}

class _HostSettingsViewState extends State<HostSettingsView> {
  List<String>? _logs;
  bool _loadingLogs = false;
  late final TextEditingController _manifestCtrl =
      TextEditingController(text: widget.settings.updateManifestUrl);
  HostUpdateCheckResult? _updateResult;
  String? _updateError;
  bool _checkingUpdates = false;
  bool _installingUpdate = false;

  @override
  void didUpdateWidget(covariant HostSettingsView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.settings.updateManifestUrl !=
            widget.settings.updateManifestUrl &&
        _manifestCtrl.text.trim() != widget.settings.updateManifestUrl) {
      _manifestCtrl.text = widget.settings.updateManifestUrl;
    }
  }

  @override
  void dispose() {
    _manifestCtrl.dispose();
    super.dispose();
  }

  Future<void> _checkUpdates() async {
    if (widget.onCheckForUpdates == null) return;
    final url = _manifestCtrl.text.trim();
    setState(() {
      _checkingUpdates = true;
      _updateError = null;
    });
    try {
      await widget.onSaveSettings(
        startWithWindows: widget.settings.startWithWindows,
        minimizeToTrayOnClose: widget.settings.minimizeToTrayOnClose,
        startMinimized: widget.settings.startMinimized,
        darkMode: widget.settings.darkMode,
        updateManifestUrl: url,
      );
      final res = await widget.onCheckForUpdates!(url);
      if (mounted) setState(() => _updateResult = res);
    } catch (e) {
      if (mounted) {
        setState(
          () => _updateError = e.toString().replaceFirst('Exception: ', ''),
        );
      }
    } finally {
      if (mounted) setState(() => _checkingUpdates = false);
    }
  }

  Future<void> _installUpdate() async {
    final res = _updateResult;
    if (res == null ||
        widget.onInstallUpdate == null ||
        !res.hasVerifiedChecksum) {
      return;
    }
    setState(() => _installingUpdate = true);
    try {
      await widget.onInstallUpdate!(res.installerUrl, res.sha256);
    } finally {
      if (mounted) setState(() => _installingUpdate = false);
    }
  }

  Future<void> _refreshLogs() async {
    if (widget.onLoadLogs == null) return;
    setState(() => _loadingLogs = true);
    try {
      final res = await widget.onLoadLogs!();
      if (mounted) setState(() => _logs = res);
    } finally {
      if (mounted) setState(() => _loadingLogs = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final settings = widget.settings;
    final serviceStatus = widget.serviceStatus;
    final onSaveSettings = widget.onSaveSettings;
    final onRestartService = widget.onRestartService;

    return ListView(
      padding: const EdgeInsets.fromLTRB(24, 20, 24, 28),
      children: [
        Text(
          'Host Settings & Preferences',
          style: TextStyle(
            fontSize: 22,
            fontWeight: FontWeight.w800,
            letterSpacing: -0.4,
            color: colors.onSurface,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          'Choose how NitroQ starts, runs in the tray, and looks on your PC.',
          style: TextStyle(fontSize: 13, color: colors.onSurfaceVariant),
        ),
        const SizedBox(height: 18),

        AppSurfaceCard(
          padding: const EdgeInsets.all(8),
          child: Material(
            type: MaterialType.transparency,
            child: Column(
            children: [
              SwitchListTile(
                secondary: const Icon(Icons.dark_mode_rounded,
                    color: AppColors.indigoAccent),
                title: const Text(
                  'Dark Mode Console',
                  style: TextStyle(fontWeight: FontWeight.w700),
                ),
                subtitle: const Text(
                    'Switch between clean light mode and dark appearance.'),
                value: settings.darkMode,
                onChanged: (v) => onSaveSettings(
                  startWithWindows: settings.startWithWindows,
                  minimizeToTrayOnClose: settings.minimizeToTrayOnClose,
                  startMinimized: settings.startMinimized,
                  darkMode: v,
                ),
              ),
              const Divider(height: 1),
              SwitchListTile(
                secondary: const Icon(Icons.login_rounded,
                    color: AppColors.brand),
                title: const Text(
                  'Start NitroQ Host at Windows Sign-In',
                  style: TextStyle(fontWeight: FontWeight.w700),
                ),
                subtitle: const Text(
                    'Automatically launch the management console tray icon when you log in.'),
                value: settings.startWithWindows,
                onChanged: (v) => onSaveSettings(
                  startWithWindows: v,
                  minimizeToTrayOnClose: settings.minimizeToTrayOnClose,
                  startMinimized: settings.startMinimized,
                  darkMode: settings.darkMode,
                ),
              ),
              const Divider(height: 1),
              SwitchListTile(
                secondary: const Icon(Icons.minimize_rounded,
                    color: AppColors.windowsBlue),
                title: const Text(
                  'Start Minimized in System Tray',
                  style: TextStyle(fontWeight: FontWeight.w700),
                ),
                subtitle: const Text(
                    'Keep the dashboard tucked cleanly in the notification tray on startup.'),
                value: settings.startMinimized,
                onChanged: (v) => onSaveSettings(
                  startWithWindows: settings.startWithWindows,
                  minimizeToTrayOnClose: settings.minimizeToTrayOnClose,
                  startMinimized: v,
                  darkMode: settings.darkMode,
                ),
              ),
              const Divider(height: 1),
              SwitchListTile(
                secondary: const Icon(Icons.notifications_active_rounded,
                    color: AppColors.success),
                title: const Text(
                  'Minimize to System Tray on Close',
                  style: TextStyle(fontWeight: FontWeight.w700),
                ),
                subtitle: const Text(
                    'Clicking X hides the console while keeping the background service active.'),
                value: settings.minimizeToTrayOnClose,
                onChanged: (v) => onSaveSettings(
                  startWithWindows: settings.startWithWindows,
                  minimizeToTrayOnClose: v,
                  startMinimized: settings.startMinimized,
                  darkMode: settings.darkMode,
                ),
              ),
            ],
            ),
          ),
        ),
        const SizedBox(height: 18),

        AppSurfaceCard(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SectionHeader('BACKGROUND SERVICE & DATA FOLDER'),
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Background Service: $serviceStatus',
                          style: const TextStyle(
                            fontSize: 14.5,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Settings & Data Folder: ${settings.dataDirectory}',
                          style: TextStyle(
                            fontSize: 12.5,
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  FilledButton.icon(
                    onPressed: onRestartService,
                    icon: const Icon(Icons.restart_alt_rounded, size: 17),
                    label: const Text('Restart Service'),
                  ),
                ],
              ),
            ],
          ),
        ),
        if (widget.onCheckForUpdates != null) ...[
          const SizedBox(height: 18),
          AppSurfaceCard(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const SectionHeader('SOFTWARE UPDATES'),
                Text(
                  'Installed version: v${_updateResult?.currentVersion ?? "2.0.0"}. Paste an HTTPS release manifest link (version.json) to check for verified NitroQ updates.',
                  style: TextStyle(
                    fontSize: 12.5,
                    color: colors.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _manifestCtrl,
                        style: const TextStyle(fontSize: 13),
                        decoration: const InputDecoration(
                          labelText: 'Update Feed URL (HTTPS)',
                          hintText: 'https://your-domain.com/nitroq/version.json',
                          prefixIcon: Icon(Icons.system_update_alt_rounded, size: 17),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    FilledButton.icon(
                      onPressed: _checkingUpdates ? null : _checkUpdates,
                      icon: const Icon(Icons.refresh_rounded, size: 17),
                      label: Text(
                        _checkingUpdates ? 'Checking...' : 'Check for Updates',
                      ),
                    ),
                  ],
                ),
                if (_updateError != null) ...[
                  const SizedBox(height: 10),
                  Text(
                    _updateError!,
                    style: const TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: AppColors.danger,
                    ),
                  ),
                ] else if (_updateResult != null) ...[
                  const SizedBox(height: 12),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: (_updateResult!.updateAvailable
                              ? AppColors.brand
                              : AppColors.success)
                          .withValues(alpha: 0.08),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: (_updateResult!.updateAvailable
                                ? AppColors.brand
                                : AppColors.success)
                            .withValues(alpha: 0.25),
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                _updateResult!.updateAvailable
                                    ? 'Update available: v${_updateResult!.latestVersion}'
                                    : 'You are up to date (v${_updateResult!.currentVersion})',
                                style: const TextStyle(
                                  fontWeight: FontWeight.w800,
                                  fontSize: 13.5,
                                ),
                              ),
                            ),
                            if (_updateResult!.updateAvailable &&
                                _updateResult!.hasVerifiedChecksum &&
                                widget.onInstallUpdate != null)
                              FilledButton.icon(
                                onPressed:
                                    _installingUpdate ? null : _installUpdate,
                                icon: const Icon(Icons.download_rounded, size: 16),
                                label: Text(
                                  _installingUpdate
                                      ? 'Downloading...'
                                      : 'Download & Update',
                                ),
                              ),
                          ],
                        ),
                        if (_updateResult!.releaseNotes.isNotEmpty) ...[
                          const SizedBox(height: 6),
                          Text(
                            _updateResult!.releaseNotes,
                            style: TextStyle(
                              fontSize: 12,
                              color: colors.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
        if (widget.onLoadLogs != null) ...[
          const SizedBox(height: 18),
          AppSurfaceCard(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SectionHeader(
                  'LIVE AGENT & HOST DIAGNOSTIC LOGS',
                  trailing: OutlinedButton.icon(
                    onPressed: _loadingLogs ? null : _refreshLogs,
                    icon: const Icon(Icons.terminal_rounded, size: 16),
                    label: Text(_logs == null ? 'Load Logs' : 'Refresh'),
                  ),
                ),
                const SizedBox(height: 6),
                if (_logs == null)
                  Text(
                    'Click "Load Logs" to inspect recent Windows Agent & Desktop Host events.',
                    style: TextStyle(fontSize: 12.5, color: colors.onSurfaceVariant),
                  )
                else
                  Container(
                    width: double.infinity,
                    constraints: const BoxConstraints(maxHeight: 240),
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: const Color(0xFF0F172A),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: SingleChildScrollView(
                      child: SelectableText(
                        _logs!.join('\n'),
                        style: const TextStyle(
                          fontFamily: 'monospace',
                          fontSize: 11.5,
                          height: 1.45,
                          color: Color(0xFFE2E8F0),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}
