import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:pdf/pdf.dart';
import 'package:printing/printing.dart';

import '../models/print_job_options.dart';
import '../services/document_service.dart';
import '../theme/app_theme.dart';
import '../widgets/app_loaders.dart';
import '../widgets/app_ui_kit.dart';
import '../widgets/excel_preview_view.dart';
import '../widgets/nitro_mobile_artwork.dart';

/// Soft-neumorphic document preview screen matching NitroQ's Indigo/Cobalt UI.
///
/// Replaces stock `PdfPreview` gray backdrops, heavy drop shadows, and the
/// bright-blue bottom bar with a minimal translucent header, softly elevated
/// pages, and a floating Share + Print pill dock.
class PrintPreviewScreen extends StatefulWidget {
  const PrintPreviewScreen({
    super.key,
    required this.documentName,
    required this.optionsSummary,
    required this.pdfBytes,
    required this.pageFormat,
    this.initialOptions = const PrintJobOptions(),
    this.spreadsheetSheets,
    this.onRebuildPdf,
    this.onOptionsChanged,
    this.onPrintWithNitroQ,
    this.onShare,
    this.onPrint,
    this.previewOverride,
  });

  final String documentName;
  final String optionsSummary;
  final Uint8List pdfBytes;
  final PdfPageFormat pageFormat;
  final PrintJobOptions initialOptions;
  final List<ExcelSheetData>? spreadsheetSheets;
  final Future<PreparedPdfResult> Function(PrintJobOptions options)?
      onRebuildPdf;
  final ValueChanged<PrintJobOptions>? onOptionsChanged;
  final Future<void> Function(PrintJobOptions currentOptions)?
      onPrintWithNitroQ;
  final Future<bool> Function()? onShare;
  final Future<bool> Function()? onPrint;

  @visibleForTesting
  final Widget? previewOverride;

  @override
  State<PrintPreviewScreen> createState() => _PrintPreviewScreenState();
}

class _PrintPreviewScreenState extends State<PrintPreviewScreen> {
  bool _sharing = false;
  bool _printing = false;
  bool _updatingPdf = false;
  int _modeIndex = 0; // 0 = Sheet & Cutoffs (for Excel/CSV), 1 = Print Pages (PDF)
  int _pdfRevision = 0;
  int _rebuildEpoch = 0;

  late Uint8List _pdfBytes;
  late PdfPageFormat _pageFormat;
  late PrintJobOptions _options;
  late String _optionsSummary;

  bool get _hasSpreadsheet =>
      widget.spreadsheetSheets != null && widget.spreadsheetSheets!.isNotEmpty;

  @override
  void initState() {
    super.initState();
    _pdfBytes = widget.pdfBytes;
    _pageFormat = widget.pageFormat;
    _options = widget.initialOptions;
    _optionsSummary = widget.optionsSummary;
  }

  String get _pdfFileName => widget.documentName.toLowerCase().endsWith('.pdf')
      ? widget.documentName
      : '${widget.documentName}.pdf';

  Future<void> _updateOptions(PrintJobOptions next) async {
    final prevOptions = _options;
    final prevPageFormat = _pageFormat;
    final prevSummary = _optionsSummary;
    final epoch = ++_rebuildEpoch;
    setState(() {
      _options = next;
      _pageFormat = next.paperSize.pdfPageFormat(landscape: next.landscape);
      _optionsSummary = next.summary;
      _updatingPdf = widget.onRebuildPdf != null;
    });
    widget.onOptionsChanged?.call(next);

    if (widget.onRebuildPdf == null) return;
    try {
      final rebuilt = await widget.onRebuildPdf!(next);
      if (!mounted || epoch != _rebuildEpoch) return;
      setState(() {
        _pdfBytes = rebuilt.bytes;
        _pdfRevision++;
      });
    } catch (e) {
      if (mounted && epoch == _rebuildEpoch) {
        setState(() {
          _options = prevOptions;
          _pageFormat = prevPageFormat;
          _optionsSummary = prevSummary;
        });
        widget.onOptionsChanged?.call(prevOptions);
        showNitroToast(
          context,
          e.toString().replaceFirst('Exception: ', '').replaceFirst('FormatException: ', ''),
        );
      }
    } finally {
      if (mounted && epoch == _rebuildEpoch) {
        setState(() => _updatingPdf = false);
      }
    }
  }

