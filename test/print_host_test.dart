import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:universal_print/models/print_host.dart';
import 'package:universal_print/models/printer_device.dart';
import 'package:universal_print/services/app_controller.dart';
import 'package:universal_print/services/app_storage.dart';
import 'package:universal_print/services/windows_connector_service.dart';

void main() {
  group('PrintHost Model & Serialization', () {
    test('PrintHost serialization round trip keeps auth token out of plain JSON', () {
      final host = PrintHost(
        id: 'host-hq',
        name: 'HQ Office Print Server',
        host: '192.168.0.209',
        port: 9123,
        siteLabel: 'HQ Office',
        authToken: 'UP-SecretAuthToken1234567890',
        status: HostHealthStatus.online,
        statusMessage: 'Ready',
        osInfo: 'Windows 11 Pro 64-bit',
        version: '2.0.0',
        latencyMs: 14,
        lastChecked: DateTime(2026, 11, 8, 12, 0, 0),
        discoveredPrinters: const [
          WindowsPrinterInfo(
            name: 'HP LaserJet Pro M12a',
            shareName: 'HP_M12a',
            status: 'Ready',
            isDefault: true,
            driverName: 'HP LaserJet Pro M12a',
          ),
          WindowsPrinterInfo(
            name: 'Office Color LaserJet',
            shareName: 'Color_Laser',
            status: 'Ready',
            isDefault: false,
            driverName: 'HP Universal Printing PCL 6',
          ),
        ],
      );

      final jsonStr = PrintHost.encodeAll([host]);
      // Verify authToken is NOT leaked into plain JSON
      expect(jsonStr.contains('UP-SecretAuthToken1234567890'), isFalse);

      final restored = PrintHost.decodeAll(jsonStr).single;
      expect(restored.id, 'host-hq');
      expect(restored.name, 'HQ Office Print Server');
      expect(restored.host, '192.168.0.209');
      expect(restored.port, 9123);
      expect(restored.siteLabel, 'HQ Office');
      expect(restored.status, HostHealthStatus.online);
      expect(restored.osInfo, 'Windows 11 Pro 64-bit');
      expect(restored.version, '2.0.0');
      expect(restored.latencyMs, 14);
      expect(restored.discoveredPrinters.length, 2);
      expect(restored.discoveredPrinters.first.name, 'HP LaserJet Pro M12a');
      expect(restored.discoveredPrinters.first.isDefault, isTrue);
    });

    test('Multiple hosts can share the same port (9123) with different IPs', () {
      const host1 = PrintHost(
        id: 'host-1',
        name: 'Office PC 1',
        host: '192.168.0.209',
        port: 9123,
        siteLabel: 'Floor 1',
      );
      const host2 = PrintHost(
        id: 'host-2',
        name: 'Office PC 2',
        host: '192.168.1.50',
        port: 9123, // Same port, different subnet/IP
        siteLabel: 'Floor 2',
      );
      const host3 = PrintHost(
        id: 'host-3',
        name: 'VPN Server',
        host: '10.8.0.5',
        port: 9125, // Custom port
        siteLabel: 'Remote Site',
      );

      final encoded = PrintHost.encodeAll([host1, host2, host3]);
      final restoredList = PrintHost.decodeAll(encoded);

      expect(restoredList.length, 3);
      expect(restoredList[0].address, '192.168.0.209:9123');
      expect(restoredList[1].address, '192.168.1.50:9123');
      expect(restoredList[2].address, '10.8.0.5:9125');
    });

    test('Secure connector metadata persists without persisting credentials', () {
      const host = PrintHost(
        id: 'secure-host',
        name: 'Secure Host',
        host: 'print-pc.local',
        port: 9123,
        secure: true,
        certificateSha256: 'AA:BB:CC',
        authToken: 'device-secret',
      );

      final encoded = PrintHost.encodeAll([host]);
      expect(encoded, isNot(contains('device-secret')));

      final restored = PrintHost.decodeAll(encoded).single;
      expect(restored.secure, isTrue);
      expect(restored.certificateSha256, 'AA:BB:CC');
      expect(restored.baseUri.scheme, 'https');
      expect(restored.authToken, isEmpty);
    });
  });

  group('Multi-Host & Multi-Queue Controller Management', () {
    late AppStorage storage;
    late AppController controller;

    setUp(() {
      storage = AppStorage(inMemory: true);
      controller = AppController(storage);
    });

    test('Add, update, and persist multiple print hosts with secure tokens', () async {
      await controller.initialize();

      const hostA = PrintHost(
        id: 'pc-alpha',
        name: 'Work Desktop Alpha',
        host: '192.168.0.10',
        port: 9123,
        siteLabel: 'HQ Office',
      );
      const hostB = PrintHost(
        id: 'pc-beta',
        name: 'Branch Server Beta',
        host: '192.168.1.20',
        port: 9123,
        siteLabel: 'Branch 1',
      );

      await controller.saveHost(hostA, authToken: 'UP-AlphaToken999');
      await controller.saveHost(hostB, authToken: 'UP-BetaToken888');

      expect(controller.hosts.length, 2);
      expect(controller.getHost('pc-alpha')?.siteLabel, 'HQ Office');
      expect(controller.getHost('pc-beta')?.siteLabel, 'Branch 1');

      // Check secure tokens
      expect(await controller.getHostAuthToken('pc-alpha'), 'UP-AlphaToken999');
      expect(await controller.getHostAuthToken('pc-beta'), 'UP-BetaToken888');

      // Update host status
      await controller.updateHostStatus(
        'pc-alpha',
        HostHealthStatus.online,
        latencyMs: 8,
        osInfo: 'Windows 11',
        version: '2.0.0',
      );

      final updatedAlpha = controller.getHost('pc-alpha');
      expect(updatedAlpha?.status, HostHealthStatus.online);
      expect(updatedAlpha?.latencyMs, 8);
      expect(updatedAlpha?.osInfo, 'Windows 11');
    });

    test('Multiple printer queues associated with a single centralized host', () async {
      await controller.initialize();

      const host = PrintHost(
        id: 'central-server',
        name: 'Centralized Print Server',
        host: '192.168.0.209',
        port: 9123,
        siteLabel: 'HQ Server Room',
      );
      await controller.saveHost(host, authToken: 'UP-ServerToken111');

      // Associate 3 different queues with this central host
      final printer1 = PrinterDevice(
        id: 'p1',
        name: 'HP LaserJet Pro M12a',
        host: '192.168.0.209',
        shareName: 'HP_LaserJet_Pro_M12a',
        type: PrinterType.smb,
        useConnector: true,
        connectorPort: 9123,
        hostId: 'central-server',
      );
      final printer2 = PrinterDevice(
        id: 'p2',
        name: 'Shipping Thermal Label',
        host: '192.168.0.209',
        shareName: 'Zebra_ZD420',
        type: PrinterType.smb,
        useConnector: true,
        connectorPort: 9123,
        hostId: 'central-server',
      );
      final printer3 = PrinterDevice(
        id: 'p3',
        name: 'Office Color Copier',
        host: '192.168.0.209',
        shareName: 'Canon_iR_ADV',
        type: PrinterType.smb,
        useConnector: true,
        connectorPort: 9123,
        hostId: 'central-server',
      );

      await controller.savePrinter(printer1);
      await controller.savePrinter(printer2);
      await controller.savePrinter(printer3);

      final linked = controller.getPrintersForHost('central-server');
      expect(linked.length, 3);
      expect(linked.map((p) => p.name).toList(), containsAll([
        'HP LaserJet Pro M12a',
        'Shipping Thermal Label',
        'Office Color Copier',
      ]));

      // Check host retrieval for a specific printer
      final hostForP1 = controller.getHostForPrinter(printer1);
      expect(hostForP1?.name, 'Centralized Print Server');
      expect(hostForP1?.siteLabel, 'HQ Server Room');

      // When host is removed, printers are unlinked safely
      await controller.removeHost('central-server');
      expect(controller.getHost('central-server'), isNull);

      final unlinkedPrinters = controller.printers;
      expect(unlinkedPrinters.length, 3);
      for (final p in unlinkedPrinters) {
        expect(p.hostId, isNull);
      }
    });
  });

  group('WindowsConnectorService Multi-Host Simultaneous Health & Auth', () {
    late HttpServer server1;
    late HttpServer server2;
    late HttpServer server3;
    const connector = WindowsConnectorService();

    setUp(() async {
      // Server 1: Port A (e.g. 19123) with valid token (header only)
      server1 = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server1.listen((req) async {
        // Explicitly check that query string 'auth' is NOT accepted
        final tokenFromHeader = req.headers.value('X-Print-Auth-Token');
        final bearerHeader = req.headers.value('Authorization');
        final tokenFromBearer = (bearerHeader != null && bearerHeader.startsWith('Bearer '))
            ? bearerHeader.substring(7).trim()
            : null;

        final effectiveToken = tokenFromHeader ?? tokenFromBearer;

        if (effectiveToken != 'TOKEN-SERVER-1') {
          req.response.statusCode = HttpStatus.unauthorized;
          req.response.write(jsonEncode({'error': 'Unauthorized'}));
        } else if (req.uri.path == '/health') {
          req.response.statusCode = HttpStatus.ok;
          req.response.write(jsonEncode({
            'status': 'online',
            'hostname': 'WIN-HOST-1',
            'version': '2.0.0',
            'os': 'Windows 11',
          }));
        } else if (req.uri.path == '/printers') {
          req.response.statusCode = HttpStatus.ok;
          req.response.write(jsonEncode([
            {
              'name': 'HP LaserJet Pro M12a',
              'shareName': 'HP_LaserJet_Pro_M12a',
              'status': 'Ready',
              'isDefault': true,
              'driverName': 'HP LaserJet Pro M12a',
            }
          ]));
        }
        await req.response.close();
      });

      // Server 2: Port B with different token
      server2 = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server2.listen((req) async {
        final token = req.headers.value('X-Print-Auth-Token');
        if (token != 'TOKEN-SERVER-2') {
          req.response.statusCode = HttpStatus.unauthorized;
          req.response.write(jsonEncode({'error': 'Unauthorized'}));
        } else if (req.uri.path == '/health') {
          req.response.statusCode = HttpStatus.ok;
          req.response.write(jsonEncode({
            'status': 'online',
            'hostname': 'WIN-HOST-2',
            'version': '2.0.0',
            'os': 'Windows 10',
          }));
        }
        await req.response.close();
      });

      // Server 3: Port C (custom port)
      server3 = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server3.listen((req) async {
        if (req.uri.path == '/health') {
          req.response.statusCode = HttpStatus.ok;
          req.response.write(jsonEncode({
            'status': 'online',
            'hostname': 'WIN-REMOTE-VPN',
            'version': '2.0.0',
            'os': 'Windows Server 2022',
          }));
        }
        await req.response.close();
      });
    });

    tearDown(() async {
      await server1.close(force: true);
      await server2.close(force: true);
      await server3.close(force: true);
    });

    test('Queries 3 distinct hosts simultaneously with individual tokens and custom ports', () async {
      final futures = await Future.wait([
        connector.checkStatus('127.0.0.1', server1.port, authToken: 'TOKEN-SERVER-1'),
        connector.checkStatus('127.0.0.1', server2.port, authToken: 'TOKEN-SERVER-2'),
        connector.checkStatus('127.0.0.1', server3.port),
      ]);

      expect(futures[0].isOnline, isTrue);
      expect(futures[0].hostname, 'WIN-HOST-1');
      expect(futures[0].osInfo, 'Windows 11');

      expect(futures[1].isOnline, isTrue);
      expect(futures[1].hostname, 'WIN-HOST-2');
      expect(futures[1].osInfo, 'Windows 10');

      expect(futures[2].isOnline, isTrue);
      expect(futures[2].hostname, 'WIN-REMOTE-VPN');
      expect(futures[2].osInfo, 'Windows Server 2022');
    });

    test('Rejects host request when token is invalid or missing', () async {
      final resBadToken = await connector.checkStatus(
        '127.0.0.1',
        server1.port,
        authToken: 'WRONG-TOKEN',
      );
      expect(resBadToken.isOnline, isFalse);
      expect(resBadToken.isUnauthorized, isTrue);

      final resNoToken = await connector.checkStatus(
        '127.0.0.1',
        server1.port,
      );
      expect(resNoToken.isOnline, isFalse);
      expect(resNoToken.isUnauthorized, isTrue);
    });

    test('Fetches printer queue list for host 1', () async {
      final printers = await connector.listPrinters(
        '127.0.0.1',
        server1.port,
        authToken: 'TOKEN-SERVER-1',
      );
      expect(printers.length, 1);
      expect(printers.first.name, 'HP LaserJet Pro M12a');
      expect(printers.first.driverName, 'HP LaserJet Pro M12a');
    });
  });
}
