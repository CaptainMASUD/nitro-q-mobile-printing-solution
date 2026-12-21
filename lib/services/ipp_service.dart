import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import '../models/print_job_options.dart';
import '../models/printer_device.dart';
import '../models/printer_health.dart';

/// A minimal, standards-based IPP/1.1 implementation.
///
/// Supports Get-Printer-Attributes and Print-Job with application/pdf.
/// It DOES NOT assume every IPP printer accepts PDF; call [probe] first.
class IppService {
  static const int _getPrinterAttributes = 0x000B;
  static const int _printJob = 0x0002;
  static const int _cancelJob = 0x0008;
  static const int _getJobAttributes = 0x0009;
  static const int _holdJob = 0x000C;
  static const int _releaseJob = 0x000D;
  static const int _operationAttributes = 0x01;
  static const int _jobAttributes = 0x02;
  static const int _endOfAttributes = 0x03;

  static Uint8List buildRequest({
    required int operation,
    required Uri printerUri,
    required int requestId,
    int? jobId,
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
    if (jobId != null) {
      _intAttribute(b, 0x21, 'job-id', jobId);
    }
    if (documentFormat != null) {
      _attribute(b, 0x49, 'document-format', documentFormat);
    }
    if (jobName != null) {
      _attribute(b, 0x42, 'job-name', jobName);
    }
    if (document != null || jobId != null) {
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
        String value;
        if ((tag == 0x21 || tag == 0x23) && bytes.length == 4) {
          final rawInt = (bytes[0] << 24) |
              (bytes[1] << 16) |
              (bytes[2] << 8) |
              bytes[3];
          final signed = (rawInt & 0x80000000) != 0
              ? rawInt - 0x100000000
              : rawInt;
          value = signed.toString();
        } else if (tag == 0x22 && bytes.length == 1) {
          value = bytes[0] != 0 ? 'true' : 'false';
        } else {
          value = String.fromCharCodes(bytes);
        }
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
          'operations-supported',
          'color-supported',
          'sides-supported',
          'media-supported',
          'queued-job-count',
          'marker-names',
          'marker-levels',
          'marker-high-levels',
          'marker-colors',
          'marker-types',
        ],
      ),
    );
    if (!reply.isSuccessful) {
      throw Exception('Printer returned IPP error 0x${reply.status.toRadixString(16)}');
    }
    final formats = reply.attributes['document-format-supported'] ?? [];
    final opsRaw = reply.attributes['operations-supported'] ?? const [];
    final ops = <int>{};
    for (final item in opsRaw) {
      final parsed = int.tryParse(item);
      if (parsed != null) ops.add(parsed);
    }
    final rawState = reply.attributes['printer-state']?.firstOrNull ?? 'unknown';
    final stateLabel = switch (rawState) {
      '3' => 'idle',
      '4' => 'processing',
      '5' => 'stopped',
      _ => rawState,
    };

    final colorRaw = reply.attributes['color-supported']?.firstOrNull;
    final supportsColor = colorRaw == null ? null : colorRaw == 'true';

    final sides = reply.attributes['sides-supported'] ?? const [];
    final bool? supportsDuplex = sides.isEmpty
        ? null
        : sides.any((s) => s.toLowerCase().contains('two-sided'));

    final mediaRaw = reply.attributes['media-supported'] ?? const [];
    final papers = <String>[];
    final seenPaper = <String>{};
    for (final m in mediaRaw) {
      final l = m.toLowerCase();
      if ((l.contains('a4') || l == 'iso_a4_210x297mm') && seenPaper.add('A4')) {
        papers.add('A4');
      } else if ((l.contains('letter') || l == 'na_letter_8.5x11in') &&
          seenPaper.add('Letter')) {
        papers.add('Letter');
      } else if ((l.contains('legal') || l == 'na_legal_8.5x14in') &&
          seenPaper.add('Legal')) {
        papers.add('Legal');
      }
    }

    final reasons = reply.attributes['printer-state-reasons'] ?? const [];
    final reasonStr = reasons.join(',').toLowerCase();
    final hasJam = reasonStr.contains('media-jam') || reasonStr.contains('jam');
    final isPaperOut =
        reasonStr.contains('media-empty') || reasonStr.contains('media-needed');
    final isDoorOpen =
        reasonStr.contains('cover-open') ||
        reasonStr.contains('door-open') ||
        reasonStr.contains('interlock-open');
    final isTonerLow =
        reasonStr.contains('toner-low') ||
        reasonStr.contains('marker-supply-low') ||
        reasonStr.contains('ink-low');
    final isNoToner =
        reasonStr.contains('toner-empty') ||
        reasonStr.contains('marker-supply-empty') ||
        reasonStr.contains('ink-empty');

