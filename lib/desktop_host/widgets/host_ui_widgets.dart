import 'dart:convert';
import 'package:flutter/material.dart';
import '../../theme/app_theme.dart';
import '../../widgets/app_glass_popup.dart';
import '../../widgets/app_transitions.dart';
import '../../widgets/app_ui_kit.dart';
import '../models/host_models.dart';
import '../utils/desktop_pdf_converter.dart';

class HostMetricTile extends StatelessWidget {
  const HostMetricTile({
    super.key,
    required this.icon,
    required this.label,
    required this.value,
    required this.subtitle,
    required this.accentColor,
    this.onTap,
  });

  final IconData icon;
  final String label;
  final String value;
  final String subtitle;
  final Color accentColor;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final colors = Theme.of(context).colorScheme;

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(20),
      child: AppSurfaceCard(
        padding: const EdgeInsets.all(16),
        borderRadius: 20,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: accentColor.withValues(alpha: isDark ? 0.20 : 0.11),
                    borderRadius: BorderRadius.circular(13),
                  ),
                  child: Icon(icon, size: 20, color: accentColor),
                ),
                const Spacer(),
                if (onTap != null)
                  Icon(
                    Icons.arrow_forward_ios_rounded,
                    size: 13,
                    color: colors.onSurfaceVariant.withValues(alpha: 0.6),
                  ),
              ],
            ),
            const SizedBox(height: 14),
            Text(
              value,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 24,
                fontWeight: FontWeight.w800,
                letterSpacing: -0.5,
                color: colors.onSurface,
              ),
            ),
            const SizedBox(height: 3),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: colors.onSurface,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              subtitle,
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
    );
  }
}

class HostStatusBadge extends StatelessWidget {
  const HostStatusBadge({
    super.key,
    required this.label,
    required this.color,
    this.icon,
  });

  final String label;
  final Color color;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: isDark ? 0.22 : 0.12),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(
          color: color.withValues(alpha: isDark ? 0.42 : 0.26),
          width: 1.0,
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 13, color: color),
            const SizedBox(width: 5),
          ],
          Text(
            label,
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w700,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}

class HostQrPreview extends StatelessWidget {
  const HostQrPreview({
    super.key,
    required this.base64Png,
    this.size = 180,
  });

  final String base64Png;
  final double size;

  @override
  Widget build(BuildContext context) {
    Widget inner;
    if (base64Png.isNotEmpty) {
      try {
        final bytes = base64Decode(base64Png);
        inner = ClipRRect(
          borderRadius: BorderRadius.circular(12),
          child: Image.memory(
            bytes,
            width: size,
            height: size,
            fit: BoxFit.contain,
            gaplessPlayback: true,
          ),
        );
      } catch (_) {
        inner = _fallback(size);
      }
    } else {
      inner = _fallback(size);
    }

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(24),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF737DAF).withValues(alpha: 0.20),
            blurRadius: 18,
            offset: const Offset(6, 9),
          ),
          BoxShadow(
            color: const Color(0xFF737DAF).withValues(alpha: 0.07),
            blurRadius: 6,
            offset: const Offset(2, 3),
          ),
        ],
      ),
      child: inner,
    );
  }

  Widget _fallback(double size) {
    return SizedBox(
      width: size,
      height: size,
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            Icons.qr_code_2_rounded,
            size: size * 0.46,
            color: AppColors.brand.withValues(alpha: 0.5),
          ),
          const SizedBox(height: 6),
          const Text(
            'Generating QR...',
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
              color: Color(0xFF64748B),
            ),
          ),
        ],
      ),
    );
  }
}

String formatHostBytes(int bytes) {
  if (bytes <= 0) return '0 B';
  if (bytes < 1024) return '$bytes B';
  if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
  return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
}

String formatHostDateTime(DateTime? dt) {
  if (dt == null) return '—';
  final local = dt.toLocal();
  String two(int n) => n.toString().padLeft(2, '0');
  return '${local.year}-${two(local.month)}-${two(local.day)} ${two(local.hour)}:${two(local.minute)}';
}

String formatSpacedPin(String pin) {
  final clean = pin.trim();
  if (clean.length == 8) {
    return '${clean.substring(0, 4)} ${clean.substring(4)}';
  }
  return clean;
}

Color hostJobStatusColor(String status) {
  switch (status.toLowerCase()) {
    case 'completed':
    case 'senttoprinter':
      return AppColors.success;
    case 'printing':
    case 'processing':
      return AppColors.brand;
    case 'queued':
    case 'scheduled':
    case 'paused':
      return AppColors.warning;
    case 'failed':
    case 'cancelled':
      return AppColors.danger;
    default:
      return const Color(0xFF64748B);
  }
}

