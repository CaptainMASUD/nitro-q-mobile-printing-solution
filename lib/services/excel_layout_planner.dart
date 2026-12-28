import 'dart:math' as math;

import 'package:pdf/pdf.dart';

import '../models/print_job_options.dart';
import 'document_service.dart';

/// A horizontal group of spreadsheet columns that fits on one printed page width.
class ExcelColumnSlice {
  const ExcelColumnSlice({
    required this.startCol,
    required this.endCol,
    required this.columnWidths,
  });

  final int startCol;
  final int endCol; // exclusive
  final List<double> columnWidths;

  int get colCount => endCol - startCol;

  String get rangeLabel {
    final first = ExcelLayoutPlanner.columnLabel(startCol);
    final last = ExcelLayoutPlanner.columnLabel(math.max(startCol, endCol - 1));
    return first == last ? 'Col $first' : 'Cols $first–$last';
  }
}

/// A vertical group of spreadsheet rows that fits on one printed page height.
class ExcelRowSlice {
  const ExcelRowSlice({
    required this.startRow,
    required this.endRow,
  });

  final int startRow;
  final int endRow; // exclusive

  int get rowCount => endRow - startRow;
}

/// Complete PC-style pagination & cutoff plan for one worksheet under given [PrintJobOptions].
class ExcelSheetPrintPlan {
  const ExcelSheetPrintPlan({
    required this.sheet,
    required this.pageFormat,
    required this.columnWidths,
    required this.columnSlices,
    required this.rowSlicesByColumnSlice,
    required this.horizontalCutAfterCols,
    required this.verticalCutAfterRows,
    required this.totalPages,
  });

  final ExcelSheetData sheet;
  final PdfPageFormat pageFormat;
  final List<double> columnWidths;
  final List<ExcelColumnSlice> columnSlices;

  /// One list of row slices per column slice (exact PDF page breakdown).
  final List<List<ExcelRowSlice>> rowSlicesByColumnSlice;

  /// 0-based column indices whose right edge is a horizontal page cutoff.
  final Set<int> horizontalCutAfterCols;

  /// 0-based row indices whose bottom edge is a vertical page cutoff
  /// (using the primary slice's breaks so PC cutoff lines render cleanly on the sheet).
  final Set<int> verticalCutAfterRows;

  final int totalPages;

  int get pagesWide => columnSlices.length;
  int get pagesTall => rowSlicesByColumnSlice.isEmpty
      ? 1
      : rowSlicesByColumnSlice
          .map((list) => list.length)
          .fold<int>(1, math.max);

  bool get fitsSinglePageWidth => pagesWide <= 1;

  /// Returns the 1-based page number (row-major by column-slice then row-slice, matching PDF order)
  /// or column-slice index for grid badges.
  int columnSliceIndexFor(int col) {
    for (var i = 0; i < columnSlices.length; i++) {
      if (col >= columnSlices[i].startCol && col < columnSlices[i].endCol) {
        return i;
      }
    }
    return 0;
  }
}

/// Deterministic page-break calculator shared by PDF generation and interactive Sheet Preview.
abstract final class ExcelLayoutPlanner {
  static String columnLabel(int zeroBasedIndex) {
    var n = zeroBasedIndex + 1;
    final chars = <int>[];
    while (n > 0) {
      final rem = (n - 1) % 26;
      chars.add(65 + rem);
      n = (n - 1) ~/ 26;
    }
    return String.fromCharCodes(chars.reversed);
  }

