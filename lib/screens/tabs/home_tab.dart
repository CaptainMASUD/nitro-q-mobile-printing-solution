import 'package:flutter/material.dart';
import '../../models/print_record.dart';
import '../../models/printer_device.dart';
import '../../services/app_controller.dart';
import '../../services/document_service.dart';
import '../../theme/app_theme.dart';
import '../../widgets/app_transitions.dart';
import '../../widgets/nitro_mobile_artwork.dart';

const _brand = AppColors.brand;

/// Clean soft-neumorphic NitroQ mobile home screen matching the PRINT DESTINATION,
/// Quick tools, and Print activity composition.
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
    this.onScanQr,
    this.onPauseJob,
    this.onResumeJob,
    this.onOpenLiveSheet,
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
  final VoidCallback? onScanQr;
  final Future<void> Function(PrintRecord record)? onPauseJob;
  final Future<void> Function(PrintRecord record)? onResumeJob;
  final ValueChanged<String?>? onOpenLiveSheet;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final printers = controller.sortedPrinters;
    final activePrinter = controller.defaultPrinter ??
        (printers.isNotEmpty ? printers.first : null);
    final history = controller.history;
    final screenWidth = MediaQuery.sizeOf(context).width;
    final horizontalPadding =
        screenWidth < 360 ? 14.0 : (screenWidth < 400 ? 18.0 : 20.0);

    return RefreshIndicator(
      onRefresh: onRefreshStatuses,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: EdgeInsets.fromLTRB(
          horizontalPadding,
          8,
          horizontalPadding,
          118,
        ),
        children: [
          _buildPrintDestinationHero(
            context,
            activePrinter: activePrinter,
            printers: printers,
            isDark: isDark,
            colors: colors,
          ),
          if (selected != null) ...[
            const SizedBox(height: 16),
            _buildSelectedDocCard(selected!, isDark, colors),
          ],
          const SizedBox(height: 22),

          Text(
            'Quick tools',
            style: TextStyle(
              fontSize: 19.5,
              fontWeight: FontWeight.w800,
              letterSpacing: -0.4,
              color: colors.onSurface,
            ),
          ),
          const SizedBox(height: 12),
          _buildQuickToolsRow(isDark),
          const SizedBox(height: 24),

          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Flexible(
                child: Text(
                  'Print activity',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 19.5,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.4,
                    color: colors.onSurface,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              InkWell(
                onTap: () => onSwitchTab(2),
                borderRadius: BorderRadius.circular(10),
                child: const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        'View all',
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w700,
                          color: _brand,
                        ),
                      ),
                      SizedBox(width: 3),
                      Icon(
                        Icons.north_east_rounded,
                        size: 16,
                        color: _brand,
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (history.isEmpty)
            _buildEmptyPrintActivityCard(isDark, colors)
          else
            for (final record in history.take(4)) ...[
              _buildPrintActivityRow(
                context,
                record: record,
                isDark: isDark,
                colors: colors,
              ),
              const SizedBox(height: 10),
            ],
        ],
      ),
    );
  }

  Widget _buildPrintDestinationHero(
    BuildContext context, {
    required PrinterDevice? activePrinter,
    required List<PrinterDevice> printers,
    required bool isDark,
    required ColorScheme colors,
  }) {
    final bool? online = activePrinter != null
        ? controller.printerOnlineStatus[activePrinter.id]
        : null;
    final health = activePrinter != null
        ? controller.printerHealth[activePrinter.id]
        : null;

    final String printerTitle = activePrinter?.name ?? 'Add a printer';
    final Color statusColor;

    if (activePrinter == null) {
      statusColor = colors.onSurfaceVariant.withValues(alpha: 0.55);
    } else if (online == false) {
      statusColor = AppColors.danger;
    } else if (health?.hasCriticalFault == true) {
      statusColor = AppColors.warning;
    } else {
      statusColor = const Color(0xFF18C97E);
    }

    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(28),
        border: Border.all(
          color: AppColors.cardBorder(isDark),
          width: 0.9,
        ),
        boxShadow: isDark
            ? AppColors.subtleShadows(true)
            : [
                BoxShadow(
                  color: const Color(0xFF6B7AA8).withValues(alpha: 0.20),
                  blurRadius: 20,
                  offset: const Offset(6, 10),
                ),
              ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(28),
        child: CustomPaint(
          painter: _HeroWaveBackgroundPainter(isDark: isDark),
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(
              onTap: () => _openPrinterPickerSheet(context, printers),
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final maxW = constraints.maxWidth;
                  final isCompact = maxW < 340;
                  final artSize =
                      isCompact ? 106.0 : (maxW > 440 ? 156.0 : 134.0);
                  final rightPad = artSize - (isCompact ? 12.0 : 6.0);

                  return Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Stack(
                        clipBehavior: Clip.none,
                        children: [
                          Positioned(
                            right: isCompact ? -6 : 2,
                            bottom: 0,
                            top: 4,
                            child: Center(
                              child: Stack(
                                alignment: Alignment.center,
                                children: [
                                  Positioned(
                                    bottom: 6,
                                    child: Container(
                                      width: artSize * 0.78,
                                      height: 16,
                                      decoration: BoxDecoration(
                                        borderRadius:
                                            BorderRadius.circular(999),
                                        gradient: RadialGradient(
                                          colors: [
                                            const Color(0xFF1E3A8A).withValues(
                                              alpha: isDark ? 0.42 : 0.16,
                                            ),
                                            Colors.transparent,
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),
                                  MobileHeroPrinterArtwork(size: artSize),
                                ],
                              ),
                            ),
                          ),
                          Padding(
                            padding: EdgeInsets.fromLTRB(
                              isCompact ? 16 : 20,
                              14,
                              rightPad,
                              10,
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                FittedBox(
                                  fit: BoxFit.scaleDown,
                                  alignment: Alignment.centerLeft,
                                  child: Text(
                                    'Print anywhere\non your network',
                                    style: TextStyle(
                                      fontSize: isCompact ? 17.5 : 20.5,
                                      fontWeight: FontWeight.w800,
                                      letterSpacing: -0.65,
                                      height: 1.08,
                                      color: isDark
                                          ? const Color(0xFFF4F7FF)
                                          : const Color(0xFF06123E),
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 5),
                                Text(
                                  'Wi-Fi, Windows PC & USB',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: isCompact ? 11.5 : 12.5,
                                    fontWeight: FontWeight.w500,
                                    letterSpacing: -0.1,
                                    color: isDark
                                        ? const Color(0xFFB4C5EE)
                                        : const Color(0xFF3E4F7A),
                                  ),
                                ),
                                const SizedBox(height: 10),
                                TappableScale(
                                  scale: 0.96,
                                  child: Container(
                                    decoration: BoxDecoration(
                                      gradient: const LinearGradient(
                                        begin: Alignment.topLeft,
                                        end: Alignment.bottomRight,
                                        colors: [
                                          Color(0xFF0D56DF),
                                          Color(0xFF003EB8),
                                        ],
                                      ),
                                      borderRadius: BorderRadius.circular(999),
                                      boxShadow: [
                                        BoxShadow(
                                          color: const Color(0xFF0040C0)
                                              .withValues(alpha: 0.28),
                                          blurRadius: 12,
                                          offset: const Offset(0, 5),
                                        ),
                                      ],
                                    ),
                                    child: Material(
                                      type: MaterialType.transparency,
                                      child: InkWell(
                                        borderRadius:
                                            BorderRadius.circular(999),
                                        onTap: busy ? null : onPickFile,
                                        child: Padding(
                                          padding: EdgeInsets.symmetric(
                                            horizontal: isCompact ? 12 : 15,
                                            vertical: isCompact ? 7.5 : 8.5,
                                          ),
                                          child: Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              Icon(
                                                Icons.add_rounded,
                                                size: isCompact ? 16 : 18,
                                                color: Colors.white,
                                              ),
                                              const SizedBox(width: 5),
                                              Flexible(
                                                child: Text(
                                                  'Choose Document',
                                                  maxLines: 1,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                  style: TextStyle(
                                                    fontSize: isCompact
                                                        ? 12.0
                                                        : 13.0,
                                                    fontWeight: FontWeight.w700,
                                                    letterSpacing: -0.1,
                                                    color: Colors.white,
                                                  ),
                                                ),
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
                      ),
                      Container(
                        margin: EdgeInsets.fromLTRB(
                          isCompact ? 10 : 14,
                          0,
                          isCompact ? 10 : 14,
                          10,
                        ),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 11,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: isDark
                              ? Colors.white.withValues(alpha: 0.08)
                              : Colors.white.withValues(alpha: 0.68),
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(
                            color: isDark
                                ? Colors.white.withValues(alpha: 0.10)
                                : Colors.white.withValues(alpha: 0.90),
                            width: 0.9,
                          ),
                        ),
                        child: Row(
                          children: [
                            Container(
                              width: 8,
                              height: 8,
                              decoration: BoxDecoration(
                                color: statusColor,
                                shape: BoxShape.circle,
                                boxShadow: [
                                  BoxShadow(
                                    color: statusColor.withValues(alpha: 0.45),
                                    blurRadius: 6,
                                    spreadRadius: 1,
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 7),
                            Expanded(
                              child: Row(
                                children: [
                                  Flexible(
                                    child: Text(
                                      printerTitle,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 12.0,
                                        fontWeight: FontWeight.w700,
                                        color: colors.onSurface,
                                      ),
                                    ),
                                  ),
                                  if (activePrinter != null)
                                    Flexible(
                                      child: Text(
                                        ' • ${online == false ? 'Offline' : (health?.hasCriticalFault == true ? 'Check' : 'Ready')}',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 11.5,
                                          fontWeight: FontWeight.w500,
                                          color: colors.onSurfaceVariant,
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 6),
                            ConstrainedBox(
                              constraints: BoxConstraints(
                                maxWidth: (maxW * 0.42).clamp(80.0, 180.0),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Flexible(
                                    child: Text(
                                      activePrinter == null
                                          ? 'Choose printer'
                                          : 'Change printer',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 12.0,
                                        fontWeight: FontWeight.w700,
                                        color: isDark
                                            ? AppColors.brandSky
                                            : const Color(0xFF0044CC),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 2),
                                  Icon(
                                    Icons.keyboard_arrow_down_rounded,
                                    size: 16,
                                    color: isDark
                                        ? AppColors.brandSky
                                        : const Color(0xFF0044CC),
                                  ),
                                ],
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
          ),
        ),
      ),
    );
  }

  Future<void> _openPrinterPickerSheet(
    BuildContext context,
    List<PrinterDevice> printers,
  ) async {
    if (printers.isEmpty) {
      onSwitchTab(1);
      return;
    }

    await AppModal.showGlassBottomSheet<void>(
      context: context,
      builder: (ctx) {
        final colors = Theme.of(ctx).colorScheme;
        final isDark = Theme.of(ctx).brightness == Brightness.dark;
        return SafeArea(
          top: false,
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 22),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Choose print destination',
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                    color: colors.onSurface,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'Select your default printer for one-tap printing.',
                  style: TextStyle(
                    fontSize: 12.5,
                    color: colors.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 14),
                for (final p in printers) ...[
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(18),
                      onTap: () {
                        controller.setDefaultPrinter(p.id);
                        Navigator.of(ctx).pop();
                      },
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 12,
                        ),
                        decoration: BoxDecoration(
                          color: p.id == controller.defaultPrinterId
                              ? _brand.withValues(alpha: isDark ? 0.22 : 0.09)
                              : (isDark
                                  ? const Color(0xFF171C30)
                                  : const Color(0xFFF6F7FE)),
                          borderRadius: BorderRadius.circular(18),
                          border: Border.all(
                            color: p.id == controller.defaultPrinterId
                                ? _brand.withValues(alpha: 0.45)
                                : AppColors.cardBorder(isDark),
                          ),
                        ),
                        child: Row(
                          children: [
                            Container(
                              width: 44,
                              height: 44,
                              decoration: BoxDecoration(
                                color: (p.isIpp ? _brand : AppColors.windowsBlue)
                                    .withValues(alpha: isDark ? 0.20 : 0.11),
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(
                                  color: AppColors.cardBorder(isDark),
                                  width: 0.85,
                                ),
                              ),
                              child: Center(
                                child: MobilePrinterClayIcon(
                                  kind: p.isIpp
                                      ? MobilePrinterIconKind.printerDeviceIpp
                                      : MobilePrinterIconKind.printerDeviceWindows,
                                  size: 32,
                                ),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    p.name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w700,
                                      fontSize: 14,
                                    ),
                                  ),
                                  Text(
                                    p.isIpp
                                        ? 'Wi-Fi IPP • ${p.host}'
                                        : 'Windows PC • ${p.host}',
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      color: colors.onSurfaceVariant,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            if (p.id == controller.defaultPrinterId)
                              const Icon(
                                Icons.check_circle_rounded,
                                color: _brand,
                                size: 22,
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: 6),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () {
                          Navigator.of(ctx).pop();
                          onSwitchTab(1);
                        },
                        icon: const MobilePrinterClayIcon(
                          kind: MobilePrinterIconKind.printerDeviceIpp,
                          size: 20,
                        ),
                        label: const Text('All Printers'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: FilledButton.icon(
                        onPressed: () {
                          Navigator.of(ctx).pop();
                          if (onScanQr != null) {
                            onScanQr!();
                          } else {
                            onAddWindowsPrinter();
                          }
                        },
                        icon: const MobileButtonClayBadge(
                          child: MobileHostClayIcon(
                            kind: MobileHostIconKind.qrScan,
                            size: 16,
                          ),
                        ),
                        label: const Text('Scan QR'),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildQuickToolsRow(bool isDark) {
    final hasFileAccess = controller.hosts.any((h) => h.hasFileAccess);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: MobileQuickToolTile(
            kind: MobileQuickToolKind.files,
            label: 'Files',
            onTap: () {
              if (!busy) onPickFile();
            },
          ),
        ),
        Expanded(
          child: MobileQuickToolTile(
            kind: MobileQuickToolKind.photos,
            label: 'Photos',
            onTap: () {
              if (!busy) onPickPhotos();
            },
          ),
        ),
        Expanded(
          child: MobileQuickToolTile(
            kind: MobileQuickToolKind.pcFolders,
            label: 'PC folders',
            badgeDot: hasFileAccess,
            onTap: () {
              if (busy) return;
              if (onOpenSharedFiles != null) {
                onOpenSharedFiles!();
              } else {
                onSwitchTab(1);
              }
            },
          ),
        ),
        Expanded(
          child: MobileQuickToolTile(
            kind: MobileQuickToolKind.scanQr,
            label: 'Scan QR',
            onTap: () {
              if (busy) return;
              if (onScanQr != null) {
                onScanQr!();
              } else {
                onSwitchTab(1);
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  onDiscoverScan();
                });
              }
            },
          ),
        ),
      ],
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
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: isDark
              ? const [Color(0xFF212842), Color(0xFF1B2138)]
              : const [Color(0xFFF6F7FE), Color(0xFFEEF0FA)],
        ),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: AppColors.cardBorder(isDark), width: 0.9),
        boxShadow: AppColors.subtleShadows(isDark),
      ),
      child: Column(
        children: [
          Row(
            children: [
              MobileDocTypeBadge(fileName: doc.name, size: 46),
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
                        fontSize: 14.5,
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
                  const MobileHostClayIcon(
                    kind: MobileHostIconKind.toastWarning,
                    size: 18,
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
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: busy ? null : onPreview,
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(0, 44),
                    shape: const StadiumBorder(),
                  ),
                  icon: const Icon(Icons.visibility_outlined, size: 18),
                  label: const Text('Preview'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Container(
                  height: 44,
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [Color(0xFF38A4FF), Color(0xFF1E4EEB)],
                    ),
                    borderRadius: BorderRadius.circular(999),
                    boxShadow: [
                      BoxShadow(
                        color: _brand.withValues(alpha: 0.28),
                        blurRadius: 12,
                        offset: const Offset(0, 5),
                      ),
                    ],
                  ),
                  child: Material(
                    type: MaterialType.transparency,
                    child: InkWell(
                      borderRadius: BorderRadius.circular(999),
                      onTap: busy ? null : onShowPrintOptions,
                      child: const Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          MobileButtonClayBadge(
                            child: MobilePrinterClayIcon(
                              kind: MobilePrinterIconKind.printerDeviceIpp,
                              size: 15,
                            ),
                          ),
                          SizedBox(width: 8),
                          Text(
                            'Print now',
                            style: TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.w700,
                              fontSize: 13.5,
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
        ],
      ),
    );
  }

  Widget _buildPrintActivityRow(
    BuildContext context, {
    required PrintRecord record,
    required bool isDark,
    required ColorScheme colors,
  }) {
    final active = record.isActiveQueueItem;
    final paused = record.isPaused;
    final pctInt = record.effectiveProgressPercent;
    final double? pct = pctInt != null ? pctInt / 100.0 : null;

    final String subtitleText;
    if (active) {
      if (record.pageCount > 0) {
        subtitleText =
            '${paused ? 'Paused' : 'Printing'} • ${record.pagesPrinted} of ${record.pageCount} pages';
      } else {
        subtitleText =
            '${record.normalizedStatusLabel} • ${record.destination}';
      }
    } else {
      subtitleText = _formatRelativeDate(record.date);
    }

    return TappableScale(
      scale: 0.985,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(22),
          onTap: () {
            if (active && onOpenLiveSheet != null) {
              onOpenLiveSheet!(record.id);
            } else {
              onSwitchTab(2);
            }
          },
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: isDark
                    ? const [Color(0xFF212842), Color(0xFF1B2138)]
                    : const [Color(0xFFF6F7FE), Color(0xFFEEF0FA)],
              ),
              borderRadius: BorderRadius.circular(22),
              border: Border.all(
                color: AppColors.cardBorder(isDark),
                width: 0.9,
              ),
              boxShadow: AppColors.subtleShadows(isDark),
            ),
            child: Row(
              children: [
                MobileDocTypeBadge(fileName: record.fileName, size: 46),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        record.fileName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          letterSpacing: -0.2,
                          color: colors.onSurface,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        subtitleText,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12.5,
                          color: colors.onSurfaceVariant,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                      if (active) ...[
                        const SizedBox(height: 8),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(999),
                          child: LinearProgressIndicator(
                            value: pct,
                            minHeight: 5.5,
                            backgroundColor: isDark
                                ? Colors.white.withValues(alpha: 0.12)
                                : const Color(0xFFD8E4FC),
                            valueColor: const AlwaysStoppedAnimation<Color>(
                              _brand,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                if (active)
                  InkWell(
                    borderRadius: BorderRadius.circular(999),
                    onTap: () {
                      if (paused) {
                        if (record.canResume && onResumeJob != null) {
                          onResumeJob!(record);
                        } else if (onOpenLiveSheet != null) {
                          onOpenLiveSheet!(record.id);
                        }
                      } else {
                        if (record.canPause && onPauseJob != null) {
                          onPauseJob!(record);
                        } else if (onOpenLiveSheet != null) {
                          onOpenLiveSheet!(record.id);
                        }
                      }
                    },
                    child: Container(
                      width: 36,
                      height: 36,
                      decoration: BoxDecoration(
                        color: isDark
                            ? _brand.withValues(alpha: 0.28)
                            : const Color(0xFFDFEAFF),
                        shape: BoxShape.circle,
                      ),
                      child: Icon(
                        paused ? Icons.play_arrow_rounded : Icons.pause_rounded,
                        size: 19,
                        color: isDark ? AppColors.brandSky : _brand,
                      ),
                    ),
                  )
                else
                  _buildStatusPill(record, isDark),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildStatusPill(PrintRecord record, bool isDark) {
    final bool failed = record.isFailed || record.isCancelled;
    final Color color =
        failed ? AppColors.danger : const Color(0xFF16A34A);
    final IconData icon =
        failed ? Icons.close_rounded : Icons.check_rounded;
    final String label = failed ? record.status : 'Printed';

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 24,
          height: 24,
          decoration: BoxDecoration(
            color: color.withValues(alpha: isDark ? 0.24 : 0.14),
            shape: BoxShape.circle,
          ),
          child: Icon(icon, size: 14, color: color),
        ),
        const SizedBox(width: 6),
        Text(
          label,
          style: TextStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.w600,
            color: color,
          ),
        ),
      ],
    );
  }

  Widget _buildEmptyPrintActivityCard(bool isDark, ColorScheme colors) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: isDark
              ? const [Color(0xFF212842), Color(0xFF1B2138)]
              : const [Color(0xFFF6F7FE), Color(0xFFEEF0FA)],
        ),
        borderRadius: BorderRadius.circular(26),
        border: Border.all(color: AppColors.cardBorder(isDark), width: 0.9),
        boxShadow: AppColors.subtleShadows(isDark),
      ),
      child: Column(
        children: [
          const MobileEmptyPrinterArtwork(size: 86),
          const SizedBox(height: 10),
          Text(
            'No print jobs yet',
            style: TextStyle(
              fontSize: 15.5,
              fontWeight: FontWeight.w700,
              color: colors.onSurface,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'Tap Files, Photos, or + below to start printing.',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 12.5,
              color: colors.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }

  static String _formatRelativeDate(DateTime dt) {
    final local = dt.toLocal();
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final date = DateTime(local.year, local.month, local.day);
    final diff = today.difference(date).inDays;

    final hour24 = local.hour;
    final hour12 = hour24 == 0 ? 12 : (hour24 > 12 ? hour24 - 12 : hour24);
    final min = local.minute.toString().padLeft(2, '0');
    final amPm = hour24 >= 12 ? 'PM' : 'AM';

    if (diff == 0) return 'Today, $hour12:$min $amPm';
    if (diff == 1) return 'Yesterday';
    return '${local.day.toString().padLeft(2, '0')}/${local.month.toString().padLeft(2, '0')}/${local.year}';
  }
}

/// Renders the soft ice-blue gradient and curved translucent wave ribbons
/// behind the 3D wireless printer illustration on the Home hero banner.
class _HeroWaveBackgroundPainter extends CustomPainter {
  const _HeroWaveBackgroundPainter({required this.isDark});

  final bool isDark;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final rect = Offset.zero & size;

    // 1. Soft diagonal ice-blue / deep-indigo base gradient
    final basePaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: isDark
            ? const [
                Color(0xFF151F3E),
                Color(0xFF192954),
                Color(0xFF1F3878),
              ]
            : const [
                Color(0xFFF3F6FF),
                Color(0xFFE7EEFF),
                Color(0xFFD6E4FF),
              ],
        stops: const [0.0, 0.54, 1.0],
      ).createShader(rect);
    canvas.drawRect(rect, basePaint);

    // 2. Primary sweeping S-curve wave ribbon from upper-right down to bottom-mid
    final wave1 = Path()
      ..moveTo(w * 0.96, 0)
      ..cubicTo(
        w * 0.74,
        h * 0.14,
        w * 0.55,
        h * 0.34,
        w * 0.44,
        h * 0.74,
      )
      ..quadraticBezierTo(w * 0.40, h * 0.90, w * 0.36, h)
      ..lineTo(w, h)
      ..lineTo(w, 0)
      ..close();

    canvas.drawPath(
      wave1,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topRight,
          end: Alignment.bottomLeft,
          colors: isDark
              ? [
                  const Color(0xFF2B52B8).withValues(alpha: 0.34),
                  const Color(0xFF1D367A).withValues(alpha: 0.16),
                ]
              : [
                  const Color(0xFFB5CFFF).withValues(alpha: 0.52),
                  const Color(0xFFDCE8FF).withValues(alpha: 0.30),
                ],
        ).createShader(rect),
    );

    // Glossy edge highlight along the leading S-curve
    final wave1Edge = Path()
      ..moveTo(w * 0.96, 0)
      ..cubicTo(
        w * 0.74,
        h * 0.14,
        w * 0.55,
        h * 0.34,
        w * 0.44,
        h * 0.74,
      )
      ..quadraticBezierTo(w * 0.40, h * 0.90, w * 0.36, h);

    canvas.drawPath(
      wave1Edge,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6
        ..color = Colors.white.withValues(alpha: isDark ? 0.12 : 0.82),
    );

    // 3. Secondary deeper curved sheen tucked behind the printer right edge
    final wave2 = Path()
      ..moveTo(w, h * 0.08)
      ..cubicTo(
        w * 0.78,
        h * 0.24,
        w * 0.65,
        h * 0.52,
        w * 0.54,
        h,
      )
      ..lineTo(w, h)
      ..close();

    canvas.drawPath(
      wave2,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: isDark
              ? [
                  const Color(0xFF3666D6).withValues(alpha: 0.28),
                  const Color(0xFF1A2F6E).withValues(alpha: 0.12),
                ]
              : [
                  const Color(0xFF9AC0FF).withValues(alpha: 0.38),
                  const Color(0xFFC5DBFF).withValues(alpha: 0.26),
                ],
        ).createShader(rect),
    );
  }

  @override
  bool shouldRepaint(covariant _HeroWaveBackgroundPainter oldDelegate) =>
      oldDelegate.isDark != isDark;
}