Future<void> showHostFolderBrowserDialog(
  BuildContext context, {
  required String folderName,
  required String rootPath,
  required Future<List<HostFolderItem>> Function(String rootPath, String subPath)
      onLoadEntries,
  Future<void> Function({
    required String fullPath,
    required String fileName,
    required int sizeBytes,
  })? onPrintFile,
  VoidCallback? onOpenExplorer,
}) async {
  var currentSubPath = '';
  var loading = true;
  String? errorMsg;
  List<HostFolderItem> entries = const [];

  Future<void> load(StateSetter setModalState, String sub) async {
    setModalState(() {
      loading = true;
      errorMsg = null;
      currentSubPath = sub;
    });
    try {
      final list = await onLoadEntries(rootPath, sub);
      setModalState(() {
        entries = list;
        loading = false;
      });
    } catch (e) {
      setModalState(() {
        errorMsg = e.toString().replaceFirst('Exception: ', '');
        loading = false;
      });
    }
  }

  var initialized = false;

  await AppModal.showSmoothDialog<void>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setModalState) {
        if (!initialized) {
          initialized = true;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            load(setModalState, '');
          });
        }
        final colors = Theme.of(ctx).colorScheme;
        final parts = currentSubPath
            .split('/')
            .where((p) => p.isNotEmpty)
            .toList();

        return AppGlassDialog(
          title: folderName,
          subtitle: currentSubPath.isEmpty
              ? rootPath
              : '$rootPath\\${currentSubPath.replaceAll('/', '\\')}',
          icon: Icons.folder_open_rounded,
          accentColor: AppColors.brand,
          maxWidth: 620,
          content: SizedBox(
            height: 380,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (parts.isNotEmpty) ...[
                  Row(
                    children: [
                      OutlinedButton.icon(
                        onPressed: loading
                            ? null
                            : () {
                                final next = parts.length <= 1
                                    ? ''
                                    : parts
                                        .sublist(0, parts.length - 1)
                                        .join('/');
                                load(setModalState, next);
                              },
                        icon: const Icon(Icons.arrow_back_rounded, size: 15),
                        label: const Text('Up One Level'),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          '/${parts.join(' / ')}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                ],
                Expanded(
                  child: loading
                      ? const Center(child: CircularProgressIndicator())
                      : errorMsg != null
                          ? Center(
                              child: Text(
                                errorMsg!,
                                textAlign: TextAlign.center,
                                style: const TextStyle(color: AppColors.danger),
                              ),
                            )
                          : entries.isEmpty
                              ? Center(
                                  child: Text(
                                    'This folder has no files or subfolders.',
                                    style: TextStyle(
                                        color: colors.onSurfaceVariant),
                                  ),
                                )
                              : ListView.separated(
                                  itemCount: entries.length,
                                  separatorBuilder: (_, __) => Divider(
                                    height: 1,
                                    color: colors.outlineVariant
                                        .withValues(alpha: 0.35),
                                  ),
                                  itemBuilder: (_, i) {
                                    final item = entries[i];
                                    return ListTile(
                                      dense: true,
                                      contentPadding:
                                          const EdgeInsets.symmetric(
                                              horizontal: 6, vertical: 2),
                                      leading: Icon(
                                        item.isDirectory
                                            ? Icons.folder_rounded
                                            : _desktopFileIcon(item.extension),
                                        color: item.isDirectory
                                            ? AppColors.warning
                                            : AppColors.brand,
                                      ),
                                      title: Text(
                                        item.name,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          fontWeight: FontWeight.w700,
                                          fontSize: 13,
                                        ),
                                      ),
                                      subtitle: Text(
                                        item.isDirectory
                                            ? 'Folder'
                                            : '${formatHostBytes(item.sizeBytes)} • ${formatHostDateTime(item.lastModifiedUtc)}',
                                        style: TextStyle(
                                          fontSize: 11.5,
                                          color: colors.onSurfaceVariant,
                                        ),
                                      ),
                                      trailing: item.isDirectory
                                          ? const Icon(
                                              Icons.chevron_right_rounded,
                                              size: 18)
                                          : (onPrintFile != null &&
                                                  DesktopPdfConverter
                                                      .isSupportedExtension(
                                                          item.extension))
                                              ? OutlinedButton.icon(
                                                  style:
                                                      OutlinedButton.styleFrom(
                                                    visualDensity:
                                                        VisualDensity.compact,
                                                    padding: const EdgeInsets
                                                        .symmetric(
                                                      horizontal: 10,
                                                      vertical: 6,
                                                    ),
                                                  ),
                                                  onPressed: () {
                                                    final normalizedRoot =
                                                        rootPath.endsWith(
                                                                    '\\') ||
                                                                rootPath
                                                                    .endsWith(
                                                                        '/')
                                                            ? rootPath
                                                                .substring(
                                                                    0,
                                                                    rootPath
                                                                            .length -
                                                                        1)
                                                            : rootPath;
                                                    final relWin = item
                                                        .relativePath
                                                        .replaceAll('/', '\\');
                                                    final fullPath =
                                                        '$normalizedRoot\\$relWin';
                                                    Navigator.of(ctx).pop();
                                                    onPrintFile(
                                                      fullPath: fullPath,
                                                      fileName: item.name,
                                                      sizeBytes: item.sizeBytes,
                                                    );
                                                  },
                                                  icon: const Icon(
                                                    Icons.print_rounded,
                                                    size: 14,
                                                  ),
                                                  label: const Text('Print'),
                                                )
                                              : null,
                                      onTap: item.isDirectory
                                          ? () => load(
                                              setModalState, item.relativePath)
                                          : null,
                                    );
                                  },
                                ),
                ),
              ],
            ),
          ),
          actions: Row(
            children: [
              if (onOpenExplorer != null) ...[
                OutlinedButton.icon(
                  onPressed: onOpenExplorer,
                  icon: const Icon(Icons.open_in_new_rounded, size: 15),
                  label: const Text('Open in Explorer'),
                ),
                const Spacer(),
              ] else
                const Spacer(),
              FilledButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: const Text('Close'),
              ),
            ],
          ),
        );
      },
    ),
  );
}

IconData _desktopFileIcon(String ext) {
  switch (ext.toLowerCase()) {
    case 'pdf':
      return Icons.picture_as_pdf_rounded;
    case 'doc':
    case 'docx':
    case 'txt':
      return Icons.description_rounded;
    case 'xls':
    case 'xlsx':
    case 'csv':
      return Icons.table_chart_rounded;
    case 'png':
    case 'jpg':
    case 'jpeg':
    case 'webp':
      return Icons.image_rounded;
    default:
      return Icons.insert_drive_file_rounded;
  }
}
