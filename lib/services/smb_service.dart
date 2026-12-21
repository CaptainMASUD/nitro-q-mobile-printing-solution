import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import '../models/print_job_options.dart';
import '../models/printer_device.dart';
import 'windows_connector_service.dart';

class SmbNegotiationResult {
  const SmbNegotiationResult({
    required this.isReachable,
    required this.statusMessage,
    this.dialect,
    this.serverGuid,
    this.requiresConnectorForGdi = false,
  });

  final bool isReachable;
  final String statusMessage;
  final String? dialect;
  final String? serverGuid;
  final bool requiresConnectorForGdi;
}

class SmbService {
  SmbService({WindowsConnectorService? connectorService})
      : connector = connectorService ?? const WindowsConnectorService();

  final WindowsConnectorService connector;

  /// Builds a standard SMB2/SMB3 NEGOTIATE packet according to [MS-SMB2] spec.
  static Uint8List buildSmb2NegotiatePacket() {
    final body = BytesBuilder(copy: false);

    // SMB2 Header (64 bytes)
    body.add([0xFE, 0x53, 0x4D, 0x42]); // ProtocolId: 0xFE 'SMB'
    body.add([0x40, 0x00]); // StructureSize: 64
    body.add([0x00, 0x00]); // CreditCharge
    body.add([0x00, 0x00]); // ChannelSequence
    body.add([0x00, 0x00]); // Reserved
    body.add([0x00, 0x00]); // Command: 0 (SMB2_NEGOTIATE)
    body.add([0x00, 0x00]); // CreditsRequested
    body.add([0x00, 0x00, 0x00, 0x00]); // Flags
    body.add([0x00, 0x00, 0x00, 0x00]); // NextCommand
    body.add([0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00]); // MessageId
    body.add([0xFE, 0xFF, 0x00, 0x00]); // ProcessId
    body.add([0x00, 0x00, 0x00, 0x00]); // TreeId
    body.add([0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00]); // SessionId
    body.add(Uint8List(16)); // Signature (16 zeros)

    // SMB2 Negotiate Request Body (36 + dialects bytes)
    body.add([0x24, 0x00]); // StructureSize: 36
    body.add([0x04, 0x00]); // DialectCount: 4
    body.add([0x01, 0x00]); // SecurityMode: SMB2_NEGOTIATE_SIGNING_ENABLED
    body.add([0x00, 0x00]); // Reserved
    body.add([0x00, 0x00, 0x00, 0x00]); // Capabilities
    // ClientGuid (16 bytes)
    body.add([
      0x41, 0x4E, 0x54, 0x49, 0x47, 0x52, 0x41, 0x56,
      0x49, 0x54, 0x59, 0x5F, 0x55, 0x50, 0x52, 0x4E
    ]);
    body.add([0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00]); // ClientStartTime

    // Dialects:
    // 0x0202 (SMB 2.0.2)
    body.add([0x02, 0x02]);
    // 0x0210 (SMB 2.1)
    body.add([0x10, 0x02]);
    // 0x0300 (SMB 3.0)
    body.add([0x00, 0x03]);
    // 0x0302 (SMB 3.0.2)
    body.add([0x02, 0x03]);

    final smbData = body.takeBytes();

    // 4-byte NetBIOS Session Service Header
    final packet = BytesBuilder(copy: false);
    final len = smbData.length;
    packet.add([
      0x00, // Session Message
      (len >> 16) & 0xFF,
      (len >> 8) & 0xFF,
      len & 0xFF,
    ]);
    packet.add(smbData);

    return packet.takeBytes();
  }

