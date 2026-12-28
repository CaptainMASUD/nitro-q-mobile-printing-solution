import 'dart:async';
import 'package:flutter/material.dart';
import '../models/print_job_options.dart';
import '../models/printer_device.dart';
import '../models/printer_health.dart';
import '../services/document_service.dart';
import '../theme/app_theme.dart';
import 'app_glass_popup.dart';
import 'app_loaders.dart';
import 'app_transitions.dart';
import 'nitro_mobile_artwork.dart';
import 'shadcn_controls.dart';

/// Modal bottom sheet allowing users to configure copies, page range,
/// paper size, orientation, smart presets, and smart printer selection.
class PrintOptionsSheet extends StatefulWidget {
  const PrintOptionsSheet({
    super.key,
    required this.document,
    required this.printers,
    required this.onSelectSystem,
    required this.onSelectPrinter,
    this.defaultPrinterId,
    this.onPreview,
    this.initialOptions,
    this.presets = const [],
    this.printerHealth = const {},
    this.printerOnlineStatus = const {},
    this.recommendedPrinterId,
    this.onSavePreset,
    this.onDeletePreset,
    this.externalOptionsSync,
  });

  final SelectedDocument document;
  final List<PrinterDevice> printers;
  final String? defaultPrinterId;
  final void Function(PrintJobOptions options) onSelectSystem;
  final void Function(PrinterDevice printer, PrintJobOptions options)
      onSelectPrinter;
  final Future<String?> Function(PrintJobOptions options)? onPreview;
  final PrintJobOptions? initialOptions;
  final List<SmartPrintPreset> presets;
  final Map<String, PrinterLiveHealth> printerHealth;
  final Map<String, bool?> printerOnlineStatus;
  final String? recommendedPrinterId;
  final Future<void> Function(SmartPrintPreset preset)? onSavePreset;
  final Future<void> Function(String id)? onDeletePreset;
  final ValueNotifier<PrintJobOptions?>? externalOptionsSync;

  @override
  State<PrintOptionsSheet> createState() => _PrintOptionsSheetState();
}

class _PrintOptionsSheetState extends State<PrintOptionsSheet> {
  static const String _systemPrinterKey = '__android_system_print__';

  int _copies = 1;
  bool _customPages = false;
  PrintPaperSize _paperSize = PrintPaperSize.a4;
  bool _landscape = false;
  PrintScaleMode _scaleMode = PrintScaleMode.fit;
  int _photosPerPage = 1;
  PrintJobPriority _priority = PrintJobPriority.normal;
  DateTime? _scheduledAt;
  bool _previewing = false;
  late String _selectedPrinterKey;
  final TextEditingController _rangeController = TextEditingController();
  final FocusNode _rangeFocus = FocusNode();
  final ValueNotifier<String?> _rangeError = ValueNotifier<String?>(null);
  final ValueNotifier<String?> _actionError = ValueNotifier<String?>(null);
  late List<SmartPrintPreset> _presets;
  String? _activePresetId;

  @override
  void initState() {
    super.initState();
    _presets = List.of(widget.presets);
    final init = widget.initialOptions;
    if (init != null) {
      _copies = init.copies;
      _paperSize = init.paperSize;
      _landscape = init.landscape;
      _scaleMode = init.scaleMode;
      _photosPerPage = init.photosPerPage;
      _priority = init.priority;
      _scheduledAt = init.scheduledAt;
      if (!init.isAllPages) {
        _customPages = true;
        _rangeController.text = init.normalizedPageRange.isNotEmpty
            ? init.normalizedPageRange
            : init.pageRange;
      }
    }
    _selectedPrinterKey = _resolveDefaultPrinterKey();
    widget.externalOptionsSync?.addListener(_onExternalOptionsChanged);
  }

  String _resolveDefaultPrinterKey() {
    if (widget.defaultPrinterId != null &&
        widget.printers.any((p) => p.id == widget.defaultPrinterId)) {
      return widget.defaultPrinterId!;
    }
    final ranked = _rankDestinations().ranked;
    if (ranked.isNotEmpty) return ranked.first.id;
    return _systemPrinterKey;
  }

