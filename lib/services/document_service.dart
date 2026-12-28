import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:archive/archive.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/painting.dart' as painting;
import 'package:flutter/services.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'package:xml/xml.dart';
import '../models/print_job_options.dart';
import 'excel_layout_planner.dart';

class RasterizedPdfPage {
  const RasterizedPdfPage({
    required this.width,
    required this.height,
    required this.rgba,
  });

  final int width;
  final int height;
  final Uint8List rgba;
}

class PreparedPdfResult {
  const PreparedPdfResult({
    required this.bytes,
    required this.pageCount,
    required this.pageRangeAppliedInPdf,
    required this.layoutAppliedInPdf,
  });

  final Uint8List bytes;
  final int pageCount;
  final bool pageRangeAppliedInPdf;
  final bool layoutAppliedInPdf;
}

typedef PdfPageRasterizer = Future<({int totalPages, Map<int, RasterizedPdfPage> pages})>
    Function(Uint8List pdfBytes, double dpi, Set<int>? neededZeroBased);

class SelectedDocument {
  SelectedDocument({
    required this.name,
    required this.bytes,
    List<Uint8List>? photoBatch,
  }) : photoBatch = photoBatch ?? const [];

  final String name;
  final Uint8List bytes;
  final List<Uint8List> photoBatch;

  bool get isPhotoBatch => photoBatch.length > 1;

  int get sizeBytes => photoBatch.isNotEmpty
      ? photoBatch.fold<int>(0, (sum, item) => sum + item.length)
      : bytes.length;

  String get extension => isPhotoBatch ? 'photos' : name.split('.').last.toLowerCase();

  String get typeLabel {
    if (isPhotoBatch) {
      return '${photoBatch.length} photos (Print grid)';
    }
    return switch (extension) {
      'pdf' => 'PDF document',
      'jpg' || 'jpeg' || 'png' => 'Image',
      'docx' => 'Word document (text-only conversion)',
      'doc' => 'Word 97–2003 document (.doc)',
      'rtf' => 'Rich Text document (.rtf)',
      'xlsx' || 'xlsm' => 'Excel spreadsheet (table conversion)',
      'txt' || 'csv' => 'Text document',
      'html' || 'htm' => 'Web page (HTML)',
      'eml' => 'Email message (.eml)',
      _ => 'File',
    };
  }
}

class ExcelSheetData {
  const ExcelSheetData({required this.name, required this.rows});

  final String name;
  final List<List<String>> rows;
}

sealed class DocumentBlock {
  const DocumentBlock();
}

class DocParagraphBlock extends DocumentBlock {
  const DocParagraphBlock({
    required this.text,
    this.isHeading = false,
    this.headingLevel = 0,
    this.isBold = false,
    this.isListItem = false,
  });

  final String text;
  final bool isHeading;
  final int headingLevel;
  final bool isBold;
  final bool isListItem;
}

class DocTableBlock extends DocumentBlock {
  const DocTableBlock({
    required this.rows,
    this.columnWeightHints = const [],
  });

  final List<List<String>> rows;
  final List<double> columnWeightHints;
}

class DocImageBlock extends DocumentBlock {
  const DocImageBlock({required this.bytes, this.inline = true});

  final Uint8List bytes;
  final bool inline;
}

class DocumentService {
  DocumentService({
    this.regularFont,
    this.boldFont,
    this.enableShapedFallback = false,
    PdfPageRasterizer? pdfRasterizer,
  }) : _pdfRasterizer = pdfRasterizer;

  final pw.Font? regularFont;
  final pw.Font? boldFont;
  final bool enableShapedFallback;
  final PdfPageRasterizer? _pdfRasterizer;

  /// Loads NitroQ's bundled TrueType Unicode fonts (`PlusJakartaSans`) and enables
  /// Skia/HarfBuzz shaping fallback for complex scripts like Bengali.
  static Future<DocumentService> loadWithBundledFonts({
    bool enableShapedFallback = true,
  }) async {
    pw.Font? reg;
    pw.Font? bold;
    try {
      final regData = await rootBundle.load('assets/fonts/PlusJakartaSans-Regular.ttf');
      reg = pw.Font.ttf(regData);
    } catch (_) {}
    try {
      final boldData = await rootBundle.load('assets/fonts/PlusJakartaSans-Bold.ttf');
      bold = pw.Font.ttf(boldData);
    } catch (_) {}
    return DocumentService(
      regularFont: reg,
      boldFont: bold,
      enableShapedFallback: enableShapedFallback,
    );
  }

  static const acceptedExtensions = [
    'pdf',
    'jpg',
    'jpeg',
    'png',
    'txt',
    'csv',
    'html',
    'htm',
    'eml',
    'doc',
    'docx',
    'rtf',
    'xlsx',
    'xlsm',
  ];

  /// Checks if a string contains any Bengali script code points (U+0980 to U+09FF).
  static bool containsBengali(String text) {
    for (final rune in text.runes) {
      if (rune >= 0x0980 && rune <= 0x09FF) {
        return true;
      }
    }
    return false;
  }

  /// Normalizes common typographical Unicode characters (smart quotes, dashes, bullets)
  /// to standard ASCII equivalents so that standard PDF Type1 fonts do not crash.
  static String sanitizeTypography(String input) {
    return input
        .replaceAll('\u2018', "'") // left single quote
        .replaceAll('\u2019', "'") // right single quote
        .replaceAll('\u201C', '"') // left double quote
        .replaceAll('\u201D', '"') // right double quote
        .replaceAll('\u2013', '-') // en dash
        .replaceAll('\u2014', '--') // em dash
        .replaceAll('\u2026', '...') // ellipsis
        .replaceAll('\u00A0', ' ') // non-breaking space
        .replaceAll('\u2022', '*') // bullet
        .replaceAll('\u25CF', '*') // black circle bullet
        .replaceAll('\u200B', ''); // zero-width space
  }