  /// Parses the SMB2 NEGOTIATE response from Windows.
  static SmbNegotiationResult parseSmb2NegotiateResponse(Uint8List response) {
    if (response.length < 68) {
      return const SmbNegotiationResult(
        isReachable: false,
        statusMessage: 'Windows host responded, but data was too short for SMB2.',
      );
    }

    // Check SMB2 Magic: 0xFE 'SMB' at offset 4 (after 4-byte NetBIOS header)
    if (response[4] != 0xFE ||
        response[5] != 0x53 ||
        response[6] != 0x4D ||
        response[7] != 0x42) {
      return const SmbNegotiationResult(
        isReachable: false,
        statusMessage: 'Windows server did not return valid SMB2 header signature.',
      );
    }

    final status = (response[12]) |
        (response[13] << 8) |
        (response[14] << 16) |
        (response[15] << 24);

    if (status != 0) {
      return SmbNegotiationResult(
        isReachable: false,
        statusMessage: 'SMB negotiation error: NT status 0x${status.toRadixString(16).padLeft(8, '0')}',
      );
    }

    // Dialect revision at offset 72 (4 + 64 + 4)
    String dialect = 'SMB 2.x';
    if (response.length >= 74) {
      final dCode = (response[73] << 8) | response[72];
      dialect = switch (dCode) {
        0x0202 => 'SMB 2.0.2',
        0x0210 => 'SMB 2.1',
        0x0300 => 'SMB 3.0',
        0x0302 => 'SMB 3.0.2',
        0x0311 => 'SMB 3.1.1',
        _ => 'SMB 2/3 (0x${dCode.toRadixString(16)})',
      };
    }

    return SmbNegotiationResult(
      isReachable: true,
      statusMessage: 'Windows SMB service verified ($dialect active).',
      dialect: dialect,
    );
  }

  /// Verifies connection to a Windows SMB server and printer share.
  Future<SmbNegotiationResult> testConnection(PrinterDevice printer) async {
    final host = printer.host;
    final port = printer.port > 0 ? printer.port : 445;

    // If using the Windows Print Connector path (required for host-based printers like HP LaserJet Pro M12a)
    if (printer.useConnector) {
      final connectorResult = await connector.checkStatus(
        host,
        printer.connectorPort,
        printerName: printer.shareName.isNotEmpty ? printer.shareName : printer.name,
        authToken: printer.authToken,
        secure: printer.connectorSecure,
        certificateSha256: printer.connectorCertificateSha256,
      );

      if (connectorResult.isOnline) {
        return SmbNegotiationResult(
          isReachable: true,
          statusMessage:
              'Windows Print Connector verified on ${connectorResult.hostname ?? host}.\n'
              'Printer status: ${connectorResult.printerStatus}.\n'
              'Host driver rendering is ACTIVE for ${printer.name}.',
          dialect: 'Windows Spooler API (Port ${printer.connectorPort})',
        );
      } else if (connectorResult.isUnauthorized) {
        return SmbNegotiationResult(
          isReachable: false,
          statusMessage:
              'Authentication required: The Windows host rejected the auth token. Please configure the correct host token.',
        );
      }
    }

    // Test Direct SMB2/3 negotiation over TCP port 445 (or 139)
    Socket? socket;
    try {
      socket = await Socket.connect(host, port, timeout: const Duration(seconds: 4));
      final negotiatePacket = buildSmb2NegotiatePacket();
      socket.add(negotiatePacket);

      final completer = Completer<Uint8List>();
      final builder = BytesBuilder(copy: false);

      final sub = socket.listen(
        (data) {
          builder.add(data);
          if (builder.length >= 68 && !completer.isCompleted) {
            completer.complete(builder.takeBytes());
          }
        },
        onError: (e) {
          if (!completer.isCompleted) completer.completeError(e);
        },
        onDone: () {
          if (!completer.isCompleted) completer.complete(builder.takeBytes());
        },
        cancelOnError: true,
      );

      final response = await completer.future.timeout(
        const Duration(seconds: 4),
        onTimeout: () => builder.takeBytes(),
      );

      await sub.cancel();

      if (response.isEmpty) {
        return SmbNegotiationResult(
          isReachable: false,
          statusMessage:
              'Connected to $host:$port, but Windows host did not return an SMB handshake response.',
        );
      }

      final result = parseSmb2NegotiateResponse(response);
      return SmbNegotiationResult(
        isReachable: result.isReachable,
        statusMessage: result.isReachable
            ? '${result.statusMessage}\n'
                'Share: \\\\$host\\${printer.shareName}\n'
                'Note: For host-based printers (like HP LaserJet Pro M12a), enable "Use Windows Print Connector" for automatic driver rasterization.'
            : result.statusMessage,
        dialect: result.dialect,
      );
    } on SocketException catch (e) {
      return SmbNegotiationResult(
        isReachable: false,
        statusMessage:
            'Cannot connect to Windows PC at $host:$port (${e.osError?.message ?? e.message}).\n\n'
            'Troubleshooting Checklist:\n'
            '1. Ensure Windows PC is powered on and connected to the same Wi-Fi.\n'
            '2. In Windows Control Panel > Network and Sharing Center > Advanced sharing settings, enable "Turn on file and printer sharing".\n'
            '3. Check Windows Firewall allows incoming connections on port 445.',
      );
    } on TimeoutException {
      return SmbNegotiationResult(
        isReachable: false,
        statusMessage:
            'Connection to Windows PC at $host:$port timed out. Check IP address and Wi-Fi network.',
      );
    } catch (e) {
      return SmbNegotiationResult(
        isReachable: false,
        statusMessage: 'Connection test error: $e',
      );
    } finally {
      try {
        await socket?.close();
        socket?.destroy();
      } catch (_) {}
    }
  }

