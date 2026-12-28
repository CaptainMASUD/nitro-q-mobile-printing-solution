import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:universal_print/main.dart';
import 'package:universal_print/models/print_host.dart';
import 'package:universal_print/models/printer_device.dart';
import 'package:universal_print/screens/print_hosts_screen.dart';
import 'package:universal_print/services/app_controller.dart';
import 'package:universal_print/services/app_storage.dart';
import 'package:universal_print/utils/host_pairing_helper.dart';

void main() {
  group('Responsiveness & Layout Overflow Safety', () {
    final screenSizes = <String, Size>{
      'Ultra-compact phone (320x568)': const Size(320, 568),
      'Standard Android (360x800)': const Size(360, 800),
      'Modern phone (390x844)': const Size(390, 844),
      'Large phone (412x915)': const Size(412, 915),
      'Small tablet (600x960)': const Size(600, 960),
      'Large tablet (800x1280)': const Size(800, 1280),
    };

    for (final entry in screenSizes.entries) {
      testWidgets('Renders Home without overflow on ${entry.key}', (tester) async {
        tester.view.physicalSize = entry.value;
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final storage = AppStorage(inMemory: true);
        final controller = AppController(storage);
        await controller.initialize();

        await controller.savePrinter(PrinterDevice(
          id: 'win_1',
          name: 'HP LaserJet Pro M12a',
          host: '192.168.0.209',
          port: 9123,
          type: PrinterType.windowsConnector,
          shareName: 'HP_LaserJet_Pro_M12a',
          useConnector: true,
        ));
        await controller.setDefaultPrinter('win_1');

        await controller.savePrinter(PrinterDevice(
          id: 'ipp_1',
          name: 'Office IPP Printer',
          host: '192.168.0.150',
          port: 631,
          type: PrinterType.ipp,
          path: '/printers/office',
        ));

        await tester.pumpWidget(MaterialApp(
          home: PrintShell(controller: controller),
        ));
        await tester.pumpAndSettle();

        // Core top elements always visible
        expect(find.bySemanticsLabel('NitroQ'), findsOneWidget);
        expect(find.text('Print anywhere\non your network'), findsOneWidget);
        expect(find.text('Choose Document'), findsOneWidget);
        expect(find.text('HP LaserJet Pro M12a'), findsOneWidget);
        expect(find.text('Quick tools'), findsOneWidget);

        // Scroll down to ensure lower elements layout cleanly without overflow
        await tester.drag(find.byType(ListView), const Offset(0, -250));
        await tester.pumpAndSettle();

        expect(find.text('Print activity'), findsOneWidget);

        // Verify zero uncaught layout exceptions
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('Renders with 1.35x accessibility font scale without overflow', (tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final storage = AppStorage(inMemory: true);
      final controller = AppController(storage);
      await controller.initialize();

      await controller.savePrinter(PrinterDevice(
        id: 'win_1',
        name: 'HP LaserJet Pro M12a',
        host: '192.168.0.209',
        port: 9123,
        type: PrinterType.windowsConnector,
        shareName: 'HP_LaserJet_Pro_M12a',
        useConnector: true,
      ));

      await tester.pumpWidget(MaterialApp(
        home: MediaQuery(
          data: const MediaQueryData(
            textScaler: TextScaler.linear(1.35),
            size: Size(360, 800),
          ),
          child: PrintShell(controller: controller),
        ),
      ));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.text('Print anywhere\non your network'), findsOneWidget);
      expect(find.text('Quick tools'), findsOneWidget);
    });

    testWidgets('Renders Printers tab with Scan QR button without overflow on 320x568 and 1.35x scale', (tester) async {
      tester.view.physicalSize = const Size(320, 568);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final storage = AppStorage(inMemory: true);
      final controller = AppController(storage);
      await controller.initialize();

      await tester.pumpWidget(MaterialApp(
        home: MediaQuery(
          data: const MediaQueryData(
            textScaler: TextScaler.linear(1.35),
            size: Size(320, 568),
          ),
          child: PrintShell(controller: controller),
        ),
      ));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('nav_tab_1')));
      await tester.pumpAndSettle();

      expect(find.text('Scan QR'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('Renders PrintHostsScreen empty state without overflow on 320x568 and 1.35x scale', (tester) async {
      tester.view.physicalSize = const Size(320, 568);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final storage = AppStorage(inMemory: true);
      final controller = AppController(storage);
      await controller.initialize();

      await tester.pumpWidget(MaterialApp(
        home: MediaQuery(
          data: const MediaQueryData(
            textScaler: TextScaler.linear(1.35),
            size: Size(320, 568),
          ),
          child: PrintHostsScreen(controller: controller),
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.text('Windows Print Hosts'), findsOneWidget);
      expect(find.text('Scan QR Code'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('Renders populated PrintHostsScreen card without overflow on 320x568 and 1.35x scale', (tester) async {
      tester.view.physicalSize = const Size(320, 568);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final controller = AppController(AppStorage(inMemory: true));
      await controller.initialize();
      await controller.saveHost(
        const PrintHost(
          id: 'h_win',
          name: 'Windows PC (Main Office Print Server)',
          host: '192.168.15.12',
          port: 9123,
          siteLabel: 'Local Network',
          status: HostHealthStatus.online,
          latencyMs: 160,
          osInfo: 'Microsoft Windows NT 10.0.26100.0',
        ),
        authToken: 'UPD-TEST-TOKEN',
      );
      await controller.savePrinter(PrinterDevice(
        id: 'p_hp',
        name: 'HP LaserJet Pro M12a',
        host: '192.168.15.12',
        port: 9123,
        type: PrinterType.windowsConnector,
        shareName: 'HP LaserJet Pro M12a',
        useConnector: true,
        hostId: 'h_win',
      ));

      await tester.pumpWidget(MaterialApp(
        home: MediaQuery(
          data: const MediaQueryData(
            textScaler: TextScaler.linear(1.35),
            size: Size(320, 568),
          ),
          child: PrintHostsScreen(controller: controller),
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.text('Windows Print Hosts'), findsOneWidget);
      expect(find.text('Online • 160ms'), findsOneWidget);
      expect(find.text('• Windows 11'), findsOneWidget);
      expect(find.text('0 detected'), findsNothing);
      expect(find.text('Check Status'), findsOneWidget);
      expect(find.text('View Printers'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('Renders populated Printers tab card without overflow on 320x568 and 1.35x scale', (tester) async {
      tester.view.physicalSize = const Size(320, 568);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final controller = AppController(AppStorage(inMemory: true));
      await controller.initialize();
      await controller.saveHost(const PrintHost(
        id: 'h_win',
        name: 'Windows PC',
        host: '192.168.15.12',
        port: 9123,
      ));
      await controller.savePrinter(PrinterDevice(
        id: 'p_hp',
        name: 'HP LaserJet Pro M12a',
        host: '192.168.15.12',
        port: 9123,
        type: PrinterType.windowsConnector,
        shareName: 'HP LaserJet Pro M12a',
        useConnector: true,
        hostId: 'h_win',
      ));
      await controller.setDefaultPrinter('p_hp');

      await tester.pumpWidget(MaterialApp(
        home: MediaQuery(
          data: const MediaQueryData(
            textScaler: TextScaler.linear(1.35),
            size: Size(320, 568),
          ),
          child: PrintShell(controller: controller),
        ),
      ));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('nav_tab_1')));
      await tester.pumpAndSettle();

      expect(find.text('Your PC and Wi-Fi printers'), findsOneWidget);
      await tester.drag(find.byType(ListView).first, const Offset(0, -250));
      await tester.pumpAndSettle();

      expect(find.text('HP LaserJet Pro M12a'), findsOneWidget);
      expect(find.text('Default'), findsOneWidget);
      expect(find.text('Check'), findsOneWidget);
      expect(find.text('Test Page'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('Pair Windows PC dialog keeps Cancel on one line on compact width', (tester) async {
      tester.view.physicalSize = const Size(320, 568);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final controller = AppController(AppStorage(inMemory: true));
      await controller.initialize();

      await tester.pumpWidget(MaterialApp(
        home: Builder(
          builder: (ctx) => Scaffold(
            body: Center(
              child: FilledButton(
                onPressed: () => HostPairingHelper.showPairDialog(
                  ctx,
                  controller: controller,
                  initialHost: const PrintHost(
                    id: 'h1',
                    name: 'Office PC',
                    host: '192.168.0.209',
                    port: 9123,
                  ),
                ),
                child: const Text('Open Pair'),
              ),
            ),
          ),
        ),
      ));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Open Pair'));
      await tester.pumpAndSettle();

      final cancelFinder = find.text('Cancel');
      expect(cancelFinder, findsOneWidget);
      expect(find.text('Pair Securely'), findsOneWidget);

      // Single-line Cancel text height stays strictly <= 28px (multi-line wrap would be >= 32px)
      final cancelSize = tester.getSize(cancelFinder);
      expect(cancelSize.height, lessThanOrEqualTo(28));
      expect(tester.takeException(), isNull);
    });
  });
}
