import 'dart:io' show Platform;
import 'package:flutter/material.dart';
import '../../config/app_release_config.dart';
import '../../services/app_controller.dart';
import '../../services/app_update_service.dart';
import '../../services/shared_intent_service.dart';
import '../../theme/app_theme.dart';
import '../../utils/host_pairing_helper.dart';
import '../../widgets/app_transitions.dart';
import '../../widgets/app_ui_kit.dart';
import '../../widgets/app_update_dialog.dart';
import '../../widgets/nitro_mobile_artwork.dart';
import '../../widgets/shadcn_controls.dart';

const _brand = AppColors.brand;

/// Preferences & Settings tab combining NitroQ soft-neumorphic cards,
/// custom 3D illustrative clay icons, and crisp shadcn/ui controls.
class SettingsTab extends StatefulWidget {
  const SettingsTab({
    super.key,
    required this.controller,
    required this.onOpenPrintHosts,
    this.onOpenSystemPrintSettings,
    this.onCheckForUpdates,
  });

  final AppController controller;
  final VoidCallback onOpenPrintHosts;
  final VoidCallback? onOpenSystemPrintSettings;
  final VoidCallback? onCheckForUpdates;

  @override
  State<SettingsTab> createState() => _SettingsTabState();
}

class _SettingsTabState extends State<SettingsTab> {
  bool _hasFilePin = false;
  bool _biometricsAvailable = false;
  bool _biometricsEnabled = true;
  bool _checkingUpdates = false;

  @override
  void initState() {
    super.initState();
    _loadSecurityPrefs();
  }

  Future<void> _loadSecurityPrefs() async {
    try {
      final hasPin = await widget.controller.fileSecurity.hasFilePin();
      final bioAvail =
          await widget.controller.fileSecurity.isBiometricsAvailable();
      final bioEnabled =
          await widget.controller.fileSecurity.isBiometricsEnabled();
      if (!mounted) return;
      setState(() {
        _hasFilePin = hasPin;
        _biometricsAvailable = bioAvail;
        _biometricsEnabled = bioEnabled;
      });
    } catch (_) {}
  }

  Future<void> _manageFilePin() async {
    final fileHost =
        widget.controller.hosts.where((h) => h.hasFileAccess).firstOrNull;
    final updated = await HostPairingHelper.promptSetFilePin(
      context,
      widget.controller,
      host: fileHost,
      isSyncingExisting: _hasFilePin,
    );
    if (!updated || !mounted) return;
    await _loadSecurityPrefs();
    if (!mounted) return;
    showNitroToast(context, 'File Access PIN saved securely.');
  }

  Future<void> _handleCheckUpdates() async {
    if (widget.onCheckForUpdates != null) {
      widget.onCheckForUpdates!();
      return;
    }
    if (_checkingUpdates) return;
    setState(() => _checkingUpdates = true);
    try {
      final service = AppUpdateService();
      final remote = await service.checkForUpdate(ignoreDismissed: true);
      if (!mounted) return;
      if (remote != null) {
        await showUpdateAvailableDialog(
          context,
          release: remote,
          isDesktop: false,
          onLater: () => service.dismissRemoteVersion(remote),
          onDownloadRequested: (_) => showNitroToast(
            context,
            'Update link copied for NitroQ v${remote.version}.',
          ),
        );
      } else {
        showNitroToast(
          context,
          'You are on the latest version (v${AppReleaseConfig.currentVersion}).',
        );
      }
    } finally {
      if (mounted) setState(() => _checkingUpdates = false);
    }
  }