  /// Queries the live printer status.
  Future<String> getPrinterStatus(PrinterDevice printer) async {
    if (printer.useConnector) {
      final res = await connector.checkStatus(
        printer.host,
        printer.connectorPort,
        printerName: printer.shareName.isNotEmpty ? printer.shareName : printer.name,
        authToken: printer.authToken,
        secure: printer.connectorSecure,
        certificateSha256: printer.connectorCertificateSha256,
      );
      if (res.isOnline) {
        return res.printerStatus;
      }
      return 'Offline (${res.message})';
    }

    final test = await testConnection(printer);
    if (!test.isReachable) return 'Offline';
    return 'Online (${test.dialect ?? 'SMB2'})';
  }

  /// Sends a print job to the Windows Shared printer.
  Future<Map<String, dynamic>> printPdf(
    PrinterDevice printer,
    Uint8List pdfBytes,
    String jobName, {
    String? password,
    PrintJobOptions options = const PrintJobOptions(),
    String? clientJobId,
    int maxRetries = 0,
    int retryIntervalSec = 15,
    int totalPages = 0,
    bool asyncQueue = false,
  }) async {
    if (pdfBytes.isEmpty) throw ArgumentError('PDF data cannot be empty');

    // 1. If configured to use Windows Print Connector (Host-based rendering for HP LaserJet Pro M12a, etc.)
    if (printer.useConnector) {
      return await connector.printPdf(
        printer,
        pdfBytes,
        jobName,
        authToken: printer.authToken,
        options: options,
        clientJobId: clientJobId,
        maxRetries: maxRetries,
        retryIntervalSec: retryIntervalSec,
        totalPages: totalPages,
        asyncQueue: asyncQueue,
      );
    }

    // 2. Direct SMB2 Spool Submission for printers with onboard PDF/raw interpreter:
    // First, verify host is reachable and active.
    final probe = await testConnection(printer);
    if (!probe.isReachable) {
      throw Exception(
        'Windows PC is unreachable:\n${probe.statusMessage}',
      );
    }

    // Detect if this is a known host-based model like HP LaserJet Pro M12a
    final isKnownHostBased = printer.name.toLowerCase().contains('m12') ||
        printer.shareName.toLowerCase().contains('m12') ||
        printer.name.toLowerCase().contains('1020') ||
        printer.name.toLowerCase().contains('1018') ||
        printer.name.toLowerCase().contains('1005') ||
        printer.name.toLowerCase().contains('p1102');

    if (isKnownHostBased) {
      throw UnsupportedError(
        'The "${printer.name}" is a host-based (GDI) printer that cannot process raw PDF bytes directly over SMB without host driver rasterization.\n\n'
        'To print to this printer:\n'
        '1. Check "Use Windows Print Connector" in printer settings.\n'
        '2. Run start_connector.ps1 on your Windows PC.\n'
        '3. Print will be rendered directly through the Windows HP driver!',
      );
    }

    // Direct SMB2 raw spool pipe printing without the Windows Print Connector is not supported.
    // Opening a TCP connection to port 445 does not establish an authenticated spooler session or render the document.
    return {
      'success': false,
      'verified': false,
      'jobId': null,
      'error': 'Direct SMB spool pipe printing without the Windows Print Connector is not supported. '
          'Please enable "Use Windows Print Connector" in printer settings to print to "${printer.name}" via the Windows driver.',
    };
  }

  /// Generates and prints a test page.
  Future<Map<String, dynamic>> printTestPage(
    PrinterDevice printer, {
    String? password,
  }) async {
    final pdfBytes = await connector.generateTestPage(
      printerName: printer.name,
      host: printer.host,
      connectionType: printer.useConnector
          ? 'Windows Print Connector (Host Driver)'
          : 'Windows Shared Printer (SMB 2/3)',
    );

    return await printPdf(printer, pdfBytes, 'NitroQ Test Page', password: password);
  }
}
