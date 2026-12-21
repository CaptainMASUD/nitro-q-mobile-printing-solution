import 'package:flutter/material.dart';
import '../../models/printer_device.dart';
import '../../services/app_controller.dart';
import '../../services/document_service.dart';
import '../../theme/app_theme.dart';
import '../../widgets/app_action_menu.dart';
import '../../widgets/app_transitions.dart';

const _brand = AppColors.brand;

/// Home dashboard tab displaying quick actions, recent printers, selected
/// document banner, and entry points for picking documents or photo batches.
class HomeTab extends StatelessWidget {
  const HomeTab({
    super.key,
    required this.controller,
    required this.selected,
    required this.busy,
    required this.onRefreshStatuses,
    required this.onPickFile,
    required this.onPickPhotos,
    required this.onClearSelected,
    required this.onPreview,
    required this.onShowPrintOptions,
    required this.onSwitchTab,
    required this.onDiscoverScan,
    required this.onAddWindowsPrinter,
    required this.onEditPrinter,
    required this.onPrintTestPage,
    required this.onDeletePrinter,
    this.onOpenSharedFiles,
  });

  final AppController controller;
  final SelectedDocument? selected;
  final bool busy;
  final Future<void> Function() onRefreshStatuses;
  final VoidCallback onPickFile;
  final VoidCallback onPickPhotos;
  final VoidCallback onClearSelected;
  final VoidCallback onPreview;
  final VoidCallback onShowPrintOptions;
  final ValueChanged<int> onSwitchTab;
  final VoidCallback onDiscoverScan;
  final VoidCallback onAddWindowsPrinter;
  final void Function(PrinterDevice p) onEditPrinter;
  final void Function(PrinterDevice p) onPrintTestPage;
  final Future<void> Function(PrinterDevice p) onDeletePrinter;
  final VoidCallback? onOpenSharedFiles;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final printers = controller.sortedPrinters;
    final screenWidth = MediaQuery.sizeOf(context).width;
    final horizontalPadding =
        screenWidth < 360 ? 14.0 : (screenWidth < 400 ? 18.0 : 20.0);