  BoxDecoration _neuCardDecoration(bool isDark, {double radius = 26}) {
    return BoxDecoration(
      gradient: LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: isDark
            ? const [Color(0xFF212B49), Color(0xFF19223B)]
            : const [Color(0xFFF7F9FF), Color(0xFFEEF2FB)],
      ),
      borderRadius: BorderRadius.circular(radius),
      border: Border.all(
        color: AppColors.cardBorder(isDark),
        width: 0.9,
      ),
      boxShadow: AppColors.subtleShadows(isDark),
    );
  }

  Widget _iconCradle(bool isDark, Widget child) {
    return Container(
      width: 44,
      height: 44,
      decoration: BoxDecoration(
        color: isDark
            ? Colors.white.withValues(alpha: 0.06)
            : const Color(0xFFE7EEFC).withValues(alpha: 0.85),
        borderRadius: BorderRadius.circular(15),
        border: Border.all(
          color: AppColors.cardBorder(isDark),
          width: 0.85,
        ),
      ),
      child: Center(child: child),
    );
  }

  Widget _cardDivider(bool isDark) {
    return Divider(
      height: 1,
      thickness: 1,
      indent: 72,
      color: isDark
          ? Colors.white.withValues(alpha: 0.07)
          : const Color(0xFFDDE5F6),
    );
  }

  @override
  Widget build(BuildContext context) {
    final controller = widget.controller;
    final colors = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final screenW = MediaQuery.sizeOf(context).width;
    final horizontalPad = screenW < 360 ? 14.0 : 20.0;

    return ListView(
      padding: EdgeInsets.fromLTRB(horizontalPad, 10, horizontalPad, 118),
      children: [
        Text(
          'Preferences',
          style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                fontWeight: FontWeight.w800,
                letterSpacing: -0.5,
                color: colors.onSurface,
              ),
        ),
        const SizedBox(height: 16),

        // Official NitroQ Brand & Encryption Overview Banner (matching Desktop Settings)
        Container(
          padding: const EdgeInsets.all(16),
          decoration: _neuCardDecoration(isDark, radius: 26),
          child: Row(
            children: [
              _iconCradle(
                isDark,
                ClipRRect(
                  borderRadius: BorderRadius.circular(10),
                  child: Image.asset(
                    'assets/logos/nitroq_logo_starting.png',
                    width: 30,
                    height: 30,
                    fit: BoxFit.contain,
                    errorBuilder: (_, __, ___) => const Icon(
                      Icons.print_rounded,
                      color: _brand,
                      size: 22,
                    ),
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
                          child: Container(
                            padding: isDark
                                ? const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 3,
                                  )
                                : EdgeInsets.zero,
                            decoration: isDark
                                ? BoxDecoration(
                                    color: Colors.white.withValues(alpha: 0.94),
                                    borderRadius: BorderRadius.circular(8),
                                  )
                                : null,
                            child: Image.asset(
                              'assets/logos/nitroq_logo_inside.png',
                              height: 19,
                              fit: BoxFit.contain,
                              errorBuilder: (_, __, ___) => const Text(
                                'NitroQ',
                                style: TextStyle(
                                  fontWeight: FontWeight.w800,
                                  fontSize: 15,
                                ),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        const ShadBadge(
                          label: 'Local TLS',
                          accent: AppColors.success,
                          icon: Icons.verified_user_rounded,
                        ),
                      ],
                    ),
                    const SizedBox(height: 5),
                    Text(
                      'v2.0.0 • Wi-Fi & PC Printing',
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
            ],
          ),
        ),
        const SizedBox(height: 20),

        const SectionHeader('APPEARANCE'),
        Container(
          decoration: _neuCardDecoration(isDark),
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(
              borderRadius: BorderRadius.circular(26),
              onTap: () => controller.setDarkMode(!controller.darkMode),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 14,
                ),
                child: Row(
                  children: [
                    _iconCradle(
                      isDark,
                      MobileSettingsClayIcon(
                        kind: MobileSettingsIconKind.themeSunMoon,
                        size: 30,
                        isDark: isDark,
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Text(
                        'Dark theme',
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 14,
                          color: colors.onSurface,
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    ShadSwitch(
                      value: controller.darkMode,
                      semanticsLabel: 'Dark theme',
                      onChanged: controller.setDarkMode,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 20),

        const SectionHeader('SERVERS & HOSTS'),
        Container(
          decoration: _neuCardDecoration(isDark),
          child: Column(
            children: [
              TappableScale(
                scale: 0.985,
                child: Material(
                  type: MaterialType.transparency,
                  child: InkWell(
                    borderRadius: (Platform.isAndroid ||
                            widget.onOpenSystemPrintSettings != null)
                        ? const BorderRadius.vertical(top: Radius.circular(26))
                        : BorderRadius.circular(26),
                    onTap: widget.onOpenPrintHosts,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 14,
                      ),
                      child: Row(
                        children: [
                          _iconCradle(
                            isDark,
                            const MobileSettingsClayIcon(
                              kind: MobileSettingsIconKind.windowsHosts,
                              size: 30,
                            ),
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Windows Print Hosts',
                                  style: TextStyle(
                                    fontWeight: FontWeight.w700,
                                    fontSize: 14,
                                    color: colors.onSurface,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  controller.hosts.isEmpty
                                      ? 'Pair a Windows PC'
                                      : '${controller.hosts.length} connected',
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: colors.onSurfaceVariant,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          ShadBadge(
                            label: controller.hosts.isEmpty
                                ? 'Pair'
                                : '${controller.hosts.length}',
                            accent: isDark ? AppColors.brandSky : _brand,
                          ),
                          const SizedBox(width: 6),
                          Icon(
                            Icons.chevron_right_rounded,
                            size: 20,
                            color: colors.onSurfaceVariant,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              if (Platform.isAndroid ||
                  widget.onOpenSystemPrintSettings != null) ...[
                _cardDivider(isDark),
                TappableScale(
                  scale: 0.985,
                  child: Material(
                    type: MaterialType.transparency,
                    child: InkWell(
                      borderRadius: const BorderRadius.vertical(
                        bottom: Radius.circular(26),
                      ),
                      onTap: widget.onOpenSystemPrintSettings ??
                          () => SharedIntentService.openSystemPrintSettings(),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 14,
                        ),
                        child: Row(
                          children: [
                            _iconCradle(
                              isDark,
                              const MobileSettingsClayIcon(
                                kind: MobileSettingsIconKind.systemPrint,
                                size: 30,
                              ),
                            ),
                            const SizedBox(width: 14),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'Print from Gmail, Chrome & Files',
                                    style: TextStyle(
                                      fontWeight: FontWeight.w700,
                                      fontSize: 14,
                                      color: colors.onSurface,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    'System Print Service & Share',
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: colors.onSurfaceVariant,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 8),
                            Icon(
                              Icons.open_in_new_rounded,
                              size: 18,
                              color: colors.onSurfaceVariant,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 20),

        const SectionHeader('PRINT QUEUE & RETRY'),
        Container(
          decoration: _neuCardDecoration(isDark),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Material(
                type: MaterialType.transparency,
                child: InkWell(
                  borderRadius: controller.autoRetryEnabled
                      ? const BorderRadius.vertical(top: Radius.circular(26))
                      : BorderRadius.circular(26),
                  onTap: () => controller.saveJobSettings(
                    autoRetryEnabled: !controller.autoRetryEnabled,
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 14,
                    ),
                    child: Row(
                      children: [
                        _iconCradle(
                          isDark,
                          const MobileSettingsClayIcon(
                            kind: MobileSettingsIconKind.autoRetry,
                            size: 30,
                          ),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Auto-retry safe failures',
                                style: TextStyle(
                                  fontWeight: FontWeight.w700,
                                  fontSize: 14,
                                  color: colors.onSurface,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                'Retry failed jobs automatically',
                                style: TextStyle(
                                  fontSize: 11.5,
                                  color: colors.onSurfaceVariant,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 10),
                        ShadSwitch(
                          value: controller.autoRetryEnabled,
                          semanticsLabel: 'Auto-retry safe failures',
                          onChanged: (v) => controller.saveJobSettings(
                            autoRetryEnabled: v,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              if (controller.autoRetryEnabled) ...[
                _cardDivider(isDark),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      final textScale =
                          MediaQuery.textScalerOf(context).scale(1.0);
                      final stackVertically =
                          constraints.maxWidth < 330 || textScale > 1.15;

                      final attemptsSelect = ShadSelect<int>(
                        label: 'Max retry attempts',
                        isExpanded: true,
                        compact: true,
                        prefixIcon: Icons.repeat_rounded,
                        value: controller.maxRetryAttempts,
                        items: const [
                          ShadSelectItem(value: 1, label: '1 attempt'),
                          ShadSelectItem(value: 2, label: '2 attempts'),
                          ShadSelectItem(value: 3, label: '3 attempts'),
                          ShadSelectItem(value: 5, label: '5 attempts'),
                        ],
                        onChanged: (n) => controller.saveJobSettings(
                          maxRetryAttempts: n,
                        ),
                      );

                      final intervalSelect = ShadSelect<int>(
                        label: 'Retry interval',
                        isExpanded: true,
                        compact: true,
                        prefixIcon: Icons.timer_outlined,
                        value: controller.retryIntervalSeconds,
                        items: const [
                          ShadSelectItem(value: 10, label: '10 seconds'),
                          ShadSelectItem(value: 15, label: '15 seconds'),
                          ShadSelectItem(value: 30, label: '30 seconds'),
                          ShadSelectItem(value: 60, label: '60 seconds'),
                        ],
                        onChanged: (s) => controller.saveJobSettings(
                          retryIntervalSeconds: s,
                        ),
                      );

                      if (stackVertically) {
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            attemptsSelect,
                            const SizedBox(height: 12),
                            intervalSelect,
                          ],
                        );
                      }

                      return Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(child: attemptsSelect),
                          const SizedBox(width: 12),
                          Expanded(child: intervalSelect),
                        ],
                      );
                    },
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 20),

        const SectionHeader('SYSTEM & PRIVACY'),
        Container(
          decoration: _neuCardDecoration(isDark),
          child: Column(
            children: [
              _compactRow(
                context,
                isDark: isDark,
                icon: const MobileSettingsClayIcon(
                  kind: MobileSettingsIconKind.formatsDoc,
                  size: 28,
                ),
                title: 'Supported formats',
                subtitle: 'PDF, Images, Office, Text',
              ),
              _cardDivider(isDark),
              _compactRow(
                context,
                isDark: isDark,
                icon: const MobileSettingsClayIcon(
                  kind: MobileSettingsIconKind.networkModes,
                  size: 28,
                ),
                title: 'Printing modes',
                subtitle: 'Agent HTTPS, Wi-Fi IPP, Android',
              ),
              _cardDivider(isDark),
              _compactRow(
                context,
                isDark: isDark,
                icon: const MobileSettingsClayIcon(
                  kind: MobileSettingsIconKind.privacyShield,
                  size: 28,
                ),
                title: 'On-device vault',
                subtitle: 'Encrypted locally on device',
              ),
              _cardDivider(isDark),
              Material(
                type: MaterialType.transparency,
                child: InkWell(
                  onTap: _manageFilePin,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 13,
                    ),
                    child: Row(
                      children: [
                        _iconCradle(
                          isDark,
                          const MobileFileClayIcon(
                            kind: MobileFileIconKind.fileLock,
                            size: 28,
                          ),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                _hasFilePin
                                    ? 'Change File Access PIN'
                                    : 'Set File Access PIN',
                                style: TextStyle(
                                  fontWeight: FontWeight.w700,
                                  fontSize: 13.5,
                                  color: colors.onSurface,
                                ),
                              ),
                              const SizedBox(height: 1.5),
                              Text(
                                _hasFilePin
                                    ? '4–8 digit secondary PIN active'
                                    : 'Protect authorized PC folders',
                                style: TextStyle(
                                  fontSize: 11.5,
                                  color: colors.onSurfaceVariant,
                                ),
                              ),
                            ],
                          ),
                        ),
                        Icon(
                          Icons.chevron_right_rounded,
                          size: 20,
                          color: colors.onSurfaceVariant,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              if (_biometricsAvailable) ...[
                _cardDivider(isDark),
                Material(
                  type: MaterialType.transparency,
                  child: InkWell(
                    onTap: () async {
                      final next = !_biometricsEnabled;
                      await widget.controller.fileSecurity
                          .setBiometricsEnabled(next);
                      if (mounted) setState(() => _biometricsEnabled = next);
                    },
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 13,
                      ),
                      child: Row(
                        children: [
                          _iconCradle(
                            isDark,
                            const MobileFileClayIcon(
                              kind: MobileFileIconKind.securityShield,
                              size: 28,
                            ),
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Biometric folder unlock',
                                  style: TextStyle(
                                    fontWeight: FontWeight.w700,
                                    fontSize: 13.5,
                                    color: colors.onSurface,
                                  ),
                                ),
                                const SizedBox(height: 1.5),
                                Text(
                                  'Use fingerprint or face unlock',
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    color: colors.onSurfaceVariant,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          ShadSwitch(
                            value: _biometricsEnabled,
                            semanticsLabel: 'Biometric folder unlock',
                            onChanged: (next) async {
                              await widget.controller.fileSecurity
                                  .setBiometricsEnabled(next);
                              if (mounted) {
                                setState(() => _biometricsEnabled = next);
                              }
                            },
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
              _cardDivider(isDark),
              Material(
                type: MaterialType.transparency,
                child: InkWell(
                  borderRadius: const BorderRadius.vertical(
                    bottom: Radius.circular(26),
                  ),
                  onTap: _checkingUpdates ? null : _handleCheckUpdates,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 13,
                    ),
                    child: Row(
                      children: [
                        _iconCradle(
                          isDark,
                          const MobileHostClayIcon(
                            kind: MobileHostIconKind.systemUpdate,
                            size: 28,
                          ),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Check for Updates',
                                style: TextStyle(
                                  fontWeight: FontWeight.w700,
                                  fontSize: 13.5,
                                  color: colors.onSurface,
                                ),
                              ),
                              const SizedBox(height: 1.5),
                              Text(
                                _checkingUpdates
                                    ? 'Checking GitHub Releases...'
                                    : 'Installed v${AppReleaseConfig.currentVersion}',
                                style: TextStyle(
                                  fontSize: 11.5,
                                  color: colors.onSurfaceVariant,
                                ),
                              ),
                            ],
                          ),
                        ),
                        Icon(
                          Icons.chevron_right_rounded,
                          size: 20,
                          color: colors.onSurfaceVariant,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 24),

        Center(
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
            decoration: BoxDecoration(
              color: isDark
                  ? const Color(0xFF19223B)
                  : const Color(0xFFE7EEFC),
              borderRadius: BorderRadius.circular(999),
              border: Border.all(
                color: AppColors.cardBorder(isDark),
                width: 0.9,
              ),
              boxShadow: AppColors.subtleShadows(isDark),
            ),
            child: Text(
              'NITROQ  •  v2.0.0',
              style: TextStyle(
                fontSize: 11,
                letterSpacing: 1.2,
                fontWeight: FontWeight.w800,
                color: colors.onSurfaceVariant,
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _compactRow(
    BuildContext context, {
    required bool isDark,
    required Widget icon,
    required String title,
    required String subtitle,
  }) {
    final colors = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
      child: Row(
        children: [
          _iconCradle(isDark, icon),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 13.5,
                    color: colors.onSurface,
                  ),
                ),
                const SizedBox(height: 1.5),
                Text(
                  subtitle,
                  style: TextStyle(
                    fontSize: 11.5,
                    color: colors.onSurfaceVariant,
                    height: 1.3,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
