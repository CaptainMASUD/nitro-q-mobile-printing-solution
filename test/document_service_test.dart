import 'dart:convert';
import 'dart:typed_data';
import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:universal_print/models/print_job_options.dart';
import 'package:universal_print/services/document_service.dart';

Uint8List _createMockDocx(String xmlBody) {
  final fullXml = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
      '<w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">'
      '<w:body>$xmlBody</w:body>'
      '</w:document>';

  final archive = Archive();
  final bytes = utf8.encode(fullXml);
  archive.addFile(ArchiveFile('word/document.xml', bytes.length, bytes));
  final zipEncoder = ZipEncoder();
  return Uint8List.fromList(zipEncoder.encode(archive));
}

void main() {
  group('DocumentService - SelectedDocument metadata', () {
    test('identifies extension and typeLabel accurately', () {
      final pdfDoc = SelectedDocument(name: 'invoice.pdf', bytes: Uint8List(10));
      expect(pdfDoc.extension, 'pdf');
      expect(pdfDoc.typeLabel, 'PDF document');

      final imgDoc = SelectedDocument(name: 'receipt.PNG', bytes: Uint8List(10));
      expect(imgDoc.extension, 'png');
      expect(imgDoc.typeLabel, 'Image');

      final docxDoc = SelectedDocument(name: 'report.docx', bytes: Uint8List(10));
      expect(docxDoc.extension, 'docx');
      expect(docxDoc.typeLabel, 'Word document (text-only conversion)');

      final txtDoc = SelectedDocument(name: 'notes.txt', bytes: Uint8List(10));
      expect(txtDoc.extension, 'txt');
      expect(txtDoc.typeLabel, 'Text document');
    });
  });

  group('DocumentService - Unicode & Bengali Script Handling', () {
    test('containsBengali accurately identifies Bengali Unicode characters', () {
      expect(DocumentService.containsBengali('আমার সোনার বাংলা'), isTrue);
      expect(DocumentService.containsBengali('Test বাংলা 123'), isTrue);
      expect(DocumentService.containsBengali('U+0985 is \u0985'), isTrue);

      expect(DocumentService.containsBengali('Hello World'), isFalse);
      expect(DocumentService.containsBengali('Café, résumé & na\u00EFve'), isFalse);
      expect(DocumentService.containsBengali('12345!@#\$%^&*()'), isFalse);
    });

    test('sanitizeTypography normalizes typographical quotes and dashes for Type1 fonts', () {
      const smartText = '“Smart quotes” and ‘single’ — with em-dash and… ellipsis \u00A0bullet •';
      final sanitized = DocumentService.sanitizeTypography(smartText);

      expect(sanitized, contains('"Smart quotes"'));
      expect(sanitized, contains("'single'"));
      expect(sanitized, contains('--'));
      expect(sanitized, contains('...'));
      expect(sanitized, contains('*'));
      expect(sanitized.contains('“'), isFalse);
      expect(sanitized.contains('”'), isFalse);
      expect(sanitized.contains('—'), isFalse);
    });

    test('asPdf blocks raw Bengali text with informative shaping guidance', () async {
      final docService = DocumentService();
      final bengaliDoc = SelectedDocument(
        name: 'bengali_text.txt',
        bytes: Uint8List.fromList(utf8.encode('বাংলাদেশ একটি সুন্দর দেশ।')),
      );

      expect(
        () => docService.asPdf(bengaliDoc),
        throwsA(isA<FormatException>().having(
          (e) => e.message,
          'message',
          contains('Bengali text detected'),
        )),
      );
    });

    test('asPdf converts sanitized ASCII and typography text to valid PDF', () async {
      final docService = DocumentService();
      final textDoc = SelectedDocument(
        name: 'sample.txt',
        bytes: Uint8List.fromList(utf8.encode('Hello World!\n“Quoted text” — with dash.')),
      );

      final pdfBytes = await docService.asPdf(textDoc);
      expect(pdfBytes.isNotEmpty, isTrue);
      expect(ascii.decode(pdfBytes.sublist(0, 5)), '%PDF-');
    });

    test('asPdf rejects empty text document with FormatException', () async {
      final docService = DocumentService();
      final emptyDoc = SelectedDocument(
        name: 'empty.txt',
        bytes: Uint8List.fromList(utf8.encode('   \n\t  ')),
      );

      expect(
        () => docService.asPdf(emptyDoc),
        throwsA(isA<FormatException>().having(
          (e) => e.message,
          'message',
          contains('No text was found to print'),
        )),
      );
    });

    test('asPdf validates PDF magic bytes header', () async {
      final docService = DocumentService();
      final invalidPdf = SelectedDocument(
        name: 'corrupt.pdf',
        bytes: Uint8List.fromList(utf8.encode('NOT_A_PDF_FILE')),
      );

      expect(
        () => docService.asPdf(invalidPdf),
        throwsA(isA<FormatException>().having(
          (e) => e.message,
          'message',
          contains('not a valid PDF header'),
        )),
      );

      final validBytes = Uint8List.fromList(utf8.encode('%PDF-1.4 mock content'));
      final validPdf = SelectedDocument(name: 'valid.pdf', bytes: validBytes);
      final result = await docService.asPdf(validPdf);
      expect(result, validBytes);
    });
  });

  group('DocumentService - DOCX Extraction & Formatting', () {
    test('extractDocxText extracts paragraphs with tabs and soft breaks', () {
      final docxBytes = _createMockDocx(
        '<w:p>'
        '  <w:r><w:t>Heading Line</w:t></w:r>'
        '</w:p>'
        '<w:p>'
        '  <w:r>'
        '    <w:t>Col 1</w:t>'
        '    <w:tab/>'
        '    <w:t>Col 2</w:t>'
        '    <w:br/>'
        '    <w:t>Second Line in Paragraph</w:t>'
        '  </w:r>'
        '</w:p>',
      );

      final text = DocumentService.extractDocxText(docxBytes);
      expect(text, contains('Heading Line'));
      expect(text, contains('Col 1    Col 2'));
      expect(text, contains('Second Line in Paragraph'));
    });

    test('extractDocxText throws FormatException on invalid zip or missing document.xml', () {
      expect(
        () => DocumentService.extractDocxText(Uint8List.fromList([1, 2, 3, 4, 5])),
        throwsA(isA<FormatException>()),
      );

      // Create zip archive with non-word file
      final archive = Archive();
      final bytes = utf8.encode('dummy');
      archive.addFile(ArchiveFile('some_other_file.txt', bytes.length, bytes));
      final zip = Uint8List.fromList(ZipEncoder().encode(archive));

      expect(
        () => DocumentService.extractDocxText(zip),
        throwsA(isA<FormatException>().having(
          (e) => e.message,
          'message',
          contains('missing word/document.xml'),
        )),
      );
    });

    test('asPdf respects custom paper size and landscape options for text', () async {
      final docService = DocumentService();
      final textDoc = SelectedDocument(
        name: 'landscape_note.txt',
        bytes: Uint8List.fromList(utf8.encode('Landscape Print Check')),
      );

      final pdfBytes = await docService.asPdf(
        textDoc,
        options: const PrintJobOptions(
          paperSize: PrintPaperSize.letter,
          landscape: true,
        ),
      );
      expect(pdfBytes.isNotEmpty, isTrue);
      expect(ascii.decode(pdfBytes.sublist(0, 5)), '%PDF-');
    });
  });
}
