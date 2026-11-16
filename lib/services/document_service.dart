import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:archive/archive.dart';
import 'package:file_picker/file_picker.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:xml/xml.dart';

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
  static const acceptedExtensions = ['pdf', 'jpg', 'jpeg', 'png', 'txt', 'csv', 'docx'];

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

  Future<Uint8List> asPdf(SelectedDocument document) async {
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
        return _imageToPdf(document.bytes);
      case 'txt':
      case 'csv':
        return _textToPdf(utf8.decode(document.bytes, allowMalformed: true));
      case 'docx':
        return _textToPdf(_extractDocxText(document.bytes));
      default:
        throw UnsupportedError('This file format is not supported.');
    }
  }

  Future<Uint8List> _imageToPdf(Uint8List data) async {
    final pdf = pw.Document(compress: true);
    final memoryImage = pw.MemoryImage(data);
    pdf.addPage(pw.Page(
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.all(18),
      build: (_) => pw.Center(child: pw.Image(memoryImage, fit: pw.BoxFit.contain)),
    ));
    return pdf.save();
  }

  Future<Uint8List> _textToPdf(String content) async {
    if (content.trim().isEmpty) {
      throw const FormatException('No text was found to print.');
    }
    final pdf = pw.Document(compress: true);
    try {
      pdf.addPage(pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(32),
        build: (context) => [
          pw.Text(content, style: const pw.TextStyle(fontSize: 10, lineSpacing: 3)),
        ],
      ));
      return await pdf.save();
    } catch (_) {
      throw const FormatException(
        'Cannot render this text. For Bengali or complex Word formatting, '
        'export the original document as PDF first.',
      );
    }
  }

  String _extractDocxText(Uint8List bytes) {
    try {
      final archive = ZipDecoder().decodeBytes(bytes);
      final file = archive.findFile('word/document.xml');
      if (file == null) throw const FormatException('Not a DOCX document.');
      final data = file.readBytes();
      if (data == null) throw const FormatException('Word document is unreadable.');
      final xml = XmlDocument.parse(utf8.decode(data, allowMalformed: true));
      final buffer = StringBuffer();
      for (final paragraph in xml.descendants.whereType<XmlElement>().where(
        (node) => node.name.local == 'p',
      )) {
        final content = paragraph.descendants
            .whereType<XmlElement>()
            .where((node) => node.name.local == 't')
            .map((node) => node.innerText)
            .join();
        if (content.isNotEmpty) buffer.writeln(content);
      }
      return buffer.toString();
    } catch (e) {
      throw FormatException('Cannot read Word document: $e');
    }
  }
}
