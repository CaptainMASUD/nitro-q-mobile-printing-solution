import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import '../models/print_job_options.dart';
import '../models/printer_device.dart';

/// A minimal, standards-based IPP/1.1 implementation.
///
/// Supports Get-Printer-Attributes and Print-Job with application/pdf.
/// It DOES NOT assume every IPP printer accepts PDF; call [probe] first.
class IppService {
  static const int _getPrinterAttributes = 0x000B;
  static const int _printJob = 0x0002;
  static const int _operationAttributes = 0x01;
  static const int _jobAttributes = 0x02;
  static const int _endOfAttributes = 0x03;

  static Uint8List buildRequest({
    required int operation,
    required Uri printerUri,
    required int requestId,
    String? documentFormat,
    String? jobName,
    List<String> requestedAttributes = const [],
    Uint8List? document,
    PrintJobOptions options = const PrintJobOptions(),
  }) {
    final b = BytesBuilder(copy: false);
    b.add([1, 1]); // IPP 1.1
    _writeShort(b, operation);
    _writeInt(b, requestId);
    b.addByte(_operationAttributes);
    _attribute(b, 0x47, 'attributes-charset', 'utf-8');
    _attribute(b, 0x48, 'attributes-natural-language', 'en');
    _attribute(b, 0x45, 'printer-uri', printerUri.toString());
    if (documentFormat != null) {
      _attribute(b, 0x49, 'document-format', documentFormat);
    }
    if (jobName != null) {
      _attribute(b, 0x42, 'job-name', jobName);
    }
    if (document != null) {
      _attribute(b, 0x42, 'requesting-user-name', 'universal-print');
    }
    for (var i = 0; i < requestedAttributes.length; i++) {
      _attribute(b, 0x44, i == 0 ? 'requested-attributes' : '', requestedAttributes[i]);
    }

    final hasCopies = document != null && options.copies > 1;
    final hasLandscape = document != null && options.landscape;
    final pageSpans = document != null && !options.isAllPages
        ? PrintJobOptions.parsePageRange(options.pageRange)
        : null;
    final hasPageRanges = pageSpans != null && pageSpans.isNotEmpty;

    if (hasCopies || hasLandscape || hasPageRanges) {
      b.addByte(_jobAttributes);
      if (hasCopies) {
        _intAttribute(b, 0x21, 'copies', options.copies);
      }
      if (hasLandscape) {
        _intAttribute(b, 0x23, 'orientation-requested', 4);
      }
      if (hasPageRanges) {
        for (var i = 0; i < pageSpans.length; i++) {
          _rangeAttribute(
            b,
            i == 0 ? 'page-ranges' : '',
            pageSpans[i].start,
            pageSpans[i].end,
          );
        }
      }
    }

    b.addByte(_endOfAttributes);
    if (document != null) b.add(document);
    return b.takeBytes();
  }

  static void _attribute(BytesBuilder b, int tag, String key, String value) {
    final name = Uint8List.fromList(key.codeUnits);
    final bytes = Uint8List.fromList(value.codeUnits);
    b.addByte(tag);
    _writeShort(b, name.length);
    b.add(name);
    _writeShort(b, bytes.length);
    b.add(bytes);
  }

  static void _intAttribute(BytesBuilder b, int tag, String key, int value) {
    final name = Uint8List.fromList(key.codeUnits);
    b.addByte(tag);
    _writeShort(b, name.length);
    b.add(name);
    _writeShort(b, 4);
    _writeInt(b, value);
  }

  static void _rangeAttribute(BytesBuilder b, String key, int start, int end) {
    final name = Uint8List.fromList(key.codeUnits);
    b.addByte(0x33);
    _writeShort(b, name.length);
    b.add(name);
    _writeShort(b, 8);
    _writeInt(b, start);
    _writeInt(b, end);
  }

  static void _writeShort(BytesBuilder b, int n) =>
      b.add([(n >> 8) & 255, n & 255]);

  static void _writeInt(BytesBuilder b, int n) => b.add([
        (n >> 24) & 255,
        (n >> 16) & 255,
        (n >> 8) & 255,
        n & 255,
      ]);

