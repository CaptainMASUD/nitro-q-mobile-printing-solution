import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:crypto/crypto.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import '../models/print_host.dart';
import '../models/print_job_options.dart';
import '../models/printer_device.dart';
import 'network_status_service.dart';

class WindowsPrinterInfo {
  const WindowsPrinterInfo({
    required this.name,
    this.shareName,
    required this.status,
    this.isDefault = false,
    this.driverName,
  });

  final String name;
  final String? shareName;
  final String status;
  final bool isDefault;
  final String? driverName;

  factory WindowsPrinterInfo.fromJson(Map<String, dynamic> json) =>
      WindowsPrinterInfo(
        name: json['name'] as String? ?? 'Unknown',
        shareName: json['shareName'] as String?,
        status: json['status'] as String? ?? 'Ready',
        isDefault: json['isDefault'] as bool? ?? false,
        driverName: json['driverName'] as String?,
      );

  Map<String, dynamic> toJson() => {
        'name': name,
        'shareName': shareName,
        'status': status,
        'isDefault': isDefault,
        'driverName': driverName,
      };
}

class ConnectorJobStatus {
  const ConnectorJobStatus({
    required this.jobId,
    required this.printer,
    required this.status,
    this.documentName = '',
    this.inSpooler = false,
    this.isTerminal = false,
    this.hasError = false,
    this.pagesPrinted = 0,
    this.totalPages = 0,
    this.message = '',
  });

  final int jobId;
  final String printer;
  final String status;
  final String documentName;
  final bool inSpooler;
  final bool isTerminal;
  final bool hasError;
  final int pagesPrinted;
  final int totalPages;
  final String message;

  factory ConnectorJobStatus.fromJson(Map<String, dynamic> map) {
    return ConnectorJobStatus(
      jobId: (map['jobId'] as num?)?.toInt() ?? 0,
      printer: (map['printer'] as String?) ?? '',
      status: (map['status'] as String?) ?? 'Unknown',
      documentName: (map['documentName'] as String?) ?? '',
      inSpooler: map['inSpooler'] == true,
      isTerminal: map['isTerminal'] == true,
      hasError: map['hasError'] == true,
      pagesPrinted: (map['pagesPrinted'] as num?)?.toInt() ?? 0,
      totalPages: (map['totalPages'] as num?)?.toInt() ?? 0,
      message: (map['message'] as String?) ?? '',
    );
  }
}

class ConnectorStatusResult {
  const ConnectorStatusResult({
    required this.isOnline,
    required this.message,
    this.printerStatus = 'Unknown',
    this.hostname,
    this.version,
    this.osInfo,
    this.latencyMs,
    this.isUnauthorized = false,
    this.printers = const [],
  });

  final bool isOnline;
  final String message;
  final String printerStatus;
  final String? hostname;
  final String? version;
  final String? osInfo;
  final int? latencyMs;
  final bool isUnauthorized;
  final List<WindowsPrinterInfo> printers;
}

class WindowsConnectorService {
  const WindowsConnectorService();

  static const _networkStatus = NetworkStatusService();

  static String normalizeCertificateFingerprint(String value) =>
      value.replaceAll(RegExp(r'[^0-9a-fA-F]'), '').toUpperCase();

  static bool certificateMatchesFingerprint(
    List<int> certificateDer,
    String expectedFingerprint,
  ) {
    final expected = normalizeCertificateFingerprint(expectedFingerprint);
    if (expected.length != 64) return false;
    final actual = sha256.convert(certificateDer).toString().toUpperCase();
    return actual == expected;
  }

  HttpClient _createClient({
    required Duration connectionTimeout,
    bool secure = false,
    String certificateSha256 = '',
  }) {
    if (secure && normalizeCertificateFingerprint(certificateSha256).length != 64) {
      throw const FormatException(
        'Secure connector requires the 64-character SHA-256 certificate fingerprint shown by Windows setup.',
      );
    }
    final client = HttpClient()..connectionTimeout = connectionTimeout;
    if (secure) {
      client.badCertificateCallback = (certificate, host, port) =>
          certificateMatchesFingerprint(certificate.der, certificateSha256);
    }
    return client;
  }

