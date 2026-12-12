import 'package:flutter/material.dart';
import '../models/print_job_options.dart';
import '../models/printer_device.dart';
import '../services/document_service.dart';
import '../theme/app_theme.dart';
import 'app_loaders.dart';
import 'app_transitions.dart';
import 'feature_card.dart';

/// Modal bottom sheet allowing users to configure copies, page range,
/// paper size, orientation, and scaling before choosing a destination printer.
class PrintOptionsSheet extends StatefulWidget {
  const PrintOptionsSheet({
    super.key,
    required this.document,
    required this.printers,
    required this.onSelectSystem,
    required this.onSelectPrinter,
    this.onPreview,
  });

  final SelectedDocument document;
  final List<PrinterDevice> printers;
  final void Function(PrintJobOptions options) onSelectSystem;
  final void Function(PrinterDevice printer, PrintJobOptions options)
      onSelectPrinter;
  final Future<String?> Function(PrintJobOptions options)? onPreview;

  @override
  State<PrintOptionsSheet> createState() => _PrintOptionsSheetState();
}

class _PrintOptionsSheetState extends State<PrintOptionsSheet> {
  int _copies = 1;
  bool _customPages = false;
  PrintPaperSize _paperSize = PrintPaperSize.a4;
  bool _landscape = false;
  PrintScaleMode _scaleMode = PrintScaleMode.fit;
  int _photosPerPage = 1;
  bool _previewing = false;
  final TextEditingController _rangeController = TextEditingController();
  final FocusNode _rangeFocus = FocusNode();
  final ValueNotifier<String?> _rangeError = ValueNotifier<String?>(null);
  final ValueNotifier<String?> _actionError = ValueNotifier<String?>(null);

  @override
  void dispose() {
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
      );
    }

    _rangeError.value = null;
    return PrintJobOptions(
      copies: _copies,
      paperSize: _paperSize,
      landscape: _landscape,
      scaleMode: _scaleMode,
      photosPerPage: widget.document.isPhotoBatch ? _photosPerPage : 1,
    );
  }

  void _pickSystem() {
    final opts = _buildValidatedOptions();
    if (opts == null) return;
    Navigator.pop(context);
    widget.onSelectSystem(opts);
  }

  void _pickPrinter(PrinterDevice printer) {
    final opts = _buildValidatedOptions();
    if (opts == null) return;
    Navigator.pop(context);
    widget.onSelectPrinter(printer, opts);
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

    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: maxHeight),
        child: SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(20, 4, 20, 24 + viewInsets),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: brand.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: const Icon(Icons.print_rounded, color: brand, size: 24),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Print Document',
                          style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'Adjust settings and pick a printer',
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
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                decoration: BoxDecoration(
                  color: isDark ? const Color(0xFF161E30) : const Color(0xFFF1F5F9),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                    color: isDark
                        ? Colors.white.withValues(alpha: 0.08)
                        : Colors.black.withValues(alpha: 0.06),
                  ),
                ),
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: doc.extension == 'pdf'
                            ? const Color(0xFFEF4444).withValues(alpha: 0.12)
                            : brand.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Icon(
                        doc.isPhotoBatch
                            ? Icons.photo_library_rounded
                            : (doc.extension == 'pdf'
                                ? Icons.picture_as_pdf_rounded
                                : Icons.description_rounded),
                        color: doc.extension == 'pdf'
                            ? const Color(0xFFEF4444)
                            : brand,
                        size: 20,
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
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: isDark ? const Color(0xFF131B2E) : Colors.white,
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(
                    color: isDark
                        ? Colors.white.withValues(alpha: 0.08)
                        : Colors.black.withValues(alpha: 0.07),
                  ),
                ),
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
                  ],
                ),
              ),
              ValueListenableBuilder<String?>(
                valueListenable: _actionError,
                builder: (context, msg, _) {
                  if (msg == null || msg.isEmpty) {
                    return const SizedBox.shrink();
                  }
                  return Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 10,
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
              const SizedBox(height: 18),
              Text(
                'DESTINATION',
                style: TextStyle(
                  fontWeight: FontWeight.w800,
                  fontSize: 11,
                  letterSpacing: 1.2,
                  color: colors.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 10),
              FeatureCard(
                icon: Icons.phone_android_rounded,
                title: 'Android print service',
                subtitle: 'System print spooler',
                onTap: _pickSystem,
                tint: const Color(0xFF10B981),
              ),
              const SizedBox(height: 10),
              if (widget.printers.isNotEmpty)
                for (final printer in widget.printers)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: FeatureCard(
                      icon: printer.isIpp
                          ? Icons.print_rounded
                          : Icons.desktop_windows_rounded,
                      title: printer.name,
                      subtitle: printer.isIpp
                          ? '${printer.host}:${printer.port} • IPP PDF'
                          : '${printer.host} • ${printer.useConnector ? 'Windows Agent' : 'SMB Spooler'}',
                      tint: printer.isIpp ? brand : const Color(0xFF0078D4),
                      onTap: () => _pickPrinter(printer),
                    ),
                  )
              else
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Text(
                    'No saved printers yet. Add one in the Printers tab.',
                    style: TextStyle(
                      color: colors.onSurfaceVariant,
                      fontSize: 12,
                    ),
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
