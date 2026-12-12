import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:universal_print/models/print_job_options.dart';
import 'package:universal_print/services/ipp_service.dart';

void main() {
  test('Creates IPP/1.1 Get-Printer-Attributes request', () {
    final request = IppService.buildRequest(
      operation: 0x000B,
      printerUri: Uri.parse('ipp://192.168.1.50:631/ipp/print'),
      requestId: 5,
      requestedAttributes: ['printer-name', 'document-format-supported'],
    );
    expect(request.take(8).toList(), [1, 1, 0, 11, 0, 0, 0, 5]);
    expect(request.last, 3);
    expect(String.fromCharCodes(request), contains('printer-uri'));
    expect(String.fromCharCodes(request), contains('requested-attributes'));
  });

  test('Parses successful IPP response and integer job-id', () {
    final data = Uint8List.fromList([
      1, 1, 0, 0, 0, 0, 0, 3,
      2, // job-attributes-tag
      0x21, 0, 6, ...'job-id'.codeUnits, 0, 4, 0, 0, 0, 42,
      3, // end-of-attributes
    ]);
    final reply = IppService.parseReply(data);
    expect(reply.isSuccessful, true);
    expect(reply.requestId, 3);
    expect(reply.jobId, '42');
  });

  test('Does not treat client error as a successful job', () {
    final reply = IppService.parseReply(Uint8List.fromList([1, 1, 4, 11, 0, 0, 0, 1, 3]));
    expect(reply.isSuccessful, false);
  });

  test('Encodes IPP job template attributes for copies, landscape, and page ranges', () {
    final docBytes = Uint8List.fromList('%PDF-1.4'.codeUnits);
    final request = IppService.buildRequest(
      operation: 0x0002,
      printerUri: Uri.parse('ipp://192.168.1.50:631/ipp/print'),
      requestId: 7,
      documentFormat: 'application/pdf',
      jobName: 'Report',
      document: docBytes,
      options: const PrintJobOptions(
        copies: 3,
        landscape: true,
        pageRange: '1-2, 5',
      ),
    );
    final text = String.fromCharCodes(request);
    expect(request.contains(0x02), isTrue); // job-attributes-tag
    expect(text, contains('copies'));
    expect(text, contains('orientation-requested'));
    expect(text, contains('page-ranges'));
    expect(request.sublist(request.length - docBytes.length), docBytes);
  });
}