  Future<String> pairDevice(
    String host,
    int port, {
    required String pairingCode,
    required String deviceId,
    required String deviceName,
    required String certificateSha256,
    Duration timeout = const Duration(seconds: 10),
  }) async {
    if (pairingCode.trim().isEmpty) {
      throw const FormatException('Enter the one-time pairing code shown by the Windows connector.');
    }
    final client = _createClient(
      connectionTimeout: timeout,
      secure: true,
      certificateSha256: certificateSha256,
    );
    try {
      final uri = Uri(scheme: 'https', host: host, port: port, path: '/pair');
      final request = await client.postUrl(uri).timeout(timeout);
      request.headers
        ..set('Accept', 'application/json')
        ..set('Content-Length', '0')
        ..set('X-Pairing-Code', pairingCode.trim())
        ..set('X-Device-Id', deviceId)
        ..set('X-Device-Name', deviceName);
      final response = await request.close().timeout(timeout);
      final body = await response.transform(utf8.decoder).join();

      Map<String, dynamic> decoded = const {};
      try {
        final raw = jsonDecode(body);
        if (raw is Map<String, dynamic>) decoded = raw;
      } catch (_) {}

      if (response.statusCode == 401) {
        final err = decoded['error'] as String?;
        throw HttpException(
          (err != null && err.isNotEmpty)
              ? err
              : 'Pairing code is invalid or expired. Generate a new code on Windows.',
        );
      }
      if (response.statusCode != 200) {
        final err = decoded['error'] as String?;
        throw HttpException(
          'Pairing failed with HTTP ${response.statusCode}: ${err ?? body}',
        );
      }
      final rawToken =
          (decoded['token'] as String?) ?? (decoded['authToken'] as String?) ?? '';
      final token = rawToken.trim();
      if ((!token.startsWith('UPD-') && !token.startsWith('UP-')) ||
          token.length < 32) {
        throw const FormatException('Connector returned an invalid device credential.');
      }
      return token;
    } on HandshakeException catch (error) {
      throw Exception(
        'TLS certificate verification failed. Confirm the SHA-256 fingerprint shown by Windows setup ($error).',
      );
    } finally {
      client.close(force: true);
    }
  }

  Future<ConnectorStatusResult> checkStatus(
    String host,
    int port, {
    String? printerName,
    String? authToken,
    bool? secure,
    String certificateSha256 = '',
    Duration timeout = const Duration(seconds: 5),
  }) async {
    final isSecure = secure ??
        (certificateSha256.isNotEmpty ||
            (host != '127.0.0.1' && host != 'localhost'));
    await _networkStatus.ensureSuitableForLocalConnector();
    final client = _createClient(
      connectionTimeout: timeout,
      secure: isSecure,
      certificateSha256: certificateSha256,
    );
    final sw = Stopwatch()..start();
    try {
      final uri = Uri(
        scheme: isSecure ? 'https' : 'http',
        host: host,
        port: port,
        path: '/health',
      );
      final req = await client.getUrl(uri).timeout(timeout);
      if (authToken != null && authToken.isNotEmpty) {
        req.headers.set('X-Print-Auth-Token', authToken);
        req.headers.set('Authorization', 'Bearer $authToken');
      }
      final resp = await req.close().timeout(timeout);
      sw.stop();

      if (resp.statusCode == 401) {
        return ConnectorStatusResult(
          isOnline: false,
          isUnauthorized: true,
          latencyMs: sw.elapsedMilliseconds,
          message:
              'Authentication failed. Please verify the Auth Token configured for this host.',
        );
      }

      if (resp.statusCode != 200) {
        return ConnectorStatusResult(
          isOnline: false,
          latencyMs: sw.elapsedMilliseconds,
          message: 'Windows Connector returned HTTP status ${resp.statusCode}',
        );
      }

      final body = await resp.transform(utf8.decoder).join();
      final data = jsonDecode(body) as Map<String, dynamic>;

      String printerState = 'Ready';
      if (printerName != null && printerName.isNotEmpty) {
        try {
          final pUri = Uri(
            scheme: isSecure ? 'https' : 'http',
            host: host,
            port: port,
            path: '/status',
            queryParameters: {'printer': printerName},
          );
          final pReq = await client.getUrl(pUri).timeout(timeout);
          if (authToken != null && authToken.isNotEmpty) {
            pReq.headers.set('X-Print-Auth-Token', authToken);
          }
          final pResp = await pReq.close().timeout(timeout);
          if (pResp.statusCode == 200) {
            final pBody = await pResp.transform(utf8.decoder).join();
            final pData = jsonDecode(pBody) as Map<String, dynamic>;
            printerState = (pData['status'] as String?) ??
                (pData['printerStatus'] as String?) ??
                'Ready';
          }
        } catch (_) {}
      }

      return ConnectorStatusResult(
        isOnline: true,
        message:
            'Connected to Windows Print Connector on ${(data['hostname'] as String?) ?? (data['machineName'] as String?) ?? host} (${sw.elapsedMilliseconds}ms)',
        printerStatus: printerState,
        hostname: (data['hostname'] as String?) ?? (data['machineName'] as String?),
        version: data['version'] as String?,
        osInfo: data['os'] as String?,
        latencyMs: sw.elapsedMilliseconds,
      );
    } on HandshakeException catch (e) {
      return ConnectorStatusResult(
        isOnline: false,
        message:
            'TLS certificate verification failed: Certificate presented by $host does not match pinned SHA-256 fingerprint ($e).',
      );
    } on FormatException catch (e) {
      return ConnectorStatusResult(
        isOnline: false,
        message: e.message,
      );
    } on SocketException catch (e) {
      return ConnectorStatusResult(
        isOnline: false,
        message:
            'Cannot reach Windows Connector at $host:$port (${e.osError?.message ?? e.message}). '
            'Ensure Universal Print Agent is running, PC Wi-Fi is set to Private (or port $port is allowed in Windows Firewall), and both devices are on the same network.',
      );
    } on TimeoutException {
      return ConnectorStatusResult(
        isOnline: false,
        message: 'Connection to Windows Connector at $host:$port timed out.',
      );
    } catch (e) {
      return ConnectorStatusResult(
        isOnline: false,
        message: 'Connector check error: $e',
      );
    } finally {
      client.close(force: true);
    }
  }