  Future<SelectedDocument?> choose() async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: acceptedExtensions,
      withData: false,
    );
    if (result == null || result.files.isEmpty) return null;
    final f = result.files.single;
    Uint8List data;
    if (f.bytes != null) {
      data = f.bytes!;
    } else if (f.path != null) {
      data = await File(f.path!).readAsBytes();
    } else {
      throw const FileSystemException('Cannot access the selected document.');
    }
    if (data.isEmpty) throw const FormatException('Selected document is empty.');
    if (data.length > 35 * 1024 * 1024) {
      throw const FormatException('Maximum file size is 35 MB in this version.');
    }
    return SelectedDocument(name: f.name, bytes: data);
  }

  /// Picks one or multiple photos (JPG/PNG) for collage / multi-photo grid printing.
  Future<SelectedDocument?> chooseMultiplePhotos() async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['jpg', 'jpeg', 'png'],
      allowMultiple: true,
      withData: false,
    );
    if (result == null || result.files.isEmpty) return null;

    final photos = <Uint8List>[];
    var totalBytes = 0;
    for (final f in result.files.take(24)) {
      Uint8List data;
      if (f.bytes != null) {
        data = f.bytes!;
      } else if (f.path != null) {
        data = await File(f.path!).readAsBytes();
      } else {
        continue;
      }
      if (data.isEmpty) continue;
      totalBytes += data.length;
      if (totalBytes > 35 * 1024 * 1024) {
        throw const FormatException('Combined photo size exceeds 35 MB.');
      }
      photos.add(data);
    }

    if (photos.isEmpty) {
      throw const FormatException('No readable photos were selected.');
    }
    if (photos.length == 1) {
      return SelectedDocument(name: result.files.first.name, bytes: photos.single);
    }
    return SelectedDocument(
      name: '${photos.length} Photos',
      bytes: photos.first,
      photoBatch: photos,
    );
  }

  /// Checks upfront if a selected document has formatting or complex-script caveats.
  static String? inspectDocumentWarning(SelectedDocument document) {
    try {
      if (document.extension == 'txt' || document.extension == 'csv') {
        final text = utf8.decode(document.bytes, allowMalformed: true);
        if (containsBengali(text)) {
          return 'Bengali text detected: rendered automatically with system complex-script shaping.';
        }
      } else if (document.extension == 'docx') {
        final text = extractDocxText(document.bytes);
        if (containsBengali(text)) {
          return 'Bengali text detected inside DOCX: rendered with text layout and system Indic font shaping.';
        }
        return 'DOCX prints text structure only; for exact fonts, tables, or images export as PDF.';
      } else if (document.extension == 'doc' || document.extension == 'rtf') {
        final text = document.extension == 'rtf'
            ? extractRtfText(utf8.decode(document.bytes, allowMalformed: true))
            : extractDocText(document.bytes);
        if (containsBengali(text)) {
          return 'Bengali text detected inside document: rendered with text layout and system Indic font shaping.';
        }
        return 'Legacy Word/RTF prints text structure only; for exact formatting or images export as PDF.';
      } else if (document.extension == 'xlsx' || document.extension == 'xlsm') {
        final text = extractXlsxText(document.bytes);
        if (containsBengali(text)) {
          return 'Bengali text detected inside Excel: rendered via table text with system Indic font shaping.';
        }
        return 'Excel prints sheet cell values as tables; for formulas, charts, or exact column widths export as PDF.';
      }
    } catch (_) {}
    return null;
  }

  Future<PreparedPdfResult> preparePdf(
    SelectedDocument document, {
    PrintJobOptions options = const PrintJobOptions(),
    bool forPreview = false,
  }) async {
    if (document.isPhotoBatch) {
      return _imagesToPdfResult(document.photoBatch, options: options);
    }
    switch (document.extension) {
      case 'pdf':
        if (document.bytes.length < 5 ||
            ascii.decode(document.bytes.sublist(0, 5), allowInvalid: true) != '%PDF-') {
          throw const FormatException('This file is not a valid PDF header.');
        }
        return _prepareExistingPdf(
          document.bytes,
          options: options,
          forPreview: forPreview,
        );
      case 'jpg':
      case 'jpeg':
      case 'png':
        return _imagesToPdfResult([document.bytes], options: options);
      case 'txt':
        return _textToPdfResult(
          utf8.decode(document.bytes, allowMalformed: true),
          options: options,
        );
      case 'csv':
        return _xlsxToPdfResult(
          extractCsvSheets(utf8.decode(document.bytes, allowMalformed: true)),
          options: options,
        );
      case 'html':
      case 'htm':
        return _blocksToPdfResult(
          extractHtmlBlocks(utf8.decode(document.bytes, allowMalformed: true)),
          options: options,
        );
      case 'eml':
        return _textToPdfResult(
          extractEmlText(document.bytes),
          options: options,
        );
      case 'docx':
        return _docxToPdfResult(
          document.bytes,
          options: options,
        );
      case 'doc':
        return _prepareDocFile(
          document.bytes,
          options: options,
          forPreview: forPreview,
        );
      case 'rtf':
        return _blocksToPdfResult(
          extractRtfBlocks(utf8.decode(document.bytes, allowMalformed: true)),
          options: options,
        );
      case 'xlsx':
      case 'xlsm':
        return _xlsxToPdfResult(
          extractXlsxSheets(document.bytes),
          options: options,
        );
      default:
        throw UnsupportedError('This file format is not supported.');
    }
  }

  Future<Uint8List> asPdf(
    SelectedDocument document, {
    PrintJobOptions options = const PrintJobOptions(),
  }) async {
    final prepared = await preparePdf(document, options: options);
    return prepared.bytes;
  }

  /// Renders complex Unicode scripts (including Bengali ligatures/matras)
  /// through Flutter's native HarfBuzz/Skia text shaper onto paginated PDF sheets.
  Future<PreparedPdfResult> renderShapedTextAsPdf(
    String content, {
    PrintJobOptions options = const PrintJobOptions(),
  }) async {
    if (content.trim().isEmpty) {
      throw const FormatException('No text was found to print.');
    }

    final pageFormat =
        options.paperSize.pdfPageFormat(landscape: options.landscape);
    const scale = 2.0; // ~144 DPI crisp text rendering
    final marginPts = options.scaleMode == PrintScaleMode.actual ? 24.0 : 38.0;
    final pageWidthPx = pageFormat.width * scale;
    final pageHeightPx = pageFormat.height * scale;
    final marginPx = marginPts * scale;
    final contentWidthPx = pageWidthPx - (marginPx * 2);
    final contentHeightPx = pageHeightPx - (marginPx * 2);

    final painter = painting.TextPainter(
      text: painting.TextSpan(
        text: content,
        style: const painting.TextStyle(
          color: ui.Color(0xFF0F172A),
          fontSize: 11.5 * scale,
          height: 1.48,
        ),
      ),
      textDirection: ui.TextDirection.ltr,
    )..layout(maxWidth: contentWidthPx);

    final lines = painter.computeLineMetrics();
    final pageImages = <Uint8List>[];

    var startLine = 0;
    while (startLine < lines.length || pageImages.isEmpty) {
      final recorder = ui.PictureRecorder();
      final canvas = ui.Canvas(
        recorder,
        ui.Rect.fromLTWH(0, 0, pageWidthPx, pageHeightPx),
      );
      canvas.drawRect(
        ui.Rect.fromLTWH(0, 0, pageWidthPx, pageHeightPx),
        ui.Paint()..color = const ui.Color(0xFFFFFFFF),
      );

      double pageTopY = startLine < lines.length
          ? lines[startLine].baseline - lines[startLine].ascent
          : 0.0;
      var endLine = startLine;
      double usedHeight = 0;

      while (endLine < lines.length) {
        final lm = lines[endLine];
        final lineBottom = (lm.baseline + lm.descent) - pageTopY;
        if (lineBottom > contentHeightPx && endLine > startLine) {
          break;
        }
        usedHeight = lineBottom;
        endLine++;
      }
      if (endLine == startLine && startLine < lines.length) {
        endLine++;
        usedHeight = contentHeightPx;
      }

      canvas.save();
      canvas.clipRect(
        ui.Rect.fromLTWH(marginPx, marginPx, contentWidthPx, usedHeight.clamp(1.0, contentHeightPx)),
      );
      painter.paint(canvas, ui.Offset(marginPx, marginPx - pageTopY));
      canvas.restore();

      final picture = recorder.endRecording();
      final img = await picture.toImage(
        pageWidthPx.round(),
        pageHeightPx.round(),
      );
      final byteData = await img.toByteData(format: ui.ImageByteFormat.png);
      img.dispose();
      picture.dispose();
      if (byteData != null) {
        pageImages.add(byteData.buffer.asUint8List());
      }
      startLine = endLine;
      if (startLine >= lines.length) break;
    }
    painter.dispose();

    final selectedIndices =
        PrintJobOptions.resolveZeroBasedPages(options, pageImages.length);
    final pdf = pw.Document(compress: true);
    for (final idx in selectedIndices) {
      final imgProvider = pw.MemoryImage(pageImages[idx]);
      pdf.addPage(
        pw.Page(
          pageFormat: pageFormat,
          margin: pw.EdgeInsets.zero,
          build: (_) => pw.FullPage(
            ignoreMargins: true,
            child: pw.Image(imgProvider, fit: pw.BoxFit.contain),
          ),
        ),
      );
    }

    return PreparedPdfResult(
      bytes: await pdf.save(),
      pageCount: selectedIndices.length,
      pageRangeAppliedInPdf: true,
      layoutAppliedInPdf: true,
    );
  }

  static Future<({int totalPages, Map<int, RasterizedPdfPage> pages})>
      _defaultPdfRasterizer(
    Uint8List pdfBytes,
    double dpi,
    Set<int>? neededZeroBased,
  ) async {
    final maxNeeded = (neededZeroBased == null || neededZeroBased.isEmpty)
        ? null
        : neededZeroBased.reduce((a, b) => a > b ? a : b);
    final collected = <int, RasterizedPdfPage>{};
    var count = 0;

    await for (final raster in Printing.raster(pdfBytes, dpi: dpi)) {
      if (neededZeroBased == null || neededZeroBased.contains(count)) {
        collected[count] = RasterizedPdfPage(
          width: raster.width,
          height: raster.height,
          rgba: raster.pixels,
        );
      }
      count++;
      if (maxNeeded != null && count > maxNeeded) {
        break;
      }
    }
    return (totalPages: count, pages: collected);
  }

  Future<PreparedPdfResult> _prepareExistingPdf(
    Uint8List pdfBytes, {
    PrintJobOptions options = const PrintJobOptions(),
    bool forPreview = false,
  }) async {
    if (!options.needsClientPdfTransform) {
      return PreparedPdfResult(
        bytes: pdfBytes,
        pageCount: 0,
        pageRangeAppliedInPdf: false,
        layoutAppliedInPdf: false,
      );
    }

    Set<int>? requestedSet;
    if (!options.isAllPages) {
      final spans = PrintJobOptions.parsePageRange(options.pageRange);
      if (spans == null || spans.isEmpty) {
        throw const FormatException(
          'Invalid page range. Enter pages like 1-3, 5.',
        );
      }
      requestedSet = {
        for (final span in spans)
          for (var p = span.start; p <= span.end; p++) p - 1,
      };
    }

    final dpi = forPreview ? 130.0 : 180.0;
    final rasterizer = _pdfRasterizer ?? _defaultPdfRasterizer;
    ({int totalPages, Map<int, RasterizedPdfPage> pages}) rasterResult;
    try {
      rasterResult = await rasterizer(pdfBytes, dpi, requestedSet);
    } on MissingPluginException {
      if (!options.isAllPages) {
        throw const FormatException(
          'Page range filtering on existing PDFs requires native PDF rendering.',
        );
      }
      return PreparedPdfResult(
        bytes: pdfBytes,
        pageCount: 0,
        pageRangeAppliedInPdf: false,
        layoutAppliedInPdf: false,
      );
    }

    final selectedIndices =
        PrintJobOptions.resolveZeroBasedPages(options, rasterResult.totalPages);
    final outPdf = pw.Document(compress: true);
    final pageFormat =
        options.paperSize.pdfPageFormat(landscape: options.landscape);
    final isActual = options.scaleMode == PrintScaleMode.actual;
    final margin =
        isActual ? pw.EdgeInsets.zero : const pw.EdgeInsets.all(14);
    final fit = isActual ? pw.BoxFit.scaleDown : pw.BoxFit.contain;

    for (final zeroIdx in selectedIndices) {
      final pageData = rasterResult.pages[zeroIdx];
      if (pageData == null) {
        throw FormatException(
          'Could not read page ${zeroIdx + 1} from this PDF.',
        );
      }
      final rawImage = pw.RawImage(
        bytes: pageData.rgba,
        width: pageData.width,
        height: pageData.height,
        dpi: dpi,
      );
      pw.Widget imageWidget;
      if (isActual && pageData.width > 0 && pageData.height > 0) {
        final actualWidthPt = pageData.width * 72.0 / dpi;
        final actualHeightPt = pageData.height * 72.0 / dpi;
        final fitScale = math.min(
          1.0,
          math.min(
            pageFormat.width / actualWidthPt,
            pageFormat.height / actualHeightPt,
          ),
        );
        final targetW = (actualWidthPt * fitScale).clamp(1.0, pageFormat.width);
        final targetH =
            (actualHeightPt * fitScale).clamp(1.0, pageFormat.height);
        imageWidget = pw.Image(
          rawImage,
          width: targetW,
          height: targetH,
          fit: pw.BoxFit.contain,
        );
      } else {
        imageWidget = pw.Image(rawImage, fit: fit);
      }
      outPdf.addPage(
        pw.Page(
          pageFormat: pageFormat,
          margin: margin,
          build: (_) => pw.Center(child: imageWidget),
        ),
      );
    }

    return PreparedPdfResult(
      bytes: await outPdf.save(),
      pageCount: selectedIndices.length,
      pageRangeAppliedInPdf: true,
      layoutAppliedInPdf: true,
    );
  }

  /// Combines multiple raster images (JPG/PNG) into a single or multi-up grid PDF.
  Future<Uint8List> imagesToPdf(
    List<Uint8List> images, {
    PrintJobOptions options = const PrintJobOptions(),
  }) async {
    final prepared = await _imagesToPdfResult(images, options: options);
    return prepared.bytes;
  }

  /// Combines multiple mixed shared documents (PDFs, images, text/office) into one PDF,
  /// safely skipping items whose pages cannot be rasterized in headless environments.
  Future<Uint8List?> mergeDocumentsToPdf(
    List<SelectedDocument> docs, {
    PrintJobOptions options = const PrintJobOptions(),
  }) async {
    if (docs.isEmpty) return null;
    final pageFormat =
        options.paperSize.pdfPageFormat(landscape: options.landscape);
    final merged = pw.Document(compress: true);
    var totalAdded = 0;

    for (final d in docs) {
      final ext = d.extension;
      if (ext == 'jpg' || ext == 'jpeg' || ext == 'png') {
        try {
          final img = pw.MemoryImage(d.bytes);
          merged.addPage(pw.Page(
            pageFormat: pageFormat,
            margin: const pw.EdgeInsets.all(18),
            build: (_) => pw.Center(child: pw.Image(img, fit: pw.BoxFit.contain)),
          ));
          totalAdded++;
        } catch (_) {}
        continue;
      }
      try {
        final prepared = await preparePdf(d, options: options, forPreview: true);
        final rasterized = _pdfRasterizer != null
            ? await _pdfRasterizer(prepared.bytes, 140.0, null)
            : await _defaultPdfRasterizer(prepared.bytes, 140.0, null);
        final sortedKeys = rasterized.pages.keys.toList()..sort();
        for (final k in sortedKeys) {
          final page = rasterized.pages[k]!;
          final img = pw.RawImage(
            bytes: page.rgba,
            width: page.width,
            height: page.height,
            dpi: 140.0,
          );
          merged.addPage(pw.Page(
            pageFormat: pageFormat,
            margin: pw.EdgeInsets.zero,
            build: (_) => pw.FullPage(
              ignoreMargins: true,
              child: pw.Image(img, fit: pw.BoxFit.contain),
            ),
          ));
          totalAdded++;
        }
      } catch (_) {}
    }

    if (totalAdded == 0) return null;
    return merged.save();
  }

  Future<PreparedPdfResult> _imagesToPdfResult(
    List<Uint8List> images, {
    PrintJobOptions options = const PrintJobOptions(),
  }) async {
    if (images.isEmpty) {
      throw const FormatException('No images provided.');
    }

    final perPage = (options.photosPerPage == 2 || options.photosPerPage == 4)
        ? options.photosPerPage
        : 1;
    final chunks = <List<Uint8List>>[];
    for (var i = 0; i < images.length; i += perPage) {
      chunks.add(images.sublist(i, (i + perPage).clamp(0, images.length)));
    }

    final selectedIndices =
        PrintJobOptions.resolveZeroBasedPages(options, chunks.length);
    final pdf = pw.Document(compress: true);
    final pageFormat =
        options.paperSize.pdfPageFormat(landscape: options.landscape);
    final isActual = options.scaleMode == PrintScaleMode.actual;
    final fit = isActual ? pw.BoxFit.scaleDown : pw.BoxFit.contain;
    final margin =
        isActual ? pw.EdgeInsets.zero : const pw.EdgeInsets.all(18);

    for (final zeroIdx in selectedIndices) {
      final chunk = chunks[zeroIdx];
      final pageImages = chunk.map(pw.MemoryImage.new).toList(growable: false);

      pdf.addPage(pw.Page(
        pageFormat: pageFormat,
        margin: margin,
        build: (_) {
          if (perPage == 1) {
            return pw.Center(child: pw.Image(pageImages.single, fit: fit));
          }

          if (perPage == 2) {
            final children = [
              for (var idx = 0; idx < 2; idx++)
                pw.Expanded(
                  child: idx < pageImages.length
                      ? pw.Padding(
                          padding: const pw.EdgeInsets.all(5),
                          child: pw.Center(
                            child: pw.Image(pageImages[idx], fit: fit),
                          ),
                        )
                      : pw.SizedBox(),
                ),
            ];
            return options.landscape
                ? pw.Row(children: children)
                : pw.Column(children: children);
          }

          pw.Widget buildCell(int index) {
            return pw.Expanded(
              child: index < pageImages.length
                  ? pw.Padding(
                      padding: const pw.EdgeInsets.all(5),
                      child: pw.Center(
                        child: pw.Image(pageImages[index], fit: fit),
                      ),
                    )
                  : pw.SizedBox(),
            );
          }

          return pw.Column(
            children: [
              pw.Expanded(child: pw.Row(children: [buildCell(0), buildCell(1)])),
              pw.Expanded(child: pw.Row(children: [buildCell(2), buildCell(3)])),
            ],
          );
        },
      ));
    }

    return PreparedPdfResult(
      bytes: await pdf.save(),
      pageCount: selectedIndices.length,
      pageRangeAppliedInPdf: true,
      layoutAppliedInPdf: true,
    );
  }

  Future<PreparedPdfResult> _textToPdfResult(
    String content, {
    PrintJobOptions options = const PrintJobOptions(),
  }) async {
    if (content.trim().isEmpty) {
      throw const FormatException('No text was found to print.');
    }

    // Check for Bengali complex script
    if (containsBengali(content)) {
      if (enableShapedFallback) {
        return renderShapedTextAsPdf(content, options: options);
      }
      throw const FormatException(
        'Bengali text detected: In-app vector PDF generation does not support complex Indic font shaping (matras and conjunct ligatures). '
        'To print Bengali documents correctly:\n'
        '1. Export the document directly as PDF from Microsoft Word or Google Docs, OR\n'
        '2. Print using the Windows Print Connector with native Windows driver rendering.',
      );
    }

    final effectiveText = regularFont != null ? content : sanitizeTypography(content);
    final pdf = pw.Document(compress: true);
    final pageFormat =
        options.paperSize.pdfPageFormat(landscape: options.landscape);
    final margin = options.scaleMode == PrintScaleMode.actual
        ? const pw.EdgeInsets.all(14)
        : const pw.EdgeInsets.all(32);
    try {
      pdf.addPage(pw.MultiPage(
        pageFormat: pageFormat,
        margin: margin,
        build: (context) => [
          pw.Text(
            effectiveText,
            overflow: pw.TextOverflow.span,
            style: regularFont != null
                ? pw.TextStyle(font: regularFont, fontSize: 10, lineSpacing: 3)
                : const pw.TextStyle(fontSize: 10, lineSpacing: 3),
          ),
        ],
      ));

      final fullBytes = await pdf.save();
      final allPages = pdf.document.pdfPageList.pages;
      if (options.isAllPages) {
        return PreparedPdfResult(
          bytes: fullBytes,
          pageCount: allPages.length,
          pageRangeAppliedInPdf: true,
          layoutAppliedInPdf: true,
        );
      }

      final selectedIndices =
          PrintJobOptions.resolveZeroBasedPages(options, allPages.length);
      final keptPages = [for (final idx in selectedIndices) allPages[idx]];
      allPages
        ..clear()
        ..addAll(keptPages);
      final slicedBytes = await pdf.document.save();

      return PreparedPdfResult(
        bytes: slicedBytes,
        pageCount: keptPages.length,
        pageRangeAppliedInPdf: true,
        layoutAppliedInPdf: true,
      );
    } on FormatException {
      rethrow;
    } catch (e) {
      throw FormatException(
        'Cannot render this text to PDF ($e). '
        'For complex formatting or non-Latin scripts, export the original document as PDF before printing.',
      );
    }
  }

  /// Extracts embedded PNG/JPG media bytes from `word/media/*` inside a DOCX ZIP.
  static List<Uint8List> extractDocxImages(Uint8List bytes) {
    try {
      final archive = ZipDecoder().decodeBytes(bytes);
      final mediaFiles = archive.files.where((f) {
        if (!f.isFile) return false;
        final lower = _normalizeArchivePath(f.name).toLowerCase();
        return lower.startsWith('word/media/') &&
            (lower.endsWith('.png') ||
                lower.endsWith('.jpg') ||
                lower.endsWith('.jpeg'));
      }).toList()
        ..sort((a, b) => a.name.compareTo(b.name));

      final images = <Uint8List>[];
      for (final file in mediaFiles.take(12)) {
        final raw = file.readBytes();
        if (raw != null && raw.isNotEmpty) {
          images.add(Uint8List.fromList(raw));
        }
      }
      return images;
    } catch (_) {
      return const [];
    }
  }

  Future<PreparedPdfResult> _docxToPdfResult(
    Uint8List docxBytes, {
    PrintJobOptions options = const PrintJobOptions(),
  }) async {
    final blocks = extractDocxBlocks(docxBytes);
    return _blocksToPdfResult(blocks, options: options);
  }

  static String _blocksPlainText(List<DocumentBlock> blocks) {
    final sb = StringBuffer();
    for (final b in blocks) {
      switch (b) {
        case DocParagraphBlock():
          if (b.text.trim().isNotEmpty) sb.writeln(b.text);
        case DocTableBlock():
          for (final row in b.rows) {
            sb.writeln(row.join(' '));
          }
        case DocImageBlock():
          break;
      }
    }
    return sb.toString();
  }

  static List<double> _computeDocTableColumnWidths(
    List<List<String>> rows,
    double availWidth,
    List<double> hints,
  ) {
    var numCols = 0;
    for (final r in rows) {
      if (r.length > numCols) numCols = r.length;
    }
    if (numCols <= 0) return const [];
    if (hints.length == numCols && hints.every((h) => h > 0)) {
      final sumHints = hints.fold<double>(0.0, (a, b) => a + b);
      if (sumHints > 0) {
        final raw = [for (final h in hints) (h / sumHints) * availWidth];
        final minW = math.min(34.0, availWidth / numCols);
        final clamped = [for (final w in raw) math.max(minW, w)];
        final clampedSum = clamped.fold<double>(0.0, (a, b) => a + b);
        final scale = clampedSum > 0 ? availWidth / clampedSum : 1.0;
        return [for (final w in clamped) w * scale];
      }
    }

    final scores = List<double>.filled(numCols, 6.0);
    for (var rIdx = 0; rIdx < rows.length; rIdx++) {
      final row = rows[rIdx];
      for (var c = 0; c < row.length; c++) {
        final cell = row[c].trim();
        if (cell.isEmpty) continue;
        final longestLine = cell
            .split('\n')
            .fold<int>(0, (best, line) => math.max(best, line.trim().length));
        final capped = longestLine.clamp(4, rIdx == 0 ? 28 : 40).toDouble();
        if (capped > scores[c]) scores[c] = capped;
      }
    }
    final minW = math.min(34.0, availWidth / numCols);
    final totalScore = scores.fold<double>(0.0, (a, b) => a + b);
    final raw = [
      for (final s in scores)
        math.max(minW, (s / math.max(totalScore, 1.0)) * availWidth),
    ];
    final sumRaw = raw.fold<double>(0.0, (a, b) => a + b);
    final scale = sumRaw > 0 ? availWidth / sumRaw : 1.0;
    return [for (final w in raw) w * scale];
  }

  Future<PreparedPdfResult> _blocksToPdfResult(
    List<DocumentBlock> blocks, {
    PrintJobOptions options = const PrintJobOptions(),
  }) async {
    final hasAnyImage = blocks.any((b) => b is DocImageBlock);
    final combinedText = _blocksPlainText(blocks);
    if (combinedText.trim().isEmpty && !hasAnyImage) {
      throw const FormatException('No text was found to print.');
    }

    if (containsBengali(combinedText)) {
      if (enableShapedFallback) {
        return _renderShapedBlocksAsPdf(blocks, options: options);
      }
      throw const FormatException(
        'Bengali text detected: In-app vector PDF generation does not support complex Indic font shaping (matras and conjunct ligatures). '
        'To print Bengali documents correctly:\n'
        '1. Export the document directly as PDF from Microsoft Word or Google Docs, OR\n'
        '2. Print using the Windows Print Connector with native Windows driver rendering.',
      );
    }

    final hasTtf = regularFont != null;
    String safe(String raw) => _cleanPdfCellText(raw, hasTtfFont: hasTtf);

    final pdf = pw.Document(compress: true);
    final pageFormat =
        options.paperSize.pdfPageFormat(landscape: options.landscape);
    final margin = options.scaleMode == PrintScaleMode.actual
        ? const pw.EdgeInsets.all(16)
        : const pw.EdgeInsets.all(30);
    final availWidth = math.max(120.0, pageFormat.width - margin.horizontal);

    final bodyStyle = hasTtf
        ? pw.TextStyle(font: regularFont, fontSize: 10, lineSpacing: 2.6)
        : const pw.TextStyle(fontSize: 10, lineSpacing: 2.6);
    final boldBodyStyle = boldFont != null
        ? pw.TextStyle(
            font: boldFont,
            fontSize: 10,
            lineSpacing: 2.6,
            fontWeight: pw.FontWeight.bold,
          )
        : pw.TextStyle(
            font: regularFont,
            fontSize: 10,
            lineSpacing: 2.6,
            fontWeight: pw.FontWeight.bold,
          );
    final tableCellStyle = hasTtf
        ? pw.TextStyle(font: regularFont, fontSize: 8.8, lineSpacing: 1.5)
        : const pw.TextStyle(fontSize: 8.8, lineSpacing: 1.5);
    final tableHeaderStyle = boldFont != null
        ? pw.TextStyle(
            font: boldFont,
            fontSize: 9.0,
            fontWeight: pw.FontWeight.bold,
          )
        : pw.TextStyle(
            font: regularFont,
            fontSize: 9.0,
            fontWeight: pw.FontWeight.bold,
          );

    final widgets = <pw.Widget>[];
    final trailingImages = <pw.MemoryImage>[];
    for (final block in blocks) {
      switch (block) {
        case DocParagraphBlock():
          final text = safe(block.text).trimRight();
          if (text.isEmpty) continue;
          if (block.isHeading) {
            final size = switch (block.headingLevel) {
              <= 1 => 15.0,
              2 => 12.8,
              _ => 11.2,
            };
            widgets.add(
              pw.Padding(
                padding: const pw.EdgeInsets.only(top: 8, bottom: 4),
                child: pw.Text(
                  text,
                  overflow: pw.TextOverflow.span,
                  style: pw.TextStyle(
                    font: boldFont ?? regularFont,
                    fontSize: size,
                    fontWeight: pw.FontWeight.bold,
                    color: const PdfColor.fromInt(0xFF0F172A),
                  ),
                ),
              ),
            );
          } else if (block.isListItem) {
            final bullet = hasTtf ? '\u2022' : '*';
            widgets.add(
              pw.Padding(
                padding: const pw.EdgeInsets.only(left: 8, bottom: 3),
                child: pw.Row(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    pw.SizedBox(
                      width: 12,
                      child: pw.Text(bullet, style: boldBodyStyle),
                    ),
                    pw.Expanded(
                      child: pw.Text(
                        text,
                        overflow: pw.TextOverflow.span,
                        style: block.isBold ? boldBodyStyle : bodyStyle,
                      ),
                    ),
                  ],
                ),
              ),
            );
          } else {
            widgets.add(
              pw.Padding(
                padding: const pw.EdgeInsets.only(bottom: 4.5),
                child: pw.Text(
                  text,
                  overflow: pw.TextOverflow.span,
                  style: block.isBold ? boldBodyStyle : bodyStyle,
                ),
              ),
            );
          }
        case DocTableBlock():
          if (block.rows.isEmpty) continue;
          var numCols = 0;
          for (final r in block.rows) {
            if (r.length > numCols) numCols = r.length;
          }
          if (numCols == 0) continue;
          final normalizedRows = [
            for (final r in block.rows)
              [
                for (var c = 0; c < numCols; c++)
                  safe(c < r.length ? r[c] : ''),
              ],
          ];
          final widths = _computeDocTableColumnWidths(
            normalizedRows,
            availWidth,
            block.columnWeightHints,
          );
          final colWidthsMap = <int, pw.TableColumnWidth>{
            for (var i = 0; i < widths.length; i++)
              i: pw.FixedColumnWidth(widths[i]),
          };
          widgets.add(
            pw.Padding(
              padding: const pw.EdgeInsets.symmetric(vertical: 6),
              child: pw.TableHelper.fromTextArray(
                data: normalizedRows,
                columnWidths: colWidthsMap,
                cellStyle: tableCellStyle,
                headerStyle: tableHeaderStyle,
                headerDecoration: const pw.BoxDecoration(
                  color: PdfColor.fromInt(0xFFF1F5F9),
                ),
                border: pw.TableBorder.all(
                  color: const PdfColor.fromInt(0xFFCBD5E1),
                  width: 0.6,
                ),
                cellPadding: const pw.EdgeInsets.symmetric(
                  horizontal: 5,
                  vertical: 4,
                ),
                headerAlignment: pw.Alignment.centerLeft,
                cellAlignment: pw.Alignment.centerLeft,
              ),
            ),
          );
        case DocImageBlock():
          try {
            final memImg = pw.MemoryImage(block.bytes);
            if (!block.inline) {
              trailingImages.add(memImg);
            } else {
              widgets.add(
                pw.Padding(
                  padding: const pw.EdgeInsets.symmetric(vertical: 8),
                  child: pw.Center(
                    child: pw.ConstrainedBox(
                      constraints: pw.BoxConstraints(
                        maxWidth: availWidth,
                        maxHeight: math.max(160.0, pageFormat.height * 0.45),
                      ),
                      child: pw.Image(memImg, fit: pw.BoxFit.contain),
                    ),
                  ),
                ),
              );
            }
          } catch (_) {}
      }
    }

    if (widgets.isEmpty && trailingImages.isEmpty) {
      throw const FormatException('No printable content found in this document.');
    }

    try {
      if (widgets.isNotEmpty) {
        pdf.addPage(
          pw.MultiPage(
            pageFormat: pageFormat,
            margin: margin,
            maxPages: 250,
            build: (_) => widgets,
          ),
        );
      }
      for (final memImg in trailingImages) {
        pdf.addPage(
          pw.Page(
            pageFormat: pageFormat,
            margin: margin,
            build: (_) => pw.Center(
              child: pw.Image(memImg, fit: pw.BoxFit.contain),
            ),
          ),
        );
      }

      final fullBytes = await pdf.save();
      final allPages = pdf.document.pdfPageList.pages;
      if (options.isAllPages) {
        return PreparedPdfResult(
          bytes: fullBytes,
          pageCount: allPages.length,
          pageRangeAppliedInPdf: true,
          layoutAppliedInPdf: true,
        );
      }

      final selectedIndices =
          PrintJobOptions.resolveZeroBasedPages(options, allPages.length);
      final keptPages = [for (final idx in selectedIndices) allPages[idx]];
      allPages
        ..clear()
        ..addAll(keptPages);
      return PreparedPdfResult(
        bytes: await pdf.document.save(),
        pageCount: keptPages.length,
        pageRangeAppliedInPdf: true,
        layoutAppliedInPdf: true,
      );
    } on FormatException {
      rethrow;
    } catch (_) {
      final fallback = _blocksPlainText(blocks).trim();
      if (fallback.isNotEmpty) {
        return _textToPdfResult(fallback, options: options);
      }
      rethrow;
    }
  }

  /// Renders complex-script structured documents (headings, paragraphs, bordered
  /// tables, and embedded images) onto paginated PDF sheets using Flutter's shaper.
  Future<PreparedPdfResult> _renderShapedBlocksAsPdf(
    List<DocumentBlock> blocks, {
    PrintJobOptions options = const PrintJobOptions(),
  }) async {
    final pageFormat =
        options.paperSize.pdfPageFormat(landscape: options.landscape);
    const scale = 2.0;
    final marginPts = options.scaleMode == PrintScaleMode.actual ? 16.0 : 30.0;
    final pageW = pageFormat.width * scale;
    final pageH = pageFormat.height * scale;
    final marginPx = marginPts * scale;
    final contentW = pageW - marginPx * 2;
    final contentH = pageH - marginPx * 2;

    final decodedImages = <int, ui.Image>{};
    for (var i = 0; i < blocks.length; i++) {
      final b = blocks[i];
      if (b is DocImageBlock) {
        try {
          final codec = await ui.instantiateImageCodec(b.bytes);
          final frame = await codec.getNextFrame();
          decodedImages[i] = frame.image;
          codec.dispose();
        } catch (_) {}
      }
    }

    final pageImages = <Uint8List>[];
    ui.PictureRecorder? recorder;
    ui.Canvas? canvas;
    double cursorY = marginPx;

    void startNewPage() {
      recorder = ui.PictureRecorder();
      canvas = ui.Canvas(recorder!, ui.Rect.fromLTWH(0, 0, pageW, pageH));
      canvas!.drawRect(
        ui.Rect.fromLTWH(0, 0, pageW, pageH),
        ui.Paint()..color = const ui.Color(0xFFFFFFFF),
      );
      cursorY = marginPx;
    }

    Future<void> finishCurrentPage() async {
      if (recorder == null) return;
      final picture = recorder!.endRecording();
      recorder = null;
      canvas = null;
      final img = await picture.toImage(pageW.round(), pageH.round());
      final byteData = await img.toByteData(format: ui.ImageByteFormat.png);
      img.dispose();
      picture.dispose();
      if (byteData != null) {
        pageImages.add(byteData.buffer.asUint8List());
      }
    }

    try {
      startNewPage();

      for (var bIdx = 0; bIdx < blocks.length; bIdx++) {
        final block = blocks[bIdx];
        switch (block) {
          case DocParagraphBlock():
            final text = block.isListItem ? '\u2022  ${block.text}' : block.text;
            if (text.trim().isEmpty) continue;
            final fontSizePt = block.isHeading
                ? switch (block.headingLevel) {
                    <= 1 => 15.0,
                    2 => 12.8,
                    _ => 11.2,
                  }
                : 10.5;
            final leftIndent = block.isListItem ? 10.0 * scale : 0.0;
            final topGap = block.isHeading ? 8.0 * scale : 0.0;
            final bottomGap = (block.isHeading ? 5.0 : 5.5) * scale;

            final painter = painting.TextPainter(
              text: painting.TextSpan(
                text: text,
                style: painting.TextStyle(
                  color: const ui.Color(0xFF0F172A),
                  fontSize: fontSizePt * scale,
                  fontWeight: (block.isHeading || block.isBold)
                      ? painting.FontWeight.w700
                      : painting.FontWeight.w400,
                  height: 1.42,
                ),
              ),
              textDirection: ui.TextDirection.ltr,
            )..layout(maxWidth: math.max(40.0, contentW - leftIndent));

            final lines = painter.computeLineMetrics();
            if (lines.isEmpty) {
              painter.dispose();
              continue;
            }
            if (cursorY + topGap < pageH - marginPx) {
              cursorY += cursorY > marginPx ? topGap : 0.0;
            } else {
              await finishCurrentPage();
              startNewPage();
            }

            var startLine = 0;
            while (startLine < lines.length) {
              final availH = (pageH - marginPx) - cursorY;
              final pageTopY = lines[startLine].baseline - lines[startLine].ascent;
              var endLine = startLine;
              var usedH = 0.0;
              while (endLine < lines.length) {
                final lm = lines[endLine];
                final lineBottom = (lm.baseline + lm.descent) - pageTopY;
                if (lineBottom > availH && endLine > startLine) break;
                usedH = lineBottom;
                endLine++;
              }
              if (endLine == startLine) {
                if (cursorY > marginPx + 1.0) {
                  await finishCurrentPage();
                  startNewPage();
                  continue;
                }
                endLine++;
                usedH = math.min(
                  (lines[startLine].baseline + lines[startLine].descent) - pageTopY,
                  contentH,
                );
              }
              canvas!.save();
              canvas!.clipRect(
                ui.Rect.fromLTWH(
                  marginPx + leftIndent,
                  cursorY,
                  math.max(1.0, contentW - leftIndent),
                  usedH.clamp(1.0, (pageH - marginPx) - cursorY),
                ),
              );
              painter.paint(
                canvas!,
                ui.Offset(marginPx + leftIndent, cursorY - pageTopY),
              );
              canvas!.restore();
              cursorY += usedH;
              startLine = endLine;
              if (startLine < lines.length) {
                await finishCurrentPage();
                startNewPage();
              }
            }
            painter.dispose();
            cursorY = math.min(pageH - marginPx, cursorY + bottomGap);

          case DocTableBlock():
            if (block.rows.isEmpty) continue;
            var numCols = 0;
            for (final r in block.rows) {
              if (r.length > numCols) numCols = r.length;
            }
            if (numCols == 0) continue;
            final colWidthsPt = _computeDocTableColumnWidths(
              block.rows,
              contentW / scale,
              block.columnWeightHints,
            );
            final colWidthsPx = [for (final w in colWidthsPt) w * scale];
            final borderPaint = ui.Paint()
              ..color = const ui.Color(0xFFCBD5E1)
              ..style = ui.PaintingStyle.stroke
              ..strokeWidth = 1.0;
            final headerFill = ui.Paint()..color = const ui.Color(0xFFF1F5F9);
            const padH = 5.0 * scale;
            const padV = 4.0 * scale;

            if (cursorY > marginPx + 1.0) cursorY += 4.0 * scale;

            Future<double> drawTableRow(List<String> row, {required bool isHeader}) async {
              final cellPainters = <painting.TextPainter>[];
              var maxTextH = 11.0 * scale;
              for (var c = 0; c < numCols; c++) {
                final raw = c < row.length ? row[c] : '';
                final tp = painting.TextPainter(
                  text: painting.TextSpan(
                    text: raw,
                    style: painting.TextStyle(
                      color: const ui.Color(0xFF0F172A),
                      fontSize: (isHeader ? 9.2 : 9.0) * scale,
                      fontWeight: isHeader
                          ? painting.FontWeight.w700
                          : painting.FontWeight.w400,
                      height: 1.32,
                    ),
                  ),
                  textDirection: ui.TextDirection.ltr,
                )..layout(maxWidth: math.max(8.0, colWidthsPx[c] - padH * 2));
                if (tp.height > maxTextH) maxTextH = tp.height;
                cellPainters.add(tp);
              }
              final rowH = math.min(contentH * 0.85, maxTextH + padV * 2);

              if (cursorY + rowH > pageH - marginPx && cursorY > marginPx + 2.0) {
                await finishCurrentPage();
                startNewPage();
                if (!isHeader && block.rows.isNotEmpty) {
                  await drawTableRow(block.rows.first, isHeader: true);
                }
              }

              var cellX = marginPx;
              for (var c = 0; c < numCols; c++) {
                final rect = ui.Rect.fromLTWH(cellX, cursorY, colWidthsPx[c], rowH);
                if (isHeader) canvas!.drawRect(rect, headerFill);
                canvas!.drawRect(rect, borderPaint);
                canvas!.save();
                canvas!.clipRect(rect.deflate(1.0));
                cellPainters[c].paint(
                  canvas!,
                  ui.Offset(cellX + padH, cursorY + padV),
                );
                canvas!.restore();
                cellPainters[c].dispose();
                cellX += colWidthsPx[c];
              }
              cursorY += rowH;
              return rowH;
            }

            for (var rIdx = 0; rIdx < block.rows.length; rIdx++) {
              await drawTableRow(block.rows[rIdx], isHeader: rIdx == 0);
            }
            cursorY = math.min(pageH - marginPx, cursorY + 6.0 * scale);

          case DocImageBlock():
            final img = decodedImages[bIdx];
            if (img == null || img.width <= 0 || img.height <= 0) continue;
            final maxImgW = contentW;
            final maxImgH = contentH * 0.55;
            final fitScale = math.min(maxImgW / img.width, maxImgH / img.height).clamp(0.05, 4.0);
            final drawW = img.width * fitScale;
            final drawH = img.height * fitScale;
            if (cursorY + drawH > pageH - marginPx && cursorY > marginPx + 2.0) {
              await finishCurrentPage();
              startNewPage();
            }
            final dx = marginPx + (contentW - drawW) / 2.0;
            canvas!.drawImageRect(
              img,
              ui.Rect.fromLTWH(0, 0, img.width.toDouble(), img.height.toDouble()),
              ui.Rect.fromLTWH(dx, cursorY, drawW, drawH),
              ui.Paint()..filterQuality = ui.FilterQuality.medium,
            );
            cursorY += drawH + 8.0 * scale;
        }
      }

      await finishCurrentPage();
    } finally {
      if (recorder != null) {
        recorder!.endRecording().dispose();
      }
      for (final img in decodedImages.values) {
        img.dispose();
      }
    }

    if (pageImages.isEmpty) {
      throw const FormatException('No printable content found in this document.');
    }

    final selectedIndices =
        PrintJobOptions.resolveZeroBasedPages(options, pageImages.length);
    final pdf = pw.Document(compress: true);
    for (final idx in selectedIndices) {
      final imgProvider = pw.MemoryImage(pageImages[idx]);
      pdf.addPage(
        pw.Page(
          pageFormat: pageFormat,
          margin: pw.EdgeInsets.zero,
          build: (_) => pw.FullPage(
            ignoreMargins: true,
            child: pw.Image(imgProvider, fit: pw.BoxFit.contain),
          ),
        ),
      );
    }

    return PreparedPdfResult(
      bytes: await pdf.save(),
      pageCount: selectedIndices.length,
      pageRangeAppliedInPdf: true,
      layoutAppliedInPdf: true,
    );
  }

  /// Extracts structured paragraphs, tables, and embedded images from a DOCX file.
  static List<DocumentBlock> extractDocxBlocks(Uint8List bytes) {
    try {
      final archive = ZipDecoder().decodeBytes(bytes);
      final docFile = _findArchiveFileCaseInsensitive(archive, 'word/document.xml') ??
          archive.findFile('word/document.xml');
      if (docFile == null) {
        throw const FormatException(
          'Not a valid DOCX document (missing word/document.xml).',
        );
      }
      final data = docFile.readBytes();
      if (data == null) {
        throw const FormatException('Word document is unreadable.');
      }

      final relTargets = <String, String>{};
      final relsFile = _findArchiveFileCaseInsensitive(
        archive,
        'word/_rels/document.xml.rels',
      );
      final relsData = relsFile?.readBytes();
      if (relsData != null) {
        try {
          final relsXml =
              XmlDocument.parse(utf8.decode(relsData, allowMalformed: true));
          for (final rel in relsXml.descendants.whereType<XmlElement>()) {
            if (rel.name.local != 'Relationship') continue;
            final id = rel.getAttribute('Id');
            final target = rel.getAttribute('Target');
            if (id != null && target != null && target.isNotEmpty) {
              var resolved = target.replaceAll('\\', '/');
              if (resolved.startsWith('/')) {
                resolved = resolved.substring(1);
              } else if (!resolved.startsWith('word/')) {
                resolved = 'word/$resolved';
              }
              relTargets[id] = _normalizeArchivePath(resolved);
            }
          }
        } catch (_) {}
      }

      final usedMediaPaths = <String>{};
      final blocks = <DocumentBlock>[];

      void appendParagraph(XmlElement paragraph) {
        final pPr = paragraph.childElements.firstWhere(
          (e) => e.name.local == 'pPr',
          orElse: () => XmlElement(XmlName('empty')),
        );
        var isHeading = false;
        var headingLevel = 0;
        for (final e in pPr.descendants.whereType<XmlElement>()) {
          if (e.name.local != 'pStyle') continue;
          final val =
              (e.getAttribute('val') ?? e.getAttribute('w:val') ?? '').toLowerCase();
          if (val.contains('heading') || val == 'title' || val == 'subtitle') {
            isHeading = true;
            final m = RegExp(r'(\d+)').firstMatch(val);
            headingLevel = m != null
                ? (int.tryParse(m.group(1)!) ?? 1)
                : (val == 'title' ? 1 : 2);
            break;
          }
        }
        final isListItem = pPr.childElements.any((e) => e.name.local == 'numPr');

        final runs = paragraph.childElements.where((e) => e.name.local == 'r').toList();
        var boldChars = 0;
        var totalChars = 0;
        for (final r in runs) {
          final runText = r.descendants
              .whereType<XmlElement>()
              .where((e) => e.name.local == 't')
              .map((e) => e.innerText)
              .join();
          if (runText.trim().isEmpty) continue;
          totalChars += runText.trim().length;
          final rPr = r.childElements.firstWhere(
            (e) => e.name.local == 'rPr',
            orElse: () => XmlElement(XmlName('empty')),
          );
          final hasBold = rPr.childElements.any((e) {
            if (e.name.local != 'b') return false;
            final v = (e.getAttribute('val') ?? e.getAttribute('w:val') ?? '').toLowerCase();
            return v != '0' && v != 'false';
          });
          if (hasBold) boldChars += runText.trim().length;
        }
        final isBold = totalChars > 0 && boldChars >= (totalChars * 0.7);

        final lineText = _extractParagraphRuns(paragraph);
        if (lineText.isNotEmpty) {
          blocks.add(
            DocParagraphBlock(
              text: lineText,
              isHeading: isHeading,
              headingLevel: headingLevel,
              isBold: isBold,
              isListItem: isListItem,
            ),
          );
        }

        // Inline images referenced inside this paragraph
        for (final imgElem in paragraph.descendants.whereType<XmlElement>()) {
          if (imgElem.name.local != 'blip' && imgElem.name.local != 'imagedata') {
            continue;
          }
          final relId = imgElem.getAttribute('r:embed') ??
              imgElem.getAttribute('embed') ??
              imgElem.getAttribute('r:id') ??
              imgElem.getAttribute('id');
          if (relId == null) continue;
          final mediaPath = relTargets[relId];
          if (mediaPath == null || usedMediaPaths.length >= 12) continue;
          final lower = mediaPath.toLowerCase();
          if (!lower.endsWith('.png') &&
              !lower.endsWith('.jpg') &&
              !lower.endsWith('.jpeg')) {
            continue;
          }
          final mediaFile = _findArchiveFileCaseInsensitive(archive, mediaPath);
          final mediaBytes = mediaFile?.readBytes();
          if (mediaBytes != null && mediaBytes.isNotEmpty) {
            usedMediaPaths.add(mediaPath.toLowerCase());
            blocks.add(DocImageBlock(bytes: Uint8List.fromList(mediaBytes)));
          }
        }
      }

      void walkNode(XmlElement node) {
        if (node.name.local == 'p') {
          appendParagraph(node);
        } else if (node.name.local == 'tbl') {
          final colHints = <double>[];
          final tblGrid = node.childElements.firstWhere(
            (e) => e.name.local == 'tblGrid',
            orElse: () => XmlElement(XmlName('empty')),
          );
          for (final gc in tblGrid.childElements.where((e) => e.name.local == 'gridCol')) {
            final wAttr = gc.getAttribute('w') ?? gc.getAttribute('w:w');
            final wVal = double.tryParse(wAttr ?? '');
            if (wVal != null && wVal > 0) colHints.add(wVal);
          }

          final rows = <List<String>>[];
          for (final row in node.childElements.where((e) => e.name.local == 'tr')) {
            final cells = <String>[];
            for (final cell in row.childElements.where((e) => e.name.local == 'tc')) {
              final cellLines = cell.childElements
                  .where((e) => e.name.local == 'p')
                  .map(_extractParagraphRuns)
                  .where((s) => s.isNotEmpty)
                  .toList();
              cells.add(cellLines.join('\n'));
            }
            if (cells.any((c) => c.isNotEmpty)) {
              rows.add(cells);
            }
          }
          if (rows.isNotEmpty) {
            blocks.add(DocTableBlock(rows: rows, columnWeightHints: colHints));
          }
        } else {
          for (final child in node.childElements) {
            walkNode(child);
          }
        }
      }

      final xml = XmlDocument.parse(utf8.decode(data, allowMalformed: true));
      final body = xml.descendants.whereType<XmlElement>().firstWhere(
            (n) => n.name.local == 'body',
            orElse: () => xml.rootElement,
          );
      for (final child in body.childElements) {
        walkNode(child);
      }

      // Append any remaining media images not already placed inline
      final mediaFiles = archive.files.where((f) {
        if (!f.isFile) return false;
        final norm = _normalizeArchivePath(f.name).toLowerCase();
        return norm.startsWith('word/media/') &&
            !usedMediaPaths.contains(norm) &&
            (norm.endsWith('.png') ||
                norm.endsWith('.jpg') ||
                norm.endsWith('.jpeg'));
      }).toList()
        ..sort((a, b) => a.name.compareTo(b.name));

      for (final file in mediaFiles) {
        if (usedMediaPaths.length >= 12) break;
        final raw = file.readBytes();
        if (raw != null && raw.isNotEmpty) {
          usedMediaPaths.add(_normalizeArchivePath(file.name).toLowerCase());
          blocks.add(
            DocImageBlock(bytes: Uint8List.fromList(raw), inline: false),
          );
        }
      }

      return blocks;
    } on FormatException {
      rethrow;
    } catch (e) {
      throw FormatException('Cannot read Word document: $e');
    }
  }

  /// Extracts text and basic layout structure from a DOCX (OpenXML) byte stream.
  static String extractDocxText(Uint8List bytes) {
    try {
      final archive = ZipDecoder().decodeBytes(bytes);
      final file = archive.findFile('word/document.xml');
      if (file == null) {
        throw const FormatException('Not a valid DOCX document (missing word/document.xml).');
      }
      final data = file.readBytes();
      if (data == null) {
        throw const FormatException('Word document is unreadable.');
      }
      final xml = XmlDocument.parse(utf8.decode(data, allowMalformed: true));
      final body = xml.descendants.whereType<XmlElement>().firstWhere(
            (n) => n.name.local == 'body',
            orElse: () => xml.rootElement,
          );
      final buffer = StringBuffer();

      void appendParagraph(XmlElement paragraph) {
        final pPr = paragraph.childElements.firstWhere(
          (e) => e.name.local == 'pPr',
          orElse: () => XmlElement(XmlName('empty')),
        );
        final isHeading = pPr.descendants.whereType<XmlElement>().any((e) {
          if (e.name.local != 'pStyle') return false;
          final val = (e.getAttribute('val') ?? e.getAttribute('w:val') ?? '').toLowerCase();
          return val.contains('heading') || val == 'title' || val == 'subtitle';
        });
        final isListItem = pPr.childElements.any((e) => e.name.local == 'numPr');

        final lineText = _extractParagraphRuns(paragraph);
        if (lineText.isEmpty) return;
        if (isHeading && buffer.isNotEmpty) {
          buffer.writeln();
        }
        if (isListItem) {
          buffer.write('* ');
        }
        buffer.writeln(lineText);
      }

      for (final node in body.childElements) {
        if (node.name.local == 'p') {
          appendParagraph(node);
        } else if (node.name.local == 'tbl') {
          for (final row in node.childElements.where((e) => e.name.local == 'tr')) {
            final cells = <String>[];
            for (final cell in row.childElements.where((e) => e.name.local == 'tc')) {
              final cellLines = cell.childElements
                  .where((e) => e.name.local == 'p')
                  .map(_extractParagraphRuns)
                  .where((s) => s.isNotEmpty)
                  .toList();
              cells.add(cellLines.join(' '));
            }
            final nonEmpty = cells.where((c) => c.isNotEmpty).toList();
            if (nonEmpty.isNotEmpty) {
              buffer.writeln(nonEmpty.join('  |  '));
            }
          }
          buffer.writeln();
        } else {
          for (final p in node.descendants.whereType<XmlElement>().where(
                (e) => e.name.local == 'p',
              )) {
            appendParagraph(p);
          }
        }
      }
      return buffer.toString();
    } on FormatException {
      rethrow;
    } catch (e) {
      throw FormatException('Cannot read Word document: $e');
    }
  }

  static String _extractParagraphRuns(XmlElement paragraph) {
    final pBuffer = StringBuffer();
    for (final elem in paragraph.descendants.whereType<XmlElement>()) {
      switch (elem.name.local) {
        case 't':
          pBuffer.write(elem.innerText);
          break;
        case 'tab':
          pBuffer.write('    ');
          break;
        case 'br':
        case 'cr':
          pBuffer.writeln();
          break;
        case 'noBreakHyphen':
          pBuffer.write('-');
          break;
      }
    }
    return pBuffer.toString().trimRight();
  }

  /// Returns parsed worksheet tables when [document] is a supported spreadsheet
  /// (`.xlsx`, `.xlsm`, or `.csv`), or `null` for non-spreadsheet formats.
  static List<ExcelSheetData>? extractSpreadsheetSheets(SelectedDocument document) {
    final ext = document.extension;
    if (ext == 'xlsx' || ext == 'xlsm') {
      return extractXlsxSheets(document.bytes);
    }
    if (ext == 'csv') {
      return extractCsvSheets(utf8.decode(document.bytes, allowMalformed: true));
    }
    return null;
  }

  /// Parses RFC-4180 style CSV content into a normalized [ExcelSheetData].
  static List<ExcelSheetData> extractCsvSheets(String csvText) {
    final cleaned = csvText.replaceFirst('\uFEFF', '');
    if (cleaned.trim().isEmpty) {
      throw const FormatException('CSV spreadsheet is empty.');
    }

    final rows = <List<String>>[];
    var currentRow = <String>[];
    final cell = StringBuffer();
    var inQuotes = false;

    for (var i = 0; i < cleaned.length; i++) {
      final ch = cleaned[i];
      if (inQuotes) {
        if (ch == '"') {
          if (i + 1 < cleaned.length && cleaned[i + 1] == '"') {
            cell.write('"');
            i++;
          } else {
            inQuotes = false;
          }
        } else {
          cell.write(ch);
        }
      } else {
        if (ch == '"') {
          inQuotes = true;
        } else if (ch == ',') {
          currentRow.add(cell.toString().trimRight());
          cell.clear();
        } else if (ch == '\r' || ch == '\n') {
          if (ch == '\r' && i + 1 < cleaned.length && cleaned[i + 1] == '\n') {
            i++;
          }
          currentRow.add(cell.toString().trimRight());
          cell.clear();
          if (currentRow.any((v) => v.isNotEmpty)) {
            rows.add(currentRow);
          }
          currentRow = <String>[];
        } else {
          cell.write(ch);
        }
      }
    }
    currentRow.add(cell.toString().trimRight());
    if (currentRow.any((v) => v.isNotEmpty)) {
      rows.add(currentRow);
    }

    if (rows.isEmpty) {
      throw const FormatException('No printable rows found in this CSV file.');
    }

    final maxCols = rows.map((r) => r.length).fold<int>(1, math.max);
    final normalized = [
      for (final r in rows)
        [for (var c = 0; c < maxCols; c++) c < r.length ? r[c] : ''],
    ];
    return [ExcelSheetData(name: 'Sheet1', rows: normalized)];
  }

  static String _normalizeArchivePath(String rawPath) {
    final unified = rawPath.replaceAll('\\', '/');
    final parts = <String>[];
    for (final seg in unified.split('/')) {
      if (seg.isEmpty || seg == '.') continue;
      if (seg == '..') {
        if (parts.isNotEmpty) parts.removeLast();
      } else {
        parts.add(seg);
      }
    }
    return parts.join('/');
  }

  static ArchiveFile? _findArchiveFileCaseInsensitive(
    Archive archive,
    String targetPath,
  ) {
    final normalizedTarget = _normalizeArchivePath(targetPath).toLowerCase();
    for (final file in archive.files) {
      if (!file.isFile) continue;
      if (_normalizeArchivePath(file.name).toLowerCase() == normalizedTarget) {
        return file;
      }
    }
    return null;
  }

  static Set<int> _extractDateStyleIndices(Archive archive) {
    final dateStyles = <int>{};
    try {
      final stylesFile = _findArchiveFileCaseInsensitive(archive, 'xl/styles.xml');
      final sBytes = stylesFile?.readBytes();
      if (sBytes == null) return dateStyles;
      final xml = XmlDocument.parse(utf8.decode(sBytes, allowMalformed: true));

      final customDateFmtIds = <int>{};
      for (final numFmt in xml.descendants
          .whereType<XmlElement>()
          .where((e) => e.name.local == 'numFmt')) {
        final id = int.tryParse(numFmt.getAttribute('numFmtId') ?? '');
        final code = (numFmt.getAttribute('formatCode') ?? '').toLowerCase();
        if (id == null || code.isEmpty) continue;
        // Strip quoted literals/colors before checking date/time tokens
        final stripped = code
            .replaceAll(RegExp(r'"[^"]*"'), '')
            .replaceAll(RegExp(r'\[[^\]]*\]'), '');
        if (RegExp(r'(yy|yyyy|mm|dd)').hasMatch(stripped)) {
          customDateFmtIds.add(id);
        }
      }

      final cellXfs = xml.descendants
          .whereType<XmlElement>()
          .where((e) => e.name.local == 'cellXfs')
          .firstOrNull;
      if (cellXfs == null) return dateStyles;

      var idx = 0;
      for (final xf
          in cellXfs.childElements.where((e) => e.name.local == 'xf')) {
        final numFmtId = int.tryParse(xf.getAttribute('numFmtId') ?? '');
        if (numFmtId != null &&
            ((numFmtId >= 14 && numFmtId <= 22) ||
                (numFmtId >= 45 && numFmtId <= 47) ||
                customDateFmtIds.contains(numFmtId))) {
          dateStyles.add(idx);
        }
        idx++;
      }
    } catch (_) {
      // Ignore malformed optional style definitions; fall back to raw cell values.
    }
    return dateStyles;
  }

  static String? _formatExcelSerialDate(String rawNumeric) {
    final serial = double.tryParse(rawNumeric.trim());
    if (serial == null || serial.isNaN || serial < 1 || serial > 2958465) {
      return null;
    }
    final wholeDays = serial.floor();
    // Excel epoch 1899-12-30 accounts for the Lotus 1-2-3 leap-year bug (1900-02-29)
    final dt = DateTime.utc(1899, 12, 30).add(Duration(days: wholeDays));
    final y = dt.year.toString().padLeft(4, '0');
    final m = dt.month.toString().padLeft(2, '0');
    final d = dt.day.toString().padLeft(2, '0');
    final frac = serial - wholeDays;
    if (frac > 0.0007) {
      final totalMins = (frac * 1440).round();
      final hh = ((totalMins ~/ 60) % 24).toString().padLeft(2, '0');
      final mm = (totalMins % 60).toString().padLeft(2, '0');
      return '$y-$m-$d $hh:$mm';
    }
    return '$y-$m-$d';
  }

  /// Extracts worksheet tables from an XLSX/XLSM (OpenXML SpreadsheetML) byte stream.
  static List<ExcelSheetData> extractXlsxSheets(Uint8List bytes) {
    if (bytes.length >= 4 &&
        bytes[0] == 0xD0 &&
        bytes[1] == 0xCF &&
        bytes[2] == 0x11 &&
        bytes[3] == 0xE0) {
      throw const FormatException(
        'Legacy binary (.xls) or password-protected Excel files cannot be opened directly. '
        'Save as an unprotected .xlsx or PDF first.',
      );
    }

    try {
      final archive = ZipDecoder().decodeBytes(bytes);
      final workbookFile =
          _findArchiveFileCaseInsensitive(archive, 'xl/workbook.xml');
      if (workbookFile == null) {
        throw const FormatException(
          'Not a valid XLSX workbook (missing xl/workbook.xml).',
        );
      }

      // 1. Parse shared strings table (xl/sharedStrings.xml) if present
      final sharedStrings = <String>[];
      final sharedFile =
          _findArchiveFileCaseInsensitive(archive, 'xl/sharedStrings.xml');
      if (sharedFile != null) {
        final sData = sharedFile.readBytes();
        if (sData != null) {
          final sXml = XmlDocument.parse(utf8.decode(sData, allowMalformed: true));
          for (final si
              in sXml.rootElement.childElements.where((e) => e.name.local == 'si')) {
            final sb = StringBuffer();
            for (final child in si.childElements) {
              if (child.name.local == 't') {
                sb.write(child.innerText);
              } else if (child.name.local == 'r') {
                for (final t
                    in child.childElements.where((e) => e.name.local == 't')) {
                  sb.write(t.innerText);
                }
              }
            }
            sharedStrings.add(sb.toString());
          }
        }
      }

      final dateStyleIndices = _extractDateStyleIndices(archive);

      // 2. Map relationship IDs -> normalized worksheet archive paths
      final relTargets = <String, String>{};
      final relsFile = _findArchiveFileCaseInsensitive(
        archive,
        'xl/_rels/workbook.xml.rels',
      );
      if (relsFile != null) {
        final rData = relsFile.readBytes();
        if (rData != null) {
          final rXml = XmlDocument.parse(utf8.decode(rData, allowMalformed: true));
          for (final rel in rXml.descendants
              .whereType<XmlElement>()
              .where((e) => e.name.local == 'Relationship')) {
            final id = rel.getAttribute('Id');
            final target = rel.getAttribute('Target');
            if (id != null && target != null) {
              var raw = target.replaceAll('\\', '/');
              if (raw.startsWith('/')) {
                raw = raw.substring(1);
              } else if (!raw.toLowerCase().startsWith('xl/')) {
                raw = 'xl/$raw';
              }
              relTargets[id] = _normalizeArchivePath(raw);
            }
          }
        }
      }

      // 3. Collect ordered (name, archivePath) sheets
      final wbData = workbookFile.readBytes();
      if (wbData == null) {
        throw const FormatException('Excel workbook is unreadable.');
      }
      final wbXml = XmlDocument.parse(utf8.decode(wbData, allowMalformed: true));
      final sheetEntries = <({String name, String path})>[];
      var sheetSeq = 1;
      for (final sheetElem in wbXml.descendants
          .whereType<XmlElement>()
          .where((e) => e.name.local == 'sheet')) {
        final name = sheetElem.getAttribute('name') ?? 'Sheet$sheetSeq';
        final rId = sheetElem.getAttribute('r:id') ??
            sheetElem.attributes
                .where((a) => a.name.local == 'id')
                .map((a) => a.value)
                .firstOrNull;
        final mappedPath = rId != null ? relTargets[rId] : null;
        final fallbackPath = 'xl/worksheets/sheet$sheetSeq.xml';
        sheetEntries.add((name: name, path: mappedPath ?? fallbackPath));
        sheetSeq++;
      }

      // Fallback if workbook.xml lacked recognizable sheet elements
      if (sheetEntries.isEmpty) {
        final wsFiles = archive.files
            .where((f) =>
                f.isFile &&
                _normalizeArchivePath(f.name)
                    .toLowerCase()
                    .startsWith('xl/worksheets/sheet'))
            .toList()
          ..sort((a, b) => a.name.compareTo(b.name));
        for (var i = 0; i < wsFiles.length; i++) {
          sheetEntries.add((name: 'Sheet${i + 1}', path: wsFiles[i].name));
        }
      }

      final sheets = <ExcelSheetData>[];
      for (var i = 0; i < sheetEntries.length; i++) {
        final entry = sheetEntries[i];
        final wsFile = _findArchiveFileCaseInsensitive(archive, entry.path) ??
            _findArchiveFileCaseInsensitive(
                archive, 'xl/worksheets/sheet${i + 1}.xml');
        if (wsFile == null) continue;
        final wsBytes = wsFile.readBytes();
        if (wsBytes == null) continue;

        final wsXml = XmlDocument.parse(utf8.decode(wsBytes, allowMalformed: true));
        final sheetData = wsXml.descendants
            .whereType<XmlElement>()
            .where((e) => e.name.local == 'sheetData')
            .firstOrNull;
        if (sheetData == null) continue;

        final rawRows = <List<String>>[];
        var maxCols = 0;

        for (final rowElem
            in sheetData.childElements.where((e) => e.name.local == 'row')) {
          final cellsByCol = <int, String>{};
          var sequentialCol = 0;
          for (final cell
              in rowElem.childElements.where((e) => e.name.local == 'c')) {
            final ref = cell.getAttribute('r');
            final colIdx = ref != null ? _excelColumnIndex(ref) : sequentialCol;
            sequentialCol = colIdx + 1;

            final cellType = cell.getAttribute('t') ?? '';
            final styleIdx = int.tryParse(cell.getAttribute('s') ?? '');
            final isNode = cell.childElements
                .where((e) => e.name.local == 'is')
                .firstOrNull;

            String val = '';
            if (cellType == 'inlineStr' || isNode != null) {
              val = (isNode ?? cell)
                  .descendants
                  .whereType<XmlElement>()
                  .where((e) => e.name.local == 't')
                  .map((e) => e.innerText)
                  .join();
            } else {
              final vText = cell.childElements
                      .where((e) => e.name.local == 'v')
                      .map((e) => e.innerText)
                      .firstOrNull ??
                  '';
              final fText = cell.childElements
                      .where((e) => e.name.local == 'f')
                      .map((e) => e.innerText)
                      .firstOrNull ??
                  '';
              if (cellType == 's') {
                final idx = int.tryParse(vText);
                if (idx != null && idx >= 0 && idx < sharedStrings.length) {
                  val = sharedStrings[idx];
                }
              } else if (cellType == 'b') {
                val = vText == '1' ? 'TRUE' : 'FALSE';
              } else if ((cellType.isEmpty || cellType == 'n') &&
                  styleIdx != null &&
                  dateStyleIndices.contains(styleIdx) &&
                  vText.isNotEmpty) {
                val = _formatExcelSerialDate(vText) ?? vText;
              } else if (vText.isNotEmpty) {
                val = vText;
              } else if (fText.isNotEmpty) {
                val = '=$fText';
              }
            }

            if (val.isNotEmpty) {
              cellsByCol[colIdx] = val;
              if (colIdx + 1 > maxCols) maxCols = colIdx + 1;
            }
          }

          if (cellsByCol.isNotEmpty) {
            final rowMax = cellsByCol.keys.reduce(math.max) + 1;
            rawRows.add([
              for (var c = 0; c < rowMax; c++) cellsByCol[c] ?? '',
            ]);
          }
        }

        if (rawRows.isNotEmpty && maxCols > 0) {
          final normalized = [
            for (final r in rawRows)
              [for (var c = 0; c < maxCols; c++) c < r.length ? r[c] : ''],
          ];
          sheets.add(ExcelSheetData(name: entry.name, rows: normalized));
        }
      }

      if (sheets.isEmpty) {
        throw const FormatException(
          'No printable cell data found in this Excel workbook.',
        );
      }
      return sheets;
    } on FormatException {
      rethrow;
    } catch (e) {
      throw FormatException('Cannot read Excel workbook: $e');
    }
  }

  static int _excelColumnIndex(String cellRef) {
    var col = 0;
    for (final code in cellRef.codeUnits) {
      if (code >= 65 && code <= 90) {
        col = col * 26 + (code - 64);
      } else if (code >= 97 && code <= 122) {
        col = col * 26 + (code - 96);
      } else {
        break;
      }
    }
    return math.max(0, col - 1);
  }

  /// Extracts readable text from all sheets of an XLSX/XLSM file.
  static String extractXlsxText(Uint8List bytes) {
    final sheets = extractXlsxSheets(bytes);
    final buf = StringBuffer();
    for (final sheet in sheets) {
      buf.writeln('=== ${sheet.name} ===');
      for (final row in sheet.rows) {
        buf.writeln(row.join(' | '));
      }
      buf.writeln();
    }
    return buf.toString();
  }

  static String _cleanPdfCellText(String raw, {required bool hasTtfFont}) {
    var text = sanitizeTypography(raw)
        .replaceAll('\r\n', '\n')
        .replaceAll('\r', '\n')
        .replaceAll('\t', '  ');
    // Strip ASCII control characters other than newline
    text = text.replaceAll(RegExp(r'[\x00-\x09\x0B-\x1F\x7F]'), '');
    if (!hasTtfFont) {
      // Standard PDF Type1 Helvetica supports Latin-1 only; prevent encoding crashes.
      final buf = StringBuffer();
      for (final rune in text.runes) {
        if (rune == 10 || (rune >= 32 && rune <= 255)) {
          buf.writeCharCode(rune);
        } else {
          buf.write('?');
        }
      }
      text = buf.toString();
    }
    // Insert soft wrap spaces inside very long unbroken tokens (e.g. URLs/hashes)
    return text.splitMapJoin(
      RegExp(r'\S{28,}'),
      onMatch: (m) {
        final word = m.group(0)!;
        final parts = <String>[];
        for (var i = 0; i < word.length; i += 24) {
          parts.add(word.substring(i, math.min(word.length, i + 24)));
        }
        return parts.join(' ');
      },
      onNonMatch: (s) => s,
    );
  }

  /// Renders complex-script (e.g. Bengali) spreadsheets as bordered paginated tables
  /// aligned with [ExcelLayoutPlanner] slices via Flutter's HarfBuzz/Skia shaper.
  Future<PreparedPdfResult> _renderShapedSpreadsheetAsPdf(
    List<ExcelSheetData> sheets, {
    PrintJobOptions options = const PrintJobOptions(),
  }) async {
    final pageFormat =
        options.paperSize.pdfPageFormat(landscape: options.landscape);
    const scale = 2.0;
    final marginPts = options.scaleMode == PrintScaleMode.actual ? 16.0 : 26.0;
    final pageW = pageFormat.width * scale;
    final pageH = pageFormat.height * scale;
    final marginPx = marginPts * scale;
    final contentW = pageW - marginPx * 2;
    final contentH = pageH - marginPx * 2;

    final pageImages = <Uint8List>[];

    for (final sheet in sheets) {
      final plan = ExcelLayoutPlanner.plan(sheet, options: options);
      for (var sIdx = 0; sIdx < plan.columnSlices.length; sIdx++) {
        final colSlice = plan.columnSlices[sIdx];
        final rowSlices = plan.rowSlicesByColumnSlice[sIdx];
        final sliceColsW = [for (final w in colSlice.columnWidths) w * scale];
        final tableW = math.min(
          contentW,
          sliceColsW.fold<double>(0.0, (a, b) => a + b),
        );
        final colScale = sliceColsW.fold<double>(0.0, (a, b) => a + b) > contentW
            ? contentW / sliceColsW.fold<double>(0.0, (a, b) => a + b)
            : 1.0;

        for (var pIdx = 0; pIdx < rowSlices.length; pIdx++) {
          final rSlice = rowSlices[pIdx];
          final recorder = ui.PictureRecorder();
          final canvas = ui.Canvas(recorder, ui.Rect.fromLTWH(0, 0, pageW, pageH));
          canvas.drawRect(
            ui.Rect.fromLTWH(0, 0, pageW, pageH),
            ui.Paint()..color = const ui.Color(0xFFFFFFFF),
          );

          var cursorY = marginPx;
          final headerText = plan.columnSlices.length > 1
              ? '${sheet.name}  •  ${colSlice.rangeLabel} (${sIdx + 1}/${plan.columnSlices.length})'
              : sheet.name;
          final titlePainter = painting.TextPainter(
            text: painting.TextSpan(
              text: headerText,
              style: const painting.TextStyle(
                color: ui.Color(0xFF0F172A),
                fontSize: 11 * scale,
                fontWeight: ui.FontWeight.w700,
              ),
            ),
            textDirection: ui.TextDirection.ltr,
            maxLines: 1,
          )..layout(maxWidth: contentW);
          titlePainter.paint(canvas, ui.Offset(marginPx, cursorY));
          cursorY += titlePainter.height + 8 * scale;
          titlePainter.dispose();

          final borderPaint = ui.Paint()
            ..color = const ui.Color(0xFFCBD5E1)
            ..style = ui.PaintingStyle.stroke
            ..strokeWidth = 0.8 * scale;

          for (var r = rSlice.startRow; r < rSlice.endRow; r++) {
            final row = sheet.rows[r];
            final isHeader = r == 0;
            final painters = <painting.TextPainter>[];
            var rowH = 18.0 * scale;

            for (var cOffset = 0; cOffset < colSlice.colCount; cOffset++) {
              final c = colSlice.startCol + cOffset;
              final cw = sliceColsW[cOffset] * colScale;
              final cellText = c < row.length ? row[c] : '';
              final tp = painting.TextPainter(
                text: painting.TextSpan(
                  text: cellText,
                  style: painting.TextStyle(
                    color: const ui.Color(0xFF0F172A),
                    fontSize: (isHeader ? 8.8 : 8.3) * scale,
                    fontWeight:
                        isHeader ? ui.FontWeight.w700 : ui.FontWeight.w400,
                    height: 1.3,
                  ),
                ),
                textDirection: ui.TextDirection.ltr,
              )..layout(maxWidth: math.max(12.0, cw - 8 * scale));
              painters.add(tp);
              final needed = tp.height + 7 * scale;
              if (needed > rowH) rowH = needed;
            }

            if (cursorY + rowH > marginPx + contentH && r > rSlice.startRow) {
              for (final tp in painters) {
                tp.dispose();
              }
              break;
            }

            var cursorX = marginPx;
            if (isHeader) {
              canvas.drawRect(
                ui.Rect.fromLTWH(marginPx, cursorY, tableW, rowH),
                ui.Paint()..color = const ui.Color(0xFFF1F5F9),
              );
            }
            for (var cOffset = 0; cOffset < colSlice.colCount; cOffset++) {
              final cw = sliceColsW[cOffset] * colScale;
              canvas.drawRect(
                ui.Rect.fromLTWH(cursorX, cursorY, cw, rowH),
                borderPaint,
              );
              painters[cOffset].paint(
                canvas,
                ui.Offset(cursorX + 4 * scale, cursorY + 3.5 * scale),
              );
              painters[cOffset].dispose();
              cursorX += cw;
            }
            cursorY += rowH;
          }

          final picture = recorder.endRecording();
          final img = await picture.toImage(pageW.round(), pageH.round());
          final byteData = await img.toByteData(format: ui.ImageByteFormat.png);
          img.dispose();
          picture.dispose();
          if (byteData != null) {
            pageImages.add(byteData.buffer.asUint8List());
          }
        }
      }
    }

    if (pageImages.isEmpty) {
      throw const FormatException('No printable cell data found in this Excel workbook.');
    }

    final selectedIndices =
        PrintJobOptions.resolveZeroBasedPages(options, pageImages.length);
    final pdf = pw.Document(compress: true);
    for (final idx in selectedIndices) {
      final imgProvider = pw.MemoryImage(pageImages[idx]);
      pdf.addPage(
        pw.Page(
          pageFormat: pageFormat,
          margin: pw.EdgeInsets.zero,
          build: (_) => pw.FullPage(
            ignoreMargins: true,
            child: pw.Image(imgProvider, fit: pw.BoxFit.contain),
          ),
        ),
      );
    }

    return PreparedPdfResult(
      bytes: await pdf.save(),
      pageCount: selectedIndices.length,
      pageRangeAppliedInPdf: true,
      layoutAppliedInPdf: true,
    );
  }

  Future<PreparedPdfResult> _xlsxToPdfResult(
    List<ExcelSheetData> sheets, {
    PrintJobOptions options = const PrintJobOptions(),
  }) async {
    final combinedText = sheets
        .map((s) => '${s.name}\n${s.rows.map((r) => r.join(' ')).join('\n')}')
        .join('\n');
    if (containsBengali(combinedText)) {
      if (enableShapedFallback) {
        return _renderShapedSpreadsheetAsPdf(sheets, options: options);
      }
      throw const FormatException(
        'Bengali text detected inside Excel: In-app vector PDF generation does not support complex Indic font shaping. '
        'Export the spreadsheet as PDF from Microsoft Excel or Google Sheets first, OR print via Windows Print Connector.',
      );
    }

    String safe(String raw) =>
        _cleanPdfCellText(raw, hasTtfFont: regularFont != null);

    final pdf = pw.Document(compress: true);
    final pageFormat =
        options.paperSize.pdfPageFormat(landscape: options.landscape);
    final margin = options.scaleMode == PrintScaleMode.actual
        ? const pw.EdgeInsets.all(16)
        : const pw.EdgeInsets.all(26);

    final textStyle = regularFont != null
        ? pw.TextStyle(font: regularFont, fontSize: 8.2)
        : const pw.TextStyle(fontSize: 8.2);
    final headerStyle = boldFont != null
        ? pw.TextStyle(font: boldFont, fontSize: 8.6, fontWeight: pw.FontWeight.bold)
        : pw.TextStyle(fontSize: 8.6, fontWeight: pw.FontWeight.bold);

    try {
      for (final sheet in sheets) {
        final plan = ExcelLayoutPlanner.plan(sheet, options: options);
        for (var sIdx = 0; sIdx < plan.columnSlices.length; sIdx++) {
          final slice = plan.columnSlices[sIdx];
          final slicedRows = [
            for (final r in sheet.rows)
              [
                for (var c = slice.startCol; c < slice.endCol; c++)
                  safe(c < r.length ? r[c] : ''),
              ],
          ];
          final colWidths = <int, pw.TableColumnWidth>{
            for (var i = 0; i < slice.colCount; i++)
              i: pw.FixedColumnWidth(slice.columnWidths[i]),
          };
          final titleText = plan.columnSlices.length > 1
              ? '${sheet.name}  •  ${slice.rangeLabel} (${sIdx + 1}/${plan.columnSlices.length})'
              : sheet.name;

          pdf.addPage(pw.MultiPage(
            pageFormat: pageFormat,
            margin: margin,
            maxPages: 250,
            header: (_) => pw.Padding(
              padding: const pw.EdgeInsets.only(bottom: 6),
              child: pw.Text(
                safe(titleText),
                style: boldFont != null
                    ? pw.TextStyle(
                        font: boldFont,
                        fontSize: 10.5,
                        fontWeight: pw.FontWeight.bold,
                      )
                    : pw.TextStyle(
                        fontSize: 10.5,
                        fontWeight: pw.FontWeight.bold,
                      ),
              ),
            ),
            build: (context) => [
              pw.TableHelper.fromTextArray(
                data: slicedRows,
                columnWidths: colWidths,
                cellStyle: textStyle,
                headerStyle: headerStyle,
                headerDecoration: const pw.BoxDecoration(
                  color: PdfColor.fromInt(0xFFF1F5F9),
                ),
                border: pw.TableBorder.all(
                  color: const PdfColor.fromInt(0xFFCBD5E1),
                  width: 0.5,
                ),
                cellPadding: const pw.EdgeInsets.symmetric(
                  horizontal: 4,
                  vertical: 3.5,
                ),
                headerAlignment: pw.Alignment.centerLeft,
                cellAlignment: pw.Alignment.centerLeft,
              ),
            ],
          ));
        }
      }

      final fullBytes = await pdf.save();
      final allPages = pdf.document.pdfPageList.pages;
      if (options.isAllPages) {
        return PreparedPdfResult(
          bytes: fullBytes,
          pageCount: allPages.length,
          pageRangeAppliedInPdf: true,
          layoutAppliedInPdf: true,
        );
      }

      final selectedIndices =
          PrintJobOptions.resolveZeroBasedPages(options, allPages.length);
      final keptPages = [for (final idx in selectedIndices) allPages[idx]];
      allPages
        ..clear()
        ..addAll(keptPages);
      final slicedBytes = await pdf.document.save();

      return PreparedPdfResult(
        bytes: slicedBytes,
        pageCount: keptPages.length,
        pageRangeAppliedInPdf: true,
        layoutAppliedInPdf: true,
      );
    } on FormatException {
      rethrow;
    } catch (e) {
      throw FormatException(
        'Cannot render this Excel workbook to PDF ($e). '
        'Export the spreadsheet as PDF before printing.',
      );
    }
  }

  /// Extracts readable text structure from an HTML page or saved webpage.
  static String extractHtmlText(String html) {
    if (html.trim().isEmpty) {
      throw const FormatException('HTML document is empty.');
    }

    String? title;
    final titleMatch = RegExp(
      r'<title[^>]*>(.*?)</title>',
      caseSensitive: false,
      dotAll: true,
    ).firstMatch(html);
    if (titleMatch != null) {
      final candidate = _decodeHtmlEntities(titleMatch.group(1) ?? '').trim();
      if (candidate.isNotEmpty) title = candidate;
    }

    var body = html;
    final bodyMatch = RegExp(
      r'<body[^>]*>(.*?)</body>',
      caseSensitive: false,
      dotAll: true,
    ).firstMatch(html);
    if (bodyMatch != null) {
      body = bodyMatch.group(1) ?? html;
    }

    body = body
        .replaceAll(RegExp(r'<!--.*?-->', dotAll: true), ' ')
        .replaceAll(
          RegExp(r'<(script|style|noscript|svg|template)[^>]*>.*?</\1>',
              caseSensitive: false, dotAll: true),
          ' ',
        )
        .replaceAll(
          RegExp(r'<br\s*/?>', caseSensitive: false),
          '\n',
        )
        .replaceAll(
          RegExp(r'<(td|th)[^>]*>', caseSensitive: false),
          ' ',
        )
        .replaceAll(
          RegExp(r'</(td|th)>', caseSensitive: false),
          ' | ',
        )
        .replaceAll(
          RegExp(r'<li[^>]*>', caseSensitive: false),
          '\n* ',
        )
        .replaceAll(
          RegExp(r'</(p|div|h[1-6]|li|tr|section|article|header|footer|blockquote|pre)>',
              caseSensitive: false),
          '\n',
        )
        .replaceAll(
          RegExp(r'<hr\s*/?>', caseSensitive: false),
          '\n---\n',
        )
        .replaceAll(RegExp(r'<[^>]+>'), ' ');

    body = _decodeHtmlEntities(body);
    final lines = body
        .split('\n')
        .map((line) => line.replaceAll(RegExp(r'[ \t]+'), ' ').trim())
        .where((line) => line.isNotEmpty && line != '|')
        .toList();

    final buf = StringBuffer();
    if (title != null && title.isNotEmpty) {
      buf.writeln(title);
      buf.writeln('=' * math.min(title.length, 48));
      buf.writeln();
    }
    for (final line in lines) {
      buf.writeln(line.endsWith(' |') ? line.substring(0, line.length - 2).trim() : line);
    }

    final text = buf.toString().trim();
    if (text.isEmpty) {
      throw const FormatException('No printable text found inside this HTML page.');
    }
    return text;
  }

  /// Extracts structured paragraphs, headings, lists, and bordered tables from HTML.
  static List<DocumentBlock> extractHtmlBlocks(String html) {
    if (html.trim().isEmpty) {
      throw const FormatException('HTML document is empty.');
    }

    final blocks = <DocumentBlock>[];
    final titleMatch = RegExp(
      r'<title[^>]*>(.*?)</title>',
      caseSensitive: false,
      dotAll: true,
    ).firstMatch(html);
    if (titleMatch != null) {
      final candidate = _decodeHtmlEntities(titleMatch.group(1) ?? '').trim();
      if (candidate.isNotEmpty) {
        blocks.add(
          DocParagraphBlock(text: candidate, isHeading: true, headingLevel: 1),
        );
      }
    }

    var body = html;
    final bodyMatch = RegExp(
      r'<body[^>]*>(.*?)</body>',
      caseSensitive: false,
      dotAll: true,
    ).firstMatch(html);
    if (bodyMatch != null) {
      body = bodyMatch.group(1) ?? html;
    }

    body = body
        .replaceAll(RegExp(r'<!--.*?-->', dotAll: true), ' ')
        .replaceAll(
          RegExp(r'<(script|style|noscript|svg|template)[^>]*>.*?</\1>',
              caseSensitive: false, dotAll: true),
          ' ',
        );

    String cleanInlineHtml(String raw) {
      var s = raw
          .replaceAll(RegExp(r'<br\s*/?>', caseSensitive: false), '\n')
          .replaceAll(
            RegExp(r'</(p|div|li|h[1-6]|tr)>', caseSensitive: false),
            '\n',
          )
          .replaceAll(RegExp(r'<[^>]+>'), ' ');
      s = _decodeHtmlEntities(s);
      return s
          .split('\n')
          .map((l) => l.replaceAll(RegExp(r'[ \t]+'), ' ').trim())
          .where((l) => l.isNotEmpty)
          .join('\n');
    }

    void appendFragmentBlocks(String fragment) {
      final blockPattern = RegExp(
        r'<(h([1-6])|li|p|div|blockquote|pre)[^>]*>(.*?)</\1>',
        caseSensitive: false,
        dotAll: true,
      );
      var last = 0;
      for (final m in blockPattern.allMatches(fragment)) {
        if (m.start > last) {
          final between = cleanInlineHtml(fragment.substring(last, m.start));
          for (final line in between.split('\n')) {
            if (line.isNotEmpty) blocks.add(DocParagraphBlock(text: line));
          }
        }
        final tag = (m.group(1) ?? '').toLowerCase();
        final level = int.tryParse(m.group(2) ?? '');
        final inner = m.group(3) ?? '';
        if ((tag == 'div' || tag == 'blockquote') &&
            RegExp(r'<(h[1-6]|p|li|table)\b', caseSensitive: false)
                .hasMatch(inner)) {
          appendFragmentBlocks(inner);
        } else {
          final text = cleanInlineHtml(inner);
          if (text.isNotEmpty) {
            blocks.add(
              DocParagraphBlock(
                text: text,
                isHeading: level != null,
                headingLevel: level ?? 0,
                isListItem: tag == 'li',
              ),
            );
          }
        }
        last = m.end;
      }
      if (last < fragment.length) {
        final tail = cleanInlineHtml(fragment.substring(last));
        for (final line in tail.split('\n')) {
          if (line.isNotEmpty) blocks.add(DocParagraphBlock(text: line));
        }
      }
    }

    final tablePattern = RegExp(
      r'<table[^>]*>(.*?)</table>',
      caseSensitive: false,
      dotAll: true,
    );
    var cursor = 0;
    for (final tm in tablePattern.allMatches(body)) {
      if (tm.start > cursor) {
        appendFragmentBlocks(body.substring(cursor, tm.start));
      }
      final tableBody = tm.group(1) ?? '';
      final rows = <List<String>>[];
      final trPattern = RegExp(
        r'<tr[^>]*>(.*?)</tr>',
        caseSensitive: false,
        dotAll: true,
      );
      final cellPattern = RegExp(
        r'<(td|th)[^>]*>(.*?)</\1>',
        caseSensitive: false,
        dotAll: true,
      );
      for (final tr in trPattern.allMatches(tableBody)) {
        final cells = <String>[
          for (final cm in cellPattern.allMatches(tr.group(1) ?? ''))
            cleanInlineHtml(cm.group(2) ?? ''),
        ];
        if (cells.any((c) => c.isNotEmpty)) {
          rows.add(cells);
        }
      }
      if (rows.isNotEmpty) {
        blocks.add(DocTableBlock(rows: rows));
      }
      cursor = tm.end;
    }
    if (cursor < body.length) {
      appendFragmentBlocks(body.substring(cursor));
    }

    if (blocks.isEmpty) {
      throw const FormatException('No printable text found inside this HTML page.');
    }
    return blocks;
  }

  static String _decodeHtmlEntities(String input) {
    return input
        .replaceAll('&nbsp;', ' ')
        .replaceAll('&amp;', '&')
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>')
        .replaceAll('&quot;', '"')
        .replaceAll('&#39;', "'")
        .replaceAll('&apos;', "'")
        .replaceAllMapped(RegExp(r'&#(\d+);'), (m) {
          final code = int.tryParse(m.group(1)!);
          return code != null && code > 0 ? String.fromCharCode(code) : '';
        })
        .replaceAllMapped(RegExp(r'&#x([0-9a-fA-F]+);'), (m) {
          final code = int.tryParse(m.group(1)!, radix: 16);
          return code != null && code > 0 ? String.fromCharCode(code) : '';
        });
  }

  /// Extracts headers and readable body from a standard RFC 5322 `.eml` email file.
  static String extractEmlText(Uint8List bytes) {
    final raw = utf8.decode(bytes, allowMalformed: true).replaceAll('\r\n', '\n');
    final headerEnd = raw.indexOf('\n\n');
    final headerRaw = headerEnd >= 0 ? raw.substring(0, headerEnd) : '';
    final bodyRaw = headerEnd >= 0 ? raw.substring(headerEnd + 2) : raw;

    final headers = _parseEmailHeaders(headerRaw);
    final subject = headers['subject'] ?? '';
    final from = headers['from'] ?? '';
    final to = headers['to'] ?? '';
    final date = headers['date'] ?? '';

    final buf = StringBuffer();
    if (subject.isNotEmpty) buf.writeln('Subject: $subject');
    if (from.isNotEmpty) buf.writeln('From: $from');
    if (to.isNotEmpty) buf.writeln('To: $to');
    if (date.isNotEmpty) buf.writeln('Date: $date');
    if (buf.isNotEmpty) {
      buf.writeln('-' * 40);
      buf.writeln();
    }

    final bodyText = _extractMimeBody(headers, bodyRaw);
    buf.writeln(bodyText.trim());

    final out = buf.toString().trim();
    if (out.isEmpty) {
      throw const FormatException('No printable message text found in this email file.');
    }
    return out;
  }

  static Map<String, String> _parseEmailHeaders(String raw) {
    final unfolded = raw.replaceAll(RegExp(r'\n[ \t]+'), ' ');
    final map = <String, String>{};
    for (final line in unfolded.split('\n')) {
      final colon = line.indexOf(':');
      if (colon <= 0) continue;
      final key = line.substring(0, colon).trim().toLowerCase();
      final value = line.substring(colon + 1).trim();
      map[key] = value;
    }
    return map;
  }

  static String _extractMimeBody(Map<String, String> headers, String rawBody) {
    final contentType = (headers['content-type'] ?? 'text/plain').toLowerCase();
    final encoding = (headers['content-transfer-encoding'] ?? '').toLowerCase();

    final boundaryMatch = RegExp(
      r'boundary\s*=\s*"?([^";\s]+)"?',
      caseSensitive: false,
    ).firstMatch(headers['content-type'] ?? '');

    if (boundaryMatch != null) {
      final boundary = boundaryMatch.group(1)!;
      final parts = rawBody.split('--$boundary');
      String? plainText;
      String? htmlFallback;
      for (final part in parts) {
        final trimmed = part.trimLeft();
        if (trimmed.isEmpty || trimmed.startsWith('--')) continue;
        final sep = trimmed.indexOf('\n\n');
        if (sep < 0) continue;
        final pHeaders = _parseEmailHeaders(trimmed.substring(0, sep));
        final pBody = trimmed.substring(sep + 2);
        final pType = (pHeaders['content-type'] ?? 'text/plain').toLowerCase();
        if (pType.contains('multipart/')) {
          final nested = _extractMimeBody(pHeaders, pBody);
          if (nested.trim().isNotEmpty) return nested;
        } else if (pType.contains('text/plain') && plainText == null) {
          plainText = _decodeTransferEncoding(
            pBody,
            pHeaders['content-transfer-encoding'] ?? '',
          );
        } else if (pType.contains('text/html') && htmlFallback == null) {
          final decodedHtml = _decodeTransferEncoding(
            pBody,
            pHeaders['content-transfer-encoding'] ?? '',
          );
          try {
            htmlFallback = extractHtmlText(decodedHtml);
          } catch (_) {}
        }
      }
      if (plainText != null && plainText.trim().isNotEmpty) return plainText;
      if (htmlFallback != null && htmlFallback.trim().isNotEmpty) return htmlFallback;
    }

    final decoded = _decodeTransferEncoding(rawBody, encoding);
    if (contentType.contains('text/html')) {
      try {
        return extractHtmlText(decoded);
      } catch (_) {}
    }
    return decoded;
  }

  static String _decodeTransferEncoding(String raw, String encoding) {
    final enc = encoding.trim().toLowerCase();
    if (enc == 'base64') {
      try {
        final compact = raw.replaceAll(RegExp(r'\s+'), '');
        return utf8.decode(base64Decode(compact), allowMalformed: true);
      } catch (_) {
        return raw;
      }
    }
    if (enc == 'quoted-printable') {
      final joined = raw.replaceAll(RegExp(r'=\n'), '');
      final out = <int>[];
      var i = 0;
      while (i < joined.length) {
        if (joined[i] == '=' && i + 2 < joined.length) {
          final hex = joined.substring(i + 1, i + 3);
          final byteVal = int.tryParse(hex, radix: 16);
          if (byteVal != null) {
            out.add(byteVal);
            i += 3;
            continue;
          }
        }
        out.addAll(utf8.encode(joined[i]));
        i++;
      }
      return utf8.decode(out, allowMalformed: true);
    }
    return raw;
  }

  /// Fetches a public HTTP/HTTPS webpage shared from Chrome and extracts readable text.
  static Future<SelectedDocument> fetchWebPageAsDocument(
    String rawUrl, {
    String? title,
    Duration timeout = const Duration(seconds: 8),
  }) async {
    final uri = Uri.tryParse(rawUrl.trim());
    if (uri == null ||
        !uri.hasScheme ||
        (uri.scheme != 'http' && uri.scheme != 'https')) {
      throw const FormatException('Only http:// and https:// web pages are supported.');
    }

    final client = HttpClient()..connectionTimeout = timeout;
    try {
      final req = await client.getUrl(uri).timeout(timeout);
      req.followRedirects = true;
      req.maxRedirects = 4;
      req.headers.set(
        HttpHeaders.acceptHeader,
        'text/html,application/xhtml+xml,text/plain;q=0.9,*/*;q=0.5',
      );
      final resp = await req.close().timeout(timeout);
      if (resp.statusCode >= 400) {
        throw FormatException(
          'Page returned HTTP ${resp.statusCode}. Use Chrome Menu → Share → Print for protected pages.',
        );
      }
      final builder = BytesBuilder(copy: false);
      await for (final chunk in resp.timeout(timeout)) {
        if (builder.length + chunk.length > 2 * 1024 * 1024) {
          throw const FormatException('Web page exceeds 2 MB limit.');
        }
        builder.add(chunk);
      }
      final rawHtml = utf8.decode(builder.takeBytes(), allowMalformed: true);
      final contentType = resp.headers.contentType?.mimeType.toLowerCase() ?? '';
      final readable = contentType.contains('text/plain')
          ? rawHtml.trim()
          : extractHtmlText(rawHtml);

      final headerPrefix = StringBuffer();
      if (title != null && title.trim().isNotEmpty && !readable.startsWith(title.trim())) {
        headerPrefix.writeln(title.trim());
      }
      headerPrefix.writeln(uri.toString());
      headerPrefix.writeln('-' * 40);
      headerPrefix.writeln();
      headerPrefix.writeln(readable);

      final safeTitle = (title != null && title.trim().isNotEmpty)
          ? title.trim().replaceAll(RegExp(r'[\\/:*?"<>|]'), '_')
          : (uri.host.isNotEmpty ? uri.host : 'Web_Page');
      final fileName = safeTitle.toLowerCase().endsWith('.txt')
          ? safeTitle
          : '$safeTitle.txt';
      return SelectedDocument(
        name: fileName,
        bytes: Uint8List.fromList(utf8.encode(headerPrefix.toString())),
      );
    } on TimeoutException {
      throw const FormatException(
        'Timed out fetching web page. Use Chrome Menu → Share → Print for instant PDF printing.',
      );
    } finally {
      client.close(force: true);
    }
  }

  Future<PreparedPdfResult> _prepareDocFile(
    Uint8List bytes, {
    PrintJobOptions options = const PrintJobOptions(),
    bool forPreview = false,
  }) async {
    if (bytes.isEmpty) {
      throw const FormatException('This .doc document is empty.');
    }
    // Many web/ERP `.doc` downloads are actually PDF, ZIP (.docx), RTF, or HTML.
    if (bytes.length >= 5 &&
        ascii.decode(bytes.sublist(0, 5), allowInvalid: true) == '%PDF-') {
      return _prepareExistingPdf(
        bytes,
        options: options,
        forPreview: forPreview,
      );
    }
    if (_looksLikeZipBytes(bytes)) {
      return _docxToPdfResult(bytes, options: options);
    }
    return _blocksToPdfResult(extractDocBlocks(bytes), options: options);
  }

  static bool _looksLikeZipBytes(Uint8List bytes) =>
      bytes.length >= 4 &&
      bytes[0] == 0x50 &&
      bytes[1] == 0x4B &&
      bytes[2] == 0x03 &&
      bytes[3] == 0x04;

  static bool _looksLikeOle2Bytes(Uint8List bytes) =>
      bytes.length >= 8 &&
      bytes[0] == 0xD0 &&
      bytes[1] == 0xCF &&
      bytes[2] == 0x11 &&
      bytes[3] == 0xE0 &&
      bytes[4] == 0xA1 &&
      bytes[5] == 0xB1 &&
      bytes[6] == 0x1A &&
      bytes[7] == 0xE1;

  /// Extracts readable text from an RTF (`{\rtf1...}`) document.
  static String extractRtfText(String rtf) {
    if (rtf.trim().isEmpty) {
      throw const FormatException('RTF document is empty.');
    }
    const skipDestinations = {
      'fonttbl',
      'colortbl',
      'stylesheet',
      'info',
      'pict',
      'object',
      'datafield',
      'themedata',
      'colorschememapping',
      'datastore',
      'latentstyles',
      'xmlnstbl',
      'rsidtbl',
      'listtable',
      'listoverridetable',
      'revtbl',
      'generator',
    };

    final out = StringBuffer();
    final skipStack = <bool>[];
    var skipping = false;
    var i = 0;

    while (i < rtf.length) {
      final ch = rtf[i];
      if (ch == '{') {
        skipStack.add(skipping);
        i++;
        continue;
      }
      if (ch == '}') {
        skipping = skipStack.isNotEmpty ? skipStack.removeLast() : false;
        i++;
        continue;
      }
      if (ch == '\r' || ch == '\n') {
        i++;
        continue;
      }
      if (ch == r'\') {
        i++;
        if (i >= rtf.length) break;
        final next = rtf[i];
        if (next == '*') {
          // Ignorable destination group `{\*\...}`
          skipping = true;
          i++;
          continue;
        }
        if (next == r'\' || next == '{' || next == '}') {
          if (!skipping) out.write(next);
          i++;
          continue;
        }
        if (next == '~') {
          if (!skipping) out.write(' ');
          i++;
          continue;
        }
        if (next == '_' || next == '-') {
          if (!skipping) out.write('-');
          i++;
          continue;
        }
        if (next == '\n' || next == '\r') {
          if (!skipping) out.writeln();
          i++;
          continue;
        }
        if (next == "'") {
          if (i + 2 < rtf.length) {
            final hex = rtf.substring(i + 1, i + 3);
            final code = int.tryParse(hex, radix: 16);
            if (!skipping && code != null) {
              out.write(_decodeWindows1252Byte(code));
            }
            i += 3;
          } else {
            i++;
          }
          continue;
        }

        // Control word `[a-zA-Z]+` followed by optional signed integer parameter
        final wordStart = i;
        while (i < rtf.length &&
            ((rtf.codeUnitAt(i) >= 65 && rtf.codeUnitAt(i) <= 90) ||
                (rtf.codeUnitAt(i) >= 97 && rtf.codeUnitAt(i) <= 122))) {
          i++;
        }
        final word = rtf.substring(wordStart, i);
        if (word.isEmpty) {
          i++;
          continue;
        }

        var paramStr = '';
        if (i < rtf.length &&
            (rtf[i] == '-' ||
                (rtf.codeUnitAt(i) >= 48 && rtf.codeUnitAt(i) <= 57))) {
          final pStart = i;
          if (rtf[i] == '-') i++;
          while (i < rtf.length &&
              rtf.codeUnitAt(i) >= 48 &&
              rtf.codeUnitAt(i) <= 57) {
            i++;
          }
          paramStr = rtf.substring(pStart, i);
        }
        // Optional single space delimiter after control word
        if (i < rtf.length && rtf[i] == ' ') {
          i++;
        }

        if (skipDestinations.contains(word)) {
          skipping = true;
          continue;
        }
        if (skipping) continue;

        switch (word) {
          case 'par':
          case 'line':
            out.writeln();
            break;
          case 'row':
            out.writeln();
            break;
          case 'cell':
            out.write('  |  ');
            break;
          case 'tab':
            out.write('    ');
            break;
          case 'emdash':
            out.write('--');
            break;
          case 'endash':
            out.write('-');
            break;
          case 'bullet':
            out.write('* ');
            break;
          case 'lquote':
          case 'rquote':
            out.write("'");
            break;
          case 'ldblquote':
          case 'rdblquote':
            out.write('"');
            break;
          case 'u':
            var codePoint = int.tryParse(paramStr);
            if (codePoint != null) {
              if (codePoint < 0) codePoint += 65536;
              if (codePoint > 0) out.writeCharCode(codePoint);
              // Skip ANSI fallback char (usually `?` or `\'hh`)
              if (i < rtf.length && rtf[i] != '{' && rtf[i] != '}') {
                if (rtf[i] == r'\' && i + 3 < rtf.length && rtf[i + 1] == "'") {
                  i += 4;
                } else {
                  i++;
                }
              }
            }
            break;
        }
        continue;
      }

      if (!skipping) out.write(ch);
      i++;
    }

    final text = out
        .toString()
        .replaceAll(RegExp(r'\n{3,}'), '\n\n')
        .trim();
    if (text.isEmpty) {
      throw const FormatException('No printable text found inside this RTF file.');
    }
    return text;
  }

  /// Extracts structured paragraphs and bordered tables from an RTF document.
  static List<DocumentBlock> extractRtfBlocks(String rtf) {
    if (rtf.trim().isEmpty) {
      throw const FormatException('RTF document is empty.');
    }
    const skipDestinations = {
      'fonttbl',
      'colortbl',
      'stylesheet',
      'info',
      'pict',
      'object',
      'datafield',
      'themedata',
      'colorschememapping',
      'datastore',
      'latentstyles',
      'xmlnstbl',
      'rsidtbl',
      'listtable',
      'listoverridetable',
      'revtbl',
      'generator',
    };

    final blocks = <DocumentBlock>[];
    final buf = StringBuffer();
    final skipStack = <bool>[];
    final boldStack = <bool>[];
    final fsStack = <int>[];
    var skipping = false;
    var bold = false;
    var fs = 22;
    var paraHasBold = false;
    var paraMaxFs = 22;

    var inTable = false;
    var curRow = <String>[];
    var pendingTableRows = <List<String>>[];

    void flushPendingTable() {
      if (pendingTableRows.isEmpty) return;
      blocks.add(DocTableBlock(rows: List<List<String>>.from(pendingTableRows)));
      pendingTableRows.clear();
    }

    void flushParagraph() {
      final text = buf.toString().trim();
      buf.clear();
      if (text.isNotEmpty) {
        flushPendingTable();
        final isHeading = paraMaxFs >= 28;
        final headingLevel = paraMaxFs >= 36 ? 1 : (isHeading ? 2 : 0);
        blocks.add(
          DocParagraphBlock(
            text: text,
            isHeading: isHeading,
            headingLevel: headingLevel,
            isBold: paraHasBold,
          ),
        );
      }
      paraHasBold = bold;
      paraMaxFs = fs;
    }

    void recordFormatting() {
      if (bold) paraHasBold = true;
      if (fs > paraMaxFs) paraMaxFs = fs;
    }

    var i = 0;
    while (i < rtf.length) {
      final ch = rtf[i];
      if (ch == '{') {
        skipStack.add(skipping);
        boldStack.add(bold);
        fsStack.add(fs);
        i++;
        continue;
      }
      if (ch == '}') {
        skipping = skipStack.isNotEmpty ? skipStack.removeLast() : false;
        bold = boldStack.isNotEmpty ? boldStack.removeLast() : false;
        fs = fsStack.isNotEmpty ? fsStack.removeLast() : 22;
        i++;
        continue;
      }
      if (ch == '\r' || ch == '\n') {
        i++;
        continue;
      }
      if (ch == r'\') {
        i++;
        if (i >= rtf.length) break;
        final next = rtf[i];
        if (next == '*') {
          skipping = true;
          i++;
          continue;
        }
        if (next == r'\' || next == '{' || next == '}') {
          if (!skipping) {
            recordFormatting();
            buf.write(next);
          }
          i++;
          continue;
        }
        if (next == '~') {
          if (!skipping) buf.write(' ');
          i++;
          continue;
        }
        if (next == '_' || next == '-') {
          if (!skipping) buf.write('-');
          i++;
          continue;
        }
        if (next == '\n' || next == '\r') {
          if (!skipping) {
            if (inTable) {
              buf.write('\n');
            } else {
              flushParagraph();
            }
          }
          i++;
          continue;
        }
        if (next == "'") {
          if (i + 2 < rtf.length) {
            final hex = rtf.substring(i + 1, i + 3);
            final code = int.tryParse(hex, radix: 16);
            if (!skipping && code != null) {
              recordFormatting();
              buf.write(_decodeWindows1252Byte(code));
            }
            i += 3;
          } else {
            i++;
          }
          continue;
        }

        final wordStart = i;
        while (i < rtf.length &&
            ((rtf.codeUnitAt(i) >= 65 && rtf.codeUnitAt(i) <= 90) ||
                (rtf.codeUnitAt(i) >= 97 && rtf.codeUnitAt(i) <= 122))) {
          i++;
        }
        final word = rtf.substring(wordStart, i);
        if (word.isEmpty) {
          i++;
          continue;
        }

        var paramStr = '';
        if (i < rtf.length &&
            (rtf[i] == '-' ||
                (rtf.codeUnitAt(i) >= 48 && rtf.codeUnitAt(i) <= 57))) {
          final pStart = i;
          if (rtf[i] == '-') i++;
          while (i < rtf.length &&
              rtf.codeUnitAt(i) >= 48 &&
              rtf.codeUnitAt(i) <= 57) {
            i++;
          }
          paramStr = rtf.substring(pStart, i);
        }
        if (i < rtf.length && rtf[i] == ' ') i++;

        if (skipDestinations.contains(word)) {
          skipping = true;
          continue;
        }
        if (skipping) continue;

        switch (word) {
          case 'trowd':
            if (!inTable && buf.toString().trim().isNotEmpty) {
              flushParagraph();
            }
            inTable = true;
          case 'intbl':
            if (!inTable &&
                pendingTableRows.isEmpty &&
                buf.toString().trim().isNotEmpty) {
              flushParagraph();
            }
            inTable = true;
          case 'pard':
            inTable = false;
            bold = false;
            fs = 22;
          case 'b':
            bold = paramStr != '0';
          case 'fs':
            fs = int.tryParse(paramStr) ?? fs;
          case 'par':
            if (inTable) {
              buf.writeln();
            } else {
              flushParagraph();
            }
          case 'line':
            buf.writeln();
          case 'cell':
            inTable = true;
            curRow.add(buf.toString().trim());
            buf.clear();
          case 'row':
            final rem = buf.toString().trim();
            if (rem.isNotEmpty) {
              curRow.add(rem);
              buf.clear();
            }
            if (curRow.any((c) => c.isNotEmpty)) {
              pendingTableRows.add(List<String>.from(curRow));
            }
            curRow.clear();
            inTable = false;
          case 'tab':
            buf.write('    ');
          case 'emdash':
            buf.write('--');
          case 'endash':
            buf.write('-');
          case 'bullet':
            buf.write('\u2022 ');
          case 'lquote':
          case 'rquote':
            buf.write("'");
          case 'ldblquote':
          case 'rdblquote':
            buf.write('"');
          case 'u':
            var codePoint = int.tryParse(paramStr);
            if (codePoint != null) {
              if (codePoint < 0) codePoint += 65536;
              if (codePoint > 0) {
                recordFormatting();
                buf.writeCharCode(codePoint);
              }
              if (i < rtf.length && rtf[i] != '{' && rtf[i] != '}') {
                if (rtf[i] == r'\' && i + 3 < rtf.length && rtf[i + 1] == "'") {
                  i += 4;
                } else {
                  i++;
                }
              }
            }
        }
        continue;
      }

      if (!skipping) {
        recordFormatting();
        buf.write(ch);
      }
      i++;
    }

    if (curRow.isNotEmpty || (inTable && buf.toString().trim().isNotEmpty)) {
      if (buf.toString().trim().isNotEmpty) curRow.add(buf.toString().trim());
      buf.clear();
      if (curRow.any((c) => c.isNotEmpty)) {
        pendingTableRows.add(List<String>.from(curRow));
      }
    }
    flushParagraph();
    flushPendingTable();

    if (blocks.isEmpty) {
      throw const FormatException('No printable text found inside this RTF file.');
    }
    return blocks;
  }

  /// Extracts readable text from a `.doc` file (handles ZIP/DOCX, RTF, HTML,
  /// plain text disguised as `.doc`, as well as true OLE2 Word 97–2003 binaries).
  static String extractDocText(Uint8List bytes) {
    if (bytes.isEmpty) {
      throw const FormatException('Word (.doc) document is empty.');
    }
    if (_looksLikeZipBytes(bytes)) {
      return extractDocxText(bytes);
    }

    // Check text-based formats disguised with `.doc` extension
    final probeLen = math.min(bytes.length, 512);
    final probe = utf8.decode(bytes.sublist(0, probeLen), allowMalformed: true).trimLeft();
    final lowerProbe = probe.toLowerCase();
    if (lowerProbe.startsWith(r'{\rtf')) {
      return extractRtfText(utf8.decode(bytes, allowMalformed: true));
    }
    if (lowerProbe.startsWith('<html') ||
        lowerProbe.startsWith('<!doctype') ||
        lowerProbe.startsWith('<body') ||
        lowerProbe.contains('<html')) {
      return extractHtmlText(utf8.decode(bytes, allowMalformed: true));
    }
    if (lowerProbe.startsWith('<?xml') ||
        lowerProbe.contains('<w:worddocument') ||
        lowerProbe.contains('<worddocument')) {
      try {
        final xml = XmlDocument.parse(utf8.decode(bytes, allowMalformed: true));
        final buf = StringBuffer();
        for (final p in xml.descendants
            .whereType<XmlElement>()
            .where((e) => e.name.local == 'p')) {
          final line = _extractParagraphRuns(p);
          if (line.isNotEmpty) buf.writeln(line);
        }
        final xmlText = buf.toString().trim();
        if (xmlText.isNotEmpty) return xmlText;
      } catch (_) {}
    }

    if (!_looksLikeOle2Bytes(bytes)) {
      // Plain UTF-8 text saved with `.doc` extension
      final hasNullBytes = bytes.take(probeLen).any((b) => b == 0);
      if (!hasNullBytes) {
        final plain = utf8.decode(bytes, allowMalformed: true).trim();
        if (plain.isNotEmpty) return plain;
      }
      throw const FormatException(
        'Cannot read this .doc file. Export or save it as .docx or PDF before printing.',
      );
    }

    final streams = _parseOle2Streams(bytes);
    if (streams.containsKey('encryptioninfo') ||
        streams.containsKey('encryptedpackage')) {
      throw const FormatException(
        'This .doc file is password-protected. Save an unprotected copy as .docx or PDF first.',
      );
    }

    final wordDoc = streams['worddocument'];
    if (wordDoc == null || wordDoc.length < 0x44) {
      throw const FormatException(
        'Not a valid Word 97–2003 (.doc) document (missing WordDocument stream).',
      );
    }

    final fib = ByteData.view(
      wordDoc.buffer,
      wordDoc.offsetInBytes,
      wordDoc.lengthInBytes,
    );
    final flags = fib.getUint16(0x0A, Endian.little);
    if ((flags & 0x0100) != 0) {
      throw const FormatException(
        'This .doc file is password-protected. Save an unprotected copy as .docx or PDF first.',
      );
    }

    final tableKey = (flags & 0x0200) != 0 ? '1table' : '0table';
    final tableStream = streams[tableKey];
    final ccpText = wordDoc.length >= 0x50 ? fib.getUint32(0x4C, Endian.little) : 0;

    if (tableStream != null && wordDoc.length >= 0x01AA) {
      final fcClx = fib.getUint32(0x01A2, Endian.little);
      final lcbClx = fib.getUint32(0x01A6, Endian.little);
      if (lcbClx > 0 && fcClx + lcbClx <= tableStream.length) {
        final pieceText = _extractWordPieceTableText(
          wordDoc: wordDoc,
          tableStream: tableStream,
          fcClx: fcClx,
          lcbClx: lcbClx,
          ccpText: ccpText,
        );
        if (pieceText.isNotEmpty) return pieceText;
      }
    }

    // Fallback for older Word 6/95 FIB or non-standard piece tables
    final fcMin = fib.getUint32(0x18, Endian.little);
    final fcMac = fib.getUint32(0x1C, Endian.little);
    if (fcMac > fcMin && fcMac <= wordDoc.length) {
      final slice = wordDoc.sublist(fcMin, fcMac);
      final fallback = _cleanExtractedDocString(_decodeCp1252Bytes(slice));
      if (fallback.isNotEmpty) return fallback;
    }

    throw const FormatException(
      'No readable text found inside this .doc file. Export as .docx or PDF before printing.',
    );
  }

  /// Extracts structured paragraphs and bordered tables from a `.doc` file
  /// (ZIP/DOCX, RTF, HTML, WordprocessingML XML, plain text, or OLE2 Word 97-2003).
  static List<DocumentBlock> extractDocBlocks(Uint8List bytes) {
    if (bytes.isEmpty) {
      throw const FormatException('Word (.doc) document is empty.');
    }
    if (_looksLikeZipBytes(bytes)) {
      return extractDocxBlocks(bytes);
    }

    final probeLen = math.min(bytes.length, 512);
    final probe = utf8.decode(bytes.sublist(0, probeLen), allowMalformed: true).trimLeft();
    final lowerProbe = probe.toLowerCase();
    if (lowerProbe.startsWith(r'{\rtf')) {
      return extractRtfBlocks(utf8.decode(bytes, allowMalformed: true));
    }
    if (lowerProbe.startsWith('<html') ||
        lowerProbe.startsWith('<!doctype') ||
        lowerProbe.startsWith('<body') ||
        lowerProbe.contains('<html')) {
      return extractHtmlBlocks(utf8.decode(bytes, allowMalformed: true));
    }
    if (lowerProbe.startsWith('<?xml') ||
        lowerProbe.contains('<w:worddocument') ||
        lowerProbe.contains('<worddocument')) {
      try {
        final xml = XmlDocument.parse(utf8.decode(bytes, allowMalformed: true));
        final blocks = <DocumentBlock>[];
        for (final node in xml.descendants.whereType<XmlElement>()) {
          if (node.name.local == 'p' &&
              node.parentElement?.name.local != 'tc') {
            final line = _extractParagraphRuns(node);
            if (line.isNotEmpty) blocks.add(DocParagraphBlock(text: line));
          } else if (node.name.local == 'tbl') {
            final rows = <List<String>>[];
            for (final row in node.childElements.where((e) => e.name.local == 'tr')) {
              final cells = <String>[];
              for (final cell in row.childElements.where((e) => e.name.local == 'tc')) {
                final cellLines = cell.childElements
                    .where((e) => e.name.local == 'p')
                    .map(_extractParagraphRuns)
                    .where((s) => s.isNotEmpty)
                    .toList();
                cells.add(cellLines.join('\n'));
              }
              if (cells.any((c) => c.isNotEmpty)) rows.add(cells);
            }
            if (rows.isNotEmpty) blocks.add(DocTableBlock(rows: rows));
          }
        }
        if (blocks.isNotEmpty) return blocks;
      } catch (_) {}
    }

    if (!_looksLikeOle2Bytes(bytes)) {
      final hasNullBytes = bytes.take(probeLen).any((b) => b == 0);
      if (!hasNullBytes) {
        final plain = utf8.decode(bytes, allowMalformed: true).trim();
        if (plain.isNotEmpty) {
          return [
            for (final p in plain.split(RegExp(r'\r?\n\s*\r?\n')))
              if (p.trim().isNotEmpty) DocParagraphBlock(text: p.trim()),
          ];
        }
      }
      throw const FormatException(
        'Cannot read this .doc file. Export or save it as .docx or PDF before printing.',
      );
    }

    final streams = _parseOle2Streams(bytes);
    if (streams.containsKey('encryptioninfo') ||
        streams.containsKey('encryptedpackage')) {
      throw const FormatException(
        'This .doc file is password-protected. Save an unprotected copy as .docx or PDF first.',
      );
    }
    final wordDoc = streams['worddocument'];
    if (wordDoc == null || wordDoc.length < 0x44) {
      throw const FormatException(
        'Not a valid Word 97–2003 (.doc) document (missing WordDocument stream).',
      );
    }

    final fib = ByteData.view(
      wordDoc.buffer,
      wordDoc.offsetInBytes,
      wordDoc.lengthInBytes,
    );
    final flags = fib.getUint16(0x0A, Endian.little);
    if ((flags & 0x0100) != 0) {
      throw const FormatException(
        'This .doc file is password-protected. Save an unprotected copy as .docx or PDF first.',
      );
    }

    final tableKey = (flags & 0x0200) != 0 ? '1table' : '0table';
    final tableStream = streams[tableKey];
    final ccpText = wordDoc.length >= 0x50 ? fib.getUint32(0x4C, Endian.little) : 0;

    if (tableStream != null && wordDoc.length >= 0x01AA) {
      final fcClx = fib.getUint32(0x01A2, Endian.little);
      final lcbClx = fib.getUint32(0x01A6, Endian.little);
      if (lcbClx > 0 && fcClx + lcbClx <= tableStream.length) {
        final rawPiece = _extractWordPieceTableRaw(
          wordDoc: wordDoc,
          tableStream: tableStream,
          fcClx: fcClx,
          lcbClx: lcbClx,
          ccpText: ccpText,
        );
        final blocks = _rawDocStringToBlocks(rawPiece);
        if (blocks.isNotEmpty) return blocks;
      }
    }

    final fcMin = fib.getUint32(0x18, Endian.little);
    final fcMac = fib.getUint32(0x1C, Endian.little);
    if (fcMac > fcMin && fcMac <= wordDoc.length) {
      final slice = wordDoc.sublist(fcMin, fcMac);
      final blocks = _rawDocStringToBlocks(_decodeCp1252Bytes(slice));
      if (blocks.isNotEmpty) return blocks;
    }

    throw const FormatException(
      'No readable text found inside this .doc file. Export as .docx or PDF before printing.',
    );
  }

  static Map<String, Uint8List> _parseOle2Streams(Uint8List bytes) {
    if (bytes.length < 512) return const {};
    final hdr = ByteData.view(bytes.buffer, bytes.offsetInBytes, bytes.lengthInBytes);
    final sectorShift = hdr.getUint16(30, Endian.little);
    final sectorSize = (sectorShift == 12) ? 4096 : 512;
    final totalSectors = (bytes.length - 512) ~/ sectorSize;
    if (totalSectors <= 0) return const {};

    final firstDirSector = hdr.getUint32(48, Endian.little);
    final miniCutoff = hdr.getUint32(56, Endian.little);
    final firstMiniFatSector = hdr.getUint32(60, Endian.little);
    final firstDifatSector = hdr.getUint32(68, Endian.little);
    final totalDifatSectors = hdr.getUint32(72, Endian.little);

    // 1. Collect FAT sector indices (109 inline + DIFAT chain)
    final fatSectorIds = <int>[];
    for (var i = 0; i < 109; i++) {
      final sec = hdr.getUint32(76 + i * 4, Endian.little);
      if (sec < totalSectors) {
        fatSectorIds.add(sec);
      } else if (sec == 0xFFFFFFFF) {
        break;
      }
    }

    var difatSec = firstDifatSector;
    final visitedDifat = <int>{};
    for (var d = 0;
        d < totalDifatSectors &&
            difatSec < totalSectors &&
            visitedDifat.add(difatSec);
        d++) {
      final off = 512 + difatSec * sectorSize;
      if (off + sectorSize > bytes.length) break;
      final intsPerSec = (sectorSize ~/ 4) - 1;
      for (var i = 0; i < intsPerSec; i++) {
        final sec = hdr.getUint32(off + i * 4, Endian.little);
        if (sec < totalSectors) fatSectorIds.add(sec);
      }
      difatSec = hdr.getUint32(off + intsPerSec * 4, Endian.little);
    }

    // 2. Build flat FAT table
    final fat = <int>[];
    final intsPerFatSec = sectorSize ~/ 4;
    for (final sec in fatSectorIds) {
      final off = 512 + sec * sectorSize;
      if (off + sectorSize > bytes.length) continue;
      for (var i = 0; i < intsPerFatSec; i++) {
        fat.add(hdr.getUint32(off + i * 4, Endian.little));
      }
    }

    Uint8List readChain(int startSector, {int? maxBytes}) {
      if (startSector >= totalSectors || startSector >= fat.length) {
        return Uint8List(0);
      }
      final builder = BytesBuilder(copy: false);
      final visited = <int>{};
      var sec = startSector;
      while (sec < totalSectors && sec < fat.length && visited.add(sec)) {
        final off = 512 + sec * sectorSize;
        if (off + sectorSize > bytes.length) break;
        builder.add(Uint8List.sublistView(bytes, off, off + sectorSize));
        if (maxBytes != null && builder.length >= maxBytes) break;
        final next = fat[sec];
        if (next >= 0xFFFFFFFC) break;
        sec = next;
      }
      final all = builder.takeBytes();
      if (maxBytes != null && all.length > maxBytes) {
        return Uint8List.sublistView(all, 0, maxBytes);
      }
      return all;
    }

    // 3. Parse directory entries (128 bytes each)
    final dirBytes = readChain(firstDirSector);
    if (dirBytes.length < 128) return const {};
    final dirHdr = ByteData.view(
      dirBytes.buffer,
      dirBytes.offsetInBytes,
      dirBytes.lengthInBytes,
    );

    final entries = <({String name, int type, int startSec, int size})>[];
    for (var off = 0; off + 128 <= dirBytes.length; off += 128) {
      final type = dirBytes[off + 66];
      if (type != 2 && type != 5) continue;
      final nameByteLen = dirHdr.getUint16(off + 64, Endian.little);
      final charLen = math.max(0, math.min(62, nameByteLen - 2)) ~/ 2;
      final codes = [
        for (var c = 0; c < charLen; c++)
          dirHdr.getUint16(off + c * 2, Endian.little),
      ];
      final name = String.fromCharCodes(codes).toLowerCase();
      final startSec = dirHdr.getUint32(off + 116, Endian.little);
      final size = dirHdr.getUint32(off + 120, Endian.little);
      entries.add((name: name, type: type, startSec: startSec, size: size));
    }

    // 4. Optional MiniFAT / MiniStream for streams smaller than miniCutoff
    final root = entries.where((e) => e.type == 5).firstOrNull;
    final miniStream = root != null
        ? readChain(root.startSec, maxBytes: root.size)
        : Uint8List(0);
    final miniFatBytes = firstMiniFatSector < totalSectors
        ? readChain(firstMiniFatSector)
        : Uint8List(0);
    final miniFat = <int>[];
    if (miniFatBytes.length >= 4) {
      final mf = ByteData.view(
        miniFatBytes.buffer,
        miniFatBytes.offsetInBytes,
        miniFatBytes.lengthInBytes,
      );
      for (var i = 0; i + 4 <= miniFatBytes.length; i += 4) {
        miniFat.add(mf.getUint32(i, Endian.little));
      }
    }

    Uint8List readMiniChain(int startMiniSec, int maxBytes) {
      const miniSecSize = 64;
      final builder = BytesBuilder(copy: false);
      final visited = <int>{};
      var sec = startMiniSec;
      while (sec < miniFat.length && visited.add(sec)) {
        final off = sec * miniSecSize;
        if (off + miniSecSize > miniStream.length) break;
        builder.add(
          Uint8List.sublistView(miniStream, off, off + miniSecSize),
        );
        if (builder.length >= maxBytes) break;
        final next = miniFat[sec];
        if (next >= 0xFFFFFFFC) break;
        sec = next;
      }
      final all = builder.takeBytes();
      return all.length > maxBytes
          ? Uint8List.sublistView(all, 0, maxBytes)
          : all;
    }

    final result = <String, Uint8List>{};
    for (final entry in entries) {
      if (entry.type != 2 || entry.size == 0 || entry.name.isEmpty) continue;
      final safeSize = math.min(entry.size, bytes.length);
      final data = (entry.size < miniCutoff && miniStream.isNotEmpty)
          ? readMiniChain(entry.startSec, safeSize)
          : readChain(entry.startSec, maxBytes: safeSize);
      if (data.isNotEmpty) {
        result[entry.name] = data;
      }
    }
    return result;
  }

  static String _extractWordPieceTableText({
    required Uint8List wordDoc,
    required Uint8List tableStream,
    required int fcClx,
    required int lcbClx,
    required int ccpText,
  }) =>
      _cleanExtractedDocString(
        _extractWordPieceTableRaw(
          wordDoc: wordDoc,
          tableStream: tableStream,
          fcClx: fcClx,
          lcbClx: lcbClx,
          ccpText: ccpText,
        ),
      );

  static String _extractWordPieceTableRaw({
    required Uint8List wordDoc,
    required Uint8List tableStream,
    required int fcClx,
    required int lcbClx,
    required int ccpText,
  }) {
    final tbl = ByteData.view(
      tableStream.buffer,
      tableStream.offsetInBytes,
      tableStream.lengthInBytes,
    );
    var pos = fcClx;
    final end = math.min(tableStream.length, fcClx + lcbClx);

    // Skip optional `Prc` (clxt == 0x01) records before `Pcdt` (clxt == 0x02)
    while (pos < end && tableStream[pos] == 0x01) {
      if (pos + 3 > end) return '';
      final cbGrpprl = tbl.getInt16(pos + 1, Endian.little);
      if (cbGrpprl < 0) return '';
      pos += 3 + cbGrpprl;
    }

    if (pos + 5 > end || tableStream[pos] != 0x02) return '';
    final lcb = tbl.getUint32(pos + 1, Endian.little);
    pos += 5;
    if (lcb < 16 || pos + lcb > end) return '';

    final n = (lcb - 4) ~/ 12;
    if (n <= 0 || pos + (n + 1) * 4 + n * 8 > end) return '';

    final cps = [
      for (var i = 0; i <= n; i++) tbl.getInt32(pos + i * 4, Endian.little),
    ];
    final pcdBase = pos + (n + 1) * 4;
    final sb = StringBuffer();
    var remainingChars = ccpText > 0 ? ccpText : 0x7FFFFFFF;

    for (var i = 0; i < n && remainingChars > 0; i++) {
      final cpStart = cps[i];
      final cpEnd = cps[i + 1];
      final pieceChars = math.min(cpEnd - cpStart, remainingChars);
      if (pieceChars <= 0) continue;

      final fcRaw = tbl.getUint32(pcdBase + i * 8 + 2, Endian.little);
      final isCompressed = (fcRaw & 0x40000000) != 0;
      final fcMasked = fcRaw & 0x3FFFFFFF;

      if (isCompressed) {
        final offset = fcMasked ~/ 2;
        if (offset < 0 || offset >= wordDoc.length) continue;
        final avail = math.min(pieceChars, wordDoc.length - offset);
        sb.write(
          _decodeCp1252Bytes(Uint8List.sublistView(wordDoc, offset, offset + avail)),
        );
      } else {
        final offset = fcMasked;
        if (offset < 0 || offset + 2 > wordDoc.length) continue;
        final availChars = math.min(pieceChars, (wordDoc.length - offset) ~/ 2);
        final docData = ByteData.view(
          wordDoc.buffer,
          wordDoc.offsetInBytes,
          wordDoc.lengthInBytes,
        );
        for (var c = 0; c < availChars; c++) {
          sb.writeCharCode(docData.getUint16(offset + c * 2, Endian.little));
        }
      }
      remainingChars -= pieceChars;
    }

    return sb.toString();
  }

  static List<DocumentBlock> _rawDocStringToBlocks(String raw) {
    final stripped = StringBuffer();
    var insideFieldCode = false;
    for (final rune in raw.runes) {
      if (rune == 0x13) {
        insideFieldCode = true;
        continue;
      }
      if (rune == 0x14 || rune == 0x15) {
        insideFieldCode = false;
        continue;
      }
      if (insideFieldCode) continue;

      if (rune == 0x0D || rune == 0x0B || rune == 0x0C) {
        stripped.write('\n');
      } else if (rune == 0x07) {
        stripped.write('\x07');
      } else if (rune == 0x09) {
        stripped.write('    ');
      } else if (rune == 0x0A || (rune >= 0x20 && rune != 0x7F)) {
        stripped.writeCharCode(rune);
      }
    }

    final clean = stripped.toString();
    if (clean.trim().isEmpty) return const [];

    final blocks = <DocumentBlock>[];
    final pendingTable = <List<String>>[];

    void emitParagraphsFromChunk(String chunk) {
      for (final line in chunk.split('\n')) {
        final t = line.trim();
        if (t.isNotEmpty) blocks.add(DocParagraphBlock(text: t));
      }
    }

    void flushTable() {
      if (pendingTable.isEmpty) return;
      blocks.add(DocTableBlock(rows: List<List<String>>.from(pendingTable)));
      pendingTable.clear();
    }

    var i = 0;
    while (i < clean.length) {
      final nextCellMark = clean.indexOf('\x07', i);
      if (nextCellMark < 0) {
        flushTable();
        emitParagraphsFromChunk(clean.substring(i));
        break;
      }

      final prefix = clean.substring(i, nextCellMark);
      final lastNl = prefix.lastIndexOf('\n');
      final cells = <String>[];
      if (lastNl >= 0) {
        final beforePara = prefix.substring(0, lastNl).trim();
        if (beforePara.isNotEmpty) {
          flushTable();
          emitParagraphsFromChunk(beforePara);
        }
        cells.add(prefix.substring(lastNl + 1).trim());
      } else {
        cells.add(prefix.trim());
      }

      var pos = nextCellMark + 1;
      while (pos < clean.length) {
        if (clean[pos] == '\x07') {
          pos++;
          break;
        }
        if (clean[pos] == '\n') {
          pos++;
          break;
        }
        final next = clean.indexOf('\x07', pos);
        final nl = clean.indexOf('\n', pos);
        if (next < 0) {
          final rem = clean.substring(pos).trim();
          if (rem.isNotEmpty) cells.add(rem);
          pos = clean.length;
          break;
        }
        if (nl >= 0 && nl < next && clean.indexOf('\x07\x07', nl) < 0) {
          final cellPart = clean.substring(pos, nl).trim();
          if (cellPart.isNotEmpty) cells.add(cellPart);
          pos = nl + 1;
          break;
        }
        cells.add(clean.substring(pos, next).trim());
        pos = next + 1;
      }

      if (cells.any((c) => c.isNotEmpty)) {
        pendingTable.add(cells);
      }
      i = pos;
    }
    flushTable();
    return blocks;
  }

  static String _decodeWindows1252Byte(int b) {
    const cp1252Extra = <int, String>{
      0x80: '€',
      0x82: ',',
      0x84: '"',
      0x85: '...',
      0x91: "'",
      0x92: "'",
      0x93: '"',
      0x94: '"',
      0x95: '*',
      0x96: '-',
      0x97: '--',
      0x99: '(TM)',
      0xA0: ' ',
    };
    if (b >= 0x80 && b <= 0x9F) return cp1252Extra[b] ?? '';
    return String.fromCharCode(b);
  }

  static String _decodeCp1252Bytes(List<int> bytes) {
    final sb = StringBuffer();
    for (final b in bytes) {
      sb.write(_decodeWindows1252Byte(b));
    }
    return sb.toString();
  }

  static String _cleanExtractedDocString(String raw) {
    // Strip embedded binary field codes (\x13 ... \x14 visible \x15)
    final stripped = StringBuffer();
    var insideFieldCode = false;
    for (final rune in raw.runes) {
      if (rune == 0x13) {
        insideFieldCode = true;
        continue;
      }
      if (rune == 0x14) {
        insideFieldCode = false;
        continue;
      }
      if (rune == 0x15) {
        insideFieldCode = false;
        continue;
      }
      if (insideFieldCode) continue;

      if (rune == 0x0D || rune == 0x0B || rune == 0x0C) {
        stripped.write('\n');
      } else if (rune == 0x07) {
        stripped.write('  |  ');
      } else if (rune == 0x09) {
        stripped.write('    ');
      } else if (rune == 0x0A || (rune >= 0x20 && rune != 0x7F)) {
        stripped.writeCharCode(rune);
      }
    }

    final lines = stripped
        .toString()
        .split('\n')
        .map((line) {
          var t = line.trimRight();
          while (t.endsWith('|')) {
            t = t.substring(0, t.length - 1).trimRight();
          }
          return t;
        })
        .toList();

    return lines.join('\n').replaceAll(RegExp(r'\n{3,}'), '\n\n').trim();
  }
}