    return RefreshIndicator(
      onRefresh: onRefreshStatuses,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding:
            EdgeInsets.fromLTRB(horizontalPadding, 10, horizontalPadding, 24),
        children: [
          _buildHeroBanner(isDark),
          if (selected != null) ...[
            const SizedBox(height: 14),
            _buildSelectedDocCard(selected!, isDark, colors),
          ],
          const SizedBox(height: 20),

          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              const Flexible(
                child: Text(
                  'Quick Actions',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontWeight: FontWeight.w900,
                    fontSize: 18,
                    letterSpacing: -0.3,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  'Get started quickly',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.end,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w500,
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: _buildQuickActionCard(
                    icon: Stack(
                      clipBehavior: Clip.none,
                      children: [
                        const Icon(
                          Icons.desktop_windows_rounded,
                          color: Color(0xFF1A56EE),
                          size: 24,
                        ),
                        Positioned(
                          bottom: -2,
                          right: -3,
                          child: Container(
                            padding: const EdgeInsets.all(1.5),
                            decoration: const BoxDecoration(
                              color: Color(0xFF1A56EE),
                              shape: BoxShape.circle,
                            ),
                            child: const Icon(
                              Icons.add_rounded,
                              size: 9,
                              color: Colors.white,
                            ),
                          ),
                        ),
                      ],
                    ),
                    iconBg: const Color(0xFFE8F1FD),
                    title: 'Add Windows\nShared Printer',
                    onTap: onAddWindowsPrinter,
                    isDark: isDark,
                    colors: colors,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _buildQuickActionCard(
                    icon: const Icon(
                      Icons.print_rounded,
                      color: Color(0xFF7C3AED),
                      size: 24,
                    ),
                    iconBg: const Color(0xFFEDE9FE),
                    title: 'My Printers',
                    subtitle: 'Manage & view',
                    onTap: () => onSwitchTab(1),
                    isDark: isDark,
                    colors: colors,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _buildQuickActionCard(
                    icon: const Icon(
                      Icons.search_rounded,
                      color: Color(0xFF16A34A),
                      size: 24,
                    ),
                    iconBg: const Color(0xFFDCFCE7),
                    title: 'Find Printers\nNearby',
                    subtitle: 'Discover on Wi-Fi',
                    onTap: () {
                      onSwitchTab(1);
                      WidgetsBinding.instance.addPostFrameCallback((_) {
                        onDiscoverScan();
                      });
                    },
                    isDark: isDark,
                    colors: colors,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 24),

          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              const Flexible(
                child: Text(
                  'Recent Printers',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontWeight: FontWeight.w900,
                    fontSize: 18,
                    letterSpacing: -0.3,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              InkWell(
                onTap: () => onSwitchTab(1),
                borderRadius: BorderRadius.circular(8),
                child: const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        'View All',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w800,
                          color: _brand,
                        ),
                      ),
                      SizedBox(width: 2),
                      Icon(Icons.chevron_right_rounded, size: 16, color: _brand),
                    ],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (printers.isNotEmpty)
            for (final p in printers.take(3)) ...[
              _buildRecentPrinterCard(p, isDark, colors),
              const SizedBox(height: 10),
            ]
          else ...[
            _buildRecentPrinterEmptyState(isDark, colors),
            const SizedBox(height: 10),
          ],

          const SizedBox(height: 6),
          _buildPrintDocumentsBanner(isDark, colors),
          const SizedBox(height: 10),
          _buildMultiPhotoBanner(isDark, colors),
          if (onOpenSharedFiles != null) ...[
            const SizedBox(height: 10),
            _buildSharedFilesBanner(isDark, colors),
          ],
        ],
      ),
    );
  }

  Widget _buildHeroBanner(bool isDark) {
    return Container(
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFF154EE5), Color(0xFF2566F8), Color(0xFF3886FB)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(24),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF154EE5).withValues(alpha: 0.35),
            blurRadius: 18,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(24),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final maxWidth = constraints.maxWidth;
            final isCompact = maxWidth < 360;
            final illustrationWidth = isCompact ? 104.0 : 124.0;
            final textRightPadding = illustrationWidth + 6.0;

            return Stack(
              clipBehavior: Clip.none,
              children: [
                Positioned(
                  right: -20,
                  bottom: -30,
                  child: Container(
                    width: 170,
                    height: 170,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: Colors.white.withValues(alpha: 0.08),
                    ),
                  ),
                ),
                Positioned(
                  right: 40,
                  top: -20,
                  child: Container(
                    width: 100,
                    height: 100,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: Colors.white.withValues(alpha: 0.06),
                    ),
                  ),
                ),
                Positioned(
                  right: 6,
                  top: 10,
                  bottom: 10,
                  child: Center(
                    child: SizedBox(
                      width: illustrationWidth,
                      child: const FittedBox(
                        fit: BoxFit.contain,
                        child: HeroPrinterIllustration(),
                      ),
                    ),
                  ),
                ),
                Padding(
                  padding: EdgeInsets.fromLTRB(16, 18, textRightPadding, 18),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        'Print anywhere\non your network',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: isCompact ? 19 : 21,
                          fontWeight: FontWeight.w900,
                          height: 1.18,
                          letterSpacing: -0.3,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'Wi-Fi, Windows PC & USB printers in one tap.',
                        style: TextStyle(
                          color: Colors.white.withValues(alpha: 0.88),
                          fontSize: isCompact ? 11 : 12,
                          height: 1.35,
                        ),
                      ),
                      const SizedBox(height: 16),
                      TappableScale(
                        scale: 0.96,
                        child: Material(
                          color: Colors.transparent,
                          child: InkWell(
                            onTap: busy ? null : onPickFile,
                            borderRadius: BorderRadius.circular(24),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 8.5,
                              ),
                              decoration: BoxDecoration(
                                color: Colors.white,
                                borderRadius: BorderRadius.circular(24),
                                boxShadow: AppColors.subtleShadows(false),
                              ),
                              child: const FittedBox(
                                fit: BoxFit.scaleDown,
                                alignment: Alignment.centerLeft,
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      Icons.add_rounded,
                                      size: 16,
                                      color: Color(0xFF154EE5),
                                    ),
                                    SizedBox(width: 5),
                                    Text(
                                      'Choose Document',
                                      style: TextStyle(
                                        color: Color(0xFF154EE5),
                                        fontWeight: FontWeight.w800,
                                        fontSize: 12.5,
                                      ),
                                    ),
                                    SizedBox(width: 6),
                                    Icon(
                                      Icons.chevron_right_rounded,
                                      size: 16,
                                      color: Color(0xFF154EE5),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _buildQuickActionCard({
    required Widget icon,
    required Color iconBg,
    required String title,
    String? subtitle,
    required VoidCallback onTap,
    required bool isDark,
    required ColorScheme colors,
  }) {
    return TappableScale(
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(20),
          child: Container(
            constraints: const BoxConstraints(minHeight: 128),
            padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 6),
            decoration: BoxDecoration(
              color: AppColors.cardFill(isDark),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(
                color: AppColors.cardBorder(isDark),
              ),
              boxShadow: AppColors.subtleShadows(isDark),
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    color: iconBg,
                    borderRadius: BorderRadius.circular(15),
                  ),
                  child: Center(child: icon),
                ),
                const SizedBox(height: 10),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    title,
                    textAlign: TextAlign.center,
                    maxLines: 2,
                    style: const TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 12,
                      height: 1.2,
                    ),
                  ),
                ),
                if (subtitle != null) ...[
                  const SizedBox(height: 3),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      subtitle,
                      textAlign: TextAlign.center,
                      maxLines: 1,
                      style: TextStyle(
                        fontSize: 10,
                        color: colors.onSurfaceVariant,
                        fontWeight: FontWeight.w500,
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

  Widget _buildRecentPrinterCard(
    PrinterDevice p,
    bool isDark,
    ColorScheme colors,
  ) {
    final isDefault = p.id == controller.defaultPrinterId;
    final isOnline = controller.printerOnlineStatus[p.id];
    final health = controller.printerHealth[p.id];
    final statusColor = switch (isOnline) {
      true => health?.hasCriticalFault == true
          ? AppColors.warning
          : const Color(0xFF16A34A),
      false => colors.error,
      null => colors.outline.withValues(alpha: 0.45),
    };
    final subtitleText = health?.hasCriticalFault == true
        ? (health!.primaryAlertMessage ?? 'Printer attention required')
        : (health != null && health.activeJobs > 0
            ? '${p.isIpp ? 'IPP' : 'Windows'} • ${health.activeJobs} active'
            : (p.groupName.trim().isNotEmpty
                ? '${p.isIpp ? 'IPP' : 'Windows'} • ${p.groupName}'
                : (p.isIpp ? 'IPP (Network)' : 'Windows SMB')));

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: () => onEditPrinter(p),
        borderRadius: BorderRadius.circular(18),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: isDark ? const Color(0xFF131926) : Colors.white,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
              color: isDark
                  ? Colors.white.withValues(alpha: 0.08)
                  : Colors.black.withValues(alpha: 0.06),
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: isDark ? 0.2 : 0.03),
                blurRadius: 8,
                offset: const Offset(0, 2),
              ),
            ],
          ),
          child: Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color:
                      isDark ? const Color(0xFF1E283D) : const Color(0xFFF1F5F9),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(
                  p.isIpp ? Icons.print_rounded : Icons.desktop_windows_rounded,
                  color: p.isIpp ? _brand : const Color(0xFF0078D4),
                  size: 20,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      p.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 13.5,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Row(
                      children: [
                        Container(
                          width: 7,
                          height: 7,
                          decoration: BoxDecoration(
                            color: statusColor,
                            shape: BoxShape.circle,
                          ),
                        ),
                        const SizedBox(width: 5),
                        Expanded(
                          child: Text(
                            subtitleText,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 11,
                              color: health?.hasCriticalFault == true
                                  ? AppColors.warning
                                  : colors.onSurfaceVariant,
                              fontWeight: health?.hasCriticalFault == true
                                  ? FontWeight.w700
                                  : FontWeight.w500,
                            ),
                          ),
                        ),
                        const SizedBox(width: 4),
                        Tooltip(
                          message: p.isFavorite ? 'Remove favorite' : 'Favorite',
                          child: InkWell(
                            borderRadius: BorderRadius.circular(8),
                            onTap: () => controller.toggleFavorite(p),
                            child: Padding(
                              padding: const EdgeInsets.all(2),
                              child: Icon(
                                p.isFavorite
                                    ? Icons.star_rounded
                                    : Icons.star_outline_rounded,
                                size: 15,
                                color: p.isFavorite
                                    ? AppColors.warning
                                    : colors.outline,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 6),
              if (isDefault)
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                  decoration: BoxDecoration(
                    color: const Color(0xFFDCFCE7),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.check_rounded,
                        size: 12,
                        color: Color(0xFF16A34A),
                      ),
                      SizedBox(width: 3),
                      Text(
                        'Default',
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w800,
                          color: Color(0xFF16A34A),
                        ),
                      ),
                    ],
                  ),
                )
              else
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                  decoration: BoxDecoration(
                    color: isDark
                        ? const Color(0xFF1E293B)
                        : const Color(0xFFF1F5F9),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Text(
                    isOnline == true ? 'Online' : 'Offline',
                    style: TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w600,
                      color: isOnline == true
                          ? const Color(0xFF16A34A)
                          : colors.onSurfaceVariant,
                    ),
                  ),
                ),
              const SizedBox(width: 5),
              AppActionMenuButton<String>(
                compact: true,
                menuTitle: p.name,
                menuSubtitle:
                    p.isIpp ? 'IPP • ${p.host}:${p.port}' : 'Windows • ${p.host}',
                menuIcon: p.isIpp ? Icons.wifi_rounded : Icons.print_rounded,
                menuAccent: p.isIpp ? _brand : AppColors.windowsBlue,
                items: buildPrinterMenuItems(isDefault: isDefault),
                onSelected: (action) {
                  switch (action) {
                    case 'default':
                      controller.setDefaultPrinter(p.id);
                      break;
                    case 'edit':
                      onEditPrinter(p);
                      break;
                    case 'test_page':
                      onPrintTestPage(p);
                      break;
                    case 'delete':
                      onDeletePrinter(p);
                      break;
                  }
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildRecentPrinterEmptyState(bool isDark, ColorScheme colors) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF131926) : Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: isDark
              ? Colors.white.withValues(alpha: 0.08)
              : Colors.black.withValues(alpha: 0.06),
        ),
      ),
      child: Row(
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: const Color(0xFFE8F1FD),
              borderRadius: BorderRadius.circular(12),
            ),
            child: const Icon(Icons.print_outlined, color: _brand, size: 22),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'No printers saved yet',
                  style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13.5),
                ),
                const SizedBox(height: 2),
                Text(
                  'Add a Windows PC printer or search Wi-Fi',
                  style:
                      TextStyle(fontSize: 11.5, color: colors.onSurfaceVariant),
                ),
              ],
            ),
          ),
          TextButton(
            onPressed: () => onSwitchTab(1),
            child:
                const Text('Add', style: TextStyle(fontWeight: FontWeight.w800)),
          ),
        ],
      ),
    );
  }

  Widget _buildSelectedDocCard(
    SelectedDocument doc,
    bool isDark,
    ColorScheme colors,
  ) {
    final warning = DocumentService.inspectDocumentWarning(doc);

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF131926) : Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: isDark
              ? Colors.white.withValues(alpha: 0.08)
              : Colors.black.withValues(alpha: 0.06),
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.2 : 0.03),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        children: [
          Row(
            children: [
              Container(
                width: 46,
                height: 46,
                decoration: BoxDecoration(
                  color: doc.extension == 'pdf'
                      ? const Color(0xFFEF4444).withValues(alpha: 0.12)
                      : _brand.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Icon(
                  doc.isPhotoBatch
                      ? Icons.photo_library_rounded
                      : (doc.extension == 'pdf'
                          ? Icons.picture_as_pdf_rounded
                          : Icons.description_rounded),
                  color:
                      doc.extension == 'pdf' ? const Color(0xFFEF4444) : _brand,
                  size: 24,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      doc.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 14,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${doc.typeLabel} • ${(doc.sizeBytes / 1024).toStringAsFixed(1)} KB',
                      style: TextStyle(
                        fontSize: 12,
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              IconButton(
                onPressed: onClearSelected,
                icon: const Icon(Icons.close_rounded, size: 20),
                tooltip: 'Remove selection',
              ),
            ],
          ),
          if (warning != null) ...[
            const SizedBox(height: 10),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
              decoration: BoxDecoration(
                color: const Color(0xFFF59E0B)
                    .withValues(alpha: isDark ? 0.16 : 0.10),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: const Color(0xFFF59E0B).withValues(alpha: 0.35),
                ),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(
                    Icons.warning_amber_rounded,
                    size: 16,
                    color: Color(0xFFD97706),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      warning,
                      style: TextStyle(
                        fontSize: 11.5,
                        height: 1.3,
                        color: isDark
                            ? const Color(0xFFFCD34D)
                            : const Color(0xFF92400E),
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: busy ? null : onPreview,
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(0, 44),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  icon: const Icon(Icons.visibility_outlined, size: 18),
                  label: const Text('Preview'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: FilledButton.icon(
                  onPressed: busy ? null : onShowPrintOptions,
                  style: FilledButton.styleFrom(
                    minimumSize: const Size(0, 44),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  icon: const Icon(Icons.print_rounded, size: 18),
                  label: const Text('Print now'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildPrintDocumentsBanner(bool isDark, ColorScheme colors) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: busy ? null : onPickFile,
        borderRadius: BorderRadius.circular(20),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          decoration: BoxDecoration(
            color: isDark ? const Color(0xFF141F36) : const Color(0xFFEFF4FE),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: isDark
                  ? Colors.white.withValues(alpha: 0.08)
                  : const Color(0xFF2E4CEE).withValues(alpha: 0.08),
            ),
            boxShadow: [
              BoxShadow(
                color: const Color(0xFF2E4CEE)
                    .withValues(alpha: isDark ? 0.15 : 0.05),
                blurRadius: 10,
                offset: const Offset(0, 3),
              ),
            ],
          ),
          child: Row(
            children: [
              Container(
                width: 46,
                height: 46,
                decoration: BoxDecoration(
                  color:
                      isDark ? const Color(0xFF1E2D4E) : const Color(0xFFDCE7FD),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: const Icon(
                  Icons.description_outlined,
                  color: Color(0xFF1A56EE),
                  size: 24,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Print Documents',
                      style: TextStyle(
                        fontWeight: FontWeight.w900,
                        fontSize: 15,
                        letterSpacing: -0.2,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'PDF, DOCX, XLSX, PPTX, Images and more',
                      style: TextStyle(
                        fontSize: 11.5,
                        color: colors.onSurfaceVariant,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ),
              ),
              Container(
                width: 38,
                height: 38,
                decoration: const BoxDecoration(
                  color: Color(0xFF1A56EE),
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  Icons.arrow_forward_rounded,
                  color: Colors.white,
                  size: 18,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildMultiPhotoBanner(bool isDark, ColorScheme colors) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: busy ? null : onPickPhotos,
        borderRadius: BorderRadius.circular(20),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
          decoration: BoxDecoration(
            color: AppColors.cardFill(isDark),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: AppColors.cardBorder(isDark)),
            boxShadow: AppColors.subtleShadows(isDark),
          ),
          child: Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: const Color(0xFF8B5CF6)
                      .withValues(alpha: isDark ? 0.22 : 0.12),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: const Icon(
                  Icons.photo_library_rounded,
                  color: Color(0xFF7C3AED),
                  size: 22,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Print Multiple Photos',
                      style: TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 14.5,
                        letterSpacing: -0.2,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '1, 2, or 4 photos per page grid',
                      style: TextStyle(
                        fontSize: 11.5,
                        color: colors.onSurfaceVariant,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ),
              ),
              Icon(
                Icons.chevron_right_rounded,
                color: colors.onSurfaceVariant,
                size: 22,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSharedFilesBanner(bool isDark, ColorScheme colors) {
    final fileHostCount = controller.hosts.where((h) => h.hasFileAccess).length;
    final hasAnyFileAccess = fileHostCount > 0;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: busy ? null : onOpenSharedFiles,
        borderRadius: BorderRadius.circular(20),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
          decoration: BoxDecoration(
            color: AppColors.cardFill(isDark),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: AppColors.cardBorder(isDark)),
            boxShadow: AppColors.subtleShadows(isDark),
          ),
          child: Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: (hasAnyFileAccess
                          ? AppColors.windowsBlue
                          : AppColors.indigoAccent)
                      .withValues(alpha: isDark ? 0.22 : 0.12),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Icon(
                  hasAnyFileAccess
                      ? Icons.folder_shared_rounded
                      : Icons.lock_outline_rounded,
                  color: hasAnyFileAccess
                      ? AppColors.windowsBlue
                      : AppColors.indigoAccent,
                  size: 22,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'PC Shared Folders',
                      style: TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 14.5,
                        letterSpacing: -0.2,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      hasAnyFileAccess
                          ? 'File PIN protected • $fileHostCount authorized PC${fileHostCount == 1 ? '' : 's'}'
                          : 'Print Only mode • Secure File QR required for folders',
                      style: TextStyle(
                        fontSize: 11.5,
                        color: colors.onSurfaceVariant,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ),
              ),
              Icon(
                hasAnyFileAccess
                    ? Icons.chevron_right_rounded
                    : Icons.verified_user_outlined,
                color: colors.onSurfaceVariant,
                size: 22,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Decorative 3D isometric printer graphic displayed on the Home hero card.
class HeroPrinterIllustration extends StatelessWidget {
  const HeroPrinterIllustration({super.key});

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: SizedBox(
        width: 135,
        height: 140,
        child: Stack(
          clipBehavior: Clip.none,
          alignment: Alignment.center,
          children: [
            Positioned(
              top: 0,
              right: 28,
              child: Container(
                padding: const EdgeInsets.all(6),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.18),
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  Icons.wifi_rounded,
                  color: Colors.white,
                  size: 24,
                ),
              ),
            ),
            Positioned(
              bottom: 6,
              right: 0,
              child: SizedBox(
                width: 125,
                height: 105,
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Positioned(
                      top: 18,
                      left: 6,
                      right: 6,
                      height: 58,
                      child: Container(
                        decoration: BoxDecoration(
                          gradient: const LinearGradient(
                            colors: [Color(0xFFFFFFFF), Color(0xFFE2E8F0)],
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                          ),
                          borderRadius: BorderRadius.circular(12),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withValues(alpha: 0.28),
                              blurRadius: 10,
                              offset: const Offset(0, 5),
                            ),
                          ],
                        ),
                        child: Stack(
                          children: [
                            Positioned(
                              top: 0,
                              left: 0,
                              right: 0,
                              height: 16,
                              child: Container(
                                decoration: BoxDecoration(
                                  color: Colors.white.withValues(alpha: 0.8),
                                  borderRadius: const BorderRadius.vertical(
                                    top: Radius.circular(12),
                                  ),
                                ),
                              ),
                            ),
                            Positioned(
                              bottom: 12,
                              left: 14,
                              right: 14,
                              height: 6,
                              child: Container(
                                decoration: BoxDecoration(
                                  color: const Color(0xFF1E293B),
                                  borderRadius: BorderRadius.circular(3),
                                ),
                              ),
                            ),
                            Positioned(
                              bottom: 21,
                              right: 14,
                              child: Container(
                                width: 5,
                                height: 5,
                                decoration: BoxDecoration(
                                  color: const Color(0xFF22C55E),
                                  shape: BoxShape.circle,
                                  boxShadow: [
                                    BoxShadow(
                                      color: const Color(0xFF22C55E)
                                          .withValues(alpha: 0.9),
                                      blurRadius: 4,
                                      spreadRadius: 1,
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    Positioned(
                      top: 2,
                      left: 26,
                      right: 26,
                      height: 24,
                      child: Container(
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: const BorderRadius.vertical(
                            top: Radius.circular(4),
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withValues(alpha: 0.12),
                              blurRadius: 3,
                            ),
                          ],
                        ),
                      ),
                    ),
                    Positioned(
                      bottom: 0,
                      left: 20,
                      width: 74,
                      height: 46,
                      child: Transform(
                        transform: Matrix4.identity()
                          ..setEntry(3, 2, 0.002)
                          ..rotateX(0.28),
                        alignment: Alignment.topCenter,
                        child: Container(
                          padding: const EdgeInsets.all(5),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(4),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withValues(alpha: 0.18),
                                blurRadius: 6,
                                offset: const Offset(0, 3),
                              ),
                            ],
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Container(
                                height: 18,
                                width: double.infinity,
                                decoration: BoxDecoration(
                                  color: const Color(0xFF3B82F6)
                                      .withValues(alpha: 0.15),
                                  borderRadius: BorderRadius.circular(2),
                                ),
                                child: const Icon(
                                  Icons.image_rounded,
                                  size: 12,
                                  color: Color(0xFF2563EB),
                                ),
                              ),
                              const SizedBox(height: 3),
                              Container(
                                height: 2,
                                width: 32,
                                color: const Color(0xFF94A3B8),
                              ),
                              const SizedBox(height: 2),
                              Container(
                                height: 2,
                                width: 50,
                                color: const Color(0xFFCBD5E1),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
