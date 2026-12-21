import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:universal_print/models/print_host.dart';
import 'package:universal_print/services/app_controller.dart';
import 'package:universal_print/services/app_storage.dart';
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

  test('parses C# Agent UPD-V2 beacon datagram with valid SHA-256 fingerprint', () {
    final fp = List.filled(32, 'AA').join(':');
    final payload = utf8.encode('UPD-V2|OFFICE-PC|Windows 11|9123|$fp');

    final host = WindowsConnectorService.parseDiscoveryDatagram(
      payload,
      '192.168.1.50',
    );

    expect(host, isNotNull);
    expect(host!.name, 'OFFICE-PC');
    expect(host.host, '192.168.1.50');
    expect(host.port, 9123);
    expect(host.secure, isTrue);
    expect(host.certificateSha256, fp);
  });

  test('rejects UPD-V2 beacon when SHA-256 fingerprint is invalid', () {
    final payload = utf8.encode('UPD-V2|OFFICE-PC|Windows 11|9123|SHORT');
    final host = WindowsConnectorService.parseDiscoveryDatagram(
      payload,
      '192.168.1.50',
    );
    expect(host, isNull);
  });

  test('reconcileDiscoveredHosts roams host IP when SHA-256 fingerprint formats differ', () async {
    final fpColons = List.filled(32, 'AB').join(':');
    final fpRawLower = List.filled(32, 'ab').join();

    final controller = AppController(AppStorage(inMemory: true));
    await controller.initialize();
    await controller.saveHost(
      PrintHost(
        id: 'pc_1',
        name: 'Office PC',
        host: '192.168.1.20',
        port: 9123,
        certificateSha256: fpColons,
      ),
    );

    final healed = await controller.reconcileDiscoveredHosts([
      PrintHost(
        id: 'discovered_hotspot',
        name: 'Office PC',
        host: '192.168.137.1',
        port: 9123,
        certificateSha256: fpRawLower,
        alternateHosts: const ['192.168.137.1', '192.168.1.20'],
      ),
    ]);

    expect(healed, 1);
    expect(controller.getHost('pc_1')!.host, '192.168.137.1');
    expect(
      controller.getHost('pc_1')!.alternateHosts,
      contains('192.168.137.1'),
    );
  });
}
