import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'package:archive/archive.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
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
      'txt' || 'csv' => 'Text document',
      _ => 'File',
    };
  }
}

class DocumentService {
  DocumentService({
    this.regularFont,
    this.boldFont,
    PdfPageRasterizer? pdfRasterizer,
  }) : _pdfRasterizer = pdfRasterizer;

  final pw.Font? regularFont;
  final pw.Font? boldFont;
  final PdfPageRasterizer? _pdfRasterizer;

  static const acceptedExtensions = ['pdf', 'jpg', 'jpeg', 'png', 'txt', 'csv', 'docx'];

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
          return 'Bengali text detected: export to PDF from Docs/Notes first so conjunct letters shape properly.';
        }
      } else if (document.extension == 'docx') {
        final text = extractDocxText(document.bytes);
        if (containsBengali(text)) {
          return 'Bengali text detected inside DOCX: export to PDF from Word or Google Docs first.';
        }
        return 'DOCX prints text structure only; for exact fonts, tables, or images export as PDF.';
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
      case 'docx':
        return _textToPdfResult(
          extractDocxText(document.bytes),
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
}