  static IppReply parseReply(Uint8List data) {
    if (data.length < 9) throw const FormatException('Invalid IPP response');
    final status = (data[2] << 8) | data[3];
    final requestId = (data[4] << 24) |
        (data[5] << 16) |
        (data[6] << 8) |
        data[7];
    final values = <String, List<String>>{};
    var pos = 8;
    String? lastName;
    while (pos < data.length) {
      final tag = data[pos++];
      if (tag == 3) break;
      if (tag <= 0x0f) {
        lastName = null;
        continue;
      }
      if (pos + 2 > data.length) break;
      final nameLen = (data[pos] << 8) | data[pos + 1];
      pos += 2;
      if (pos + nameLen + 2 > data.length) break;
      String name;
      if (nameLen > 0) {
        name = String.fromCharCodes(data.sublist(pos, pos + nameLen));
        lastName = name;
      } else {
        name = lastName ?? '';
      }
      pos += nameLen;
      final valueLen = (data[pos] << 8) | data[pos + 1];
      pos += 2;
      if (pos + valueLen > data.length) break;
      if (name.isNotEmpty) {
        final bytes = data.sublist(pos, pos + valueLen);
        final value = tag == 0x21 && bytes.length == 4
            ? ((bytes[0] << 24) |
                    (bytes[1] << 16) |
                    (bytes[2] << 8) |
                    bytes[3])
                .toString()
            : String.fromCharCodes(bytes);
        values.putIfAbsent(name, () => []).add(value);
      }
      pos += valueLen;
    }
    return IppReply(status: status, requestId: requestId, attributes: values);
  }

  Future<IppReply> _request(PrinterDevice printer, Uint8List body) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 6);
    try {
      final request = await client.postUrl(printer.httpUri).timeout(
            const Duration(seconds: 8),
          );
      request.headers.set('Content-Type', 'application/ipp');
      request.headers.set('Accept', 'application/ipp');
      request.contentLength = body.length;
      request.add(body);
      final response = await request.close().timeout(const Duration(seconds: 20));
      if (response.statusCode != 200) {
        throw HttpException('Printer HTTP ${response.statusCode}', uri: printer.httpUri);
      }
      final data = await response.fold<BytesBuilder>(
        BytesBuilder(copy: false),
        (builder, part) {
          if (builder.length + part.length > 1024 * 1024) {
            throw const FormatException('IPP reply too large');
          }
          return builder..add(part);
        },
      );
      return parseReply(data.takeBytes());
    } on HandshakeException {
      throw Exception('TLS certificate rejected. Use a trusted printer certificate.');
    } on SocketException {
      throw Exception('Cannot reach printer. Check Wi-Fi, IP address and port.');
    } on TimeoutException {
      throw Exception('Printer connection timed out.');
    } finally {
      client.close(force: true);
    }
  }

  Future<PrinterCapability> probe(PrinterDevice printer) async {
    final reply = await _request(
      printer,
      buildRequest(
        operation: _getPrinterAttributes,
        printerUri: printer.uri,
        requestId: 10,
        requestedAttributes: [
          'printer-name',
          'printer-state',
          'document-format-supported',
          'printer-state-reasons',
        ],
      ),
    );
    if (!reply.isSuccessful) {
      throw Exception('Printer returned IPP error 0x${reply.status.toRadixString(16)}');
    }
    final formats = reply.attributes['document-format-supported'] ?? [];
    return PrinterCapability(
      displayName: reply.attributes['printer-name']?.firstOrNull ?? printer.name,
      acceptsPdf: formats.contains('application/pdf'),
      supportedFormats: formats,
      state: reply.attributes['printer-state']?.firstOrNull ?? 'unknown',
    );
  }

  Future<IppReply> printPdf(
    PrinterDevice printer,
    Uint8List pdfBytes,
    String jobName, {
    PrintJobOptions options = const PrintJobOptions(),
  }) async {
    if (pdfBytes.isEmpty) throw ArgumentError('PDF cannot be empty');
    final capability = await probe(printer);
    if (!capability.acceptsPdf) {
      throw UnsupportedError(
        'This printer does not advertise application/pdf via IPP. '
        'Use Android system printing or a compatible print service instead.',
      );
    }
    final response = await _request(
      printer,
      buildRequest(
        operation: _printJob,
        printerUri: printer.uri,
        requestId: DateTime.now().millisecondsSinceEpoch & 0x7fffffff,
        documentFormat: 'application/pdf',
        jobName: jobName,
        document: pdfBytes,
        options: options,
      ),
    );
    if (!response.isSuccessful) {
      throw Exception('Printer rejected job: IPP status 0x${response.status.toRadixString(16)}');
    }
    return response;
  }
}

class IppReply {
  const IppReply({
    required this.status,
    required this.requestId,
    required this.attributes,
  });

  final int status;
  final int requestId;
  final Map<String, List<String>> attributes;

  bool get isSuccessful => status >= 0x0000 && status <= 0x00ff;
  String? get jobId => attributes['job-id']?.firstOrNull;
}

class PrinterCapability {
  const PrinterCapability({
    required this.displayName,
    required this.acceptsPdf,
    required this.supportedFormats,
    required this.state,
  });
  final String displayName;
  final bool acceptsPdf;
  final List<String> supportedFormats;
  final String state;
}