    final markerNames = reply.attributes['marker-names'] ?? const [];
    final markerLevels = reply.attributes['marker-levels'] ?? const [];
    final markerHighs = reply.attributes['marker-high-levels'] ?? const [];
    final markerColors = reply.attributes['marker-colors'] ?? const [];
    final markerTypes = reply.attributes['marker-types'] ?? const [];

    final supplies = <SupplyLevel>[];
    final count = [
      markerNames.length,
      markerLevels.length,
    ].reduce((a, b) => a > b ? a : b);
    for (var i = 0; i < count; i++) {
      final name = i < markerNames.length && markerNames[i].trim().isNotEmpty
          ? markerNames[i].trim()
          : 'Cartridge ${i + 1}';
      final rawLevel = i < markerLevels.length ? int.tryParse(markerLevels[i]) : null;
      final high = i < markerHighs.length ? int.tryParse(markerHighs[i]) : null;
      int? pct;
      String? note;
      if (rawLevel != null && rawLevel >= 0) {
        if (high != null && high > 0 && high != 100) {
          pct = ((rawLevel * 100) / high).round().clamp(0, 100);
        } else {
          pct = rawLevel.clamp(0, 100);
        }
        if (pct == 0) {
          note = 'Empty';
        } else if (pct <= 15) {
          note = 'Low';
        }
      } else if (rawLevel == -3) {
        note = 'OK';
      }
      supplies.add(SupplyLevel(
        name: name,
        type: i < markerTypes.length ? markerTypes[i] : 'supply',
        levelPercent: pct,
        colorHex: i < markerColors.length ? markerColors[i] : null,
        stateNote: note,
      ));
    }

    if (supplies.isEmpty && (isNoToner || isTonerLow)) {
      supplies.add(SupplyLevel(
        name: 'Ink / Toner',
        type: 'toner',
        stateNote: isNoToner ? 'Empty' : 'Low',
      ));
    }

    final queuedCount =
        int.tryParse(reply.attributes['queued-job-count']?.firstOrNull ?? '') ?? 0;

