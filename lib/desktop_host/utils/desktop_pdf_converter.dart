import 'dart:convert';
import 'dart:ui' as ui;

import 'package:flutter/painting.dart' as painting;
import 'package:flutter/services.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../../models/print_job_options.dart';
import '../../services/document_service.dart';

/// Pure Web/Desktop-safe document converter that turns local PC files
/// (images, Word DOCX, Excel XLSX, text/CSV, or PDF) into print-ready PDF bytes
/// without requiring `dart:io`.
class DesktopPdfConverter {
  const DesktopPdfConverter._();

  static const Set<String> printableExtensions = {
    'pdf',
    'png',
    'jpg',
    'jpeg',
    'webp',
    'bmp',
    'gif',
    'txt',
    'csv',
    'log',
    'md',
    'doc',
    'docx',
    'rtf',
    'xlsx',
    'xlsm',
  };

  static bool isSupportedExtension(String ext) =>
      printableExtensions.contains(ext.trim().toLowerCase());

  static PdfPageFormat resolvePageFormat({
    required String paperSize,
    required bool landscape,
  }) {
    final base = switch (paperSize.trim().toLowerCase()) {
      'letter' => PdfPageFormat.letter,
      'legal' => PdfPageFormat.legal,
      _ => PdfPageFormat.a4,
    };
    return landscape ? base.landscape : base;
  }

  /// Prepares raw bytes into print-ready PDF bytes.
  /// Native PDFs preserve crisp vector layout because the Windows printer
  /// handles paper size, orientation, page range, scaling, and copies directly.
  static Future<Uint8List> preparePrintablePdf({
    required String fileName,
    required Uint8List bytes,
    String paperSize = 'A4',
    bool landscape = false,
    bool fitToPage = true,
  }) async {
    if (bytes.isEmpty) {
      throw const FormatException('The selected file is empty.');
    }

    final ext = _extensionOf(fileName);
    switch (ext) {
      case 'pdf':
        if (bytes.length < 5 ||
            ascii.decode(bytes.sublist(0, 5), allowInvalid: true) != '%PDF-') {
          throw const FormatException('This file is not a valid PDF document.');
        }
        return bytes;

      case 'png':
      case 'jpg':
      case 'jpeg':
      case 'webp':
      case 'bmp':
      case 'gif':
        return _imageToPdf(
          bytes: bytes,
          ext: ext,
          paperSize: paperSize,
          landscape: landscape,
          fitToPage: fitToPage,
        );

      case 'txt':
      case 'log':
      case 'md':
        final text = utf8.decode(bytes, allowMalformed: true);
        return _textToPdf(
          text: text,
          paperSize: paperSize,
          landscape: landscape,
          fitToPage: fitToPage,
        );

      case 'csv':
      case 'doc':
      case 'docx':
      case 'rtf':
      case 'xlsx':
      case 'xlsm':
        final parsedPaper = switch (paperSize.trim().toLowerCase()) {
          'letter' => PrintPaperSize.letter,
          'legal' => PrintPaperSize.legal,
          _ => PrintPaperSize.a4,
        };
        final docService = await DocumentService.loadWithBundledFonts(
          enableShapedFallback: true,
        );
        final prepared = await docService.preparePdf(
          SelectedDocument(name: fileName, bytes: bytes),
          options: PrintJobOptions(
            paperSize: parsedPaper,
            landscape: landscape,
            scaleMode:
                fitToPage ? PrintScaleMode.fit : PrintScaleMode.actual,
          ),
        );
        return prepared.bytes;

      default:
        throw UnsupportedError(
          '".$ext" files cannot be printed directly. Try PDF, PNG, JPG, Word (.doc/.docx/.rtf), Excel (.xlsx), or Text.',
        );
    }
  }

  static String _extensionOf(String name) {
    final idx = name.lastIndexOf('.');
    if (idx < 0 || idx == name.length - 1) return '';
    return name.substring(idx + 1).trim().toLowerCase();
  }

  static Future<Uint8List> _imageToPdf({
    required Uint8List bytes,
    required String ext,
    required String paperSize,
    required bool landscape,
    required bool fitToPage,
  }) async {
    Uint8List rasterBytes = bytes;
    if (ext == 'webp' || ext == 'bmp' || ext == 'gif') {
      final codec = await ui.instantiateImageCodec(bytes);
      final frame = await codec.getNextFrame();
      final pngData = await frame.image.toByteData(format: ui.ImageByteFormat.png);
      frame.image.dispose();
      codec.dispose();
      if (pngData == null) {
        throw const FormatException('Could not read the selected image.');
      }
      rasterBytes = pngData.buffer.asUint8List();
    }

    final pageFormat = resolvePageFormat(paperSize: paperSize, landscape: landscape);
    final doc = pw.Document(compress: true);
    final image = pw.MemoryImage(rasterBytes);
    doc.addPage(
      pw.Page(
        pageFormat: pageFormat,
        margin: fitToPage ? const pw.EdgeInsets.all(18) : pw.EdgeInsets.zero,
        build: (_) => pw.Center(
          child: pw.Image(
            image,
            fit: fitToPage ? pw.BoxFit.contain : pw.BoxFit.scaleDown,
          ),
        ),
      ),
    );
    return doc.save();
  }

