import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../models/print_job_options.dart';
import '../services/document_service.dart';
import '../services/excel_layout_planner.dart';
import '../theme/app_theme.dart';

/// Interactive Excel / CSV preview with PC-style dashed print page-break cut-off lines.
///
/// Users can inspect column & row cut-offs for the chosen paper/orientation/scale,
/// switch worksheet tabs, and toggle Portrait/Landscape or Fit/Actual live.
class ExcelPreviewView extends StatefulWidget {
  const ExcelPreviewView({
    super.key,
    required this.sheets,
    required this.options,
    this.onUpdateOptions,
    this.updatingPdf = false,
  });

  final List<ExcelSheetData> sheets;
  final PrintJobOptions options;
  final ValueChanged<PrintJobOptions>? onUpdateOptions;
  final bool updatingPdf;

  @override
  State<ExcelPreviewView> createState() => _ExcelPreviewViewState();
}

class _ExcelPreviewViewState extends State<ExcelPreviewView> {
  static const int _maxPreviewRows = 450;

  int _selectedSheetIndex = 0;

  @override
  void didUpdateWidget(covariant ExcelPreviewView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_selectedSheetIndex >= widget.sheets.length) {
      _selectedSheetIndex = 0;
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final sheet = widget.sheets[_selectedSheetIndex];
    final plan = ExcelLayoutPlanner.plan(sheet, options: widget.options);

    final totalRows = sheet.rows.length;
    final displayRows = math.min(totalRows, _maxPreviewRows);
    final truncated = totalRows > _maxPreviewRows;
    final colCount = plan.columnWidths.length;

    // Scale PDF point widths to comfortable touch-readable DP widths (~1.42x)
    final colPixelWidths = [
      for (final w in plan.columnWidths) (w * 1.42).clamp(64.0, 210.0),
    ];
    const rowNumWidth = 42.0;
    final gridTotalWidth =
        rowNumWidth + colPixelWidths.fold<double>(0.0, (a, b) => a + b);

    final primaryText = isDark ? Colors.white : AppColors.lightTextPrimary;
    final secondaryText =
        isDark ? const Color(0xFFA9B7D9) : AppColors.lightTextSecondary;

    final firstCutCol = plan.horizontalCutAfterCols.isEmpty
        ? null
        : (plan.horizontalCutAfterCols.toList()..sort()).first;

    final fitStatusText = plan.fitsSinglePageWidth
        ? 'All columns fit width'
        : 'Cut after Col ${ExcelLayoutPlanner.columnLabel(firstCutCol!)} (${plan.pagesWide} wide)';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // 1. Compact Page-Fit Status & Quick Orientation/Scale Adjust Bar
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
          child: Container(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
            decoration: BoxDecoration(
              color: AppColors.cardFill(isDark),
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: AppColors.cardBorder(isDark)),
              boxShadow: AppColors.subtleShadows(isDark),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    _StatusChip(
                      icon: plan.fitsSinglePageWidth
                          ? Icons.check_circle_rounded
                          : Icons.content_cut_rounded,
                      label: fitStatusText,
                      accent: plan.fitsSinglePageWidth
                          ? AppColors.success
                          : const Color(0xFFEA580C),
                      isDark: isDark,
                    ),
                    _StatusChip(
                      icon: Icons.description_outlined,
                      label:
                          '${plan.totalPages} ${plan.totalPages == 1 ? 'page' : 'pages'}',
                      accent: AppColors.brand,
                      isDark: isDark,
                    ),
                    if (widget.updatingPdf)
                      const SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                  ],
                ),
                if (widget.onUpdateOptions != null) ...[
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      _QuickToggleGroup(
                        isDark: isDark,
                        leftLabel: 'Portrait',
                        rightLabel: 'Landscape',
                        rightSelected: widget.options.landscape,
                        onSelect: (landscape) {
                          if (landscape != widget.options.landscape) {
                            widget.onUpdateOptions!(
                              widget.options.copyWith(landscape: landscape),
                            );
                          }
                        },
                      ),
                      _QuickToggleGroup(
                        isDark: isDark,
                        leftLabel: 'Fit Width',
                        rightLabel: 'Actual',
                        rightSelected:
                            widget.options.scaleMode == PrintScaleMode.actual,
                        onSelect: (actual) {
                          final mode = actual
                              ? PrintScaleMode.actual
                              : PrintScaleMode.fit;
                          if (mode != widget.options.scaleMode) {
                            widget.onUpdateOptions!(
                              widget.options.copyWith(scaleMode: mode),
                            );
                          }
                        },
                      ),
                    ],
                  ),
                ],
                const SizedBox(height: 7),
                Row(
                  children: [
                    _LegendLineSample(
                      color: const Color(0xFFEA580C),
                      label: 'Column cut-off',
                      textColor: secondaryText,
                    ),
                    const SizedBox(width: 14),
                    _LegendLineSample(
                      color: isDark ? const Color(0xFF5CA6FF) : AppColors.brand,
                      label: 'Page break',
                      textColor: secondaryText,
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),

        // 2. Multi-sheet selector tabs (when workbook has > 1 sheet)
        if (widget.sheets.length > 1)
          SizedBox(
            height: 38,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
              itemCount: widget.sheets.length,
              separatorBuilder: (_, __) => const SizedBox(width: 8),
              itemBuilder: (context, idx) {
                final active = idx == _selectedSheetIndex;
                return GestureDetector(
                  onTap: () => setState(() => _selectedSheetIndex = idx),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 160),
                    padding: const EdgeInsets.symmetric(horizontal: 13),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(999),
                      color: active
                          ? AppColors.brand
                          : AppColors.cardFill(isDark),
                      border: Border.all(
                        color: active
                            ? AppColors.brand
                            : AppColors.cardBorder(isDark),
                      ),
                    ),
                    child: Center(
                      child: Text(
                        widget.sheets[idx].name,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: active ? Colors.white : primaryText,
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),

        // 3. Scrollable 2D Spreadsheet Grid with PC Page-Break Cut-off Lines
        Expanded(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 2, 16, 0),
            child: Container(
              clipBehavior: Clip.antiAlias,
              decoration: BoxDecoration(
                color: isDark ? const Color(0xFF151D33) : Colors.white,
                borderRadius: BorderRadius.circular(22),
                border: Border.all(
                  color: isDark
                      ? Colors.white.withValues(alpha: 0.12)
                      : const Color(0xFFD5DFF4),
                  width: 1.0,
                ),
                boxShadow: AppColors.subtleShadows(isDark),
              ),
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: SizedBox(
                  width: gridTotalWidth,
                  child: Column(
                    children: [
                      // Frozen A / B / C Column Headers with Vertical Cut Badges
                      _ColumnHeaderRow(
                        colCount: colCount,
                        colWidths: colPixelWidths,
                        rowNumWidth: rowNumWidth,
                        horizontalCutAfterCols: plan.horizontalCutAfterCols,
                        isDark: isDark,
                      ),
                      // Scrollable Sheet Rows + Horizontal Page Break Dividers
                      Expanded(
                        child: ListView.builder(
                          padding: const EdgeInsets.only(bottom: 108),
                          itemCount: displayRows + (truncated ? 1 : 0),
                          itemBuilder: (context, rowIdx) {
                            if (truncated && rowIdx == displayRows) {
                              return Padding(
                                padding: const EdgeInsets.all(14),
                                child: Text(
                                  'Showing first $_maxPreviewRows of $totalRows rows. All $totalRows rows are included when printing.',
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                    color: secondaryText,
                                  ),
                                ),
                              );
                            }

                            final row = sheet.rows[rowIdx];
                            final isHeaderRow = rowIdx == 0;
                            final isVerticalBreak =
                                plan.verticalCutAfterRows.contains(rowIdx);

                            // Find matching 1-based page break label if cut occurs here
                            final pageBreakIndex = _pageNumberAfterRow(
                              plan,
                              rowIdx,
                            );

                            return Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                _DataRowStrip(
                                  rowIndex: rowIdx,
                                  row: row,
                                  colCount: colCount,
                                  colWidths: colPixelWidths,
                                  rowNumWidth: rowNumWidth,
                                  isHeaderRow: isHeaderRow,
                                  horizontalCutAfterCols:
                                      plan.horizontalCutAfterCols,
                                  isDark: isDark,
                                ),
                                if (isVerticalBreak)
                                  _HorizontalPageBreakLine(
                                    nextPageNumber: pageBreakIndex,
                                    isDark: isDark,
                                  ),
                              ],
                            );
                          },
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
    );
  }

  int _pageNumberAfterRow(ExcelSheetPrintPlan plan, int rowIdx) {
    if (plan.rowSlicesByColumnSlice.isEmpty) return 2;
    final primary = plan.rowSlicesByColumnSlice.first;
    for (var i = 0; i < primary.length - 1; i++) {
      if (primary[i].endRow - 1 == rowIdx) {
        return i + 2;
      }
    }
    return 2;
  }
}

class _ColumnHeaderRow extends StatelessWidget {
  const _ColumnHeaderRow({
    required this.colCount,
    required this.colWidths,
    required this.rowNumWidth,
    required this.horizontalCutAfterCols,
    required this.isDark,
  });

  final int colCount;
  final List<double> colWidths;
  final double rowNumWidth;
  final Set<int> horizontalCutAfterCols;
  final bool isDark;

  @override
  Widget build(BuildContext context) {
    final bg = isDark ? const Color(0xFF1D2847) : const Color(0xFFF1F5FE);
    final border = isDark
        ? Colors.white.withValues(alpha: 0.10)
        : const Color(0xFFD7E1F5);
    final fg = isDark ? const Color(0xFFD6E2FF) : AppColors.lightTextPrimary;

    return Container(
      height: 34,
      decoration: BoxDecoration(
        color: bg,
        border: Border(bottom: BorderSide(color: border, width: 1.0)),
      ),
      child: Row(
        children: [
          Container(
            width: rowNumWidth,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              border: Border(right: BorderSide(color: border, width: 0.8)),
            ),
            child: Text(
              '#',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w800,
                color: fg.withValues(alpha: 0.65),
              ),
            ),
          ),
          for (var c = 0; c < colCount; c++)
            Stack(
              clipBehavior: Clip.none,
              children: [
                Container(
                  width: colWidths[c],
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    border: Border(
                      right: BorderSide(
                        color: horizontalCutAfterCols.contains(c)
                            ? Colors.transparent
                            : border,
                        width: 0.8,
                      ),
                    ),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        ExcelLayoutPlanner.columnLabel(c),
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w800,
                          color: fg,
                        ),
                      ),
                      if (horizontalCutAfterCols.contains(c)) ...[
                        const SizedBox(width: 4),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 5,
                            vertical: 1.5,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xFFEA580C),
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: const Text(
                            'Cut',
                            style: TextStyle(
                              fontSize: 9,
                              fontWeight: FontWeight.w800,
                              color: Colors.white,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                if (horizontalCutAfterCols.contains(c))
                  Positioned(
                    right: 0,
                    top: 0,
                    bottom: 0,
                    child: CustomPaint(
                      size: const Size(2, 34),
                      painter: _DashedVerticalPainter(
                        color: const Color(0xFFEA580C),
                      ),
                    ),
                  ),
              ],
            ),
        ],
      ),
    );
  }
}

class _DataRowStrip extends StatelessWidget {
  const _DataRowStrip({
    required this.rowIndex,
    required this.row,
    required this.colCount,
    required this.colWidths,
    required this.rowNumWidth,
    required this.isHeaderRow,
    required this.horizontalCutAfterCols,
    required this.isDark,
  });

  final int rowIndex;
  final List<String> row;
  final int colCount;
  final List<double> colWidths;
  final double rowNumWidth;
  final bool isHeaderRow;
  final Set<int> horizontalCutAfterCols;
  final bool isDark;

  @override
  Widget build(BuildContext context) {
    final border = isDark
        ? Colors.white.withValues(alpha: 0.08)
        : const Color(0xFFE3EAF8);
    final rowBg = isHeaderRow
        ? (isDark ? const Color(0xFF1F2B4B) : const Color(0xFFF6F8FE))
        : (rowIndex.isEven
            ? Colors.transparent
            : (isDark
                ? Colors.white.withValues(alpha: 0.02)
                : const Color(0xFFFAFCFF)));
    final fg = isDark ? const Color(0xFFEAF0FF) : AppColors.lightTextPrimary;

    return IntrinsicHeight(
      child: Container(
        decoration: BoxDecoration(
          color: rowBg,
          border: Border(bottom: BorderSide(color: border, width: 0.8)),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              width: rowNumWidth,
              padding: const EdgeInsets.symmetric(vertical: 8),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: isDark
                    ? const Color(0xFF192340)
                    : const Color(0xFFF5F8FE),
                border: Border(right: BorderSide(color: border, width: 0.8)),
              ),
              child: Text(
                '${rowIndex + 1}',
                style: TextStyle(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w700,
                  color: fg.withValues(alpha: 0.55),
                ),
              ),
            ),
            for (var c = 0; c < colCount; c++)
              Stack(
                children: [
                  Container(
                    width: colWidths[c],
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 7,
                    ),
                    alignment: Alignment.centerLeft,
                    decoration: BoxDecoration(
                      border: Border(
                        right: BorderSide(
                          color: horizontalCutAfterCols.contains(c)
                              ? Colors.transparent
                              : border,
                          width: 0.8,
                        ),
                      ),
                    ),
                    child: Text(
                      c < row.length ? row[c] : '',
                      style: TextStyle(
                        fontSize: isHeaderRow ? 11.8 : 11.3,
                        fontWeight:
                            isHeaderRow ? FontWeight.w800 : FontWeight.w500,
                        color: fg,
                        height: 1.25,
                      ),
                    ),
                  ),
                  if (horizontalCutAfterCols.contains(c))
                    Positioned(
                      right: 0,
                      top: 0,
                      bottom: 0,
                      child: CustomPaint(
                        size: const Size(2.2, double.infinity),
                        painter: _DashedVerticalPainter(
                          color: const Color(0xFFEA580C),
                        ),
                      ),
                    ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}

class _HorizontalPageBreakLine extends StatelessWidget {
  const _HorizontalPageBreakLine({
    required this.nextPageNumber,
    required this.isDark,
  });

  final int nextPageNumber;
  final bool isDark;

  @override
  Widget build(BuildContext context) {
    final color = isDark ? const Color(0xFF5CA6FF) : AppColors.brand;
    return Container(
      height: 22,
      color: color.withValues(alpha: isDark ? 0.10 : 0.06),
      child: Stack(
        alignment: Alignment.centerLeft,
        children: [
          Positioned.fill(
            child: CustomPaint(
              painter: _DashedHorizontalPainter(color: color),
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(left: 10),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              decoration: BoxDecoration(
                color: color,
                borderRadius: BorderRadius.circular(999),
              ),
              child: Text(
                'Page break → Page $nextPageNumber',
                style: const TextStyle(
                  fontSize: 9.5,
                  fontWeight: FontWeight.w800,
                  color: Colors.white,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _DashedVerticalPainter extends CustomPainter {
  const _DashedVerticalPainter({required this.color});

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 2.0
      ..style = PaintingStyle.stroke;

    const dash = 5.0;
    const gap = 3.5;
    var y = 0.0;
    final x = size.width - 1.0;
    while (y < size.height) {
      final yEnd = math.min(size.height, y + dash);
      canvas.drawLine(Offset(x, y), Offset(x, yEnd), paint);
      y += dash + gap;
    }
  }

  @override
  bool shouldRepaint(covariant _DashedVerticalPainter oldDelegate) =>
      oldDelegate.color != color;
}

class _DashedHorizontalPainter extends CustomPainter {
  const _DashedHorizontalPainter({required this.color});

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 1.8
      ..style = PaintingStyle.stroke;

    const dash = 6.0;
    const gap = 4.0;
    var x = 0.0;
    final y = size.height / 2;
    while (x < size.width) {
      final xEnd = math.min(size.width, x + dash);
      canvas.drawLine(Offset(x, y), Offset(xEnd, y), paint);
      x += dash + gap;
    }
  }

  @override
  bool shouldRepaint(covariant _DashedHorizontalPainter oldDelegate) =>
      oldDelegate.color != color;
}

class _StatusChip extends StatelessWidget {
  const _StatusChip({
    required this.icon,
    required this.label,
    required this.accent,
    required this.isDark,
  });

  final IconData icon;
  final String label;
  final Color accent;
  final bool isDark;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4.5),
      decoration: BoxDecoration(
        color: accent.withValues(alpha: isDark ? 0.20 : 0.10),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(
          color: accent.withValues(alpha: isDark ? 0.35 : 0.24),
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 13.5, color: accent),
          const SizedBox(width: 5),
          Text(
            label,
            style: TextStyle(
              fontSize: 11.2,
              fontWeight: FontWeight.w800,
              color: isDark ? Colors.white : accent,
            ),
          ),
        ],
      ),
    );
  }
}

class _QuickToggleGroup extends StatelessWidget {
  const _QuickToggleGroup({
    required this.isDark,
    required this.leftLabel,
    required this.rightLabel,
    required this.rightSelected,
    required this.onSelect,
  });

  final bool isDark;
  final String leftLabel;
  final String rightLabel;
  final bool rightSelected;
  final ValueChanged<bool> onSelect;

  @override
  Widget build(BuildContext context) {
    final trackBg =
        isDark ? const Color(0xFF131A2E) : const Color(0xFFE7ECF8);

    Widget item(String label, bool active, bool selectRight) {
      return GestureDetector(
        onTap: () => onSelect(selectRight),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 140),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(999),
            color: active ? AppColors.brand : Colors.transparent,
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: active
                  ? Colors.white
                  : (isDark
                      ? const Color(0xFFB5C3E6)
                      : AppColors.lightTextSecondary),
            ),
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(2.5),
      decoration: BoxDecoration(
        color: trackBg,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          item(leftLabel, !rightSelected, false),
          item(rightLabel, rightSelected, true),
        ],
      ),
    );
  }
}

class _LegendLineSample extends StatelessWidget {
  const _LegendLineSample({
    required this.color,
    required this.label,
    required this.textColor,
  });

  final Color color;
  final String label;
  final Color textColor;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          width: 18,
          height: 2,
          child: CustomPaint(
            painter: _DashedHorizontalPainter(color: color),
          ),
        ),
        const SizedBox(width: 6),
        Text(
          label,
          style: TextStyle(
            fontSize: 10.5,
            fontWeight: FontWeight.w600,
            color: textColor,
          ),
        ),
      ],
    );
  }
}