  Future<void> _handleShare() async {
    if (_sharing || _printing) return;
    setState(() => _sharing = true);
    try {
      if (widget.onShare != null) {
        await widget.onShare!();
      } else {
        await Printing.sharePdf(
          bytes: _pdfBytes,
          filename: _pdfFileName,
        );
      }
    } catch (e) {
      if (mounted) {
        showNitroToast(
          context,
          'Could not share document: ${e.toString().replaceFirst('Exception: ', '')}',
        );
      }
    } finally {
      if (mounted) setState(() => _sharing = false);
    }
  }

  Future<void> _handlePrint() async {
    if (_sharing || _printing) return;
    setState(() => _printing = true);
    try {
      if (widget.onPrint != null) {
        await widget.onPrint!();
      } else if (widget.onPrintWithNitroQ != null) {
        await widget.onPrintWithNitroQ!(_options);
      } else {
        await Printing.layoutPdf(
          name: widget.documentName,
          format: _pageFormat,
          onLayout: (_) async => _pdfBytes,
        );
      }
    } catch (e) {
      if (mounted) {
        showNitroToast(
          context,
          'Print preview failed: ${e.toString().replaceFirst('Exception: ', '')}',
        );
      }
    } finally {
      if (mounted) setState(() => _printing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final scaffoldBg = isDark ? AppColors.darkScaffold : AppColors.lightScaffold;
    final titleColor = isDark ? Colors.white : AppColors.lightTextPrimary;
    final subColor = isDark ? const Color(0xFFA9B7D9) : AppColors.lightTextSecondary;

    final pageShadow = isDark
        ? [
            BoxShadow(
              color: const Color(0xFF040712).withValues(alpha: 0.28),
              blurRadius: 14,
              offset: const Offset(0, 6),
            ),
          ]
        : [
            BoxShadow(
              color: const Color(0xFF6B7AA8).withValues(alpha: 0.14),
              blurRadius: 18,
              offset: const Offset(0, 8),
            ),
            BoxShadow(
              color: const Color(0xFF6B7AA8).withValues(alpha: 0.05),
              blurRadius: 5,
              offset: const Offset(0, 2),
            ),
          ];

    return Scaffold(
      backgroundColor: scaffoldBg,
      body: Stack(
        children: [
          Column(
            children: [
              // Clean soft-neumorphic top header
              SafeArea(
                bottom: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
                  child: Row(
                    children: [
                      _PreviewCircleBackButton(
                        isDark: isDark,
                        onTap: () => Navigator.of(context).maybePop(),
                      ),
                      const SizedBox(width: 12),
                      MobileDocTypeBadge(
                        fileName: widget.documentName,
                        size: 38,
                      ),
                      const SizedBox(width: 11),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              widget.documentName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 15.5,
                                fontWeight: FontWeight.w800,
                                letterSpacing: -0.2,
                                color: titleColor,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              _optionsSummary,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w600,
                                color: subColor,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              if (_hasSpreadsheet)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                  child: _PreviewModeSwitcher(
                    modeIndex: _modeIndex,
                    isDark: isDark,
                    onChanged: (idx) => setState(() => _modeIndex = idx),
                  ),
                ),
              if (widget.onRebuildPdf != null &&
                  !(_hasSpreadsheet && _modeIndex == 0))
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                  child: _PreviewLayoutBar(
                    options: _options,
                    updating: _updatingPdf,
                    isDark: isDark,
                    onChanged: _updateOptions,
                  ),
                ),
              // Subtle divider hairline so pages feel crisp beneath the header
              Container(
                height: 1,
                margin: const EdgeInsets.symmetric(horizontal: 20),
                color: isDark
                    ? Colors.white.withValues(alpha: 0.06)
                    : const Color(0xFFDCE3F5).withValues(alpha: 0.8),
              ),
              // Interactive document canvas without heavy black shadows or stock bar
              Expanded(
                child: (_hasSpreadsheet && _modeIndex == 0)
                    ? ExcelPreviewView(
                        sheets: widget.spreadsheetSheets!,
                        options: _options,
                        updatingPdf: _updatingPdf,
                        onUpdateOptions: widget.onRebuildPdf != null
                            ? _updateOptions
                            : null,
                      )
                    : (widget.previewOverride ??
                        PdfPreview(
                          key: ValueKey<int>(_pdfRevision),
                          build: (_) async => _pdfBytes,
                          initialPageFormat: _pageFormat,
                      canChangeOrientation: false,
                      canChangePageFormat: false,
                      canDebug: false,
                      dynamicLayout: false,
                      allowPrinting: false,
                      allowSharing: false,
                      useActions: false,
                      pdfFileName: _pdfFileName,
                      scrollViewDecoration: const BoxDecoration(
                        color: Colors.transparent,
                      ),
                      pdfPreviewPageDecoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(
                          color: isDark
                              ? Colors.white.withValues(alpha: 0.14)
                              : const Color(0xFFD9E2F5),
                          width: 1.0,
                        ),
                        boxShadow: pageShadow,
                      ),
                      previewPageMargin:
                          const EdgeInsets.fromLTRB(18, 12, 18, 14),
                      padding: const EdgeInsets.fromLTRB(0, 6, 0, 114),
                      loadingWidget: const Center(
                        child: PrinterPulseLoader(size: 56),
                      ),
                      onError: (context, error) => Center(
                        child: Padding(
                          padding: const EdgeInsets.all(24),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const MobileHostClayIcon(
                                kind: MobileHostIconKind.toastError,
                                size: 48,
                              ),
                              const SizedBox(height: 12),
                              Text(
                                'Could not render preview',
                                style: TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w800,
                                  color: titleColor,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                'Tap Print or Share below to open the file.',
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  fontSize: 12.5,
                                  color: subColor,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    )),
              ),
            ],
          ),
          // Floating soft-neumorphic bottom action dock
          Align(
            alignment: Alignment.bottomCenter,
            child: SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 14),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 400),
                  child: Container(
                    padding: const EdgeInsets.all(6),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(999),
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: isDark
                            ? const [Color(0xFF202B4A), Color(0xFF161E35)]
                            : const [Color(0xFFFDFEFF), Color(0xFFF1F4FD)],
                      ),
                      border: Border.all(
                        color: isDark
                            ? Colors.white.withValues(alpha: 0.11)
                            : Colors.white.withValues(alpha: 0.94),
                        width: 1.15,
                      ),
                      boxShadow: AppColors.subtleShadows(isDark),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          flex: 4,
                          child: _PreviewActionPill(
                            icon: Icons.ios_share_rounded,
                            label: 'Share',
                            busy: _sharing,
                            isDark: isDark,
                            primary: false,
                            onTap: _handleShare,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          flex: 6,
                          child: _PreviewActionPill(
                            icon: Icons.print_rounded,
                            label: 'Print',
                            busy: _printing,
                            isDark: isDark,
                            primary: true,
                            onTap: _handlePrint,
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
    );
  }
}

class _PreviewCircleBackButton extends StatefulWidget {
  const _PreviewCircleBackButton({
    required this.isDark,
    required this.onTap,
  });

  final bool isDark;
  final VoidCallback onTap;

  @override
  State<_PreviewCircleBackButton> createState() =>
      _PreviewCircleBackButtonState();
}

class _PreviewCircleBackButtonState extends State<_PreviewCircleBackButton> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTapDown: (_) => setState(() => _pressed = true),
      onTapUp: (_) => setState(() => _pressed = false),
      onTapCancel: () => setState(() => _pressed = false),
      onTap: widget.onTap,
      child: Semantics(
        button: true,
        label: 'Back',
        child: AnimatedScale(
          scale: _pressed ? 0.92 : 1.0,
          duration: const Duration(milliseconds: 110),
          curve: Curves.easeOutCubic,
          child: Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: AppColors.cardFill(widget.isDark),
              border: Border.all(
                color: AppColors.cardBorder(widget.isDark),
                width: 1.0,
              ),
              boxShadow: AppColors.subtleShadows(widget.isDark),
            ),
            child: Icon(
              Icons.arrow_back_rounded,
              size: 20,
              color: widget.isDark
                  ? const Color(0xFFEAF0FF)
                  : AppColors.lightTextPrimary,
            ),
          ),
        ),
      ),
    );
  }
}

class _PreviewActionPill extends StatefulWidget {
  const _PreviewActionPill({
    required this.icon,
    required this.label,
    required this.busy,
    required this.isDark,
    required this.primary,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool busy;
  final bool isDark;
  final bool primary;
  final VoidCallback onTap;

  @override
  State<_PreviewActionPill> createState() => _PreviewActionPillState();
}

class _PreviewActionPillState extends State<_PreviewActionPill> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final fgColor = widget.primary
        ? Colors.white
        : (widget.isDark
            ? const Color(0xFFD8E4FF)
            : AppColors.lightTextPrimary);

    return GestureDetector(
      onTapDown: (_) => setState(() => _pressed = true),
      onTapUp: (_) => setState(() => _pressed = false),
      onTapCancel: () => setState(() => _pressed = false),
      onTap: widget.busy ? null : widget.onTap,
      child: AnimatedScale(
        scale: _pressed ? 0.96 : 1.0,
        duration: const Duration(milliseconds: 110),
        curve: Curves.easeOutCubic,
        child: Container(
          height: 46,
          padding: const EdgeInsets.symmetric(horizontal: 14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(999),
            gradient: widget.primary
                ? const LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [Color(0xFF3282FF), Color(0xFF1745DF)],
                  )
                : LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: widget.isDark
                        ? const [Color(0xFF28375E), Color(0xFF202C4D)]
                        : const [Color(0xFFEAF0FC), Color(0xFFDFE8FA)],
                  ),
            border: Border.all(
              color: widget.primary
                  ? Colors.white.withValues(alpha: 0.24)
                  : (widget.isDark
                      ? Colors.white.withValues(alpha: 0.08)
                      : Colors.white.withValues(alpha: 0.72)),
              width: 1.0,
            ),
            boxShadow: widget.primary
                ? [
                    BoxShadow(
                      color: const Color(0xFF1745DF).withValues(alpha: 0.26),
                      blurRadius: 12,
                      offset: const Offset(0, 4),
                    ),
                  ]
                : null,
          ),
          child: Center(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (widget.busy)
                    SizedBox(
                      width: 17,
                      height: 17,
                      child: CircularProgressIndicator(
                        strokeWidth: 2.2,
                        valueColor: AlwaysStoppedAnimation<Color>(fgColor),
                      ),
                    )
                  else
                    Icon(widget.icon, size: 18, color: fgColor),
                  const SizedBox(width: 7),
                  Text(
                    widget.label,
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.1,
                      color: fgColor,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _PreviewModeSwitcher extends StatelessWidget {
  const _PreviewModeSwitcher({
    required this.modeIndex,
    required this.isDark,
    required this.onChanged,
  });

  final int modeIndex;
  final bool isDark;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    final containerBg =
        isDark ? const Color(0xFF17203A) : const Color(0xFFE3E9F8);

    Widget pill(int idx, IconData icon, String label) {
      final active = modeIndex == idx;
      return Expanded(
        child: GestureDetector(
          onTap: () => onChanged(idx),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 160),
            curve: Curves.easeOutCubic,
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(999),
              color: active ? AppColors.cardFill(isDark) : Colors.transparent,
              boxShadow: active ? AppColors.subtleShadows(isDark) : null,
            ),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    icon,
                    size: 16,
                    color: active
                        ? AppColors.brand
                        : (isDark
                            ? const Color(0xFFA9B7D9)
                            : AppColors.lightTextSecondary),
                  ),
                  const SizedBox(width: 6),
                  Text(
                    label,
                    style: TextStyle(
                      fontSize: 12.2,
                      fontWeight: FontWeight.w800,
                      color: active
                          ? (isDark ? Colors.white : AppColors.lightTextPrimary)
                          : (isDark
                              ? const Color(0xFFA9B7D9)
                              : AppColors.lightTextSecondary),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: containerBg,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        children: [
          pill(0, Icons.table_chart_rounded, 'Sheet & Cutoffs'),
          pill(1, Icons.picture_as_pdf_rounded, 'Print Pages'),
        ],
      ),
    );
  }
}

class _PreviewLayoutBar extends StatelessWidget {
  const _PreviewLayoutBar({
    required this.options,
    required this.updating,
    required this.isDark,
    required this.onChanged,
  });

  final PrintJobOptions options;
  final bool updating;
  final bool isDark;
  final ValueChanged<PrintJobOptions> onChanged;

  @override
  Widget build(BuildContext context) {
    final bg = isDark ? const Color(0xFF17203A) : const Color(0xFFE3E9F8);

    Widget buildPair({
      required String leftLabel,
      required IconData leftIcon,
      required String rightLabel,
      required IconData rightIcon,
      required bool rightSelected,
      required ValueChanged<bool> onSelect,
    }) {
      Widget seg(String label, IconData icon, bool selected, VoidCallback onTap) {
        final fg = selected
            ? AppColors.brand
            : (isDark
                ? const Color(0xFFA9B7D9)
                : AppColors.lightTextSecondary);
        return GestureDetector(
          onTap: onTap,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 140),
            curve: Curves.easeOutCubic,
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(999),
              color: selected ? AppColors.cardFill(isDark) : Colors.transparent,
              boxShadow: selected ? AppColors.subtleShadows(isDark) : null,
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 14, color: fg),
                const SizedBox(width: 5),
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w800,
                    color: selected
                        ? (isDark ? Colors.white : AppColors.lightTextPrimary)
                        : fg,
                  ),
                ),
              ],
            ),
          ),
        );
      }

      return Container(
        padding: const EdgeInsets.all(3),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(999),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            seg(leftLabel, leftIcon, !rightSelected, () => onSelect(false)),
            seg(rightLabel, rightIcon, rightSelected, () => onSelect(true)),
          ],
        ),
      );
    }

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: AppColors.cardFill(isDark),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppColors.cardBorder(isDark)),
        boxShadow: AppColors.subtleShadows(isDark),
      ),
      child: Wrap(
        spacing: 8,
        runSpacing: 6,
        crossAxisAlignment: WrapCrossAlignment.center,
        alignment: WrapAlignment.spaceBetween,
        children: [
          buildPair(
            leftLabel: 'Portrait',
            leftIcon: Icons.stay_current_portrait_rounded,
            rightLabel: 'Landscape',
            rightIcon: Icons.stay_current_landscape_rounded,
            rightSelected: options.landscape,
            onSelect: (landscape) {
              if (landscape != options.landscape) {
                onChanged(options.copyWith(landscape: landscape));
              }
            },
          ),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              buildPair(
                leftLabel: 'Fit',
                leftIcon: Icons.fit_screen_rounded,
                rightLabel: 'Actual',
                rightIcon: Icons.aspect_ratio_rounded,
                rightSelected: options.scaleMode == PrintScaleMode.actual,
                onSelect: (actual) {
                  final mode = actual ? PrintScaleMode.actual : PrintScaleMode.fit;
                  if (mode != options.scaleMode) {
                    onChanged(options.copyWith(scaleMode: mode));
                  }
                },
              ),
              if (updating) ...[
                const SizedBox(width: 8),
                const SizedBox(
                  width: 14,
                  height: 14,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }
}
