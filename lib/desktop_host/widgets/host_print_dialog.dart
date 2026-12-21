import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../../theme/app_theme.dart';
import '../bridge/host_bridge.dart';
import '../models/host_models.dart';
import '../utils/desktop_pdf_converter.dart';
import 'host_ui_widgets.dart';

Future<({String message, bool queued, int? jobId})?> showHostPrintSetupDialog(
  BuildContext context, {
  required HostBridge bridge,
  required List<HostPrinterInfo> printers,
  String? initialPrinterName,
  String? initialFilePath,
  String? initialFileName,
  int initialSizeBytes = 0,
}) async {
  if (printers.isEmpty) {
    return showDialog<({String message, bool queued, int? jobId})>(
      context: context,
      builder: (ctx) => AppGlassDialog(
        title: 'No Printers Found',
        subtitle: 'Connect or install a printer in Windows first, then click Refresh.',
        icon: Icons.print_disabled_rounded,
        accentColor: AppColors.warning,
        maxWidth: 420,
        content: const SizedBox.shrink(),
        actions: Row(
          mainAxisAlignment: MainAxisAlignment.end,
          children: [
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('OK'),
            ),
          ],
        ),
      ),
    );
  }

  final defaultPrinter = printers.firstWhere(
    (p) => p.name == initialPrinterName,
    orElse: () => printers.firstWhere(
      (p) => p.isDefault && !p.isOffline,
      orElse: () => printers.firstWhere(
        (p) => !p.isOffline,
        orElse: () => printers.first,
      ),
    ),
  );

  var selectedPrinter = defaultPrinter.name;
  var filePath = initialFilePath ?? '';
  var fileName = initialFileName ?? '';
  var fileSizeBytes = initialSizeBytes;
  var fileExt = _extOf(fileName.isNotEmpty ? fileName : filePath);

  var copies = 1;
  var landscape = false;
  var paperSize = 'A4';
  var fitToPage = true;
  var customPages = false;
  var pageRangeText = '';
  var priority = 'Normal';
  var scheduleLater = false;
  var scheduleDateTime = DateTime.now().add(const Duration(minutes: 15));

  var submitting = false;
  var statusStep = '';
  String? errorMsg;

  return showDialog<({String message, bool queued, int? jobId})>(
    context: context,
    barrierDismissible: false,
    builder: (ctx) {
      return StatefulBuilder(
        builder: (ctx, setModalState) {
          final colors = Theme.of(ctx).colorScheme;
          final isDark = Theme.of(ctx).brightness == Brightness.dark;
          final activePrinter = printers.firstWhere(
            (p) => p.name == selectedPrinter,
            orElse: () => printers.first,
          );

          Future<void> chooseFile() async {
            setModalState(() => errorMsg = null);
            try {
              final picked = await bridge.pickPrintFile();
              if (picked == null) return;
              setModalState(() {
                filePath = picked.path;
                fileName = picked.fileName;
                fileSizeBytes = picked.sizeBytes;
                fileExt = picked.extension.isNotEmpty
                    ? picked.extension
                    : _extOf(picked.fileName);
              });
            } catch (e) {
              setModalState(() => errorMsg = e.toString());
            }
          }

          Future<void> pickScheduleDateTime() async {
            final now = DateTime.now();
            final pickedDate = await showDatePicker(
              context: ctx,
              initialDate: scheduleDateTime.isAfter(now) ? scheduleDateTime : now,
              firstDate: now,
              lastDate: now.add(const Duration(days: 30)),
            );
            if (pickedDate == null || !ctx.mounted) return;
            final pickedTime = await showTimePicker(
              context: ctx,
              initialTime: TimeOfDay.fromDateTime(scheduleDateTime),
            );
            if (pickedTime == null) return;
            setModalState(() {
              scheduleDateTime = DateTime(
                pickedDate.year,
                pickedDate.month,
                pickedDate.day,
                pickedTime.hour,
                pickedTime.minute,
              );
            });
          }

          Future<void> submitPrint() async {
            if (filePath.isEmpty) {
              setModalState(() => errorMsg = 'Please choose a file from this PC first.');
              return;
            }
            if (!DesktopPdfConverter.isSupportedExtension(fileExt)) {
              setModalState(
                () => errorMsg =
                    '".$fileExt" files cannot be printed yet. Pick a PDF, PNG, JPG, Word (.docx), Excel (.xlsx), or Text file.',
              );
              return;
            }
            if (customPages && pageRangeText.trim().isEmpty) {
              setModalState(() => errorMsg = 'Enter page numbers like 1-3 or 1,4.');
              return;
            }
            if (scheduleLater && !scheduleDateTime.isAfter(DateTime.now())) {
              setModalState(() => errorMsg = 'Scheduled print time must be in the future.');
              return;
            }

            setModalState(() {
              submitting = true;
              errorMsg = null;
              statusStep = fileExt == 'pdf'
                  ? 'Sending PDF to printer...'
                  : 'Preparing pages for printing...';
            });

            try {
              String? pdfBase64;
              var targetDocName = fileName.isNotEmpty ? fileName : 'Desktop Document.pdf';

              if (fileExt != 'pdf') {
                final fileData = await bridge.readLocalFileBytes(filePath);
                if (fileData == null) {
                  throw Exception('Could not read the selected file.');
                }
                final rawBytes = base64Decode(fileData.base64);
                final Uint8List pdfBytes =
                    await DesktopPdfConverter.preparePrintablePdf(
                  fileName: fileData.fileName,
                  bytes: rawBytes,
                  paperSize: paperSize,
                  landscape: landscape,
                  fitToPage: fitToPage,
                );
                pdfBase64 = base64Encode(pdfBytes);
                targetDocName = fileData.fileName;
                if (ctx.mounted) {
                  setModalState(() => statusStep = 'Sending to printer...');
                }
              }

              final result = await bridge.printLocalFile(
                printerName: activePrinter.name,
                filePath: fileExt == 'pdf' ? filePath : null,
                pdfBase64: pdfBase64,
                documentName: targetDocName,
                copies: copies,
                landscape: landscape,
                paperSize: paperSize,
                pageRange: customPages ? pageRangeText.trim() : null,
                fitToPage: fitToPage,
                priority: priority,
                scheduledAt: scheduleLater ? scheduleDateTime : null,
              );

              if (ctx.mounted) {
                Navigator.of(ctx).pop(result);
              }
            } catch (e) {
              if (ctx.mounted) {
                setModalState(() {
                  submitting = false;
                  statusStep = '';
                  errorMsg = e.toString().replaceFirst('Exception: ', '');
                });
              }
            }
          }

          return AppGlassDialog(
            title: 'Print Document',
            subtitle:
                'Choose any document or photo on this PC, adjust print settings, and print directly.',
            icon: Icons.print_rounded,
            accentColor: AppColors.brand,
            maxWidth: 560,
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // 1. File Selection Box
                  Text(
                    '1. DOCUMENT',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.7,
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: isDark
                          ? Colors.white.withValues(alpha: 0.04)
                          : AppColors.brand.withValues(alpha: 0.04),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: filePath.isEmpty
                            ? AppColors.brand.withValues(alpha: 0.35)
                            : colors.outlineVariant.withValues(alpha: 0.6),
                      ),
                    ),
                    child: Row(
                      children: [
                        Container(
                          width: 40,
                          height: 40,
                          decoration: BoxDecoration(
                            color: AppColors.brand.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(11),
                          ),
                          child: Icon(
                            _fileIcon(fileExt),
                            color: AppColors.brand,
                            size: 20,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: filePath.isEmpty
                              ? Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      'No file chosen yet',
                                      style: TextStyle(
                                        fontSize: 13.5,
                                        fontWeight: FontWeight.w700,
                                        color: colors.onSurface,
                                      ),
                                    ),
                                    Text(
                                      'Supports PDF, Photos, Word, Excel & Text',
                                      style: TextStyle(
                                        fontSize: 11.5,
                                        color: colors.onSurfaceVariant,
                                      ),
                                    ),
                                  ],
                                )
                              : Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      fileName,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 13.5,
                                        fontWeight: FontWeight.w800,
                                        color: colors.onSurface,
                                      ),
                                    ),
                                    Text(
                                      fileSizeBytes > 0
                                          ? '${_friendlyType(fileExt)} • ${formatHostBytes(fileSizeBytes)}'
                                          : _friendlyType(fileExt),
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
                        const SizedBox(width: 8),
                        FilledButton.tonalIcon(
                          onPressed: submitting ? null : chooseFile,
                          icon: const Icon(Icons.folder_open_rounded, size: 16),
                          label: Text(filePath.isEmpty ? 'Choose File' : 'Change'),
                        ),
                      ],
                    ),
                  ),

                  const SizedBox(height: 14),

                  // 2. Printer Selection
                  Text(
                    '2. PRINTER',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.7,
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 6),
                  DropdownButtonFormField<String>(
                    initialValue: activePrinter.name,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      isDense: true,
                      prefixIcon: Icon(Icons.print_rounded, size: 18),
                    ),
                    items: printers.map((p) {
                      final statusTag = p.isOffline
                          ? ' (Offline)'
                          : p.isDefault
                              ? ' (Default • Ready)'
                              : ' (Ready)';
                      return DropdownMenuItem(
                        value: p.name,
                        child: Text(
                          '${p.name}$statusTag',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      );
                    }).toList(),
                    onChanged: submitting
                        ? null
                        : (v) {
                            if (v != null) {
                              setModalState(() => selectedPrinter = v);
                            }
                          },
                  ),
                  if (activePrinter.isOffline) ...[
                    const SizedBox(height: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 8),
                      decoration: BoxDecoration(
                        color: AppColors.warning.withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                            color: AppColors.warning.withValues(alpha: 0.3)),
                      ),
                      child: Row(
                        children: [
                          const Icon(Icons.info_outline_rounded,
                              size: 16, color: AppColors.warning),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'This printer appears offline. NitroQ will hold your job and print it automatically once the printer turns back on.',
                              style: TextStyle(
                                fontSize: 11.5,
                                color: colors.onSurface,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],

                  const SizedBox(height: 14),

                  // 3. Print Settings
                  Text(
                    '3. PRINT SETTINGS',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.7,
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 8),

                  // Copies + Orientation row
                  Wrap(
                    spacing: 12,
                    runSpacing: 10,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: colors.outlineVariant),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Padding(
                              padding: EdgeInsets.symmetric(horizontal: 6),
                              child: Text(
                                'Copies',
                                style: TextStyle(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w700),
                              ),
                            ),
                            IconButton(
                              visualDensity: VisualDensity.compact,
                              onPressed: submitting || copies <= 1
                                  ? null
                                  : () => setModalState(() => copies--),
                              icon: const Icon(Icons.remove_rounded, size: 17),
                            ),
                            Text(
                              '$copies',
                              style: const TextStyle(
                                  fontSize: 14, fontWeight: FontWeight.w800),
                            ),
                            IconButton(
                              visualDensity: VisualDensity.compact,
                              onPressed: submitting || copies >= 99
                                  ? null
                                  : () => setModalState(() => copies++),
                              icon: const Icon(Icons.add_rounded, size: 17),
                            ),
                          ],
                        ),
                      ),
                      ChoiceChip(
                        label: const Text('Portrait'),
                        avatar: const Icon(Icons.stay_current_portrait_rounded,
                            size: 16),
                        selected: !landscape,
                        onSelected: submitting
                            ? null
                            : (_) => setModalState(() => landscape = false),
                      ),
                      ChoiceChip(
                        label: const Text('Landscape'),
                        avatar: const Icon(
                            Icons.stay_current_landscape_rounded,
                            size: 16),
                        selected: landscape,
                        onSelected: submitting
                            ? null
                            : (_) => setModalState(() => landscape = true),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),

                  // Paper Size & Scaling row
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final sz in const ['A4', 'Letter', 'Legal'])
                        ChoiceChip(
                          label: Text(sz),
                          selected: paperSize == sz,
                          onSelected: submitting
                              ? null
                              : (_) => setModalState(() => paperSize = sz),
                        ),
                      FilterChip(
                        label: const Text('Fit to Page'),
                        selected: fitToPage,
                        onSelected: submitting
                            ? null
                            : (v) => setModalState(() => fitToPage = v),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),

                  // Pages & Priority
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      ChoiceChip(
                        label: const Text('All Pages'),
                        selected: !customPages,
                        onSelected: submitting
                            ? null
                            : (_) => setModalState(() => customPages = false),
                      ),
                      ChoiceChip(
                        label: const Text('Page Range'),
                        selected: customPages,
                        onSelected: submitting
                            ? null
                            : (_) => setModalState(() => customPages = true),
                      ),
                      const SizedBox(width: 6),
                      for (final p in const ['Normal', 'High', 'Urgent'])
                        ChoiceChip(
                          label: Text('$p Priority'),
                          selected: priority == p,
                          onSelected: submitting
                              ? null
                              : (_) => setModalState(() => priority = p),
                        ),
                    ],
                  ),

                  if (customPages) ...[
                    const SizedBox(height: 8),
                    TextFormField(
                      initialValue: pageRangeText,
                      enabled: !submitting,
                      decoration: const InputDecoration(
                        isDense: true,
                        labelText: 'Pages to print',
                        hintText: 'Example: 1-3, 5',
                      ),
                      onChanged: (v) => pageRangeText = v,
                    ),
                  ],

                  const SizedBox(height: 10),

                  // Schedule Print Switch
                  Row(
                    children: [
                      Switch.adaptive(
                        value: scheduleLater,
                        onChanged: submitting
                            ? null
                            : (v) => setModalState(() => scheduleLater = v),
                      ),
                      const SizedBox(width: 4),
                      const Text(
                        'Print Later (Schedule)',
                        style: TextStyle(
                            fontSize: 12.5, fontWeight: FontWeight.w700),
                      ),
                      const Spacer(),
                      if (scheduleLater)
                        OutlinedButton.icon(
                          onPressed: submitting ? null : pickScheduleDateTime,
                          icon: const Icon(Icons.schedule_rounded, size: 15),
                          label: Text(formatHostDateTime(scheduleDateTime)),
                        ),
                    ],
                  ),

                  if (errorMsg != null) ...[
                    const SizedBox(height: 10),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: AppColors.danger.withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                            color: AppColors.danger.withValues(alpha: 0.35)),
                      ),
                      child: Text(
                        errorMsg!,
                        style: const TextStyle(
                          fontSize: 12,
                          color: AppColors.danger,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],

                  if (submitting && statusStep.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        ),
                        const SizedBox(width: 10),
                        Text(
                          statusStep,
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
            actions: Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton(
                  onPressed: submitting ? null : () => Navigator.of(ctx).pop(),
                  child: const Text('Cancel'),
                ),
                const SizedBox(width: 10),
                FilledButton.icon(
                  onPressed: submitting ? null : submitPrint,
                  icon: Icon(
                    scheduleLater
                        ? Icons.schedule_send_rounded
                        : Icons.print_rounded,
                    size: 16,
                  ),
                  label: Text(
                    scheduleLater ? 'Schedule Print' : 'Print Now',
                  ),
                ),
              ],
            ),
          );
        },
      );
    },
  );
}

