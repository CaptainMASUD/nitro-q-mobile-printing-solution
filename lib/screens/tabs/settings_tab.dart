import 'package:flutter/material.dart';
import '../../services/app_controller.dart';
import '../../theme/app_theme.dart';
import '../../widgets/app_ui_kit.dart';

const _brand = AppColors.brand;

/// Preferences & Settings tab for dark mode, host access, and documentation.
class SettingsTab extends StatelessWidget {
  const SettingsTab({
    super.key,
    required this.controller,
    required this.onOpenPrintHosts,
  });

  final AppController controller;
  final VoidCallback onOpenPrintHosts;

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
        const SizedBox(height: 22),

        const SectionHeader('PRINTING METHODS'),
        _info(
          context,
          'Windows Shared & USB Printers',
          'Pairs securely with your Windows PC over HTTPS so USB-connected printers (including HP LaserJet Pro M12a) print reliably.',
        ),
        _info(
          context,
          'Direct Wi-Fi (IPP)',
          'Prints PDFs directly to Wi-Fi network printers with zero extra computer setup.',
        ),
        _info(
          context,
          'Android System Print',
          'Connects to built-in Android print services and vendor plugins.',
        ),
        const SizedBox(height: 18),

        const SectionHeader('SUPPORTED DOCUMENTS'),
        _info(
          context,
          'PDF • JPG • PNG',
          'PDF files print at full vector quality. Photos scale cleanly to A4.',
        ),
        _info(
          context,
          'TXT • CSV • DOCX',
          'Automatically converted to PDF. For complex layouts or Bengali text, export as PDF first.',
        ),
        const SizedBox(height: 18),

        const SectionHeader('PRIVACY & CREDENTIALS'),
        _info(
          context,
          'Encrypted On-Device Vault',
          'Pairing tokens and printer passwords stay encrypted in your phone\'s secure keystore. Zero cloud tracking.',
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
              'UNIVERSAL PRINT  •  v2.0.0',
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

  Widget _info(BuildContext context, String title, String description) {
    final colors = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: isDark ? const Color(0xFF131926) : Colors.white,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(
            color: isDark
                ? Colors.white.withValues(alpha: 0.08)
                : Colors.black.withValues(alpha: 0.06),
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13),
            ),
            const SizedBox(height: 5),
            Text(
              description,
              style: TextStyle(
                color: colors.onSurfaceVariant,
                height: 1.4,
                fontSize: 12,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