  static ExcelSheetPrintPlan plan(
    ExcelSheetData sheet, {
    PrintJobOptions options = const PrintJobOptions(),
  }) {
    final pageFormat =
        options.paperSize.pdfPageFormat(landscape: options.landscape);
    final margin = options.scaleMode == PrintScaleMode.actual ? 16.0 : 26.0;
    final contentWidth = math.max(180.0, pageFormat.width - margin * 2);
    final contentHeight = math.max(220.0, pageFormat.height - margin * 2);

    final rowCount = sheet.rows.length;
    final colCount = sheet.rows.isNotEmpty
        ? sheet.rows.map((r) => r.length).fold<int>(1, math.max)
        : 1;

    // 1. Estimate natural PDF point widths per column from sample rows.
    const minColW = 46.0;
    const maxColW = 148.0;
    final naturalWidths = List<double>.filled(colCount, minColW);
    final sampleLimit = math.min(rowCount, 120);
    for (var r = 0; r < sampleLimit; r++) {
      final row = sheet.rows[r];
      for (var c = 0; c < math.min(colCount, row.length); c++) {
        final lines = row[c].split('\n');
        final longest = lines.fold<int>(
          0,
          (best, line) => math.max(best, line.trim().length),
        );
        // ~4.9pt per char at 8.5pt font + 12pt horizontal padding
        final est = (longest * 4.9 + 14.0).clamp(minColW, maxColW);
        if (est > naturalWidths[c]) {
          naturalWidths[c] = est;
        }
      }
    }

    // 2. When Fit-to-Page is selected, gently compress columns up to 0.72x
    // if that avoids awkward single-column overflows or fits more cleanly.
    final totalNaturalW =
        naturalWidths.fold<double>(0.0, (sum, w) => sum + w);
    final workingWidths = List<double>.from(naturalWidths);
    if (options.scaleMode == PrintScaleMode.fit && totalNaturalW > contentWidth) {
      final ratio = contentWidth / totalNaturalW;
      // Fit up to ~35% overflow onto 1 page wide; otherwise apply gentle 0.78x compression
      final scale = ratio >= 0.68 ? ratio : 0.78;
      for (var c = 0; c < colCount; c++) {
        workingWidths[c] =
            math.max(40.0, (workingWidths[c] * scale)).clamp(40.0, maxColW);
      }
    }

    // 3. Partition columns into horizontal slices fitting within contentWidth.
    final columnSlices = <ExcelColumnSlice>[];
    var startCol = 0;
    while (startCol < colCount) {
      var usedW = 0.0;
      var endCol = startCol;
      while (endCol < colCount) {
        final nextW = math.min(workingWidths[endCol], contentWidth);
        if (endCol > startCol && usedW + nextW > contentWidth) {
          break;
        }
        usedW += nextW;
        endCol++;
      }
      if (endCol == startCol) endCol = startCol + 1;

      final sliceWidths = [
        for (var c = startCol; c < endCol; c++)
          math.min(workingWidths[c], contentWidth),
      ];
      // Distribute tiny leftover space only when Fit mode keeps a single slice narrow?
      // Keeping true packed widths preserves predictable wrap estimation.
      columnSlices.add(ExcelColumnSlice(
        startCol: startCol,
        endCol: endCol,
        columnWidths: sliceWidths,
      ));
      startCol = endCol;
    }

    final horizontalCuts = <int>{
      for (var i = 0; i < columnSlices.length - 1; i++)
        columnSlices[i].endCol - 1,
    };

    // 4. Estimate vertical row breaks for each column slice (matching MultiPage wrap height).
    const bannerReservedH = 26.0;
    final usableTableH = math.max(120.0, contentHeight - bannerReservedH);
    const lineH = 11.2;
    const cellVertPad = 8.0;

    final rowSlicesPerCol = <List<ExcelRowSlice>>[];
    var totalPages = 0;
    for (final colSlice in columnSlices) {
      final rSlices = <ExcelRowSlice>[];
      if (rowCount == 0) {
        rSlices.add(const ExcelRowSlice(startRow: 0, endRow: 0));
      } else {
        var rStart = 0;
        var usedH = 0.0;
        for (var r = 0; r < rowCount; r++) {
          final row = sheet.rows[r];
          var maxLines = 1;
          for (var c = colSlice.startCol; c < colSlice.endCol; c++) {
            final text = c < row.length ? row[c] : '';
            if (text.isEmpty) continue;
            final colW = colSlice.columnWidths[c - colSlice.startCol];
            final charsPerLine = math.max(6, ((colW - 10.0) / 4.8).floor());
            var lineCount = 0;
            for (final seg in text.split('\n')) {
              lineCount += math.max(1, (seg.length / charsPerLine).ceil());
            }
            if (lineCount > maxLines) maxLines = lineCount;
          }
          final rowH = (maxLines * lineH + cellVertPad).clamp(18.0, usableTableH);
          if (r > rStart && usedH + rowH > usableTableH) {
            rSlices.add(ExcelRowSlice(startRow: rStart, endRow: r));
            rStart = r;
            // Account for repeated sheet header line on new page slice
            usedH = rowH;
          } else {
            usedH += rowH;
          }
        }
        rSlices.add(ExcelRowSlice(startRow: rStart, endRow: rowCount));
      }
      totalPages += rSlices.length;
      rowSlicesPerCol.add(rSlices);
    }

    final verticalCuts = <int>{};
    if (rowSlicesPerCol.isNotEmpty) {
      final primary = rowSlicesPerCol.first;
      for (var i = 0; i < primary.length - 1; i++) {
        if (primary[i].endRow > 0) {
          verticalCuts.add(primary[i].endRow - 1);
        }
      }
    }

    return ExcelSheetPrintPlan(
      sheet: sheet,
      pageFormat: pageFormat,
      columnWidths: workingWidths,
      columnSlices: columnSlices,
      rowSlicesByColumnSlice: rowSlicesPerCol,
      horizontalCutAfterCols: horizontalCuts,
      verticalCutAfterRows: verticalCuts,
      totalPages: math.max(1, totalPages),
    );
  }
}