String _extOf(String nameOrPath) {
  final idx = nameOrPath.lastIndexOf('.');
  if (idx < 0 || idx == nameOrPath.length - 1) return '';
  return nameOrPath.substring(idx + 1).trim().toLowerCase();
}

IconData _fileIcon(String ext) {
  switch (ext) {
    case 'pdf':
      return Icons.picture_as_pdf_rounded;
    case 'docx':
    case 'txt':
    case 'log':
    case 'md':
      return Icons.description_rounded;
    case 'xlsx':
    case 'xlsm':
    case 'csv':
      return Icons.table_chart_rounded;
    case 'png':
    case 'jpg':
    case 'jpeg':
    case 'webp':
    case 'bmp':
    case 'gif':
      return Icons.image_rounded;
    default:
      return Icons.insert_drive_file_rounded;
  }
}

String _friendlyType(String ext) {
  return switch (ext) {
    'pdf' => 'PDF Document',
    'png' || 'jpg' || 'jpeg' || 'webp' || 'bmp' || 'gif' => 'Image',
    'docx' => 'Word Document',
    'xlsx' || 'xlsm' => 'Excel Spreadsheet',
    'txt' || 'log' || 'md' => 'Text Document',
    'csv' => 'CSV Table',
    '' => 'Document',
    _ => '${ext.toUpperCase()} File',
  };
}