  @override
  void didUpdateWidget(covariant PrintOptionsSheet oldWidget) {
    super.didUpdateWidget(oldWidget);
    final selectedMissing = _selectedPrinterKey != _systemPrinterKey &&
        !widget.printers.any((p) => p.id == _selectedPrinterKey);
    final printersJustLoaded =
        oldWidget.printers.isEmpty && widget.printers.isNotEmpty;
    if (selectedMissing ||
        (printersJustLoaded && _selectedPrinterKey == _systemPrinterKey)) {
      _selectedPrinterKey = _resolveDefaultPrinterKey();
    }
  }

  void _onExternalOptionsChanged() {
    final next = widget.externalOptionsSync?.value;
    if (next == null || !mounted) return;
    setState(() {
      _landscape = next.landscape;
      _scaleMode = next.scaleMode;
      _paperSize = next.paperSize;
    });
  }

  @override
  void dispose() {
    widget.externalOptionsSync?.removeListener(_onExternalOptionsChanged);
    _rangeController.dispose();
    _rangeFocus.dispose();
    _rangeError.dispose();
    _actionError.dispose();
    super.dispose();
  }

  void _clearActionError() {
    if (_actionError.value != null) {
      _actionError.value = null;
    }
  }

  PrintJobOptions? _buildValidatedOptions() {
    if (_scheduledAt != null && !_scheduledAt!.isAfter(DateTime.now())) {
      _actionError.value = 'Scheduled time must be in the future.';
      return null;
    }

    if (_customPages) {
      final raw = _rangeController.text.trim();
      final parsed = PrintJobOptions.parsePageRange(raw);
      if (raw.isEmpty || parsed == null || parsed.isEmpty) {
        _rangeError.value = 'Enter pages like 1-3, 5';
        return null;
      }
      _rangeError.value = null;
      return PrintJobOptions(
        copies: _copies,
        pageRange: parsed.map((s) => s.formatted).join(','),
        paperSize: _paperSize,
        landscape: _landscape,
        scaleMode: _scaleMode,
        photosPerPage: widget.document.isPhotoBatch ? _photosPerPage : 1,
        priority: _priority,
        scheduledAt: _scheduledAt,
      );
    }

    _rangeError.value = null;
    return PrintJobOptions(
      copies: _copies,
      paperSize: _paperSize,
      landscape: _landscape,
      scaleMode: _scaleMode,
      photosPerPage: widget.document.isPhotoBatch ? _photosPerPage : 1,
      priority: _priority,
      scheduledAt: _scheduledAt,
    );
  }

  Future<void> _pickScheduleDateTime() async {
    _clearActionError();
    final now = DateTime.now();
    final initialDate = (_scheduledAt != null && _scheduledAt!.isAfter(now))
        ? _scheduledAt!
        : now.add(const Duration(minutes: 15));

    final pickedDate = await showDatePicker(
      context: context,
      initialDate: initialDate,
      firstDate: DateTime(now.year, now.month, now.day),
      lastDate: now.add(const Duration(days: 30)),
    );
    if (pickedDate == null || !mounted) return;

    final pickedTime = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(initialDate),
    );
    if (pickedTime == null || !mounted) return;