  Future<List<WindowsPrinterInfo>> listPrinters(
    String host,
    int port, {
    String? authToken,
    bool? secure,
    String certificateSha256 = '',
    Duration timeout = const Duration(seconds: 8),
  }) async {
    final isSecure = secure ??
        (certificateSha256.isNotEmpty ||
            (host != '127.0.0.1' && host != 'localhost'));
    await _networkStatus.ensureSuitableForLocalConnector();
    final client = _createClient(
      connectionTimeout: timeout,
      secure: isSecure,
      certificateSha256: certificateSha256,
    );
    try {
      final uri = Uri(
        scheme: isSecure ? 'https' : 'http',
        host: host,
        port: port,
        path: '/printers',
      );
      final req = await client.getUrl(uri).timeout(timeout);
      if (authToken != null && authToken.isNotEmpty) {
        req.headers.set('X-Print-Auth-Token', authToken);
        req.headers.set('Authorization', 'Bearer $authToken');
      }
      final resp = await req.close().timeout(timeout);
      if (resp.statusCode == 401) {
        throw const HttpException(
            'Unauthorized: Invalid or missing Windows host auth token.');
      }
      if (resp.statusCode != 200) {
        throw HttpException('Connector returned HTTP ${resp.statusCode}');
      }
      final body = await resp.transform(utf8.decoder).join();
      final data = jsonDecode(body);
      return parsePrintersResponse(data);
    } on HandshakeException catch (e) {
      throw Exception(
        'TLS certificate verification failed for $host:$port. '
        'The host certificate does not match the pinned SHA-256 fingerprint ($e).',
      );
    } on SocketException catch (e) {
      throw Exception(
        'Cannot reach Windows Connector at $host:$port (${e.osError?.message ?? e.message}). '
        'Verify that Universal Print Agent is running and port $port is open in Windows Firewall.',
      );
    } finally {
      client.close(force: true);
    }
  }

  /// Parses printer list payloads from either C# Agent (`{"printers": [...]}`)
  /// or PowerShell connector (`[...]` or single-object map).
  static List<WindowsPrinterInfo> parsePrintersResponse(dynamic data) {
    if (data is List) {
      return data
          .whereType<Map<String, dynamic>>()
          .map(WindowsPrinterInfo.fromJson)
          .toList();
    }
    if (data is Map<String, dynamic>) {
      final list = data['printers'];
      if (list is List) {
        return list
            .whereType<Map<String, dynamic>>()
            .map(WindowsPrinterInfo.fromJson)
            .toList();
      }
      if (data.containsKey('name')) {
        return [WindowsPrinterInfo.fromJson(data)];
      }
    }
    return [];
  }

