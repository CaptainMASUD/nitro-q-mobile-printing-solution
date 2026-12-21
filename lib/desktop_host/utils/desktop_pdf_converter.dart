import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:archive/archive.dart';
import 'package:flutter/painting.dart' as painting;
import 'package:flutter/services.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:xml/xml.dart';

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
    'docx',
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
      case 'csv':
      case 'log':
      case 'md':
        final text = utf8.decode(bytes, allowMalformed: true);
        return _textToPdf(
          text: text,
          paperSize: paperSize,
          landscape: landscape,
          fitToPage: fitToPage,
        );

      case 'docx':
        final docText = _extractDocxText(bytes);
        return _textToPdf(
          text: docText,
          paperSize: paperSize,
          landscape: landscape,
          fitToPage: fitToPage,
        );

      case 'xlsx':
      case 'xlsm':
        final sheets = _extractXlsxSheets(bytes);
        return _xlsxToPdf(
          sheets: sheets,
          paperSize: paperSize,
          landscape: landscape,
          fitToPage: fitToPage,
        );

      default:
        throw UnsupportedError(
          '".$ext" files cannot be printed directly. Try PDF, PNG, JPG, Word (.docx), Excel (.xlsx), or Text.',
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

  static Future<Uint8List> _xlsxToPdf({
    required List<({String name, List<List<String>> rows})> sheets,
    required String paperSize,
    required bool landscape,
    required bool fitToPage,
  }) async {
    if (sheets.isEmpty) {
      throw const FormatException('No printable data found in this Excel file.');
    }

    final combined = StringBuffer();
    for (final sheet in sheets) {
      if (sheet.rows.isEmpty) continue;
      combined.writeln(sheet.name);
      for (final r in sheet.rows) {
        combined.writeln(r.join(' '));
      }
    }
    if (_containsComplexIndic(combined.toString())) {
      final buffer = StringBuffer();
      for (final sheet in sheets) {
        if (sheet.rows.isEmpty) continue;
        buffer.writeln('=== ${sheet.name} ===');
        for (final r in sheet.rows) {
          buffer.writeln(r.join('  |  '));
        }
        buffer.writeln();
      }
      return _renderShapedTextPdf(
        content: buffer.toString(),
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
      boldFont = pw.Font.ttf(
        await rootBundle.load('assets/fonts/PlusJakartaSans-Bold.ttf'),
      );
    } catch (_) {}

    final pageFormat = resolvePageFormat(paperSize: paperSize, landscape: landscape);
    final doc = pw.Document(
      compress: true,
      theme: pw.ThemeData.withFont(
        base: regFont ?? pw.Font.helvetica(),
        bold: boldFont ?? regFont ?? pw.Font.helveticaBold(),
      ),
    );

    doc.addPage(
      pw.MultiPage(
        pageFormat: pageFormat,
        margin: fitToPage ? const pw.EdgeInsets.all(28) : const pw.EdgeInsets.all(18),
        build: (_) {
          final widgets = <pw.Widget>[];
          for (final sheet in sheets) {
            if (sheet.rows.isEmpty) continue;
            widgets.add(
              pw.Padding(
                padding: const pw.EdgeInsets.only(top: 6, bottom: 6),
                child: pw.Text(
                  _sanitizeTypography(sheet.name),
                  style: pw.TextStyle(fontSize: 12, fontWeight: pw.FontWeight.bold),
                ),
              ),
            );
            final maxCols = sheet.rows.fold<int>(
              1,
              (prev, r) => r.length > prev ? r.length : prev,
            );
            widgets.add(
              pw.TableHelper.fromTextArray(
                cellStyle: const pw.TextStyle(fontSize: 8.5),
                headerStyle: pw.TextStyle(
                  fontSize: 9,
                  fontWeight: pw.FontWeight.bold,
                ),
                headerDecoration: const pw.BoxDecoration(color: PdfColors.grey200),
                border: pw.TableBorder.all(color: PdfColors.grey400, width: 0.4),
                data: sheet.rows
                    .map(
                      (r) => List<String>.generate(
                        maxCols,
                        (c) => c < r.length ? _sanitizeTypography(r[c]) : '',
                      ),
                    )
                    .toList(),
              ),
            );
            widgets.add(pw.SizedBox(height: 12));
          }
          return widgets;
        },
      ),
    );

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

  static String _extractDocxText(Uint8List bytes) {
    final archive = ZipDecoder().decodeBytes(bytes);
    final docFile = archive.findFile('word/document.xml');
    if (docFile == null) {
      throw const FormatException('This Word document cannot be read.');
    }
    final xmlBytes = docFile.readBytes();
    if (xmlBytes == null) {
      throw const FormatException('This Word document is empty.');
    }
    final document = XmlDocument.parse(utf8.decode(xmlBytes, allowMalformed: true));
    final body = document.rootElement.childElements.firstWhere(
      (e) => e.name.local == 'body',
      orElse: () => document.rootElement,
    );

    final buffer = StringBuffer();
    for (final node in body.childElements) {
      if (node.name.local == 'p') {
        final line = _extractParagraphRuns(node);
        if (line.isNotEmpty) buffer.writeln(line);
      } else if (node.name.local == 'tbl') {
        for (final row in node.childElements.where((e) => e.name.local == 'tr')) {
          final cells = <String>[];
          for (final cell in row.childElements.where((e) => e.name.local == 'tc')) {
            final cellText = cell.childElements
                .where((e) => e.name.local == 'p')
                .map(_extractParagraphRuns)
                .where((s) => s.isNotEmpty)
                .join(' ');
            if (cellText.isNotEmpty) cells.add(cellText);
          }
          if (cells.isNotEmpty) buffer.writeln(cells.join('  |  '));
        }
        buffer.writeln();
      } else {
        for (final p in node.descendants.whereType<XmlElement>().where((e) => e.name.local == 'p')) {
          final line = _extractParagraphRuns(p);
          if (line.isNotEmpty) buffer.writeln(line);
        }
      }
    }
    return buffer.toString();
  }

  static String _extractParagraphRuns(XmlElement paragraph) {
    final sb = StringBuffer();
    for (final elem in paragraph.descendants.whereType<XmlElement>()) {
      switch (elem.name.local) {
        case 't':
          sb.write(elem.innerText);
          break;
        case 'tab':
          sb.write('    ');
          break;
        case 'br':
        case 'cr':
          sb.writeln();
          break;
        case 'noBreakHyphen':
          sb.write('-');
          break;
      }
    }
    return sb.toString().trimRight();
  }

  static List<({String name, List<List<String>> rows})> _extractXlsxSheets(Uint8List bytes) {
    final archive = ZipDecoder().decodeBytes(bytes);
    final workbookFile = archive.findFile('xl/workbook.xml');
    if (workbookFile == null) {
      throw const FormatException('This Excel workbook cannot be read.');
    }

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

    final wbData = workbookFile.readBytes();
    if (wbData == null) {
      throw const FormatException('Excel workbook is empty.');
    }
    final wbXml = XmlDocument.parse(utf8.decode(wbData, allowMalformed: true));
    final sheetEntries = <({String name, String path})>[];
    var seq = 1;
    for (final sheetEl in wbXml.descendants.whereType<XmlElement>().where((e) => e.name.local == 'sheet')) {
      final name = sheetEl.getAttribute('name') ?? 'Sheet$seq';
      final rId = sheetEl.getAttribute('r:id') ??
          sheetEl.attributes.where((a) => a.name.local == 'id').map((a) => a.value).firstOrNull;
      sheetEntries.add((
        name: name,
        path: (rId != null ? relTargets[rId] : null) ?? 'xl/worksheets/sheet$seq.xml',
      ));
      seq++;
    }

    final sheets = <({String name, List<List<String>> rows})>[];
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

      final rows = <List<String>>[];
      for (final rowEl in sheetData.childElements.where((e) => e.name.local == 'row')) {
        final cells = <String>[];
        for (final c in rowEl.childElements.where((e) => e.name.local == 'c')) {
          final type = c.getAttribute('t');
          final vEl = c.childElements.where((e) => e.name.local == 'v').firstOrNull;
          var val = '';
          if (type == 's' && vEl != null) {
            final idx = int.tryParse(vEl.innerText);
            if (idx != null && idx >= 0 && idx < sharedStrings.length) {
              val = sharedStrings[idx];
            }
          } else if (type == 'inlineStr') {
            val = c.descendants
                .whereType<XmlElement>()
                .where((e) => e.name.local == 't')
                .map((e) => e.innerText)
                .join();
          } else if (vEl != null) {
            val = vEl.innerText;
          }
          cells.add(val);
        }
        if (cells.any((x) => x.trim().isNotEmpty)) {
          rows.add(cells);
        }
      }
      if (rows.isNotEmpty) {
        sheets.add((name: entry.name, rows: rows));
      }
    }
    return sheets;
  }
}
