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

    test('enableShapedFallback renders Bengali Unicode text to valid PDF via Skia shaper', () async {
      final docService = DocumentService(enableShapedFallback: true);
      final bengaliDoc = SelectedDocument(
        name: 'bengali_shaped.txt',
        bytes: Uint8List.fromList(utf8.encode('আমার সোনার বাংলা\nআমি তোমায় ভালোবাসি।')),
      );

      final pdfBytes = await docService.asPdf(bengaliDoc);
      expect(pdfBytes.length, greaterThan(100));
      expect(ascii.decode(pdfBytes.sublist(0, 5)), '%PDF-');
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

    test('extractDocxText formats headings, lists, and tables clearly', () {
      final docxBytes = _createMockDocx(
        '<w:p>'
        '  <w:pPr><w:pStyle w:val="Heading1"/></w:pPr>'
        '  <w:r><w:t>Monthly Report</w:t></w:r>'
        '</w:p>'
        '<w:p>'
        '  <w:pPr><w:numPr><w:ilvl w:val="0"/></w:numPr></w:pPr>'
        '  <w:r><w:t>First item</w:t></w:r>'
        '</w:p>'
        '<w:tbl>'
        '  <w:tr>'
        '    <w:tc><w:p><w:r><w:t>Item</w:t></w:r></w:p></w:tc>'
        '    <w:tc><w:p><w:r><w:t>Qty</w:t></w:r></w:p></w:tc>'
        '  </w:tr>'
        '</w:tbl>',
      );

      final text = DocumentService.extractDocxText(docxBytes);
      expect(text, contains('Monthly Report'));
      expect(text, contains('* First item'));
      expect(text, contains('Item  |  Qty'));
    });

    test('inspectDocumentWarning catches Bengali DOCX and plain DOCX caveats upfront', () {
      final bengaliTxt = SelectedDocument(
        name: 'note.txt',
        bytes: Uint8List.fromList(utf8.encode('বাংলা টেক্সট')),
      );
      final warningTxt = DocumentService.inspectDocumentWarning(bengaliTxt);
      expect(warningTxt, contains('Bengali text detected'));

      final normalDocx = SelectedDocument(
        name: 'ok.docx',
        bytes: _createMockDocx('<w:p><w:r><w:t>Hello</w:t></w:r></w:p>'),
      );
      final warningDocx = DocumentService.inspectDocumentWarning(normalDocx);
      expect(warningDocx, contains('text structure only'));
    });

    test('imagesToPdf renders 2-up and 4-up multi-photo grids into valid PDFs', () async {
      final tinyPng = Uint8List.fromList([
        0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00, 0x00, 0x0D,
        0x49, 0x48, 0x44, 0x52, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
        0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4, 0x89, 0x00, 0x00, 0x00,
        0x0A, 0x49, 0x44, 0x41, 0x54, 0x78, 0x9C, 0x63, 0x00, 0x01, 0x00, 0x00,
        0x05, 0x00, 0x01, 0x0D, 0x0A, 0x2D, 0xB4, 0x00, 0x00, 0x00, 0x00, 0x49,
        0x45, 0x4E, 0x44, 0xAE, 0x42, 0x60, 0x82,
      ]);
      final docService = DocumentService();
      final batchDoc = SelectedDocument(
        name: '3 Photos',
        bytes: tinyPng,
        photoBatch: [tinyPng, tinyPng, tinyPng],
      );
      expect(batchDoc.isPhotoBatch, isTrue);
      expect(batchDoc.sizeBytes, tinyPng.length * 3);

      final pdf2 = await docService.asPdf(
        batchDoc,
        options: const PrintJobOptions(photosPerPage: 2),
      );
      expect(ascii.decode(pdf2.sublist(0, 5)), '%PDF-');

      final pdf4 = await docService.asPdf(
        batchDoc,
        options: const PrintJobOptions(photosPerPage: 4, landscape: true),
      );
      expect(ascii.decode(pdf4.sublist(0, 5)), '%PDF-');

      // Custom range slicing on a 2-page 2-up photo batch (3 images => 2 pages)
      final preparedPage2 = await docService.preparePdf(
        batchDoc,
        options: const PrintJobOptions(photosPerPage: 2, pageRange: '2'),
      );
      expect(preparedPage2.pageCount, 1);
      expect(preparedPage2.pageRangeAppliedInPdf, isTrue);

      // Single image requesting page 2 fails clearly
      final singleImg = SelectedDocument(name: 'one.png', bytes: tinyPng);
      expect(
        () => docService.preparePdf(
          singleImg,
          options: const PrintJobOptions(pageRange: '2'),
        ),
        throwsA(isA<FormatException>().having(
          (e) => e.message,
          'message',
          contains('document has 1 page'),
        )),
      );
    });

    test('preparePdf applies custom page range, paper size, landscape, and actual scale on PDFs',
        () async {
      Set<int>? requestedPages;
      final fakeRaster = Uint8List.fromList(List<int>.filled(4 * 200 * 280, 255));
      final docService = DocumentService(
        pdfRasterizer: (bytes, dpi, needed) async {
          requestedPages = needed;
          return (
            totalPages: 3,
            pages: {
              0: RasterizedPdfPage(width: 200, height: 280, rgba: fakeRaster),
              1: RasterizedPdfPage(width: 200, height: 280, rgba: fakeRaster),
              2: RasterizedPdfPage(width: 200, height: 280, rgba: fakeRaster),
            },
          );
        },
      );

      final pdfDoc = SelectedDocument(
        name: 'multi.pdf',
        bytes: Uint8List.fromList(utf8.encode('%PDF-1.4 mock')),
      );

      // Default options keep raw vector PDF untouched
      final passthrough = await docService.preparePdf(pdfDoc);
      expect(passthrough.pageRangeAppliedInPdf, isFalse);
      expect(passthrough.layoutAppliedInPdf, isFalse);

      // Custom range + Letter + Landscape + Actual size rebuilds requested page
      final custom = await docService.preparePdf(
        pdfDoc,
        options: const PrintJobOptions(
          pageRange: '2',
          paperSize: PrintPaperSize.letter,
          landscape: true,
          scaleMode: PrintScaleMode.actual,
        ),
      );
      expect(requestedPages, {1});
      expect(custom.pageCount, 1);
      expect(custom.pageRangeAppliedInPdf, isTrue);
      expect(custom.layoutAppliedInPdf, isTrue);
      expect(ascii.decode(custom.bytes.sublist(0, 5)), '%PDF-');
      final rawText = latin1.decode(custom.bytes, allowInvalid: true);
      expect(rawText, contains('/Count 1'));
      expect(rawText, contains('/MediaBox[0 0 792 612]'));

      // Out-of-range request throws descriptive FormatException
      expect(
        () => docService.preparePdf(
          pdfDoc,
          options: const PrintJobOptions(pageRange: '5'),
        ),
        throwsA(isA<FormatException>().having(
          (e) => e.message,
          'message',
          contains('Page 5 is out of range'),
        )),
      );
    });

    test('preparePdf slices multi-page text documents cleanly', () async {
      final docService = DocumentService();
      final longText = List.generate(120, (i) => 'Line ${i + 1}: Sample print item')
          .join('\n');
      final textDoc = SelectedDocument(
        name: 'long.txt',
        bytes: Uint8List.fromList(utf8.encode(longText)),
      );

      final allPages = await docService.preparePdf(textDoc);
      expect(allPages.pageCount, greaterThanOrEqualTo(2));

      final onlyPage2 = await docService.preparePdf(
        textDoc,
        options: const PrintJobOptions(pageRange: '2'),
      );
      expect(onlyPage2.pageCount, 1);
      expect(onlyPage2.pageRangeAppliedInPdf, isTrue);
      expect(ascii.decode(onlyPage2.bytes.sublist(0, 5)), '%PDF-');

      expect(
        () => docService.preparePdf(
          textDoc,
          options: const PrintJobOptions(pageRange: '99'),
        ),
        throwsA(isA<FormatException>().having(
          (e) => e.message,
          'message',
          contains('Page 99 is out of range'),
        )),
      );
    });
  });
}