  /// Inspects a Windows Agent's TLS certificate and `/discover` metadata so the
  /// user can explicitly verify and pin its SHA-256 fingerprint before pairing.
  Future<({String fingerprintSha256, String? machineName, String? os})>
      inspectHostCertificate(
    String host,
    int port, {
    Duration timeout = const Duration(seconds: 6),
  }) async {
    await _networkStatus.ensureSuitableForLocalConnector();
    String? capturedSha256;
    final client = HttpClient()..connectionTimeout = timeout;
    client.badCertificateCallback = (certificate, _, __) {
      final rawHex =
          sha256.convert(certificate.der).toString().toUpperCase();
      final pairs = <String>[];
      for (var i = 0; i < rawHex.length; i += 2) {
        pairs.add(rawHex.substring(i, i + 2));
      }
      capturedSha256 = pairs.join(':');
      return true;
    };

    try {
      final uri = Uri(scheme: 'https', host: host, port: port, path: '/discover');
      final req = await client.getUrl(uri).timeout(timeout);
      final resp = await req.close().timeout(timeout);
      final body = await resp.transform(utf8.decoder).join();
      String? machineName;
      String? osInfo;
      String? reportedSha;
      try {
        final decoded = jsonDecode(body);
        if (decoded is Map<String, dynamic>) {
          machineName = (decoded['machineName'] as String?) ??
              (decoded['hostname'] as String?);
          osInfo = decoded['os'] as String?;
          reportedSha = decoded['certificateSha256'] as String?;
        }
      } catch (_) {}

      final fp = capturedSha256 ?? reportedSha ?? '';
      if (normalizeCertificateFingerprint(fp).length != 64) {
        throw const FormatException(
          'Host did not present a valid SHA-256 TLS certificate.',
        );
      }
      return (fingerprintSha256: fp, machineName: machineName, os: osInfo);
    } finally {
      client.close(force: true);
    }
  }

  Future<Map<String, dynamic>> printPdf(
    PrinterDevice printer,
    Uint8List pdfBytes,
    String jobName, {
    String? authToken,
    PrintJobOptions options = const PrintJobOptions(),
    Duration timeout = const Duration(seconds: 75),
  }) async {
    if (pdfBytes.isEmpty) throw ArgumentError('PDF data cannot be empty');
    await _networkStatus.ensureSuitableForLocalConnector();

    final targetPrinter =
        printer.shareName.isNotEmpty ? printer.shareName : printer.name;

    final token = authToken ?? printer.authToken ?? '';

    final client = _createClient(
      connectionTimeout: const Duration(seconds: 10),
      secure: printer.connectorSecure,
      certificateSha256: printer.connectorCertificateSha256,
    );
    var waitingForConnectorResponse = false;
    try {
      final queryParams = <String, String>{
        'printer': targetPrinter,
        'jobName': jobName,
        'paperSize': options.paperSize.apiValue,
        'orientation': options.landscape ? 'landscape' : 'portrait',
        'fitToPage':
            options.scaleMode == PrintScaleMode.fit ? 'true' : 'false',
      };
      if (options.copies > 1) {
        queryParams['copies'] = options.copies.toString();
      }
      if (!options.isAllPages && options.normalizedPageRange.isNotEmpty) {
        queryParams['pageRange'] = options.normalizedPageRange;
      }

      final uri = Uri(
        scheme: printer.connectorSecure ? 'https' : 'http',
        host: printer.host,
        port: printer.connectorPort,
        path: '/print',
        queryParameters: queryParams,
      );

      final req =
          await client.postUrl(uri).timeout(const Duration(seconds: 10));
      req.headers.set('Content-Type', 'application/pdf');
      req.headers.set('Accept', 'application/json');
      if (token.isNotEmpty) {
        req.headers.set('X-Print-Auth-Token', token);
        req.headers.set('Authorization', 'Bearer $token');
      }
      req.contentLength = pdfBytes.length;
      req.add(pdfBytes);

      waitingForConnectorResponse = true;
      final resp = await req.close().timeout(timeout);
      final body = await resp.transform(utf8.decoder).join();

      if (resp.statusCode == 401) {
        throw const HttpException(
            'Authentication failed: Windows host rejected print token.');
      }

      if (resp.statusCode != 200) {
        String errMsg =
            'Windows Print Connector failed (HTTP ${resp.statusCode})';
        try {
          final errData = jsonDecode(body) as Map<String, dynamic>;
          if (errData.containsKey('error')) errMsg = errData['error'] as String;
        } catch (_) {}
        throw Exception(errMsg);
      }

      final resData = jsonDecode(body) as Map<String, dynamic>;
      if (resData['success'] != true) {
        throw Exception(resData['error'] ??
            resData['message'] ??
            'Print job was rejected by Windows spooler.');
      }
      return resData;
    } on HandshakeException catch (e) {
      throw Exception(
        'TLS handshake failed with Windows Print Connector on ${printer.host}:${printer.connectorPort}. '
        'The host certificate does not match the pinned SHA-256 fingerprint ($e).',
      );
    } on FormatException catch (e) {
      throw Exception('Connector security error: ${e.message}');
    } on SocketException catch (e) {
      throw Exception(
        'Cannot reach Windows Print Connector on ${printer.host}:${printer.connectorPort}. '
        'Verify host IP address, port, and that the connector service is active (${e.message}).',
      );
    } on TimeoutException {
      if (waitingForConnectorResponse) {
        throw Exception(
          'Connector accepted the print request but did not finish processing it within '
          '${timeout.inSeconds} seconds on ${printer.host}:${printer.connectorPort}. '
          'Check the Windows connector window for a PDF renderer or spooler error.',
        );
      }
      throw Exception(
        'Connection to the Windows Print Connector timed out at '
        '${printer.host}:${printer.connectorPort}. Start start_connector.bat, verify the PC address, '
        'and allow TCP port ${printer.connectorPort} through Windows Firewall.',
      );
    } finally {
      client.close(force: true);
    }
  }

