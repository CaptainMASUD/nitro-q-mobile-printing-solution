import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:archive/archive.dart';
import 'package:file_picker/file_picker.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:xml/xml.dart';
import '../models/print_job_options.dart';

class SelectedDocument {
  SelectedDocument({required this.name, required this.bytes});
  final String name;
  final Uint8List bytes;
  String get extension => name.split('.').last.toLowerCase();
  String get typeLabel => switch (extension) {
        'pdf' => 'PDF document',
        'jpg' || 'jpeg' || 'png' => 'Image',
        'docx' => 'Word document (text-only conversion)',
        'txt' || 'csv' => 'Text document',
        _ => 'File',
      };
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

  Future<Uint8List> asPdf(
    SelectedDocument document, {
    PrintJobOptions options = const PrintJobOptions(),
  }) async {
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

  /// Combines multiple raster images (JPG/PNG) into a multi-page PDF.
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
      final buffer = StringBuffer();
      for (final paragraph in xml.descendants.whereType<XmlElement>().where(
        (node) => node.name.local == 'p',
      )) {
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
        final line = pBuffer.toString().trimRight();
        if (line.isNotEmpty) {
          buffer.writeln(line);
        }
      }
      return buffer.toString();
    } on FormatException {
      rethrow;
    } catch (e) {
      throw FormatException('Cannot read Word document: $e');
    }
  }
}
