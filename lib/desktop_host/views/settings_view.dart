import 'package:flutter/material.dart';
import '../../theme/app_theme.dart';
import '../../widgets/app_ui_kit.dart';
import '../models/host_models.dart';
import '../theme/nitro_neumorphic.dart';
import '../widgets/host_ui_widgets.dart';
import '../widgets/nitro_3d_icons.dart';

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
          padding: const EdgeInsets.all(18),
          child: Row(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(14),
                child: Image.asset(
                  'assets/logos/nitroq_logo_starting.png',
                  width: 52,
                  height: 52,
                  fit: BoxFit.contain,
                  errorBuilder: (_, __, ___) => const SizedBox(
                    width: 52,
                    height: 52,
                  ),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      padding: Theme.of(context).brightness == Brightness.dark
                          ? const EdgeInsets.symmetric(
                              horizontal: 9,
                              vertical: 4,
                            )
                          : EdgeInsets.zero,
                      decoration:
                          Theme.of(context).brightness == Brightness.dark
                              ? BoxDecoration(
                                  color: Colors.white.withValues(alpha: 0.94),
                                  borderRadius: BorderRadius.circular(9),
                                )
                              : null,
                      child: Image.asset(
                        'assets/logos/nitroq_logo_inside.png',
                        height: 22,
                        fit: BoxFit.contain,
                      ),
                    ),
                    const SizedBox(height: 5),
                    Text(
                      'Desktop Print Host • v${_updateResult?.currentVersion ?? "2.0.0"} • IPP, Wi-Fi & Windows SMB',
                      style: TextStyle(
                        fontSize: 12.5,
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 18),

        AppSurfaceCard(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          child: Material(
            type: MaterialType.transparency,
            child: Column(
              children: [
                SwitchListTile(
                  secondary: _SettingsIconWell(
                    child: NitroAnimatedIcon(
                      kind: NitroIconKind.themeToggle,
                      size: 26,
                      isDark: Theme.of(context).brightness == Brightness.dark,
                      hoverable: true,
                    ),
                  ),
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
                Divider(
                  height: 1,
                  indent: 68,
                  color: colors.outlineVariant.withValues(alpha: 0.35),
                ),
                SwitchListTile(
                  secondary: const _SettingsIconWell(
                    child: NitroAnimatedIcon(
                      kind: NitroIconKind.security,
                      size: 26,
                      hoverable: true,
                    ),
                  ),
                  title: const Text(
                    'Start NitroQ Host at Windows Sign-In',
                    style: TextStyle(fontWeight: FontWeight.w700),
                  ),
                  subtitle: const Text(
                      'Launch the desktop tray console automatically at sign-in.'),
                  value: settings.startWithWindows,
                  onChanged: (v) => onSaveSettings(
                    startWithWindows: v,
                    minimizeToTrayOnClose: settings.minimizeToTrayOnClose,
                    startMinimized: settings.startMinimized,
                    darkMode: settings.darkMode,
                  ),
                ),
                Divider(
                  height: 1,
                  indent: 68,
                  color: colors.outlineVariant.withValues(alpha: 0.35),
                ),
                SwitchListTile(
                  secondary: const _SettingsIconWell(
                    child: NitroAnimatedIcon(
                      kind: NitroIconKind.dashboard,
                      size: 26,
                      hoverable: true,
                    ),
                  ),
                  title: const Text(
                    'Start Minimized in System Tray',
                    style: TextStyle(fontWeight: FontWeight.w700),
                  ),
                  subtitle: const Text(
                      'Keep the dashboard tucked quietly in your Windows tray.'),
                  value: settings.startMinimized,
                  onChanged: (v) => onSaveSettings(
                    startWithWindows: settings.startWithWindows,
                    minimizeToTrayOnClose: settings.minimizeToTrayOnClose,
                    startMinimized: v,
                    darkMode: settings.darkMode,
                  ),
                ),
                Divider(
                  height: 1,
                  indent: 68,
                  color: colors.outlineVariant.withValues(alpha: 0.35),
                ),
                SwitchListTile(
                  secondary: const _SettingsIconWell(
                    child: NitroAnimatedIcon(
                      kind: NitroIconKind.connectPhone,
                      size: 26,
                      hoverable: true,
                    ),
                  ),
                  title: const Text(
                    'Minimize to System Tray on Close',
                    style: TextStyle(fontWeight: FontWeight.w700),
                  ),
                  subtitle: const Text(
                      'Closing the window keeps wireless printing running in the tray.'),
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
                  _SettingsIconWell(
                    size: 46,
                    child: NitroAnimatedIcon(
                      kind: NitroIconKind.printers,
                      size: 28,
                      online: serviceStatus.toLowerCase() == 'running',
                      hoverable: true,
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Wrap(
                          spacing: 8,
                          runSpacing: 4,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            const Text(
                              'Background Service',
                              style: TextStyle(
                                fontSize: 14.5,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            HostStatusBadge(
                              label: serviceStatus,
                              color: serviceStatus.toLowerCase() == 'running'
                                  ? AppColors.success
                                  : AppColors.warning,
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Settings folder: ${settings.dataDirectory}',
                          style: TextStyle(
                            fontSize: 12.5,
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  NitroNeuPillButton(
                    onPressed: onRestartService,
                    leading: const NitroAnimatedIcon(
                      kind: NitroIconKind.restart,
                      size: 17,
                      hoverable: true,
                    ),
                    label: 'Restart Service',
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
                  'Installed version: v${_updateResult?.currentVersion ?? "2.0.0"}. Check for verified NitroQ releases directly from this console.',
                  style: TextStyle(
                    fontSize: 12.5,
                    color: colors.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _manifestCtrl,
                        style: const TextStyle(fontSize: 13),
                        decoration: const InputDecoration(
                          labelText: 'Update Link (HTTPS)',
                          hintText:
                              'Leave blank for default NitroQ GitHub Releases',
                          prefixIcon: Padding(
                            padding: EdgeInsets.all(9),
                            child: NitroAnimatedIcon(
                              kind: NitroIconKind.softwareUpdate,
                              size: 20,
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    NitroPrimaryGradientButton(
                      onPressed: _checkingUpdates ? null : _checkUpdates,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 18,
                        vertical: 11,
                      ),
                      icon: Container(
                        padding: const EdgeInsets.all(2.5),
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.94),
                          borderRadius: BorderRadius.circular(7),
                        ),
                        child: NitroAnimatedIcon(
                          kind: _checkingUpdates
                              ? NitroIconKind.refresh
                              : NitroIconKind.softwareUpdate,
                          size: 15,
                          busy: _checkingUpdates,
                        ),
                      ),
                      label: _checkingUpdates
                          ? 'Checking...'
                          : 'Check for Updates',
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
                      borderRadius: BorderRadius.circular(16),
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
                            NitroAnimatedIcon(
                              kind: _updateResult!.updateAvailable
                                  ? NitroIconKind.softwareUpdate
                                  : NitroIconKind.security,
                              size: 22,
                            ),
                            const SizedBox(width: 10),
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
                              NitroPrimaryGradientButton(
                                onPressed:
                                    _installingUpdate ? null : _installUpdate,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 16,
                                  vertical: 10,
                                ),
                                icon: Container(
                                  padding: const EdgeInsets.all(2.5),
                                  decoration: BoxDecoration(
                                    color: Colors.white.withValues(alpha: 0.94),
                                    borderRadius: BorderRadius.circular(7),
                                  ),
                                  child: NitroAnimatedIcon(
                                    kind: NitroIconKind.softwareUpdate,
                                    size: 15,
                                    busy: _installingUpdate,
                                  ),
                                ),
                                label: _installingUpdate
                                    ? 'Downloading...'
                                    : 'Download & Update',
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
                  'DIAGNOSTIC LOGS',
                  trailing: NitroNeuPillButton(
                    onPressed: _loadingLogs ? null : _refreshLogs,
                    leading: NitroAnimatedIcon(
                      kind: _logs == null
                          ? NitroIconKind.history
                          : NitroIconKind.refresh,
                      size: 16,
                      busy: _loadingLogs,
                    ),
                    label: _logs == null ? 'View Logs' : 'Refresh',
                  ),
                ),
                const SizedBox(height: 6),
                if (_logs == null)
                  Text(
                    'Click "View Logs" if you need to check recent activity or troubleshoot a printer issue.',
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

class _SettingsIconWell extends StatelessWidget {
  const _SettingsIconWell({
    required this.child,
    this.size = 42,
  });

  final Widget child;
  final double size;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: isDark
            ? Colors.white.withValues(alpha: 0.06)
            : const Color(0xFFE7EEFC).withValues(alpha: 0.85),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: Colors.white.withValues(alpha: isDark ? 0.09 : 0.90),
          width: 0.9,
        ),
      ),
      child: Center(child: child),
    );
  }
}