  /// Queries live Windows Print Spooler status for a submitted job ID.
  /// Returns `null` if the host does not implement `/jobs/{jobId}` (e.g. legacy connector)
  /// or cannot be reached cleanly.
  Future<ConnectorJobStatus?> getJobStatus(
    PrinterDevice printer,
    int jobId, {
    String? authToken,
    Duration timeout = const Duration(seconds: 5),
  }) async {
    if (jobId <= 0) return null;
    final targetPrinter =
        printer.shareName.isNotEmpty ? printer.shareName : printer.name;
    final token = authToken ?? printer.authToken ?? '';
    final client = _createClient(
      connectionTimeout: timeout,
      secure: printer.connectorSecure,
      certificateSha256: printer.connectorCertificateSha256,
    );
    try {
      final uri = Uri(
        scheme: printer.connectorSecure ? 'https' : 'http',
        host: printer.host,
        port: printer.connectorPort,
        path: '/jobs/$jobId',
        queryParameters: {'printer': targetPrinter},
      );
      final req = await client.getUrl(uri).timeout(timeout);
      req.headers.set('Accept', 'application/json');
      if (token.isNotEmpty) {
        req.headers.set('X-Print-Auth-Token', token);
        req.headers.set('Authorization', 'Bearer $token');
      }
      final resp = await req.close().timeout(timeout);
      if (resp.statusCode != 200) return null;
      final body = await resp.transform(utf8.decoder).join();
      final data = jsonDecode(body);
      if (data is! Map<String, dynamic>) return null;
      return ConnectorJobStatus.fromJson(data);
    } catch (_) {
      return null;
    } finally {
      client.close(force: true);
    }
  }

