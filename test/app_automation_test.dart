import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:universal_print/models/print_host.dart';
import 'package:universal_print/models/printer_device.dart';
import 'package:universal_print/screens/tabs/printers_tab.dart';
import 'package:universal_print/screens/tabs/settings_tab.dart';
import 'package:universal_print/services/app_controller.dart';
import 'package:universal_print/services/app_storage.dart';
import 'package:universal_print/services/document_service.dart';
import 'package:universal_print/services/windows_connector_service.dart';
import 'package:universal_print/theme/app_theme.dart';
import 'package:universal_print/widgets/print_options_sheet.dart';

void main() {
  group('AppController Automation', () {
    test('syncPrintersFromHost skips virtual queues, avoids duplicates, and promotes Windows default',
        () async {
      final controller = AppController(AppStorage(inMemory: true));
      await controller.initialize();

      const host = PrintHost(
        id: 'office_pc',
        name: 'Office PC',
        host: '192.168.1.50',
        port: 9123,
        authToken: 'secret-tok',
        certificateSha256: 'aa:bb:cc:dd',
        discoveredPrinters: [
          WindowsPrinterInfo(
            name: 'Microsoft Print to PDF',
            shareName: 'Microsoft Print to PDF',
            status: 'Ready',
          ),
          WindowsPrinterInfo(
            name: 'Canon LBP6030',
            shareName: 'Canon_LBP6030',
            status: 'Ready',
            isDefault: false,
          ),
          WindowsPrinterInfo(
            name: 'HP LaserJet Pro M12a',
            shareName: 'HPLaserJet',
            status: 'Ready',
            isDefault: true,
          ),
          WindowsPrinterInfo(
            name: 'Fax',
            status: 'Offline',
          ),
        ],
      );
      await controller.saveHost(host);

      final synced = await controller.syncPrintersFromHost(host);
      expect(synced.length, 2);
      expect(controller.printers.map((p) => p.name), [
        'HP LaserJet Pro M12a',
        'Canon LBP6030',
      ]);
      expect(controller.defaultPrinter?.name, 'HP LaserJet Pro M12a');
      expect(controller.defaultPrinter?.hostId, 'office_pc');

      // Re-syncing the same host updates in place without duplicates
      final resynced = await controller.syncPrintersFromHost(host);
      expect(resynced.length, 2);
      expect(controller.printers.length, 2);
    });

    test('reconcileDiscoveredHosts heals rotated DHCP IPs via pinned SHA-256 fingerprint',
        () async {
      final controller = AppController(AppStorage(inMemory: true));
      await controller.initialize();

      const savedHost = PrintHost(
        id: 'h_office',
        name: 'Office Server',
        host: '192.168.0.10',
        port: 9123,
        certificateSha256: 'DE:AD:BE:EF:01',
      );
      await controller.saveHost(savedHost);
      await controller.savePrinter(const PrinterDevice(
        id: 'p_hp',
        name: 'HP LaserJet Pro M12a',
        host: '192.168.0.10',
        port: 445,
        type: PrinterType.windowsConnector,
        shareName: 'HPLaserJet',
        useConnector: true,
        connectorPort: 9123,
        connectorCertificateSha256: 'DE:AD:BE:EF:01',
        hostId: 'h_office',
      ));

      final healed = await controller.reconcileDiscoveredHosts([
        const PrintHost(
          id: 'beacon_1',
          name: 'Office Server',
          host: '192.168.15.44',
          port: 9443,
          certificateSha256: 'de:ad:be:ef:01',
          isDiscovered: true,
        ),
        const PrintHost(
          id: 'beacon_other',
          name: 'Stranger PC',
          host: '192.168.15.99',
          port: 9123,
          certificateSha256: '11:22:33:44',
          isDiscovered: true,
        ),
      ]);

      expect(healed, 1);
      expect(controller.getHost('h_office')?.host, '192.168.15.44');
      expect(controller.getHost('h_office')?.port, 9443);
      expect(controller.printers.single.host, '192.168.15.44');
      expect(controller.printers.single.connectorPort, 9443);
    });
  });

  group('UI Clarity & Automation Widget Behavior', () {
    testWidgets('PrintOptionsSheet prioritizes default printer ahead of Android spooler',
        (tester) async {
      final doc = SelectedDocument(
        name: 'Contract.pdf',
        bytes: Uint8List.fromList(utf8.encode('%PDF-1.4 mock')),
      );
      const secondary = PrinterDevice(
        id: 'p_2',
        name: 'Secondary IPP',
        host: '192.168.1.20',
      );
      const preferred = PrinterDevice(
        id: 'p_default',
        name: 'HP LaserJet Pro M12a',
        host: '192.168.1.50',
        type: PrinterType.windowsConnector,
        shareName: 'HPLaserJet',
        useConnector: true,
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: Scaffold(
            body: PrintOptionsSheet(
              document: doc,
              printers: const [secondary, preferred],
              defaultPrinterId: 'p_default',
              onSelectSystem: (_) {},
              onSelectPrinter: (_, __) {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Default printer is pre-selected in the closed dropdown
      expect(find.text('HP LaserJet Pro M12a'), findsOneWidget);
      expect(find.textContaining('Default •'), findsOneWidget);

      // Open dropdown popover to verify ranking order
      await tester.tap(find.text('HP LaserJet Pro M12a'));
      await tester.pumpAndSettle();

      final defaultDy =
          tester.getTopLeft(find.text('HP LaserJet Pro M12a').last).dy;
      final secondaryDy = tester.getTopLeft(find.text('Secondary IPP')).dy;
      final androidDy =
          tester.getTopLeft(find.text('Android print service')).dy;

      expect(defaultDy, lessThan(secondaryDy));
      expect(secondaryDy, lessThan(androidDy));
    });

    testWidgets('PrintersTab hides already-paired hosts and saved IPP printers from nearby lists',
        (tester) async {
      final controller = AppController(AppStorage(inMemory: true));
      await controller.initialize();
      await controller.saveHost(const PrintHost(
        id: 'h1',
        name: 'My Server PC',
        host: '192.168.1.50',
        port: 9123,
        certificateSha256: 'AA:BB',
      ));
      await controller.savePrinter(const PrinterDevice(
        id: 'ipp_1',
        name: 'Canon Office',
        host: '192.168.1.77',
        port: 631,
      ));

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: Scaffold(
            body: PrintersTab(
              controller: controller,
              selected: null,
              discovering: false,
              discoveredHosts: const [
                PrintHost(
                  id: 'd1',
                  name: 'My Server PC',
                  host: '192.168.1.50',
                  port: 9123,
                  certificateSha256: 'aa:bb',
                ),
                PrintHost(
                  id: 'd2',
                  name: 'New Reception PC',
                  host: '192.168.1.88',
                  port: 9123,
                  certificateSha256: 'cc:dd',
                ),
              ],
              discoveredPrinters: const [
                PrinterDevice(
                  id: 'dip_1',
                  name: 'Canon Office',
                  host: '192.168.1.77',
                  port: 631,
                ),
                PrinterDevice(
                  id: 'dip_2',
                  name: 'Brother Wi-Fi',
                  host: '192.168.1.99',
                  port: 631,
                ),
              ],
              onRefreshStatuses: () async {},
              onScanQr: () {},
              onScanNetwork: () {},
              onOpenPrintHosts: () {},
              onAddWindowsPrinter: () {},
              onAddIppPrinter: () {},
              onEditPrinter: (_) {},
              onCheckPrinter: (_) {},
              onPrintTestPage: (_) {},
              onPrintToDevice: (_) {},
              onDeletePrinter: (_) async {},
              onPairDiscoveredHost: (_) async {},
              onSaveDiscoveredIpp: (_) {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(
        find.text('NEARBY WINDOWS PCs (1)'),
        180,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('NEARBY WINDOWS PCs (1)'), findsOneWidget);
      expect(find.text('New Reception PC'), findsOneWidget);

      await tester.scrollUntilVisible(
        find.text('Brother Wi-Fi'),
        180,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('FOUND ON WI-FI (1)'), findsOneWidget);
      expect(find.text('Brother Wi-Fi'), findsOneWidget);
    });

    testWidgets('SettingsTab grouped minimal layout renders without overflow on 320x568 at 1.35x',
        (tester) async {
      tester.view.physicalSize = const Size(320, 568);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final controller = AppController(AppStorage(inMemory: true));
      await controller.initialize();

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: Builder(
            builder: (ctx) => MediaQuery(
              data: MediaQuery.of(ctx).copyWith(
                textScaler: const TextScaler.linear(1.35),
              ),
              child: Scaffold(
                body: SettingsTab(
                  controller: controller,
                  onOpenPrintHosts: () {},
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(
        find.text('On-device vault'),
        180,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('SYSTEM & PRIVACY'), findsOneWidget);
      expect(find.text('On-device vault'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
