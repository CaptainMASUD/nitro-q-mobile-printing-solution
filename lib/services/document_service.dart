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
    'docx',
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
      case 'csv':
        return _textToPdfResult(
          utf8.decode(document.bytes, allowMalformed: true),
          options: options,
        );
      case 'html':
      case 'htm':
        return _textToPdfResult(
          extractHtmlText(utf8.decode(document.bytes, allowMalformed: true)),
          options: options,
        );
      case 'eml':
        return _textToPdfResult(
          extractEmlText(document.bytes),
          options: options,
        );
      case 'docx':
        return _textToPdfResult(
          extractDocxText(document.bytes),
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

  /// Extracts worksheet tables from an XLSX/XLSM (OpenXML SpreadsheetML) byte stream.
  static List<ExcelSheetData> extractXlsxSheets(Uint8List bytes) {
    try {
      final archive = ZipDecoder().decodeBytes(bytes);
      final workbookFile = archive.findFile('xl/workbook.xml');
      if (workbookFile == null) {
        throw const FormatException(
          'Not a valid XLSX workbook (missing xl/workbook.xml).',
        );
      }

      // 1. Parse shared strings table (xl/sharedStrings.xml) if present
      final sharedStrings = <String>[];
      final sharedFile = archive.findFile('xl/sharedStrings.xml');
      if (sharedFile != null) {
        final sData = sharedFile.readBytes();
        if (sData != null) {
          final sXml = XmlDocument.parse(utf8.decode(sData, allowMalformed: true));
          for (final si in sXml.rootElement.childElements.where((e) => e.name.local == 'si')) {
            final sb = StringBuffer();
            for (final child in si.childElements) {
              if (child.name.local == 't') {
                sb.write(child.innerText);
              } else if (child.name.local == 'r') {
                for (final t in child.childElements.where((e) => e.name.local == 't')) {
                  sb.write(t.innerText);
                }
              }
            }
            sharedStrings.add(sb.toString());
          }
        }
      }

      // 2. Map relationship IDs -> worksheet archive paths
      final relTargets = <String, String>{};
      final relsFile = archive.findFile('xl/_rels/workbook.xml.rels');
      if (relsFile != null) {
        final rData = relsFile.readBytes();
        if (rData != null) {
          final rXml = XmlDocument.parse(utf8.decode(rData, allowMalformed: true));
          for (final rel in rXml.descendants.whereType<XmlElement>().where((e) => e.name.local == 'Relationship')) {
            final id = rel.getAttribute('Id');
            final target = rel.getAttribute('Target');
            if (id != null && target != null) {
              var normalized = target.replaceAll('\\', '/');
              if (normalized.startsWith('/')) {
                normalized = normalized.substring(1);
              } else if (!normalized.startsWith('xl/')) {
                normalized = 'xl/$normalized';
              }
              relTargets[id] = normalized;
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
      for (final sheetElem in wbXml.descendants.whereType<XmlElement>().where((e) => e.name.local == 'sheet')) {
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

      final sheets = <ExcelSheetData>[];
      for (final entry in sheetEntries) {
        final wsFile = archive.findFile(entry.path);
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

        for (final rowElem in sheetData.childElements.where((e) => e.name.local == 'row')) {
          final cellsByCol = <int, String>{};
          var sequentialCol = 0;
          for (final cell in rowElem.childElements.where((e) => e.name.local == 'c')) {
            final ref = cell.getAttribute('r');
            final colIdx = ref != null ? _excelColumnIndex(ref) : sequentialCol;
            sequentialCol = colIdx + 1;

            final cellType = cell.getAttribute('t') ?? '';
            String val = '';
            if (cellType == 'inlineStr') {
              val = cell.descendants
                  .whereType<XmlElement>()
                  .where((e) => e.name.local == 't')
                  .map((e) => e.innerText)
                  .join();
            } else {
              final vText = cell.childElements
                  .where((e) => e.name.local == 'v')
                  .map((e) => e.innerText)
                  .firstOrNull ?? '';
              if (cellType == 's') {
                final idx = int.tryParse(vText);
                if (idx != null && idx >= 0 && idx < sharedStrings.length) {
                  val = sharedStrings[idx];
                }
              } else if (cellType == 'b') {
                val = vText == '1' ? 'TRUE' : 'FALSE';
              } else {
                val = vText;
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
        throw const FormatException('No printable cell data found in this Excel workbook.');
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

  Future<PreparedPdfResult> _xlsxToPdfResult(
    List<ExcelSheetData> sheets, {
    PrintJobOptions options = const PrintJobOptions(),
  }) async {
    final combinedText = sheets
        .map((s) => '${s.name}\n${s.rows.map((r) => r.join(' ')).join('\n')}')
        .join('\n');
    if (containsBengali(combinedText)) {
      if (enableShapedFallback) {
        final formatted = sheets
            .map((s) =>
                '${s.name}\n${s.rows.map((r) => r.join('   |   ')).join('\n')}')
            .join('\n\n');
        return renderShapedTextAsPdf(formatted, options: options);
      }
      throw const FormatException(
        'Bengali text detected inside Excel: In-app vector PDF generation does not support complex Indic font shaping. '
        'Export the spreadsheet as PDF from Microsoft Excel or Google Sheets first, OR print via Windows Print Connector.',
      );
    }

    String safe(String raw) =>
        regularFont != null ? raw : sanitizeTypography(raw);

    final pdf = pw.Document(compress: true);
    final pageFormat =
        options.paperSize.pdfPageFormat(landscape: options.landscape);
    final margin = options.scaleMode == PrintScaleMode.actual
        ? const pw.EdgeInsets.all(14)
        : const pw.EdgeInsets.all(28);

    final textStyle = regularFont != null
        ? pw.TextStyle(font: regularFont, fontSize: 8.5)
        : const pw.TextStyle(fontSize: 8.5);
    final headerStyle = boldFont != null
        ? pw.TextStyle(font: boldFont, fontSize: 9, fontWeight: pw.FontWeight.bold)
        : pw.TextStyle(fontSize: 9, fontWeight: pw.FontWeight.bold);

    try {
      for (final sheet in sheets) {
        final colCount = sheet.rows.isNotEmpty ? sheet.rows.first.length : 1;
        // Split very wide sheets cleanly into readable table chunks (up to 12 columns per slice)
        const maxColsPerTable = 12;
        for (var startCol = 0; startCol < colCount; startCol += maxColsPerTable) {
          final endCol = math.min(colCount, startCol + maxColsPerTable);
          final slicedRows = [
            for (final r in sheet.rows)
              [for (var c = startCol; c < endCol; c++) safe(r[c])],
          ];

          pdf.addPage(pw.MultiPage(
            pageFormat: pageFormat,
            margin: margin,
            build: (context) => [
              pw.Text(
                safe(startCol == 0
                    ? sheet.name
                    : '${sheet.name} (Cols ${startCol + 1}-$endCol)'),
                style: boldFont != null
                    ? pw.TextStyle(
                        font: boldFont,
                        fontSize: 12,
                        fontWeight: pw.FontWeight.bold,
                      )
                    : pw.TextStyle(
                        fontSize: 12,
                        fontWeight: pw.FontWeight.bold,
                      ),
              ),
              pw.SizedBox(height: 8),
              pw.TableHelper.fromTextArray(
                data: slicedRows,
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
                  horizontal: 5,
                  vertical: 4,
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
}