  static Future<Uint8List> _textToPdf({
    required String text,
    required String paperSize,
    required bool landscape,
    required bool fitToPage,
  }) async {
    final trimmed = text.trim();
    if (trimmed.isEmpty) {
      throw const FormatException('No printable text was found in this document.');
    }

    if (_containsComplexIndic(trimmed)) {
      return _renderShapedTextPdf(
        content: trimmed,
        paperSize: paperSize,
        landscape: landscape,
        fitToPage: fitToPage,
      );
    }

    pw.Font? regFont;
    pw.Font? boldFont;
    try {
      regFont = pw.Font.ttf(
        await rootBundle.load('assets/fonts/PlusJakartaSans-Regular.ttf'),
      );
    } catch (_) {}
    try {
      boldFont = pw.Font.ttf(
        await rootBundle.load('assets/fonts/PlusJakartaSans-Bold.ttf'),
      );
    } catch (_) {}

    final pageFormat = resolvePageFormat(paperSize: paperSize, landscape: landscape);
    final clean = _sanitizeTypography(trimmed);
    final doc = pw.Document(
      compress: true,
      theme: pw.ThemeData.withFont(
        base: regFont ?? pw.Font.helvetica(),
        bold: boldFont ?? regFont ?? pw.Font.helveticaBold(),
      ),
    );

    final lines = clean.split('\n');
    doc.addPage(
      pw.MultiPage(
        pageFormat: pageFormat,
        margin: fitToPage ? const pw.EdgeInsets.all(36) : const pw.EdgeInsets.all(24),
        build: (_) => lines
            .map(
              (line) => pw.Padding(
                padding: const pw.EdgeInsets.only(bottom: 3),
                child: pw.Text(
                  line.isEmpty ? ' ' : line,
                  style: const pw.TextStyle(fontSize: 10.5, lineSpacing: 3),
                ),
              ),
            )
            .toList(),
      ),
    );
    return doc.save();
  }

  static Future<Uint8List> _renderShapedTextPdf({
    required String content,
    required String paperSize,
    required bool landscape,
    required bool fitToPage,
  }) async {
    final pageFormat = resolvePageFormat(paperSize: paperSize, landscape: landscape);
    const scale = 2.0;
    final marginPts = fitToPage ? 38.0 : 24.0;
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

    final lineMetrics = painter.computeLineMetrics();
    final pageSlices = <({double startY, double endY})>[];
    if (lineMetrics.isEmpty) {
      pageSlices.add((startY: 0, endY: contentHeightPx));
    } else {
      var pageStartY = 0.0;
      var pageEndY = 0.0;
      for (final line in lineMetrics) {
        final top = line.baseline - line.ascent;
        final bottom = line.baseline + line.descent;
        if (bottom - pageStartY > contentHeightPx && pageEndY > pageStartY) {
          pageSlices.add((startY: pageStartY, endY: pageEndY));
          pageStartY = top;
        }
        pageEndY = bottom;
      }
      pageSlices.add((startY: pageStartY, endY: pageEndY));
    }

    final doc = pw.Document(compress: true);
    for (final slice in pageSlices) {
      final sliceH = (slice.endY - slice.startY).clamp(1.0, contentHeightPx);
      final recorder = ui.PictureRecorder();
      final canvas = ui.Canvas(recorder);
      canvas.drawRect(
        ui.Rect.fromLTWH(0, 0, pageWidthPx, pageHeightPx),
        ui.Paint()..color = const ui.Color(0xFFFFFFFF),
      );
      canvas.save();
      canvas.clipRect(
        ui.Rect.fromLTWH(marginPx, marginPx, contentWidthPx, sliceH),
      );
      painter.paint(canvas, ui.Offset(marginPx, marginPx - slice.startY));
      canvas.restore();

      final picture = recorder.endRecording();
      final img = await picture.toImage(pageWidthPx.round(), pageHeightPx.round());
      final pngBytes = await img.toByteData(format: ui.ImageByteFormat.png);
      img.dispose();
      picture.dispose();

      if (pngBytes == null) continue;
      final mem = pw.MemoryImage(pngBytes.buffer.asUint8List());
      doc.addPage(
        pw.Page(
          pageFormat: pageFormat,
          margin: pw.EdgeInsets.zero,
          build: (_) => pw.Image(mem, fit: pw.BoxFit.contain),
        ),
      );
    }

    painter.dispose();
    return doc.save();
  }

  static bool _containsComplexIndic(String text) {
    for (final rune in text.runes) {
      if ((rune >= 0x0980 && rune <= 0x09FF) ||
          (rune >= 0x0900 && rune <= 0x097F) ||
          (rune >= 0x0600 && rune <= 0x06FF)) {
        return true;
      }
    }
    return false;
  }

  static String _sanitizeTypography(String input) {
    return input
        .replaceAll('\u2018', "'")
        .replaceAll('\u2019', "'")
        .replaceAll('\u201C', '"')
        .replaceAll('\u201D', '"')
        .replaceAll('\u2013', '-')
        .replaceAll('\u2014', '--')
        .replaceAll('\u2026', '...')
        .replaceAll('\u00A0', ' ')
        .replaceAll('\u2022', '*')
        .replaceAll('\u25CF', '*')
        .replaceAll('\u200B', '');
  }
}