  /// Parses a UDP discovery datagram from either the JSON `UP_DISCOVER_V1`
  /// responder (`{"service":"UniversalPrintConnector",...}`) or the legacy
  /// pipe-delimited `UPD-V2|<machineName>|<os>|<port>|<certSha256>` beacon.
  static PrintHost? parseDiscoveryDatagram(
    Uint8List bytes,
    String senderAddress,
  ) {
    try {
      final rawText = utf8.decode(bytes).trim();
      if (rawText.isEmpty) return null;

      if (rawText.startsWith('UPD-V2|')) {
        final parts = rawText.split('|');
        if (parts.length < 5) return null;
        final machineName = parts[1].trim();
        final osInfo = parts[2].trim();
        final port = int.tryParse(parts[3].trim()) ?? 9123;
        final fingerprint = parts[4].trim();
        if (normalizeCertificateFingerprint(fingerprint).length != 64) {
          return null;
        }
        return PrintHost(
          id: 'discovered_${senderAddress.replaceAll(RegExp(r'[^A-Za-z0-9]'), '_')}_$port',
          name: machineName.isNotEmpty ? machineName : senderAddress,
          host: senderAddress,
          port: port,
          siteLabel: 'Discovered on current network',
          secure: true,
          certificateSha256: fingerprint,
          isDiscovered: true,
          status: HostHealthStatus.unauthorized,
          statusMessage: 'Discovered; secure pairing required',
          osInfo: osInfo.isNotEmpty ? osInfo : null,
          lastChecked: DateTime.now(),
        );
      }

      final data = jsonDecode(rawText);
      if (data is! Map<String, dynamic> ||
          data['service'] != 'UniversalPrintConnector') {
        return null;
      }
      final port = (data['port'] as num?)?.toInt() ?? 9123;
      final secure = data['secure'] as bool? ?? true;
      final fingerprint = data['certificateSha256'] as String? ?? '';
      if (secure && normalizeCertificateFingerprint(fingerprint).length != 64) {
        return null;
      }
      final name = (data['hostname'] as String?) ??
          (data['machineName'] as String?) ??
          senderAddress;
      return PrintHost(
        id: 'discovered_${senderAddress.replaceAll(RegExp(r'[^A-Za-z0-9]'), '_')}_$port',
        name: name.isNotEmpty ? name : senderAddress,
        host: senderAddress,
        port: port,
        siteLabel: 'Discovered on current network',
        secure: secure,
        certificateSha256: fingerprint,
        isDiscovered: true,
        status: HostHealthStatus.unauthorized,
        statusMessage: 'Discovered; secure pairing required',
        version: data['version'] as String?,
        osInfo: data['os'] as String?,
        lastChecked: DateTime.now(),
      );
    } catch (_) {
      return null;
    }
  }

  /// Discovers connectors through bounded multicast/broadcast queries without
  /// enumerating or probing subnet addresses.
  Future<List<PrintHost>> discoverLocalConnectors({
    InternetAddress? discoveryAddress,
    int discoveryPort = 9124,
    Duration timeout = const Duration(seconds: 3),
  }) async {
    await _networkStatus.ensureSuitableForLocalConnector();
    final target = discoveryAddress ?? InternetAddress('239.255.91.23');
    final socket = await RawDatagramSocket.bind(
      InternetAddress.anyIPv4,
      0,
      reuseAddress: true,
    )..broadcastEnabled = true;

    RawDatagramSocket? passiveListener;
    if (discoveryAddress == null) {
      try {
        passiveListener = await RawDatagramSocket.bind(
          InternetAddress.anyIPv4,
          discoveryPort,
          reuseAddress: true,
        )..broadcastEnabled = true;
      } catch (_) {
        // Port 9124 may be bound by a local agent on desktop; active query still works.
      }
    }

    final found = <String, PrintHost>{};
    final done = Completer<void>();

    void handleSocket(RawDatagramSocket sock) {
      Datagram? datagram;
      while ((datagram = sock.receive()) != null) {
        final parsed = parseDiscoveryDatagram(
          datagram!.data,
          datagram.address.address,
        );
        if (parsed != null) {
          final fpNorm = normalizeCertificateFingerprint(parsed.certificateSha256);
          found['${parsed.host}:${parsed.port}:$fpNorm'] = parsed;
        }
      }
    }

    final subscriptions = <StreamSubscription<RawSocketEvent>>[
      socket.listen((event) {
        if (event == RawSocketEvent.read) handleSocket(socket);
      }),
    ];
    if (passiveListener != null) {
      final listenerRef = passiveListener;
      subscriptions.add(
        listenerRef.listen((event) {
          if (event == RawSocketEvent.read) handleSocket(listenerRef);
        }),
      );
    }

    void sendDiscoveryPacket() {
      final query = utf8.encode('UP_DISCOVER_V1');
      try {
        socket.send(query, target, discoveryPort);
      } catch (_) {}
      if (discoveryAddress == null) {
        try {
          socket.send(query, InternetAddress('255.255.255.255'), discoveryPort);
        } catch (_) {}
      }
    }

    sendDiscoveryPacket();
    Timer? retryTimer;
    if (timeout > const Duration(milliseconds: 900)) {
      retryTimer = Timer(const Duration(milliseconds: 700), () {
        if (!done.isCompleted) sendDiscoveryPacket();
      });
    }
    Timer(timeout, () {
      if (!done.isCompleted) done.complete();
    });
    try {
      await done.future;
      return found.values.toList();
    } finally {
      retryTimer?.cancel();
      for (final sub in subscriptions) {
        await sub.cancel();
      }
      socket.close();
      passiveListener?.close();
    }
  }