    return PrinterCapability(
      displayName: reply.attributes['printer-name']?.firstOrNull ?? printer.name,
      acceptsPdf: formats.contains('application/pdf'),
      supportedFormats: formats,
      state: stateLabel,
      supportedOperations: ops,
      supportsColor: supportsColor,
      supportsDuplex: supportsDuplex,
      supportedPaperSizes: papers,
      stateReasons: reasons,
      supplies: supplies,
      queuedJobCount: queuedCount,
      hasPaperJam: hasJam,
      isPaperOut: isPaperOut,
      isDoorOpen: isDoorOpen,
      isTonerLow: isTonerLow,
      isNoToner: isNoToner,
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

  Future<IppJobStatus?> getJobStatus(
    PrinterDevice printer,
    int jobId, {
    PrinterCapability? capability,
  }) async {
    if (jobId <= 0) return null;
    try {
      final reply = await _request(
        printer,
        buildRequest(
          operation: _getJobAttributes,
          printerUri: printer.uri,
          requestId: DateTime.now().millisecondsSinceEpoch & 0x7fffffff,
          jobId: jobId,
          requestedAttributes: const [
            'job-id',
            'job-state',
            'job-state-reasons',
            'job-impressions-completed',
            'job-impressions',
          ],
        ),
      );
      if (!reply.isSuccessful) {
        return null;
      }
      final rawState = int.tryParse(reply.attributes['job-state']?.firstOrNull ?? '') ?? 0;
      final pagesCompleted =
          int.tryParse(reply.attributes['job-impressions-completed']?.firstOrNull ?? '') ?? 0;
      final impressions =
          int.tryParse(reply.attributes['job-impressions']?.firstOrNull ?? '') ?? 0;
      final reasons =
          (reply.attributes['job-state-reasons'] ?? const []).join(', ');

      final status = switch (rawState) {
        3 => 'Queued',
        4 => 'Paused',
        5 => 'Printing',
        6 => 'Paused',
        7 => 'Cancelled',
        8 => 'Failed',
        9 => 'Completed',
        _ => 'Processing',
      };
      final isTerminal = rawState >= 7 && rawState <= 9;
      final isPaused = rawState == 4 || rawState == 6;
      final canPause = !isTerminal && !isPaused && (capability?.canHoldJob ?? false);
      final canResume = !isTerminal && isPaused && (capability?.canReleaseJob ?? false);
      final canCancel = !isTerminal && (capability?.canCancelJob ?? false);

      return IppJobStatus(
        jobId: jobId,
        status: status,
        jobStateCode: rawState,
        pagesPrinted: pagesCompleted,
        totalPages: impressions,
        confirmedPrinted: rawState == 9,
        isTerminal: isTerminal,
        hasError: rawState == 8,
        reasons: reasons,
        canPause: canPause,
        canResume: canResume,
        canCancel: canCancel,
      );
    } catch (_) {
      return null;
    }
  }

  Future<bool> cancelJob(PrinterDevice printer, int jobId) async {
    final reply = await _request(
      printer,
      buildRequest(
        operation: _cancelJob,
        printerUri: printer.uri,
        requestId: DateTime.now().millisecondsSinceEpoch & 0x7fffffff,
        jobId: jobId,
      ),
    );
    return reply.isSuccessful;
  }

  Future<bool> holdJob(PrinterDevice printer, int jobId) async {
    final reply = await _request(
      printer,
      buildRequest(
        operation: _holdJob,
        printerUri: printer.uri,
        requestId: DateTime.now().millisecondsSinceEpoch & 0x7fffffff,
        jobId: jobId,
      ),
    );
    return reply.isSuccessful;
  }

  Future<bool> releaseJob(PrinterDevice printer, int jobId) async {
    final reply = await _request(
      printer,
      buildRequest(
        operation: _releaseJob,
        printerUri: printer.uri,
        requestId: DateTime.now().millisecondsSinceEpoch & 0x7fffffff,
        jobId: jobId,
      ),
    );
    return reply.isSuccessful;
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

class IppJobStatus {
  const IppJobStatus({
    required this.jobId,
    required this.status,
    required this.jobStateCode,
    this.pagesPrinted = 0,
    this.totalPages = 0,
    this.confirmedPrinted = false,
    this.isTerminal = false,
    this.hasError = false,
    this.reasons = '',
    this.canPause = false,
    this.canResume = false,
    this.canCancel = false,
  });

  final int jobId;
  final String status;
  final int jobStateCode;
  final int pagesPrinted;
  final int totalPages;
  final bool confirmedPrinted;
  final bool isTerminal;
  final bool hasError;
  final String reasons;
  final bool canPause;
  final bool canResume;
  final bool canCancel;
}

class PrinterCapability {
  const PrinterCapability({
    required this.displayName,
    required this.acceptsPdf,
    required this.supportedFormats,
    required this.state,
    this.supportedOperations = const {},
    this.supportsColor,
    this.supportsDuplex,
    this.supportedPaperSizes = const [],
    this.stateReasons = const [],
    this.supplies = const [],
    this.queuedJobCount = 0,
    this.hasPaperJam = false,
    this.isPaperOut = false,
    this.isDoorOpen = false,
    this.isTonerLow = false,
    this.isNoToner = false,
  });

  final String displayName;
  final bool acceptsPdf;
  final List<String> supportedFormats;
  final String state;
  final Set<int> supportedOperations;
  final bool? supportsColor;
  final bool? supportsDuplex;
  final List<String> supportedPaperSizes;
  final List<String> stateReasons;
  final List<SupplyLevel> supplies;
  final int queuedJobCount;
  final bool hasPaperJam;
  final bool isPaperOut;
  final bool isDoorOpen;
  final bool isTonerLow;
  final bool isNoToner;

  bool get canCancelJob => supportedOperations.contains(0x0008);
  bool get canQueryJob => supportedOperations.contains(0x0009);
  bool get canHoldJob => supportedOperations.contains(0x000C);
  bool get canReleaseJob => supportedOperations.contains(0x000D);

  PrinterCapabilities toPrinterCapabilities() => PrinterCapabilities(
        supportsColor: supportsColor,
        supportsDuplex: supportsDuplex,
        supportedPaperSizes: supportedPaperSizes,
        acceptsPdf: acceptsPdf,
        canPauseJob: canHoldJob,
        canResumeJob: canReleaseJob,
        canCancelJob: canCancelJob,
        detectedAt: DateTime.now(),
      );

  PrinterLiveHealth toLiveHealth() {
    final faults = <String>[
      if (hasPaperJam) 'Paper jam detected on printer',
      if (isPaperOut) 'Paper tray is empty',
      if (isDoorOpen) 'Printer cover is open',
      if (isNoToner) 'Toner or ink cartridge is empty',
      if (isTonerLow && !isNoToner) 'Toner or ink is running low',
    ];
    final stopped = state.toLowerCase().contains('stopped') ||
        state.toLowerCase().contains('offline');
    final statusLabel = hasPaperJam
        ? 'Paper Jam'
        : (isPaperOut
            ? 'Paper Empty'
            : (isDoorOpen
                ? 'Door Open'
                : (stopped
                    ? 'Offline'
                    : (state.toLowerCase().contains('processing')
                        ? 'Printing'
                        : 'Ready'))));
    return PrinterLiveHealth(
      isOnline: !stopped && !hasPaperJam && !isPaperOut,
      statusLabel: statusLabel,
      activeJobs: queuedJobCount,
      hasPaperJam: hasPaperJam,
      isPaperOut: isPaperOut,
      isDoorOpen: isDoorOpen,
      isTonerLow: isTonerLow,
      isNoToner: isNoToner,
      supplies: supplies,
      faultMessages: faults,
      capabilities: toPrinterCapabilities(),
      lastChecked: DateTime.now(),
    );
  }
}