    final chosen = DateTime(
      pickedDate.year,
      pickedDate.month,
      pickedDate.day,
      pickedTime.hour,
      pickedTime.minute,
    );
    if (!chosen.isAfter(DateTime.now())) {
      _actionError.value = 'Please choose a future date and time.';
      return;
    }
    setState(() => _scheduledAt = chosen);
  }

  String _formatSchedule(DateTime dt) {
    final l = dt.toLocal();
    String p(int n) => n.toString().padLeft(2, '0');
    return '${p(l.day)}/${p(l.month)} ${p(l.hour)}:${p(l.minute)}';
  }

  void _submitSelectedDestination() {
    if (_selectedPrinterKey == _systemPrinterKey) {
      _pickSystem();
      return;
    }
    final match = widget.printers
        .where((p) => p.id == _selectedPrinterKey)
        .firstOrNull;
    if (match != null) {
      _pickPrinter(match);
    } else {
      _pickSystem();
    }
  }

  void _pickSystem() {
    if (_scheduledAt != null) {
      _actionError.value =
          'Background scheduled printing requires a paired Windows Host printer.';
      return;
    }
    final opts = _buildValidatedOptions();
    if (opts == null) return;
    Navigator.pop(context);
    widget.onSelectSystem(opts);
  }

  void _pickPrinter(PrinterDevice printer) {
    if (_scheduledAt != null && (printer.isIpp || !printer.useConnector)) {
      _actionError.value =
          'Scheduled printing is supported on Windows Agent printers only.';
      return;
    }
    final opts = _buildValidatedOptions();
    if (opts == null) return;
    Navigator.pop(context);
    widget.onSelectPrinter(printer, opts);
  }

  void _applyPreset(SmartPrintPreset preset) {
    _clearActionError();
    final parsed = PrintJobOptions.fromJson(preset.optionsJson);
    setState(() {
      _activePresetId = preset.id;
      _copies = parsed.copies;
      _paperSize = parsed.paperSize;
      _landscape = parsed.landscape;
      _scaleMode = parsed.scaleMode;
      _photosPerPage = parsed.photosPerPage;
      _priority = parsed.priority;
      _scheduledAt = null;
      if (parsed.isAllPages) {
        _customPages = false;
        _rangeController.clear();
      } else {
        _customPages = true;
        _rangeController.text = parsed.pageRange;
      }
      _rangeError.value = null;
    });
  }

  Future<void> _promptSavePreset() async {
    final opts = _buildValidatedOptions();
    if (opts == null || widget.onSavePreset == null) return;
    final ctrl = TextEditingController(
      text: '${opts.paperSize.label} ${opts.landscape ? 'Landscape' : 'Portrait'}',
    );
    final name = await AppModal.showSmoothDialog<String>(
      context: context,
      builder: (ctx) => AppGlassDialog(
        title: 'Save Print Preset',
        subtitle: opts.summary,
        icon: Icons.bookmark_add_rounded,
        accentColor: AppColors.brand,
        content: TextField(
          controller: ctrl,
          autofocus: true,
          textCapitalization: TextCapitalization.words,
          decoration: const InputDecoration(
            labelText: 'Preset name',
            hintText: 'e.g. Office A4 Duplex',
          ),
        ),
        actions: Row(
          children: [
            Expanded(
              child: OutlinedButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Cancel'),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              flex: 2,
              child: FilledButton(
                onPressed: () {
                  final val = ctrl.text.trim();
                  if (val.isNotEmpty) Navigator.pop(ctx, val);
                },
                child: const Text('Save Preset'),
              ),
            ),
          ],
        ),
      ),
    );
    unawaited(Future<void>.delayed(const Duration(milliseconds: 250), ctrl.dispose));
    if (name == null || name.isEmpty || !mounted) return;
    final preset = SmartPrintPreset(
      id: DateTime.now().microsecondsSinceEpoch.toString(),
      name: name,
      optionsJson: opts.copyWith(clearScheduledAt: true).toJson(),
    );
    await widget.onSavePreset!(preset);
    if (!mounted) return;
    setState(() {
      _presets = [preset, ..._presets.where((p) => p.id != preset.id)];
      _activePresetId = preset.id;
    });
  }

  Future<void> _deletePreset(SmartPrintPreset preset) async {
    if (widget.onDeletePreset == null) return;
    await widget.onDeletePreset!(preset.id);
    if (!mounted) return;
    setState(() {
      _presets.removeWhere((p) => p.id == preset.id);
      if (_activePresetId == preset.id) _activePresetId = null;
    });
  }

  ({List<PrinterDevice> ranked, String? recommendedId}) _rankDestinations() {
    if (widget.printers.isEmpty) {
      return (ranked: const [], recommendedId: null);
    }
    int scoreFor(PrinterDevice p) {
      final online = widget.printerOnlineStatus[p.id];
      final health = widget.printerHealth[p.id];
      var score = 0;
      if (online == true) {
        score += 100;
      } else if (online == null) {
        score += 40;
      } else {
        score -= 100;
      }
      if (health != null) {
        if (health.hasCriticalFault) score -= 120;
        if (health.isTonerLow) score -= 10;
        score -= health.activeJobs.clamp(0, 10) * 4;
      }
      if (_scheduledAt != null && (p.isIpp || !p.useConnector)) {
        score -= 150;
      }
      if (p.id == widget.defaultPrinterId) score += 35;
      if (p.isFavorite) score += 25;
      final caps = health?.capabilities ?? p.capabilities;
      if (caps != null) {
        if (p.isIpp && !caps.acceptsPdf) score -= 60;
        if (caps.supportedPaperSizes.contains(_paperSize.label)) score += 15;
      }
      return score;
    }

    final ranked = [...widget.printers]
      ..sort((a, b) => scoreFor(b).compareTo(scoreFor(a)));
    final top = ranked.first;
    final topHealth = widget.printerHealth[top.id];
    final topOnline = widget.printerOnlineStatus[top.id] != false;
    final topSchedOk =
        _scheduledAt == null || (!top.isIpp && top.useConnector);
    final recId = (topOnline &&
            topSchedOk &&
            !(topHealth?.hasCriticalFault ?? false))
        ? (widget.recommendedPrinterId != null &&
                ranked.any((p) => p.id == widget.recommendedPrinterId) &&
                scoreFor(ranked.firstWhere((p) => p.id == widget.recommendedPrinterId)) >=
                    scoreFor(top)
            ? widget.recommendedPrinterId
            : top.id)
        : null;
    return (ranked: ranked, recommendedId: recId);
  }

  Future<void> _handlePreview() async {
    final opts = _buildValidatedOptions();
    if (opts == null || widget.onPreview == null) return;
    _clearActionError();
    setState(() => _previewing = true);
    try {
      final error = await widget.onPreview!(opts);
      if (mounted && error != null && error.trim().isNotEmpty) {
        _actionError.value = error;
      }
    } finally {
      if (mounted) setState(() => _previewing = false);
    }
  }

  Widget _chip({
    required String label,
    required bool selected,
    required VoidCallback onTap,
    IconData? icon,
  }) {
    final colors = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    const brand = AppColors.brand;
    final bg = selected
        ? brand.withValues(alpha: isDark ? 0.24 : 0.12)
        : (isDark
            ? Colors.white.withValues(alpha: 0.05)
            : const Color(0xFFF1F5F9));
    final border = selected
        ? brand.withValues(alpha: 0.55)
        : (isDark
            ? Colors.white.withValues(alpha: 0.08)
            : Colors.black.withValues(alpha: 0.07));
    final fg = selected ? brand : colors.onSurfaceVariant;

    return TappableScale(
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(11),
          onTap: onTap,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 140),
            curve: Curves.easeOutCubic,
            padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
            decoration: BoxDecoration(
              color: bg,
              borderRadius: BorderRadius.circular(11),
              border: Border.all(color: border),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (icon != null) ...[
                  Icon(icon, size: 15, color: fg),
                  const SizedBox(width: 5),
                ],
                Flexible(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
                      color: fg,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    const brand = AppColors.brand;
    final doc = widget.document;
    final viewInsets = MediaQuery.viewInsetsOf(context).bottom;
    final maxHeight = MediaQuery.sizeOf(context).height * 0.88;
    final rankedResult = _rankDestinations();
    final recId = rankedResult.recommendedId;

    final destinationItems = <ShadSelectItem<String>>[
      for (final printer in rankedResult.ranked)
        () {
          final health = widget.printerHealth[printer.id];
          final isOnline = widget.printerOnlineStatus[printer.id];
          final caps = health?.capabilities ?? printer.capabilities;
          final supportsSchedule = _scheduledAt == null ||
              (!printer.isIpp && printer.useConnector);
          final paperSupported = caps == null ||
              caps.supportedPaperSizes.isEmpty ||
              caps.supportedPaperSizes.contains(_paperSize.label);
          final isRec = printer.id == recId;
          final hasCriticalFault = health?.hasCriticalFault == true;

          final badges = <String>[
            if (printer.id == widget.defaultPrinterId) 'Default',
            if (isRec) 'Recommended',
            if (printer.isFavorite && !isRec) 'Favorite',
            if (hasCriticalFault)
              health!.primaryAlertMessage!
            else if (isOnline == false)
              'Offline'
            else if (health != null && health.activeJobs > 0)
              '${health.activeJobs} active',
            if (!paperSupported) '${_paperSize.label} not listed by driver',
          ];

          final baseSubtitle = printer.isIpp
              ? '${printer.host}:${printer.port} • ${caps?.acceptsPdf == false ? 'PDF not advertised' : 'IPP PDF'}'
              : '${printer.host} • ${printer.useConnector ? 'Windows Agent' : 'SMB Spooler'}';

          final subtitle = !supportsSchedule
              ? 'Scheduled jobs require Windows Agent'
              : (badges.isEmpty
                  ? baseSubtitle
                  : '${badges.join(' • ')} • $baseSubtitle');

          return ShadSelectItem<String>(
            value: printer.id,
            label: printer.name,
            subtitle: subtitle,
            iconWidget: hasCriticalFault
                ? const MobileHostClayIcon(
                    kind: MobileHostIconKind.toastWarning,
                    size: 22,
                  )
                : MobilePrinterClayIcon(
                    kind: printer.isIpp
                        ? MobilePrinterIconKind.printerDeviceIpp
                        : MobilePrinterIconKind.printerDeviceWindows,
                    size: 24,
                    online: isOnline != false,
                  ),
            icon: hasCriticalFault
                ? Icons.warning_amber_rounded
                : (isRec
                    ? Icons.auto_awesome_rounded
                    : (printer.isIpp
                        ? Icons.print_rounded
                        : Icons.desktop_windows_rounded)),
          );
        }(),
      ShadSelectItem<String>(
        value: _systemPrinterKey,
        label: 'Android print service',
        subtitle: _scheduledAt == null
            ? 'System print spooler'
            : 'Immediate print only',
        iconWidget: const MobileSettingsClayIcon(
          kind: MobileSettingsIconKind.systemPrint,
          size: 22,
        ),
        icon: Icons.phone_android_rounded,
      ),
    ];

    final activeKey = destinationItems.any((i) => i.value == _selectedPrinterKey)
        ? _selectedPrinterKey
        : _systemPrinterKey;
    final selectedItem =
        destinationItems.where((i) => i.value == activeKey).firstOrNull;

    return SafeArea(
      top: false,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: maxHeight),
        child: Padding(
          padding: EdgeInsets.only(bottom: viewInsets),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(
                fit: FlexFit.loose,
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(20, 6, 20, 14),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const MobilePrinterClayIcon(
                            kind: MobilePrinterIconKind.printerDeviceIpp,
                            size: 40,
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text(
                                  'Print Document',
                                  style: TextStyle(
                                      fontSize: 19,
                                      fontWeight: FontWeight.w800),
                                ),
                                const SizedBox(height: 1),
                                Text(
                                  'Adjust settings and tap Print',
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: colors.onSurfaceVariant,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),
              // Document banner
              AppGlassTile(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                child: Row(
                  children: [
                    if (doc.isPhotoBatch)
                      const MobileQuickToolIcon(
                        kind: MobileQuickToolKind.photos,
                        size: 38,
                      )
                    else
                      MobileDocTypeBadge(
                        fileName: doc.name,
                        size: 38,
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
                              fontWeight: FontWeight.w700,
                              fontSize: 13,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '${doc.typeLabel} • ${(doc.sizeBytes / 1024).toStringAsFixed(1)} KB',
                            style: TextStyle(
                              fontSize: 11,
                              color: colors.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (widget.onPreview != null) ...[
                      const SizedBox(width: 8),
                      TappableScale(
                        child: Tooltip(
                          message: 'Preview',
                          child: Material(
                            color: brand.withValues(alpha: isDark ? 0.22 : 0.11),
                            borderRadius: BorderRadius.circular(12),
                            child: InkWell(
                              borderRadius: BorderRadius.circular(12),
                              onTap: _previewing ? null : _handlePreview,
                              child: SizedBox(
                                width: 40,
                                height: 40,
                                child: Center(
                                  child: _previewing
                                      ? const InlineSpinner(size: 16, color: brand)
                                      : const Icon(
                                          Icons.visibility_rounded,
                                          size: 20,
                                          color: brand,
                                        ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 16),
              if (widget.onSavePreset != null || _presets.isNotEmpty) ...[
                Row(
                  children: [
                    Text(
                      'SMART PRESETS',
                      style: TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 11,
                        letterSpacing: 1.2,
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                    const Spacer(),
                    if (widget.onSavePreset != null)
                      TextButton.icon(
                        onPressed: _promptSavePreset,
                        style: TextButton.styleFrom(
                          visualDensity: VisualDensity.compact,
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                        ),
                        icon: const Icon(Icons.bookmark_add_outlined, size: 15),
                        label: const Text(
                          'Save Preset',
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                  ],
                ),
                if (_presets.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  SizedBox(
                    height: 36,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      itemCount: _presets.length,
                      separatorBuilder: (_, __) => const SizedBox(width: 8),
                      itemBuilder: (context, i) {
                        final preset = _presets[i];
                        final active = _activePresetId == preset.id;
                        return InputChip(
                          selected: active,
                          showCheckmark: false,
                          avatar: Icon(
                            Icons.auto_fix_high_rounded,
                            size: 14,
                            color: active ? Colors.white : brand,
                          ),
                          label: Text(
                            preset.name,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: active ? Colors.white : null,
                            ),
                          ),
                          selectedColor: brand,
                          deleteIcon: widget.onDeletePreset != null
                              ? Icon(
                                  Icons.close_rounded,
                                  size: 14,
                                  color: active
                                      ? Colors.white
                                      : colors.onSurfaceVariant,
                                )
                              : null,
                          onDeleted: widget.onDeletePreset != null
                              ? () => _deletePreset(preset)
                              : null,
                          onPressed: () => _applyPreset(preset),
                        );
                      },
                    ),
                  ),
                ],
                const SizedBox(height: 12),
              ],
              Text(
                'PRINT SETTINGS',
                style: TextStyle(
                  fontWeight: FontWeight.w800,
                  fontSize: 11,
                  letterSpacing: 1.2,
                  color: colors.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 8),
              AppGlassTile(
                padding: const EdgeInsets.all(14),
                borderRadius: 18,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Copies & Orientation row
                    Wrap(
                      spacing: 10,
                      runSpacing: 10,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      alignment: WrapAlignment.spaceBetween,
                      children: [
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              'Copies',
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w700,
                                color: colors.onSurface,
                              ),
                            ),
                            const SizedBox(width: 10),
                            _CopiesStepper(
                              value: _copies,
                              onChanged: (v) {
                                _clearActionError();
                                setState(() => _copies = v);
                              },
                            ),
                          ],
                        ),
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: [
                            _chip(
                              label: 'Portrait',
                              icon: Icons.stay_current_portrait_rounded,
                              selected: !_landscape,
                              onTap: () {
                                _clearActionError();
                                setState(() => _landscape = false);
                              },
                            ),
                            _chip(
                              label: 'Landscape',
                              icon: Icons.stay_current_landscape_rounded,
                              selected: _landscape,
                              onTap: () {
                                _clearActionError();
                                setState(() => _landscape = true);
                              },
                            ),
                          ],
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    // Paper size selector
                    Wrap(
                      spacing: 6,
                      runSpacing: 8,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          'Paper',
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                            color: colors.onSurface,
                          ),
                        ),
                        const SizedBox(width: 4),
                        for (final size in PrintPaperSize.values)
                          _chip(
                            label: size.label,
                            selected: _paperSize == size,
                            onTap: () {
                              _clearActionError();
                              setState(() => _paperSize = size);
                            },
                          ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    // Scale mode selector
                    Wrap(
                      spacing: 6,
                      runSpacing: 8,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          'Scale',
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                            color: colors.onSurface,
                          ),
                        ),
                        const SizedBox(width: 4),
                        _chip(
                          label: PrintScaleMode.fit.label,
                          icon: Icons.fit_screen_rounded,
                          selected: _scaleMode == PrintScaleMode.fit,
                          onTap: () {
                            _clearActionError();
                            setState(() => _scaleMode = PrintScaleMode.fit);
                          },
                        ),
                        _chip(
                          label: PrintScaleMode.actual.label,
                          icon: Icons.aspect_ratio_rounded,
                          selected: _scaleMode == PrintScaleMode.actual,
                          onTap: () {
                            _clearActionError();
                            setState(() => _scaleMode = PrintScaleMode.actual);
                          },
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    // Multi-photo grid selector (only when multiple photos loaded)
                    if (doc.isPhotoBatch) ...[
                      Wrap(
                        spacing: 6,
                        runSpacing: 8,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            'Grid',
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                              color: colors.onSurface,
                            ),
                          ),
                          const SizedBox(width: 4),
                          for (final count in const [1, 2, 4])
                            _chip(
                              label: '$count / page',
                              selected: _photosPerPage == count,
                              onTap: () {
                                _clearActionError();
                                setState(() => _photosPerPage = count);
                              },
                            ),
                        ],
                      ),
                      const SizedBox(height: 12),
                    ],
                    // Pages selector
                    Wrap(
                      spacing: 6,
                      runSpacing: 8,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          'Pages',
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                            color: colors.onSurface,
                          ),
                        ),
                        const SizedBox(width: 4),
                        _chip(
                          label: 'All pages',
                          selected: !_customPages,
                          onTap: () {
                            _rangeError.value = null;
                            _clearActionError();
                            setState(() => _customPages = false);
                          },
                        ),
                        _chip(
                          label: 'Custom range',
                          selected: _customPages,
                          onTap: () {
                            _clearActionError();
                            setState(() => _customPages = true);
                            WidgetsBinding.instance.addPostFrameCallback((_) {
                              if (mounted) _rangeFocus.requestFocus();
                            });
                          },
                        ),
                      ],
                    ),
                    AnimatedSize(
                      duration: const Duration(milliseconds: 180),
                      curve: Curves.easeOutCubic,
                      child: _customPages
                          ? Padding(
                              padding: const EdgeInsets.only(top: 10),
                              child: ValueListenableBuilder<String?>(
                                valueListenable: _rangeError,
                                builder: (context, errText, _) {
                                  return TextField(
                                    controller: _rangeController,
                                    focusNode: _rangeFocus,
                                    keyboardType: TextInputType.text,
                                    textInputAction: TextInputAction.done,
                                    onChanged: (v) {
                                      _clearActionError();
                                      if (_rangeError.value != null &&
                                          PrintJobOptions.isValidPageRange(v)) {
                                        _rangeError.value = null;
                                      }
                                    },
                                    decoration: InputDecoration(
                                      isDense: true,
                                      hintText: 'e.g. 1-3, 5',
                                      labelText: 'Page range',
                                      errorText: errText,
                                      prefixIcon: const Icon(
                                        Icons.format_list_numbered_rounded,
                                        size: 18,
                                      ),
                                    ),
                                  );
                                },
                              ),
                            )
                          : const SizedBox.shrink(),
                    ),
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 6,
                      runSpacing: 8,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          'Priority',
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                            color: colors.onSurface,
                          ),
                        ),
                        const SizedBox(width: 2),
                        for (final prio in PrintJobPriority.values)
                          _chip(
                            label: prio.label,
                            selected: _priority == prio,
                            onTap: () {
                              _clearActionError();
                              setState(() => _priority = prio);
                            },
                          ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 6,
                      runSpacing: 8,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          'Schedule',
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                            color: colors.onSurface,
                          ),
                        ),
                        const SizedBox(width: 2),
                        _chip(
                          label: 'Print now',
                          icon: Icons.bolt_rounded,
                          selected: _scheduledAt == null,
                          onTap: () {
                            _clearActionError();
                            setState(() => _scheduledAt = null);
                          },
                        ),
                        _chip(
                          label: _scheduledAt == null
                              ? 'Schedule time'
                              : _formatSchedule(_scheduledAt!),
                          icon: Icons.schedule_rounded,
                          selected: _scheduledAt != null,
                          onTap: _pickScheduleDateTime,
                        ),
                      ],
                    ),
                  ],
                ),
              ),
                    ],
                  ),
                ),
              ),
              // Fixed Bottom Dock: Inline Error + Printer Dropdown + Pill Print Button
              Container(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
                decoration: BoxDecoration(
                  color: AppColors.cardFill(isDark),
                  border: Border(
                    top: BorderSide(color: AppColors.cardBorder(isDark)),
                  ),
                  boxShadow: AppColors.subtleShadows(isDark),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    ValueListenableBuilder<String?>(
                      valueListenable: _actionError,
                      builder: (context, msg, _) {
                        if (msg == null || msg.isEmpty) {
                          return const SizedBox.shrink();
                        }
                        return Padding(
                          padding: const EdgeInsets.only(bottom: 10),
                          child: Container(
                            width: double.infinity,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 9,
                            ),
                            decoration: BoxDecoration(
                              color: colors.errorContainer.withValues(
                                alpha: isDark ? 0.35 : 0.65,
                              ),
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(
                                color: colors.error.withValues(alpha: 0.45),
                              ),
                            ),
                            child: Row(
                              children: [
                                Icon(
                                  Icons.error_outline_rounded,
                                  color: colors.error,
                                  size: 18,
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    msg,
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                      color: isDark
                                          ? Colors.white
                                          : colors.onErrorContainer,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
                    ShadSelect<String>(
                      label: 'PRINTER',
                      value: activeKey,
                      items: destinationItems,
                      isExpanded: true,
                      showSubtitleInTrigger: true,
                      borderRadius: 16,
                      prefixWidget: selectedItem?.iconWidget ??
                          const MobilePrinterClayIcon(
                            kind: MobilePrinterIconKind.printerDeviceIpp,
                            size: 24,
                          ),
                      prefixIcon:
                          selectedItem?.icon ?? Icons.print_rounded,
                      onChanged: (nextKey) {
                        _clearActionError();
                        setState(() => _selectedPrinterKey = nextKey);
                      },
                    ),
                    const SizedBox(height: 12),
                    TappableScale(
                      child: GestureDetector(
                        onTap: _submitSelectedDestination,
                        child: Container(
                          width: double.infinity,
                          height: 50,
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(999),
                            gradient: const LinearGradient(
                              begin: Alignment.topLeft,
                              end: Alignment.bottomRight,
                              colors: [Color(0xFF3282FF), Color(0xFF1745DF)],
                            ),
                            boxShadow: [
                              BoxShadow(
                                color: const Color(0xFF1745DF)
                                    .withValues(alpha: 0.28),
                                blurRadius: 12,
                                offset: const Offset(0, 4),
                              ),
                            ],
                          ),
                          child: Center(
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  if (_scheduledAt != null)
                                    const Icon(
                                      Icons.schedule_send_rounded,
                                      size: 19,
                                      color: Colors.white,
                                    )
                                  else
                                    const MobileButtonClayBadge(
                                      child: MobilePrinterClayIcon(
                                        kind: MobilePrinterIconKind
                                            .printerDeviceIpp,
                                        size: 15,
                                      ),
                                    ),
                                  const SizedBox(width: 8),
                                  Text(
                                    _scheduledAt != null
                                        ? 'Schedule Print'
                                        : 'Print Now',
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 15,
                                      fontWeight: FontWeight.w800,
                                      letterSpacing: -0.1,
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
        ),
      ),
    );
  }
}

class _CopiesStepper extends StatelessWidget {
  const _CopiesStepper({
    required this.value,
    required this.onChanged,
  });

  final int value;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      decoration: BoxDecoration(
        color: isDark
            ? Colors.white.withValues(alpha: 0.05)
            : const Color(0xFFF1F5F9),
        borderRadius: BorderRadius.circular(11),
        border: Border.all(
          color: isDark
              ? Colors.white.withValues(alpha: 0.08)
              : Colors.black.withValues(alpha: 0.07),
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _stepButton(
            icon: Icons.remove_rounded,
            enabled: value > 1,
            onTap: () => onChanged(value - 1),
            colors: colors,
          ),
          ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 28),
            child: Text(
              '$value',
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontWeight: FontWeight.w800,
                fontSize: 13,
              ),
            ),
          ),
          _stepButton(
            icon: Icons.add_rounded,
            enabled: value < 99,
            onTap: () => onChanged(value + 1),
            colors: colors,
          ),
        ],
      ),
    );
  }

  Widget _stepButton({
    required IconData icon,
    required bool enabled,
    required VoidCallback onTap,
    required ColorScheme colors,
  }) {
    return InkWell(
      borderRadius: BorderRadius.circular(9),
      onTap: enabled ? onTap : null,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        child: Icon(
          icon,
          size: 16,
          color: enabled
              ? colors.onSurface
              : colors.onSurfaceVariant.withValues(alpha: 0.35),
        ),
      ),
    );
  }
}
