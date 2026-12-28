import 'dart:convert';
import 'dart:typed_data';
import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:universal_print/models/print_job_options.dart';
import 'package:universal_print/services/document_service.dart';
import 'package:universal_print/services/excel_layout_planner.dart';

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

    test('extractXlsxSheets handles case-insensitive ZIP paths, relative targets, dates, and inline strings', () {
      final archive = Archive();
      void addXml(String path, String xml) {
        final b = utf8.encode(xml);
        archive.addFile(ArchiveFile(path, b.length, b));
      }

      addXml(
        'xl/Workbook.xml',
        '<?xml version="1.0" encoding="UTF-8"?>'
        '<workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" '
        'xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">'
        '<sheets><sheet name="Sales" sheetId="1" r:id="rId1"/></sheets>'
        '</workbook>',
      );
      addXml(
        'xl/_rels/workbook.xml.rels',
        '<?xml version="1.0" encoding="UTF-8"?>'
        '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
        '<Relationship Id="rId1" Target="../xl/worksheets/sheet1.xml"/>'
        '</Relationships>',
      );
      addXml(
        'xl/SharedStrings.xml',
        '<?xml version="1.0" encoding="UTF-8"?>'
        '<sst xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">'
        '<si><t>Item</t></si>'
        '<si><t>Date</t></si>'
        '</sst>',
      );
      addXml(
        'xl/styles.xml',
        '<?xml version="1.0" encoding="UTF-8"?>'
        '<styleSheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">'
        '<cellXfs count="2">'
        '<xf numFmtId="0"/>'
        '<xf numFmtId="14"/>'
        '</cellXfs>'
        '</styleSheet>',
      );
      addXml(
        'xl/worksheets/sheet1.xml',
        '<?xml version="1.0" encoding="UTF-8"?>'
        '<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">'
        '<sheetData>'
        '<row r="1"><c r="A1" t="s"><v>0</v></c><c r="B1" t="s"><v>1</v></c><c r="C1" t="inlineStr"><is><t>Active</t></is></c></row>'
        '<row r="2"><c r="A2" t="str"><v>Widget</v></c><c r="B2" s="1"><v>46379</v></c><c r="C2" t="b"><v>1</v></c></row>'
        '</sheetData>'
        '</worksheet>',
      );

      final bytes = Uint8List.fromList(ZipEncoder().encode(archive));
      final sheets = DocumentService.extractXlsxSheets(bytes);
      expect(sheets.length, 1);
      expect(sheets.first.name, 'Sales');
      expect(sheets.first.rows[0], ['Item', 'Date', 'Active']);
      expect(sheets.first.rows[1], ['Widget', '2026-12-23', 'TRUE']);
    });

    test('extractXlsxSheets rejects legacy binary OLE/xls header clearly', () {
      final oleBytes = Uint8List.fromList([0xD0, 0xCF, 0x11, 0xE0, 0xA1, 0xB1]);
      expect(
        () => DocumentService.extractXlsxSheets(oleBytes),
        throwsA(isA<FormatException>().having(
          (e) => e.message,
          'message',
          contains('Legacy binary (.xls)'),
        )),
      );
    });

    test('preparePdf renders wide & multi-page XLSX (>20 pages) without crashing', () async {
      final archive = Archive();
      void addXml(String path, String xml) {
        final b = utf8.encode(xml);
        archive.addFile(ArchiveFile(path, b.length, b));
      }

      addXml(
        'xl/workbook.xml',
        '<workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" '
        'xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">'
        '<sheets><sheet name="BigLedger" sheetId="1" r:id="rId1"/></sheets></workbook>',
      );
      addXml(
        'xl/_rels/workbook.xml.rels',
        '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
        '<Relationship Id="rId1" Target="worksheets/sheet1.xml"/></Relationships>',
      );

      final rowsXml = StringBuffer();
      rowsXml.write('<row r="1">');
      for (var c = 0; c < 14; c++) {
        final col = ExcelLayoutPlanner.columnLabel(c);
        rowsXml.write('<c r="${col}1" t="inlineStr"><is><t>Header_$col</t></is></c>');
      }
      rowsXml.write('</row>');

      for (var r = 2; r <= 750; r++) {
        rowsXml.write('<row r="$r">');
        for (var c = 0; c < 14; c++) {
          final col = ExcelLayoutPlanner.columnLabel(c);
          final val = c == 0
              ? 'https://example.com/very_long_unspaced_invoice_identifier_token_1234567890_$r'
              : 'Val_${r}_$c • €';
          rowsXml.write('<c r="$col$r" t="inlineStr"><is><t>$val</t></is></c>');
        }
        rowsXml.write('</row>');
      }

      addXml(
        'xl/worksheets/sheet1.xml',
        '<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">'
        '<sheetData>$rowsXml</sheetData></worksheet>',
      );

      final doc = SelectedDocument(
        name: 'ledger.xlsx',
        bytes: Uint8List.fromList(ZipEncoder().encode(archive)),
      );
      final docService = DocumentService();
      final prepared = await docService.preparePdf(
        doc,
        options: const PrintJobOptions(),
        forPreview: true,
      );
      expect(prepared.pageCount, greaterThan(20));
      expect(ascii.decode(prepared.bytes.sublist(0, 5)), '%PDF-');

      final planPortrait = ExcelLayoutPlanner.plan(
        DocumentService.extractXlsxSheets(doc.bytes).first,
        options: const PrintJobOptions(landscape: false),
      );
      final planLandscape = ExcelLayoutPlanner.plan(
        DocumentService.extractXlsxSheets(doc.bytes).first,
        options: const PrintJobOptions(landscape: true),
      );
      expect(planPortrait.horizontalCutAfterCols, isNotEmpty);
      expect(planLandscape.pagesWide, lessThanOrEqualTo(planPortrait.pagesWide));
    });

    test('extractCsvSheets and preparePdf convert CSV into multi-column table PDF', () async {
      const csv = 'Name,Role,Note\n"Alam, Masud",Engineer,"Uses ""A4"" paper"\nSara,Designer,Ready';
      final sheets = DocumentService.extractCsvSheets(csv);
      expect(sheets.first.rows.length, 3);
      expect(sheets.first.rows[1], ['Alam, Masud', 'Engineer', 'Uses "A4" paper']);

      final docService = DocumentService();
      final prepared = await docService.preparePdf(
        SelectedDocument(name: 'team.csv', bytes: Uint8List.fromList(utf8.encode(csv))),
      );
      expect(prepared.pageCount, 1);
      expect(ascii.decode(prepared.bytes.sublist(0, 5)), '%PDF-');
    });

    test('preparePdf renders Bengali spreadsheet as bordered table when shaped fallback is enabled', () async {
      const csv = 'পণ্য,পরিমাণ,মোট\nকাগজ,১০,৫০০৳\nকালি,২,১২০০৳';
      final docService = DocumentService(enableShapedFallback: true);
      final prepared = await docService.preparePdf(
        SelectedDocument(
          name: 'bengali_sheet.csv',
          bytes: Uint8List.fromList(utf8.encode(csv)),
        ),
      );
      expect(prepared.pageCount, 1);
      expect(ascii.decode(prepared.bytes.sublist(0, 5)), '%PDF-');
    });

    test('extractXlsxSheets falls back to formula text when cached <v> is absent', () {
      final archive = Archive();
      void addXml(String path, String xml) {
        final b = utf8.encode(xml);
        archive.addFile(ArchiveFile(path, b.length, b));
      }

      addXml(
        'xl/workbook.xml',
        '<workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" '
        'xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">'
        '<sheets><sheet name="Calc" sheetId="1" r:id="rId1"/></sheets></workbook>',
      );
      addXml(
        'xl/_rels/workbook.xml.rels',
        '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
        '<Relationship Id="rId1" Target="worksheets/sheet1.xml"/></Relationships>',
      );
      addXml(
        'xl/worksheets/sheet1.xml',
        '<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">'
        '<sheetData>'
        '<row r="1"><c r="A1" t="inlineStr"><is><t>Total</t></is></c><c r="B1"><f>SUM(B2:B5)</f></c></row>'
        '</sheetData></worksheet>',
      );

      final sheets = DocumentService.extractXlsxSheets(
        Uint8List.fromList(ZipEncoder().encode(archive)),
      );
      expect(sheets.first.rows.first, ['Total', '=SUM(B2:B5)']);
    });

    test('extractDocxImages and preparePdf include embedded word/media images cleanly', () async {
      final tinyPng = Uint8List.fromList([
        0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00, 0x00, 0x0D,
        0x49, 0x48, 0x44, 0x52, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
        0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4, 0x89, 0x00, 0x00, 0x00,
        0x0A, 0x49, 0x44, 0x41, 0x54, 0x78, 0x9C, 0x63, 0x00, 0x01, 0x00, 0x00,
        0x05, 0x00, 0x01, 0x0D, 0x0A, 0x2D, 0xB4, 0x00, 0x00, 0x00, 0x00, 0x49,
        0x45, 0x4E, 0x44, 0xAE, 0x42, 0x60, 0x82,
      ]);

      final archive = Archive();
      final docXml = utf8.encode(
        '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">'
        '<w:body><w:p><w:r><w:t>Document with signature image</w:t></w:r></w:p></w:body>'
        '</w:document>',
      );
      archive.addFile(ArchiveFile('word/document.xml', docXml.length, docXml));
      archive.addFile(ArchiveFile('word/media/image1.png', tinyPng.length, tinyPng));

      final docxBytes = Uint8List.fromList(ZipEncoder().encode(archive));
      final images = DocumentService.extractDocxImages(docxBytes);
      expect(images.length, 1);

      final docService = DocumentService();
      final prepared = await docService.preparePdf(
        SelectedDocument(name: 'signed.docx', bytes: docxBytes),
      );
      expect(prepared.pageCount, 2);
      expect(ascii.decode(prepared.bytes.sublist(0, 5)), '%PDF-');
    });

    test('extractRtfText and preparePdf convert RTF files cleanly while skipping header tables', () async {
      const rtf = r'{\rtf1\ansi\deff0{\fonttbl{\f0 Arial;}}{\colortbl;\red0\green0\blue0;}{\*\generator NitroQ}'
          r'Invoice\par Item\tab Total\par Masud\rquote s Order \endash  Done\u8364?\par}';
      final text = DocumentService.extractRtfText(rtf);
      expect(text, contains('Invoice'));
      expect(text, contains('Item    Total'));
      expect(text, contains("Masud's Order - Done€"));
      expect(text, isNot(contains('Arial')));
      expect(text, isNot(contains('NitroQ')));

      final docService = DocumentService();
      final prepared = await docService.preparePdf(
        SelectedDocument(
          name: 'memo.rtf',
          bytes: Uint8List.fromList(utf8.encode(rtf)),
        ),
      );
      expect(prepared.pageCount, 1);
      expect(ascii.decode(prepared.bytes.sublist(0, 5)), '%PDF-');
    });

    test('extractDocText handles RTF, HTML, and ZIP/DOCX disguised as .doc', () async {
      final docService = DocumentService();

      // RTF saved as .doc
      const rtfDoc = r'{\rtf1\ansi Letterhead\par Body text}';
      final rtfPrep = await docService.preparePdf(
        SelectedDocument(
          name: 'offer.doc',
          bytes: Uint8List.fromList(utf8.encode(rtfDoc)),
        ),
      );
      expect(ascii.decode(rtfPrep.bytes.sublist(0, 5)), '%PDF-');
      expect(DocumentService.extractDocText(Uint8List.fromList(utf8.encode(rtfDoc))),
          contains('Letterhead'));

      // HTML saved as .doc
      const htmlDoc = '<html><body><h1>Notice</h1><p>Office opens at 9 AM.</p></body></html>';
      expect(DocumentService.extractDocText(Uint8List.fromList(utf8.encode(htmlDoc))),
          contains('Office opens at 9 AM.'));

      // DOCX ZIP saved as .doc
      final docxAsDoc = _createMockDocx('<w:p><w:r><w:t>Wrapped DOCX</w:t></w:r></w:p>');
      final zipPrep = await docService.preparePdf(
        SelectedDocument(name: 'wrapped.doc', bytes: docxAsDoc),
      );
      expect(ascii.decode(zipPrep.bytes.sublist(0, 5)), '%PDF-');
    });

    test('extractDocText parses pure OLE2 Word 97-2003 binary .doc via piece table and detects encryption', () async {
      Uint8List buildMockOle2WordDoc({
        required String text,
        bool encrypted = false,
      }) {
        // Build WordDocument stream (FIB >= 0x1AA bytes + text payload at 0x200)
        final textBytes = utf8.encode(text); // ASCII / single-byte CP1252 test text
        const textOffset = 0x200;
        final wordDoc = Uint8List(512 + textBytes.length);
        final wdData = ByteData.view(wordDoc.buffer);
        wdData.setUint16(0x00, 0xA5EC, Endian.little); // wIdent Word 97-2003
        wdData.setUint16(0x0A, encrypted ? 0x0300 : 0x0200, Endian.little); // fWhichTblStm=1
        wdData.setUint32(0x4C, textBytes.length, Endian.little); // ccpText

        // Build 1Table PlcPcd Clx: clxt=2, lcb = 4 + 4 + 8 = 16, CP=[0, len], PCD(fc = (textOffset*2) | 0x40000000)
        final tableStream = Uint8List(21);
        final tblData = ByteData.view(tableStream.buffer);
        tableStream[0] = 0x02;
        tblData.setUint32(1, 16, Endian.little);
        tblData.setInt32(5, 0, Endian.little);
        tblData.setInt32(9, textBytes.length, Endian.little);
        tblData.setUint32(13 + 2, (textOffset * 2) | 0x40000000, Endian.little);

        wdData.setUint32(0x01A2, 0, Endian.little); // fcClx
        wdData.setUint32(0x01A6, tableStream.length, Endian.little); // lcbClx
        wordDoc.setRange(textOffset, textOffset + textBytes.length, textBytes);

        // Pack into minimal 512-byte sector OLE2 CFBF:
        // Sector 0: FAT
        // Sector 1: Directory (Root, WordDocument, 1Table)
        // Sector 2..(2+wdSec-1): WordDocument
        // Next sector: 1Table
        final wdSectors = (wordDoc.length + 511) ~/ 512;
        const tblSectors = 1;
        final totalSectors = 2 + wdSectors + tblSectors;
        final ole = Uint8List(512 + totalSectors * 512);
        final h = ByteData.view(ole.buffer);
        // Magic D0 CF 11 E0 A1 B1 1A E1
        ole.setRange(0, 8, [0xD0, 0xCF, 0x11, 0xE0, 0xA1, 0xB1, 0x1A, 0xE1]);
        h.setUint16(30, 9, Endian.little); // 512-byte sectors
        h.setUint32(44, 1, Endian.little); // 1 FAT sector
        h.setUint32(48, 1, Endian.little); // firstDirSector = 1
        h.setUint32(56, 4096, Endian.little); // miniCutoff
        h.setUint32(60, 0xFFFFFFFE, Endian.little); // no MiniFAT
        h.setUint32(68, 0xFFFFFFFE, Endian.little); // no extra DIFAT
        h.setUint32(76, 0, Endian.little); // FAT sector 0
        for (var i = 1; i < 109; i++) {
          h.setUint32(76 + i * 4, 0xFFFFFFFF, Endian.little);
        }

        // Write FAT in sector 0 (offset 512)
        final fatOff = 512;
        h.setUint32(fatOff + 0 * 4, 0xFFFFFFFD, Endian.little); // FATSEC
        h.setUint32(fatOff + 1 * 4, 0xFFFFFFFE, Endian.little); // Dir end
        for (var s = 0; s < wdSectors; s++) {
          final secId = 2 + s;
          final next = s == wdSectors - 1 ? 0xFFFFFFFE : secId + 1;
          h.setUint32(fatOff + secId * 4, next, Endian.little);
        }
        final tblStartSec = 2 + wdSectors;
        h.setUint32(fatOff + tblStartSec * 4, 0xFFFFFFFE, Endian.little);

        // Write Directory entries in sector 1 (offset 1024)
        void writeDirEntry(int index, String name, int type, int startSec, int size) {
          final off = 1024 + index * 128;
          final units = name.codeUnits;
          for (var c = 0; c < units.length; c++) {
            h.setUint16(off + c * 2, units[c], Endian.little);
          }
          h.setUint16(off + units.length * 2, 0, Endian.little);
          h.setUint16(off + 64, (units.length + 1) * 2, Endian.little);
          ole[off + 66] = type;
          h.setUint32(off + 116, startSec, Endian.little);
          h.setUint32(off + 120, size, Endian.little);
        }

        writeDirEntry(0, 'Root Entry', 5, 0xFFFFFFFE, 0);
        writeDirEntry(1, 'WordDocument', 2, 2, wordDoc.length);
        writeDirEntry(2, '1Table', 2, tblStartSec, tableStream.length);

        ole.setRange(512 + 2 * 512, 512 + 2 * 512 + wordDoc.length, wordDoc);
        ole.setRange(
          512 + tblStartSec * 512,
          512 + tblStartSec * 512 + tableStream.length,
          tableStream,
        );
        return ole;
      }

      final validOleDoc = buildMockOle2WordDoc(
        text: 'NitroQ Binary DOC\rSecond Paragraph\rCell A\x07Cell B\x07\r',
      );
      final extracted = DocumentService.extractDocText(validOleDoc);
      expect(extracted, contains('NitroQ Binary DOC'));
      expect(extracted, contains('Second Paragraph'));
      expect(extracted, contains('Cell A  |  Cell B'));

      final docService = DocumentService();
      final prepared = await docService.preparePdf(
        SelectedDocument(name: 'legacy.doc', bytes: validOleDoc),
      );
      expect(prepared.pageCount, 1);
      expect(ascii.decode(prepared.bytes.sublist(0, 5)), '%PDF-');

      final encryptedOleDoc = buildMockOle2WordDoc(
        text: 'Secret',
        encrypted: true,
      );
      expect(
        () => DocumentService.extractDocText(encryptedOleDoc),
        throwsA(isA<FormatException>().having(
          (e) => e.message,
          'message',
          contains('password-protected'),
        )),
      );
    });

    test('extractDocxBlocks preserves headings, lists, and bordered tables + renders valid PDF', () async {
      final docxBytes = _createMockDocx('''
        <w:p>
          <w:pPr><w:pStyle w:val="Heading1"/></w:pPr>
          <w:r><w:t>Monthly Invoice</w:t></w:r>
        </w:p>
        <w:p>
          <w:pPr><w:numPr><w:ilvl w:val="0"/><w:numId w:val="1"/></w:numPr></w:pPr>
          <w:r><w:t>Prepared for NitroQ</w:t></w:r>
        </w:p>
        <w:tbl>
          <w:tblGrid><w:gridCol w:w="4000"/><w:gridCol w:w="2000"/><w:gridCol w:w="2000"/></w:tblGrid>
          <w:tr>
            <w:tc><w:p><w:r><w:t>Item</w:t></w:r></w:p></w:tc>
            <w:tc><w:p><w:r><w:t>Qty</w:t></w:r></w:p></w:tc>
            <w:tc><w:p><w:r><w:t>Total</w:t></w:r></w:p></w:tc>
          </w:tr>
          <w:tr>
            <w:tc><w:p><w:r><w:t>Cotton Yarn</w:t></w:r></w:p></w:tc>
            <w:tc><w:p><w:r><w:t>12</w:t></w:r></w:p></w:tc>
            <w:tc><w:p><w:r><w:t>2400</w:t></w:r></w:p></w:tc>
          </w:tr>
        </w:tbl>
      ''');

      final blocks = DocumentService.extractDocxBlocks(docxBytes);
      expect(blocks.length, 3);
      expect(blocks[0], isA<DocParagraphBlock>());
      expect((blocks[0] as DocParagraphBlock).isHeading, isTrue);
      expect((blocks[1] as DocParagraphBlock).isListItem, isTrue);
      expect(blocks[2], isA<DocTableBlock>());
      final tbl = blocks[2] as DocTableBlock;
      expect(tbl.rows, [
        ['Item', 'Qty', 'Total'],
        ['Cotton Yarn', '12', '2400'],
      ]);
      expect(tbl.columnWeightHints, [4000, 2000, 2000]);

      final docService = DocumentService();
      final prepared = await docService.preparePdf(
        SelectedDocument(name: 'invoice.docx', bytes: docxBytes),
      );
      expect(prepared.pageCount, 1);
      expect(ascii.decode(prepared.bytes.sublist(0, 5)), '%PDF-');
    });

    test('extractRtfBlocks and extractHtmlBlocks parse structured tables into PDFs', () async {
      const rtfDoc = r'{\rtf1\ansi {\fs32 Report Title}\par \trowd Name\cell Amount\cell\row\trowd Paper\cell 500\cell\row\pard Closing Note\par}';
      final rtfBlocks = DocumentService.extractRtfBlocks(rtfDoc);
      expect(rtfBlocks.any((b) => b is DocTableBlock), isTrue);
      final rtfTable = rtfBlocks.whereType<DocTableBlock>().first;
      expect(rtfTable.rows, [
        ['Name', 'Amount'],
        ['Paper', '500'],
      ]);

      const htmlDoc = '<html><body><h1>Summary</h1><table><tr><th>Dept</th><th>Count</th></tr><tr><td>IT</td><td>8</td></tr></table><p>End</p></body></html>';
      final htmlBlocks = DocumentService.extractHtmlBlocks(htmlDoc);
      expect(htmlBlocks.any((b) => b is DocTableBlock), isTrue);
      final htmlTable = htmlBlocks.whereType<DocTableBlock>().first;
      expect(htmlTable.rows, [
        ['Dept', 'Count'],
        ['IT', '8'],
      ]);

      final service = DocumentService();
      final rtfPdf = await service.preparePdf(
        SelectedDocument(name: 'report.rtf', bytes: Uint8List.fromList(utf8.encode(rtfDoc))),
      );
      final htmlPdf = await service.preparePdf(
        SelectedDocument(name: 'summary.html', bytes: Uint8List.fromList(utf8.encode(htmlDoc))),
      );
      expect(ascii.decode(rtfPdf.bytes.sublist(0, 5)), '%PDF-');
      expect(ascii.decode(htmlPdf.bytes.sublist(0, 5)), '%PDF-');
    });

    test('preparePdf renders Bengali DOCX bordered tables via shaped fallback', () async {
      final docxBytes = _createMockDocx('''
        <w:p><w:r><w:t>বেতন তালিকা</w:t></w:r></w:p>
        <w:tbl>
          <w:tr>
            <w:tc><w:p><w:r><w:t>নাম</w:t></w:r></w:p></w:tc>
            <w:tc><w:p><w:r><w:t>পদবী</w:t></w:r></w:p></w:tc>
          </w:tr>
          <w:tr>
            <w:tc><w:p><w:r><w:t>মাসুদ</w:t></w:r></w:p></w:tc>
            <w:tc><w:p><w:r><w:t>অফিসার</w:t></w:r></w:p></w:tc>
          </w:tr>
        </w:tbl>
      ''');

      final service = DocumentService(enableShapedFallback: true);
      final prepared = await service.preparePdf(
        SelectedDocument(name: 'salary_bn.docx', bytes: docxBytes),
      );
      expect(prepared.pageCount, greaterThanOrEqualTo(1));
      expect(ascii.decode(prepared.bytes.sublist(0, 5)), '%PDF-');
    });
  });
}
