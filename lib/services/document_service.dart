import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:archive/archive.dart';
import 'package:file_picker/file_picker.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:xml/xml.dart';
import '../models/print_job_options.dart';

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
  });

  final pw.Font? regularFont;
  final pw.Font? boldFont;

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

  Future<Uint8List> asPdf(
    SelectedDocument document, {
    PrintJobOptions options = const PrintJobOptions(),
  }) async {
    if (document.isPhotoBatch) {
      return imagesToPdf(document.photoBatch, options: options);
    }
    switch (document.extension) {
      case 'pdf':
        if (document.bytes.length < 5 ||
            ascii.decode(document.bytes.sublist(0, 5), allowInvalid: true) != '%PDF-') {
          throw const FormatException('This file is not a valid PDF header.');
        }
        return document.bytes;
      case 'jpg':
      case 'jpeg':
      case 'png':
        return _imageToPdf(document.bytes, options: options);
      case 'txt':
      case 'csv':
        return _textToPdf(
          utf8.decode(document.bytes, allowMalformed: true),
          options: options,
        );
      case 'docx':
        return _textToPdf(
          extractDocxText(document.bytes),
          options: options,
        );
      default:
        throw UnsupportedError('This file format is not supported.');
    }
  }

  Future<Uint8List> _imageToPdf(
    Uint8List data, {
    PrintJobOptions options = const PrintJobOptions(),
  }) async {
    final pdf = pw.Document(compress: true);
    final memoryImage = pw.MemoryImage(data);
    final pageFormat = options.paperSize.pdfPageFormat(landscape: options.landscape);
    final fit = options.scaleMode == PrintScaleMode.actual
        ? pw.BoxFit.scaleDown
        : pw.BoxFit.contain;
    pdf.addPage(pw.Page(
      pageFormat: pageFormat,
      margin: const pw.EdgeInsets.all(18),
      build: (_) => pw.Center(child: pw.Image(memoryImage, fit: fit)),
    ));
    return pdf.save();
  }

  /// Combines multiple raster images (JPG/PNG) into a single or multi-up grid PDF.
  Future<Uint8List> imagesToPdf(
    List<Uint8List> images, {
    PrintJobOptions options = const PrintJobOptions(),
  }) async {
    if (images.isEmpty) {
      throw const FormatException('No images provided.');
    }
    final pdf = pw.Document(compress: true);
    final pageFormat = options.paperSize.pdfPageFormat(landscape: options.landscape);
    final fit = options.scaleMode == PrintScaleMode.actual
        ? pw.BoxFit.scaleDown
        : pw.BoxFit.contain;
    final perPage = (options.photosPerPage == 2 || options.photosPerPage == 4)
        ? options.photosPerPage
        : 1;

    if (perPage == 1) {
      for (final data in images) {
        final memoryImage = pw.MemoryImage(data);
        pdf.addPage(pw.Page(
          pageFormat: pageFormat,
          margin: const pw.EdgeInsets.all(18),
          build: (_) => pw.Center(child: pw.Image(memoryImage, fit: fit)),
        ));
      }
      return pdf.save();
    }

    for (var i = 0; i < images.length; i += perPage) {
      final chunk = images.sublist(i, (i + perPage).clamp(0, images.length));
      final pageImages = chunk.map(pw.MemoryImage.new).toList(growable: false);

      pdf.addPage(pw.Page(
        pageFormat: pageFormat,
        margin: const pw.EdgeInsets.all(18),
        build: (_) {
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

          // 4-up 2x2 grid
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
    return pdf.save();
  }

  Future<Uint8List> _textToPdf(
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
    final pageFormat = options.paperSize.pdfPageFormat(landscape: options.landscape);
    try {
      pdf.addPage(pw.MultiPage(
        pageFormat: pageFormat,
        margin: const pw.EdgeInsets.all(32),
        build: (context) => [
          pw.Text(
            effectiveText,
            style: regularFont != null
                ? pw.TextStyle(font: regularFont, fontSize: 10, lineSpacing: 3)
                : const pw.TextStyle(fontSize: 10, lineSpacing: 3),
          ),
        ],
      ));
      return await pdf.save();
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