  Future<Uint8List> generateTestPage({
    required String printerName,
    required String host,
    required String connectionType,
    String? siteLabel,
  }) async {
    final pdf = pw.Document(compress: true);
    final now = DateTime.now();
    final dateStr =
        '${now.day.toString().padLeft(2, '0')}/${now.month.toString().padLeft(2, '0')}/${now.year} '
        '${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}:${now.second.toString().padLeft(2, '0')}';

    pdf.addPage(
      pw.Page(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(36),
        build: (context) => pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Container(
              padding:
                  const pw.EdgeInsets.symmetric(vertical: 14, horizontal: 16),
              decoration: const pw.BoxDecoration(
                color: PdfColors.indigo900,
                borderRadius: pw.BorderRadius.all(pw.Radius.circular(8)),
              ),
              child: pw.Row(
                mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                children: [
                  pw.Text(
                    'UNIVERSAL PRINT v2.0',
                    style: pw.TextStyle(
                      color: PdfColors.white,
                      fontSize: 18,
                      fontWeight: pw.FontWeight.bold,
                    ),
                  ),
                  pw.Text(
                    'TEST PAGE',
                    style: const pw.TextStyle(
                      color: PdfColors.white,
                      fontSize: 14,
                    ),
                  ),
                ],
              ),
            ),
            pw.SizedBox(height: 24),
            pw.Text(
              'Multi-Host Printer Configuration & Status Verification',
              style: pw.TextStyle(fontSize: 15, fontWeight: pw.FontWeight.bold),
            ),
            pw.SizedBox(height: 6),
            pw.Text(
              'This test page confirms that your Android mobile device has successfully '
              'communicated with this Windows print host and printer queue.',
              style: const pw.TextStyle(fontSize: 11, color: PdfColors.grey700),
            ),
            pw.SizedBox(height: 20),
            pw.Table(
              border: pw.TableBorder.all(color: PdfColors.grey300, width: 1),
              children: [
                _tableRow('Printer Name', printerName),
                _tableRow('Host Address', host),
                if (siteLabel != null && siteLabel.isNotEmpty)
                  _tableRow('Network / Site', siteLabel),
                _tableRow('Connection Type', connectionType),
                _tableRow('Timestamp', dateStr),
                _tableRow('Document Format', 'application/pdf (A4 Vector)'),
                _tableRow(
                    'Application', 'Universal Print v2.0 (Flutter / Android)'),
                _tableRow('Spooler Status', 'ACCEPTED & RENDERED'),
              ],
            ),
            pw.SizedBox(height: 24),
            pw.Container(
              padding: const pw.EdgeInsets.all(12),
              decoration: pw.BoxDecoration(
                border: pw.Border.all(color: PdfColors.grey400),
                borderRadius: const pw.BorderRadius.all(pw.Radius.circular(6)),
              ),
              child: pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Text(
                    'Host Driver Architecture & Multi-Queue Management:',
                    style: pw.TextStyle(
                        fontSize: 10, fontWeight: pw.FontWeight.bold),
                  ),
                  pw.SizedBox(height: 4),
                  pw.Text(
                    'For host-based printers such as the HP LaserJet Pro M12a, the Universal Print Connector '
                    'invokes the native Windows driver to rasterize vector pages into printer-specific commands. '
                    'Multiple Windows hosts and multiple queues are supported simultaneously across different subnets and VPNs.',
                    style: const pw.TextStyle(
                        fontSize: 9, color: PdfColors.grey800),
                  ),
                ],
              ),
            ),
            pw.Spacer(),
            pw.Divider(color: PdfColors.grey400),
            pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              children: [
                pw.Text('Universal Print - Multi-Host Network Printing',
                    style: const pw.TextStyle(
                        fontSize: 9, color: PdfColors.grey600)),
                pw.Text('Page 1 of 1',
                    style: const pw.TextStyle(
                        fontSize: 9, color: PdfColors.grey600)),
              ],
            ),
          ],
        ),
      ),
    );

    return pdf.save();
  }

  static pw.TableRow _tableRow(String label, String value) {
    return pw.TableRow(
      children: [
        pw.Padding(
          padding: const pw.EdgeInsets.all(7),
          child: pw.Text(label,
              style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 9)),
        ),
        pw.Padding(
          padding: const pw.EdgeInsets.all(7),
          child: pw.Text(value, style: const pw.TextStyle(fontSize: 9)),
        ),
      ],
    );
  }
}
