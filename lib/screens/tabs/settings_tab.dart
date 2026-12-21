import 'dart:io' show Platform;
import 'package:flutter/material.dart';
import '../../services/app_controller.dart';
import '../../services/shared_intent_service.dart';
import '../../theme/app_theme.dart';
import '../../widgets/app_ui_kit.dart';

const _brand = AppColors.brand;

/// Preferences & Settings tab for dark mode, host access, and documentation.
class SettingsTab extends StatelessWidget {
  const SettingsTab({
    super.key,
    required this.controller,
    required this.onOpenPrintHosts,
    this.onOpenSystemPrintSettings,
  });

  final AppController controller;
  final VoidCallback onOpenPrintHosts;
  final VoidCallback? onOpenSystemPrintSettings;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 10, 20, 24),
      children: [
        Text(
          'Preferences',
          style: Theme.of(context)
              .textTheme
              .headlineSmall
              ?.copyWith(fontWeight: FontWeight.w900, letterSpacing: -0.5),
        ),
        const SizedBox(height: 4),
        Text(
          'Keep your printing experience simple and private.',
          style: TextStyle(color: colors.onSurfaceVariant, fontSize: 13),
        ),
        const SizedBox(height: 22),

        const SectionHeader('APPEARANCE'),
        Container(
          decoration: BoxDecoration(
            color: isDark ? const Color(0xFF131926) : Colors.white,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: isDark
                  ? Colors.white.withValues(alpha: 0.08)
                  : Colors.black.withValues(alpha: 0.06),
            ),
          ),
          child: Material(
            color: Colors.transparent,
            borderRadius: BorderRadius.circular(20),
            child: SwitchListTile.adaptive(
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 18,
                vertical: 6,
              ),
              secondary: Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: _brand.withValues(alpha: 0.12),
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  Icons.dark_mode_outlined,
                  color: _brand,
                  size: 20,
                ),
              ),
              title: const Text(
                'Dark theme',
                style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
              ),
              subtitle: const Text(
                'Use a high-contrast dark interface',
                style: TextStyle(fontSize: 12),
              ),
              value: controller.darkMode,
              onChanged: controller.setDarkMode,
            ),
          ),
        ),
        const SizedBox(height: 22),

        const SectionHeader('SERVERS & HOSTS'),
        Container(
          decoration: BoxDecoration(
            color: isDark ? const Color(0xFF131926) : Colors.white,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: isDark
                  ? Colors.white.withValues(alpha: 0.08)
                  : Colors.black.withValues(alpha: 0.06),
            ),
          ),
          child: Material(
            color: Colors.transparent,
            borderRadius: BorderRadius.circular(20),
            child: ListTile(
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(20),
              ),
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 18,
                vertical: 8,
              ),
              leading: Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: const Color(0xFF0078D4).withValues(alpha: 0.12),
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  Icons.dns_rounded,
                  color: Color(0xFF0078D4),
                  size: 20,
                ),
              ),
              title: const Text(
                'Windows Print Hosts',
                style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
              ),
              subtitle: Text(
                controller.hosts.isEmpty
                    ? 'Add or pair Windows PCs on Wi-Fi'
                    : '${controller.hosts.length} connected PC${controller.hosts.length == 1 ? '' : 's'}',
                style: const TextStyle(fontSize: 12),
              ),
              trailing: const Icon(Icons.chevron_right_rounded),
              onTap: onOpenPrintHosts,
            ),
          ),
        ),
        if (Platform.isAndroid || onOpenSystemPrintSettings != null) ...[
          const SizedBox(height: 12),
          Container(
            decoration: BoxDecoration(
              color: isDark ? const Color(0xFF131926) : Colors.white,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(
                color: isDark
                    ? Colors.white.withValues(alpha: 0.08)
                    : Colors.black.withValues(alpha: 0.06),
              ),
            ),
            child: Material(
              color: Colors.transparent,
              borderRadius: BorderRadius.circular(20),
              child: ListTile(
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(20),
                ),
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 18,
                  vertical: 8,
                ),
                leading: Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: _brand.withValues(alpha: 0.12),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(
                    Icons.print_rounded,
                    color: _brand,
                    size: 20,
                  ),
                ),
                title: const Text(
                  'Print from Gmail, Chrome & Files',
                  style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
                ),
                subtitle: const Text(
                  'Turn on NitroQ in Android System Printing, or use Share / Open With',
                  style: TextStyle(fontSize: 12),
                ),
                trailing: const Icon(Icons.open_in_new_rounded, size: 18),
                onTap: onOpenSystemPrintSettings ??
                    () => SharedIntentService.openSystemPrintSettings(),
              ),
            ),
          ),
        ],
        const SizedBox(height: 22),

        const SectionHeader('PRINT QUEUE & RETRY'),
        Container(
          decoration: BoxDecoration(
            color: isDark ? const Color(0xFF131926) : Colors.white,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: isDark
                  ? Colors.white.withValues(alpha: 0.08)
                  : Colors.black.withValues(alpha: 0.06),
            ),
          ),
          child: Material(
            color: Colors.transparent,
            borderRadius: BorderRadius.circular(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SwitchListTile.adaptive(
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 18,
                    vertical: 4,
                  ),
                  secondary: Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: AppColors.success.withValues(alpha: 0.12),
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(
                      Icons.autorenew_rounded,
                      color: AppColors.success,
                      size: 20,
                    ),
                  ),
                  title: const Text(
                    'Auto-retry safe failures',
                    style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
                  ),
                  subtitle: const Text(
                    'Retries pre-spool errors; skips uncertain jobs to prevent duplicates',
                    style: TextStyle(fontSize: 11.5),
                  ),
                  value: controller.autoRetryEnabled,
                  onChanged: (v) => controller.saveJobSettings(autoRetryEnabled: v),
                ),
                if (controller.autoRetryEnabled) ...[
                  Divider(
                    height: 1,
                    indent: 58,
                    color: isDark
                        ? Colors.white.withValues(alpha: 0.06)
                        : Colors.black.withValues(alpha: 0.05),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(18, 10, 18, 12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Max retry attempts',
                          style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
                        ),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: [1, 2, 3, 5]
                              .map((n) => ChoiceChip(
                                    label: Text('$n'),
                                    selected: controller.maxRetryAttempts == n,
                                    onSelected: (_) => controller.saveJobSettings(
                                      maxRetryAttempts: n,
                                    ),
                                    visualDensity: VisualDensity.compact,
                                  ))
                              .toList(),
                        ),
                      ],
                    ),
                  ),
                  Divider(
                    height: 1,
                    indent: 58,
                    color: isDark
                        ? Colors.white.withValues(alpha: 0.06)
                        : Colors.black.withValues(alpha: 0.05),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(18, 10, 18, 12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Retry interval',
                          style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
                        ),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: [10, 15, 30, 60]
                              .map((s) => ChoiceChip(
                                    label: Text('${s}s'),
                                    selected: controller.retryIntervalSeconds == s,
                                    onSelected: (_) => controller.saveJobSettings(
                                      retryIntervalSeconds: s,
                                    ),
                                    visualDensity: VisualDensity.compact,
                                  ))
                              .toList(),
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
        const SizedBox(height: 22),

        const SectionHeader('SYSTEM & PRIVACY'),
        Container(
          decoration: BoxDecoration(
            color: isDark ? const Color(0xFF131926) : Colors.white,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: isDark
                  ? Colors.white.withValues(alpha: 0.08)
                  : Colors.black.withValues(alpha: 0.06),
            ),
          ),
          child: Column(
            children: [
              _compactRow(
                context,
                icon: Icons.description_outlined,
                accent: _brand,
                title: 'Supported formats',
                subtitle: 'PDF, JPG/PNG, DOCX, XLSX, HTML, EML, TXT, CSV',
              ),
              Divider(
                height: 1,
                indent: 58,
                color: isDark
                    ? Colors.white.withValues(alpha: 0.06)
                    : Colors.black.withValues(alpha: 0.05),
              ),
              _compactRow(
                context,
                icon: Icons.router_rounded,
                accent: AppColors.windowsBlue,
                title: 'Printing modes',
                subtitle: 'Windows Agent HTTPS, Wi-Fi IPP, Android spooler',
              ),
              Divider(
                height: 1,
                indent: 58,
                color: isDark
                    ? Colors.white.withValues(alpha: 0.06)
                    : Colors.black.withValues(alpha: 0.05),
              ),
              _compactRow(
                context,
                icon: Icons.verified_user_outlined,
                accent: AppColors.success,
                title: 'On-device vault',
                subtitle: 'Tokens and PINs stay encrypted locally; no cloud relay',
              ),
            ],
          ),
        ),
        const SizedBox(height: 24),

        Center(
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
            decoration: BoxDecoration(
              color: isDark ? const Color(0xFF182030) : const Color(0xFFF1F5F9),
              borderRadius: BorderRadius.circular(20),
            ),
            child: Text(
              'NITROQ  •  v2.0.0',
              style: TextStyle(
                fontSize: 11,
                letterSpacing: 1.2,
                fontWeight: FontWeight.w800,
                color: colors.outline,
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _compactRow(
    BuildContext context, {
    required IconData icon,
    required Color accent,
    required String title,
    required String subtitle,
  }) {
    final colors = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
      child: Row(
        children: [
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              color: accent.withValues(alpha: isDark ? 0.2 : 0.11),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(icon, color: accent, size: 18),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5),
                ),
                const SizedBox(height: 1),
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
