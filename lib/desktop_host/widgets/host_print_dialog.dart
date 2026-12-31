import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../../models/print_job_options.dart';
import '../../theme/app_theme.dart';
import '../../widgets/app_glass_popup.dart';
import '../../widgets/shadcn_controls.dart';
import '../bridge/host_bridge.dart';
import '../models/host_models.dart';
import '../theme/nitro_neumorphic.dart';
import '../utils/desktop_pdf_converter.dart';
import 'host_ui_widgets.dart';
import 'nitro_3d_icons.dart';

Future<({String message, bool queued, int? jobId})?> showHostPrintSetupDialog(
  BuildContext context, {
  required HostBridge bridge,
  required List<HostPrinterItem> printers,
  String? initialPrinterName,
  String? initialFilePath,
  String? initialFileName,
  Uint8List? initialBytes,
  int initialSizeBytes = 0,
}) async {
  if (printers.isEmpty) {
    return showDialog<({String message, bool queued, int? jobId})>(
      context: context,
      builder: (ctx) => AppGlassDialog(
        title: 'No Printers Found',
        subtitle:
            'Connect or install a printer in Windows first, then click Refresh.',
        icon: Icons.print_disabled_rounded,
        iconWidget: const NitroAnimatedIcon(
          kind: NitroIconKind.printers,
          size: 30,
        ),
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

  return showDialog<({String message, bool queued, int? jobId})>(
    context: context,
    barrierDismissible: false,
    builder: (_) => _HostPrintSetupDialogBody(
      bridge: bridge,
      printers: printers,
      initialPrinterName: initialPrinterName,
      initialFilePath: initialFilePath,
      initialFileName: initialFileName,
      initialBytes: initialBytes,
      initialSizeBytes: initialSizeBytes,
    ),
  );
}

class _HostPrintSetupDialogBody extends StatefulWidget {
  const _HostPrintSetupDialogBody({
    required this.bridge,
    required this.printers,
    this.initialPrinterName,
    this.initialFilePath,
    this.initialFileName,
    this.initialBytes,
    this.initialSizeBytes = 0,
  });

  final HostBridge bridge;
  final List<HostPrinterItem> printers;
  final String? initialPrinterName;
  final String? initialFilePath;
  final String? initialFileName;
  final Uint8List? initialBytes;
  final int initialSizeBytes;

  @override
  State<_HostPrintSetupDialogBody> createState() =>
      _HostPrintSetupDialogBodyState();
}

class _HostPrintSetupDialogBodyState extends State<_HostPrintSetupDialogBody> {
  late String _selectedPrinter;
  late String _filePath;
  late String _fileName;
  Uint8List? _droppedBytes;
  late int _fileSizeBytes;
  late String _fileExt;

  int _copies = 1;
  bool _landscape = false;
  String _paperSize = 'A4';
  bool _fitToPage = true;
  bool _customPages = false;
  final TextEditingController _pageRangeCtrl = TextEditingController();
  String _priority = 'Normal';
  bool _scheduleLater = false;
  DateTime _scheduleDateTime = DateTime.now().add(const Duration(minutes: 15));

  bool _dragHover = false;
  bool _submitting = false;
  String _statusStep = '';
  String? _errorMsg;

  StreamSubscription<bool>? _dragSub;
  StreamSubscription<({String fileName, int sizeBytes, Uint8List bytes})>?
      _dropSub;
  StreamSubscription<String>? _dropErrSub;

  @override
  void initState() {
    super.initState();
    final defaultPrinter = widget.printers.firstWhere(
      (p) => p.name == widget.initialPrinterName,
      orElse: () => widget.printers.firstWhere(
        (p) => p.isDefault && p.isOnline,
        orElse: () => widget.printers.firstWhere(
          (p) => p.isOnline,
          orElse: () => widget.printers.first,
        ),
      ),
    );
    _selectedPrinter = defaultPrinter.name;
    _filePath = widget.initialFilePath ?? '';
    _fileName = widget.initialFileName ?? '';
    _droppedBytes = widget.initialBytes;
    _fileSizeBytes = widget.initialSizeBytes > 0
        ? widget.initialSizeBytes
        : (widget.initialBytes?.length ?? 0);
    _fileExt = _extOf(_fileName.isNotEmpty ? _fileName : _filePath);

    _dragSub = widget.bridge.combinedDragActiveStream.listen((active) {
      if (!mounted || _submitting) return;
      if (_dragHover != active) {
        setState(() => _dragHover = active);
      }
    });

    _dropSub = widget.bridge.droppedFileStream.listen((drop) {
      if (!mounted || _submitting) return;
      _acceptDroppedFile(drop.fileName, drop.bytes, drop.sizeBytes);
    });

    _dropErrSub = widget.bridge.dropErrorStream.listen((err) {
      if (!mounted || _submitting) return;
      setState(() {
        _dragHover = false;
        _errorMsg = err;
      });
    });
  }

  @override
  void dispose() {
    _dragSub?.cancel();
    _dropSub?.cancel();
    _dropErrSub?.cancel();
    _pageRangeCtrl.dispose();
    super.dispose();
  }

  void _acceptDroppedFile(String name, Uint8List bytes, int sizeBytes) {
    final ext = _extOf(name);
    if (!DesktopPdfConverter.isSupportedExtension(ext)) {
      setState(() {
        _dragHover = false;
        _errorMsg =
            '".${ext.isEmpty ? "file" : ext}" cannot be printed yet. Drop a PDF, Photo, Word (.doc/.docx/.rtf), Excel (.xlsx), or Text file.';
      });
      return;
    }
    setState(() {
      _dragHover = false;
      _errorMsg = null;
      _filePath = '';
      _fileName = name;
      _droppedBytes = bytes;
      _fileSizeBytes = sizeBytes > 0 ? sizeBytes : bytes.length;
      _fileExt = ext;
    });
  }

  Future<void> _chooseFile() async {
    setState(() => _errorMsg = null);
    try {
      final picked = await widget.bridge.pickPrintFile();
      if (picked == null || !mounted) return;
      setState(() {
        _filePath = picked.path;
        _fileName = picked.fileName;
        _droppedBytes = null;
        _fileSizeBytes = picked.sizeBytes;
        _fileExt = picked.extension.isNotEmpty
            ? picked.extension
            : _extOf(picked.fileName);
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _errorMsg = e.toString());
    }
  }

  Future<void> _pickScheduleDateTime() async {
    final now = DateTime.now();
    final pickedDate = await showDatePicker(
      context: context,
      initialDate: _scheduleDateTime.isAfter(now) ? _scheduleDateTime : now,
      firstDate: now,
      lastDate: now.add(const Duration(days: 30)),
    );
    if (pickedDate == null || !mounted) return;
    final pickedTime = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(_scheduleDateTime),
    );
    if (pickedTime == null || !mounted) return;
    setState(() {
      _scheduleDateTime = DateTime(
        pickedDate.year,
        pickedDate.month,
        pickedDate.day,
        pickedTime.hour,
        pickedTime.minute,
      );
    });
  }

  bool get _hasFile => _droppedBytes != null || _filePath.isNotEmpty;

  Future<void> _submitPrint() async {
    if (!_hasFile) {
      setState(
        () => _errorMsg = 'Drop a file here or click Choose File first.',
      );
      return;
    }
    if (!DesktopPdfConverter.isSupportedExtension(_fileExt)) {
      setState(
        () => _errorMsg =
            '".$_fileExt" files cannot be printed yet. Pick a PDF, PNG, JPG, Word (.doc/.docx/.rtf), Excel (.xlsx), or Text file.',
      );
      return;
    }
    String? normalizedPageRange;
    if (_customPages) {
      final raw = _pageRangeCtrl.text.trim();
      final parsed = PrintJobOptions.parsePageRange(raw);
      if (raw.isEmpty || parsed == null || parsed.isEmpty) {
        setState(() => _errorMsg = 'Enter valid pages like 1-3 or 1, 4.');
        return;
      }
      normalizedPageRange = parsed.map((s) => s.formatted).join(',');
    }
    if (_scheduleLater && !_scheduleDateTime.isAfter(DateTime.now())) {
      setState(
        () => _errorMsg = 'Scheduled print time must be in the future.',
      );
      return;
    }

    setState(() {
      _submitting = true;
      _errorMsg = null;
      _statusStep = _fileExt == 'pdf'
          ? 'Sending PDF to printer...'
          : 'Preparing pages for printing...';
    });

    final activePrinter = widget.printers.firstWhere(
      (p) => p.name == _selectedPrinter,
      orElse: () => widget.printers.first,
    );

    try {
      String? pdfBase64;
      var targetDocName =
          _fileName.isNotEmpty ? _fileName : 'Desktop Document.pdf';

      if (_droppedBytes != null) {
        if (_fileExt == 'pdf') {
          pdfBase64 = base64Encode(_droppedBytes!);
        } else {
          final Uint8List pdfBytes =
              await DesktopPdfConverter.preparePrintablePdf(
            fileName: targetDocName,
            bytes: _droppedBytes!,
            paperSize: _paperSize,
            landscape: _landscape,
            fitToPage: _fitToPage,
          );
          pdfBase64 = base64Encode(pdfBytes);
          if (mounted) {
            setState(() => _statusStep = 'Sending to printer...');
          }
        }
      } else if (_fileExt != 'pdf') {
        final fileData = await widget.bridge.readLocalFileBytes(_filePath);
        if (fileData == null) {
          throw Exception('Could not read the selected file.');
        }
        final rawBytes = base64Decode(fileData.base64);
        final Uint8List pdfBytes =
            await DesktopPdfConverter.preparePrintablePdf(
          fileName: fileData.fileName,
          bytes: rawBytes,
          paperSize: _paperSize,
          landscape: _landscape,
          fitToPage: _fitToPage,
        );
        pdfBase64 = base64Encode(pdfBytes);
        targetDocName = fileData.fileName;
        if (mounted) {
          setState(() => _statusStep = 'Sending to printer...');
        }
      }

      final result = await widget.bridge.printLocalFile(
        printerName: activePrinter.name,
        remoteHostId: activePrinter.remoteHostId,
        filePath: (_droppedBytes == null && _fileExt == 'pdf') ? _filePath : null,
        pdfBase64: pdfBase64,
        documentName: targetDocName,
        copies: _copies,
        landscape: _landscape,
        paperSize: _paperSize,
        pageRange: _customPages ? normalizedPageRange : null,
        fitToPage: _fitToPage,
        priority: _priority,
        scheduledAt: _scheduleLater ? _scheduleDateTime : null,
      );

      if (mounted) {
        Navigator.of(context).pop(result);
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _submitting = false;
          _statusStep = '';
          _errorMsg = e.toString().replaceFirst('Exception: ', '');
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final activePrinter = widget.printers.firstWhere(
      (p) => p.name == _selectedPrinter,
      orElse: () => widget.printers.first,
    );

    final dropBorderColor = _dragHover
        ? NitroNeuColors.primaryPurple
        : (_hasFile
            ? (isDark
                ? Colors.white.withValues(alpha: 0.14)
                : const Color(0xFFD0D7EE))
            : NitroNeuColors.primaryPurple.withValues(alpha: 0.45));

    final dropFillColor = _dragHover
        ? NitroNeuColors.primaryPurple.withValues(alpha: isDark ? 0.16 : 0.08)
        : (isDark ? const Color(0xFF131829) : const Color(0xFFF6F7FD));

    return AppGlassDialog(
      title: 'Print Document',
      subtitle: 'Drop any file below or click Choose File.',
      icon: Icons.print_rounded,
      accentColor: AppColors.brand,
      maxWidth: 560,
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // 1. Document Dropzone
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
            _DashedDropzoneContainer(
              borderRadius: 14,
              strokeColor: dropBorderColor,
              strokeWidth: _dragHover ? 1.8 : 1.25,
              dashed: !_hasFile || _dragHover,
              fillColor: dropFillColor,
              padding: const EdgeInsets.all(14),
              child: Row(
                children: [
                  Container(
                    width: 42,
                    height: 42,
                    decoration: BoxDecoration(
                      color: NitroNeuColors.primaryPurple.withValues(
                        alpha: isDark ? 0.22 : 0.12,
                      ),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Icon(
                      _dragHover
                          ? Icons.file_download_outlined
                          : _fileIcon(_fileExt),
                      color: NitroNeuColors.primaryPurple,
                      size: 20,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: !_hasFile
                        ? Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                _dragHover
                                    ? 'Drop file to print'
                                    : 'Drag & drop a file here',
                                style: TextStyle(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w700,
                                  color: _dragHover
                                      ? NitroNeuColors.primaryPurple
                                      : colors.onSurface,
                                ),
                              ),
                              Text(
                                'PDF, Photos, Word, Excel & Text',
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
                                _dragHover
                                    ? 'Drop to replace "$_fileName"'
                                    : _fileName,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w800,
                                  color: _dragHover
                                      ? NitroNeuColors.primaryPurple
                                      : colors.onSurface,
                                ),
                              ),
                              Text(
                                _fileSizeBytes > 0
                                    ? '${_friendlyType(_fileExt)} • ${formatHostBytes(_fileSizeBytes)}'
                                    : _friendlyType(_fileExt),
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
                    onPressed: _submitting ? null : _chooseFile,
                    icon: const Icon(Icons.folder_open_rounded, size: 16),
                    label: Text(!_hasFile ? 'Choose File' : 'Change'),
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
            ShadSelect<String>(
              value: activePrinter.name,
              isExpanded: true,
              enabled: !_submitting,
              prefixIcon: Icons.print_rounded,
              items: widget.printers.map((p) {
                final statusTag = !p.isOnline
                    ? 'Offline'
                    : p.isDefault
                        ? 'Default • Ready'
                        : 'Ready';
                return ShadSelectItem<String>(
                  value: p.name,
                  label: '${p.name} ($statusTag)',
                  subtitle: p.isRemoteHostPrinter && p.remoteHostName != null
                      ? 'Via ${p.remoteHostName}'
                      : null,
                  icon: p.isRemoteHostPrinter
                      ? Icons.hub_rounded
                      : Icons.print_rounded,
                );
              }).toList(),
              onChanged: _submitting
                  ? null
                  : (v) => setState(() => _selectedPrinter = v),
            ),
            if (!activePrinter.isOnline) ...[
              const SizedBox(height: 8),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                decoration: BoxDecoration(
                  color: AppColors.warning.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: AppColors.warning.withValues(alpha: 0.3),
                  ),
                ),
                child: Row(
                  children: [
                    const Icon(
                      Icons.info_outline_rounded,
                      size: 16,
                      color: AppColors.warning,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        '${activePrinter.name} is offline. NitroQ will queue the job and print it automatically once ready.',
                        style: TextStyle(
                          fontSize: 12,
                          color: colors.onSurface,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],

            const SizedBox(height: 16),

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
                NitroNeuWell(
                  borderRadius: 20,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Padding(
                        padding: EdgeInsets.symmetric(horizontal: 6),
                        child: Text(
                          'Copies',
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        onPressed: _submitting || _copies <= 1
                            ? null
                            : () => setState(() => _copies--),
                        icon: const Icon(Icons.remove_rounded, size: 17),
                      ),
                      Text(
                        '$_copies',
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        onPressed: _submitting || _copies >= 99
                            ? null
                            : () => setState(() => _copies++),
                        icon: const Icon(Icons.add_rounded, size: 17),
                      ),
                    ],
                  ),
                ),
                ChoiceChip(
                  label: const Text('Portrait'),
                  avatar: Icon(
                    Icons.stay_current_portrait_rounded,
                    size: 16,
                    color: !_landscape
                        ? NitroNeuColors.primaryPurple
                        : colors.onSurfaceVariant,
                  ),
                  selected: !_landscape,
                  onSelected: _submitting
                      ? null
                      : (_) => setState(() => _landscape = false),
                ),
                ChoiceChip(
                  label: const Text('Landscape'),
                  avatar: Icon(
                    Icons.stay_current_landscape_rounded,
                    size: 16,
                    color: _landscape
                        ? NitroNeuColors.primaryPurple
                        : colors.onSurfaceVariant,
                  ),
                  selected: _landscape,
                  onSelected: _submitting
                      ? null
                      : (_) => setState(() => _landscape = true),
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
                    selected: _paperSize == sz,
                    onSelected: _submitting
                        ? null
                        : (_) => setState(() => _paperSize = sz),
                  ),
                FilterChip(
                  label: const Text('Fit to Page'),
                  selected: _fitToPage,
                  onSelected: _submitting
                      ? null
                      : (v) => setState(() => _fitToPage = v),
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
                  selected: !_customPages,
                  onSelected: _submitting
                      ? null
                      : (_) => setState(() => _customPages = false),
                ),
                ChoiceChip(
                  label: const Text('Page Range'),
                  selected: _customPages,
                  onSelected: _submitting
                      ? null
                      : (_) => setState(() => _customPages = true),
                ),
                const SizedBox(width: 6),
                for (final pr in const ['Normal', 'High', 'Urgent'])
                  ChoiceChip(
                    label: Text('$pr Priority'),
                    selected: _priority == pr,
                    onSelected: _submitting
                        ? null
                        : (_) => setState(() => _priority = pr),
                  ),
              ],
            ),
            if (_customPages) ...[
              const SizedBox(height: 10),
              TextFormField(
                controller: _pageRangeCtrl,
                enabled: !_submitting,
                decoration: const InputDecoration(
                  isDense: true,
                  labelText: 'Pages to Print',
                  hintText: 'Example: 1-3 or 1,3,5',
                  prefixIcon: Icon(Icons.filter_none_rounded, size: 17),
                ),
              ),
            ],
            const SizedBox(height: 10),

            // Schedule Later row
            Row(
              children: [
                Switch(
                  value: _scheduleLater,
                  onChanged: _submitting
                      ? null
                      : (v) => setState(() => _scheduleLater = v),
                ),
                const SizedBox(width: 4),
                const Text(
                  'Print Later (Schedule)',
                  style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
                ),
                const Spacer(),
                if (_scheduleLater)
                  NitroNeuPillButton(
                    onPressed: _submitting ? null : _pickScheduleDateTime,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 8,
                    ),
                    leading: const NitroAnimatedIcon(
                      kind: NitroIconKind.history,
                      size: 16,
                    ),
                    label: formatHostDateTime(_scheduleDateTime),
                  ),
              ],
            ),

            if (_errorMsg != null) ...[
              const SizedBox(height: 10),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: AppColors.danger.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: AppColors.danger.withValues(alpha: 0.35),
                  ),
                ),
                child: Text(
                  _errorMsg!,
                  style: const TextStyle(
                    fontSize: 12,
                    color: AppColors.danger,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],

            if (_submitting && _statusStep.isNotEmpty) ...[
              const SizedBox(height: 12),
              Row(
                children: [
                  const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                  const SizedBox(width: 10),
                  Text(
                    _statusStep,
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: colors.primary,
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
            onPressed: _submitting ? null : () => Navigator.of(context).pop(),
            child: const Text('Cancel'),
          ),
          const SizedBox(width: 10),
          NitroPrimaryGradientButton(
            onPressed: _submitting ? null : _submitPrint,
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 11),
            icon: _submitting
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Colors.white,
                    ),
                  )
                : (_scheduleLater
                    ? const NitroAnimatedIcon(
                        kind: NitroIconKind.history,
                        size: 17,
                      )
                    : const NitroAnimatedIcon(
                        kind: NitroIconKind.printDocumentWhite,
                        size: 17,
                      )),
            label: _scheduleLater ? 'Schedule Print' : 'Print Now',
          ),
        ],
      ),
    );
  }
}

class _DashedDropzoneContainer extends StatelessWidget {
  const _DashedDropzoneContainer({
    required this.child,
    required this.borderRadius,
    required this.strokeColor,
    required this.strokeWidth,
    required this.dashed,
    required this.fillColor,
    required this.padding,
  });

  final Widget child;
  final double borderRadius;
  final Color strokeColor;
  final double strokeWidth;
  final bool dashed;
  final Color fillColor;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      painter: _DashedRRectPainter(
        borderRadius: borderRadius,
        color: strokeColor,
        strokeWidth: strokeWidth,
        dashed: dashed,
      ),
      child: Container(
        padding: padding,
        decoration: BoxDecoration(
          color: fillColor,
          borderRadius: BorderRadius.circular(borderRadius),
        ),
        child: child,
      ),
    );
  }
}

class _DashedRRectPainter extends CustomPainter {
  const _DashedRRectPainter({
    required this.borderRadius,
    required this.color,
    required this.strokeWidth,
    required this.dashed,
  });

  final double borderRadius;
  final Color color;
  final double strokeWidth;
  final bool dashed;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final rrect = RRect.fromRectAndRadius(
      rect.deflate(strokeWidth / 2),
      Radius.circular(borderRadius),
    );
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth;

    if (!dashed) {
      canvas.drawRRect(rrect, paint);
      return;
    }

    final path = Path()..addRRect(rrect);
    const dashLen = 6.0;
    const gapLen = 4.0;
    for (final ui.PathMetric metric in path.computeMetrics()) {
      var dist = 0.0;
      while (dist < metric.length) {
        final next = (dist + dashLen).clamp(0.0, metric.length);
        canvas.drawPath(metric.extractPath(dist, next), paint);
        dist += dashLen + gapLen;
      }
    }
  }

  @override
  bool shouldRepaint(covariant _DashedRRectPainter oldDelegate) =>
      oldDelegate.color != color ||
      oldDelegate.strokeWidth != strokeWidth ||
      oldDelegate.dashed != dashed ||
      oldDelegate.borderRadius != borderRadius;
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
    case 'doc':
    case 'docx':
    case 'rtf':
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
    'doc' || 'docx' => 'Word Document',
    'rtf' => 'Rich Text Document',
    'xlsx' || 'xlsm' => 'Excel Spreadsheet',
    'txt' || 'log' || 'md' => 'Text Document',
    'csv' => 'CSV Table',
    '' => 'Document',
    _ => '${ext.toUpperCase()} File',
  };
}
