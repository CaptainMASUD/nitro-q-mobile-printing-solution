import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:universal_print/services/windows_connector_service.dart';

void main() {
  test('discovers and deduplicates a secure connector without subnet probing', () async {
    final responder = await RawDatagramSocket.bind(
      InternetAddress.loopbackIPv4,
      0,
    );
    responder.listen((event) {
      if (event != RawSocketEvent.read) return;
      final request = responder.receive();
      if (request == null || utf8.decode(request.data) != 'UP_DISCOVER_V1') return;
      final response = utf8.encode(jsonEncode({
        'service': 'UniversalPrintConnector',
        'version': '2.1.0',
        'hostname': 'WIN-PRINT',
        'port': 9123,
        'secure': true,
        'certificateSha256': List.filled(64, 'A').join(),
      }));
      responder.send(response, request.address, request.port);
      responder.send(response, request.address, request.port);
    });

    try {
      final hosts = await const WindowsConnectorService().discoverLocalConnectors(
        discoveryAddress: InternetAddress.loopbackIPv4,
        discoveryPort: responder.port,
        timeout: const Duration(milliseconds: 300),
      );

      expect(hosts, hasLength(1));
      expect(hosts.single.name, 'WIN-PRINT');
      expect(hosts.single.host, InternetAddress.loopbackIPv4.address);
      expect(hosts.single.port, 9123);
      expect(hosts.single.secure, isTrue);
      expect(hosts.single.certificateSha256, hasLength(64));
    } finally {
      responder.close();
    }
  });
}
