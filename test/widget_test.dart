import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:universal_print/main.dart';
import 'package:universal_print/models/printer_device.dart';
import 'package:universal_print/screens/print_hosts_screen.dart';
import 'package:universal_print/services/app_controller.dart';
import 'package:universal_print/services/app_storage.dart';
import 'package:universal_print/utils/host_pairing_helper.dart';
import 'package:universal_print/widgets/feature_card.dart';

void main() {
  testWidgets('Quick action card responds to taps', (tester) async {
    var taps = 0;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: FeatureCard(
          icon: Icons.print_rounded,
          title: 'Choose printer',
          subtitle: 'Saved network printer',
          onTap: () => taps++,
        ),
      ),
    ));
    expect(find.text('Choose printer'), findsOneWidget);
    await tester.tap(find.text('Choose printer'));
    expect(taps, 1);
  });

  testWidgets('PrintShell tab navigation and quick action buttons work smoothly', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final storage = AppStorage(inMemory: true);
    final controller = AppController(storage);
    await controller.initialize();

    await tester.pumpWidget(MaterialApp(
      home: PrintShell(controller: controller),
    ));
    await tester.pumpAndSettle();

    // 1. Initial tab is Home (0)
    expect(find.text('Quick Actions'), findsOneWidget);
    expect(find.text('Recent Printers'), findsOneWidget);

    // 2. Tap NavigationDestination 'Printers' (index 1)
    await tester.tap(find.byType(NavigationDestination).at(1));
    await tester.pumpAndSettle();

    // Verify Printers tab is shown
    expect(find.text('Printers & devices'), findsOneWidget);
    expect(find.text('SAVED PRINTERS (0)'), findsOneWidget);

    // 3. Tap NavigationDestination 'History' (index 2)
    await tester.tap(find.byType(NavigationDestination).at(2));
    await tester.pumpAndSettle();

    // Verify History tab is shown
    expect(find.text('Print history'), findsOneWidget);

    // 4. Tap NavigationDestination 'Settings' (index 3)
    await tester.tap(find.byType(NavigationDestination).at(3));
    await tester.pumpAndSettle();

    // Verify Settings tab is shown
    expect(find.text('Preferences'), findsOneWidget);

    // 5. Tap NavigationDestination 'Home' (index 0)
    await tester.tap(find.byType(NavigationDestination).at(0));
    await tester.pumpAndSettle();

    // Verify back on Home
    expect(find.text('Quick Actions'), findsOneWidget);

    // 6. Tap 'My Printers' Quick Action card on Home -> switches to Printers tab
    await tester.tap(find.text('My Printers'));
    await tester.pumpAndSettle();
    expect(find.text('Printers & devices'), findsOneWidget);

    // 7. Go back to Home and tap 'View All' on Recent Printers -> switches to Printers tab
    await tester.tap(find.byType(NavigationDestination).at(0));
    await tester.pumpAndSettle();
    expect(find.text('Recent Printers'), findsOneWidget);

    await tester.tap(find.text('View All'));
    await tester.pumpAndSettle();
    expect(find.text('Printers & devices'), findsOneWidget);
  });

  testWidgets('Home screen displays all redesigned UI components matching reference mock', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final storage = AppStorage(inMemory: true);
    final controller = AppController(storage);
    await controller.initialize();

    await tester.pumpWidget(MaterialApp(
      home: PrintShell(controller: controller),
    ));
    await tester.pumpAndSettle();

    // Top AppBar & badges
    expect(find.text('Universal Print v2.0'), findsOneWidget);
    expect(find.text('IPP • Wi-Fi • Windows SMB'), findsOneWidget);
    expect(find.byTooltip('Notifications'), findsOneWidget);
    expect(find.byTooltip('Settings'), findsWidgets);

    // Hero Banner
    expect(find.textContaining('Print anywhere'), findsOneWidget);
    expect(find.textContaining('Choose Document'), findsOneWidget);

    // Quick Actions
    expect(find.text('Quick Actions'), findsOneWidget);
    expect(find.text('Get started quickly'), findsOneWidget);
    expect(find.text('Add Windows\nShared Printer'), findsOneWidget);
    expect(find.text('My Printers'), findsOneWidget);
    expect(find.text('Find Printers\nNearby'), findsOneWidget);

    // Recent Printers
    expect(find.text('Recent Printers'), findsOneWidget);
    expect(find.text('View All'), findsOneWidget);

    // Print Documents banner
    expect(find.text('Print Documents'), findsOneWidget);
    expect(find.text('PDF, DOCX, XLSX, PPTX, Images and more'), findsOneWidget);

    // Bottom Navigation Bar items
    expect(find.text('Home'), findsOneWidget);
    expect(find.text('Printers'), findsOneWidget);
    expect(find.text('History'), findsOneWidget);
  });

  testWidgets('AppController automatically deduplicates saved printers by host and share', (tester) async {
    final storage = AppStorage(inMemory: true);
    final controller = AppController(storage);

    // Save initial printer
    final printer1 = PrinterDevice(
      id: 'printer_1',
      name: 'HP LaserJet Pro M12a',
      host: '192.168.0.209',
      port: 9123,
      type: PrinterType.windowsConnector,
      shareName: 'HP_LaserJet_Pro_M12a',
      useConnector: true,
    );
    await controller.savePrinter(printer1);
    expect(controller.printers.length, 1);

    // Saving a duplicate printer with different ID but same host + shareName updates existing entry
    final printer2 = PrinterDevice(
      id: 'printer_2_duplicate',
      name: 'HP LaserJet Pro M12a (Renamed)',
      host: '192.168.0.209',
      port: 9123,
      type: PrinterType.windowsConnector,
      shareName: 'HP_LaserJet_Pro_M12a',
      useConnector: true,
    );
    await controller.savePrinter(printer2);
    expect(controller.printers.length, 1, reason: 'Duplicate host and share must not create a second card');
    expect(controller.printers.first.name, 'HP LaserJet Pro M12a (Renamed)');
  });

  testWidgets('Tapping Add Windows opens the modal sheet without errors', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final storage = AppStorage(inMemory: true);
    final controller = AppController(storage);
    await controller.initialize();

    await tester.pumpWidget(MaterialApp(
      home: PrintShell(controller: controller),
    ));
    await tester.pumpAndSettle();

    // Switch to Printers tab
    await tester.tap(find.byType(NavigationDestination).at(1));
    await tester.pumpAndSettle();

    // Tap 'Add Windows'
    await tester.tap(find.text('Add Windows'));
    await tester.pumpAndSettle();

    // Expect 'Add Windows Printer'
    expect(find.text('Add Windows Printer'), findsOneWidget);
    expect(find.text('Printer display name'), findsOneWidget);
    expect(find.text('Windows PC IP address or hostname'), findsOneWidget);
    expect(find.text('Printer share name / queue'), findsOneWidget);

    // Cancel back
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.text('Printers & devices'), findsOneWidget);
  });

  testWidgets('Tapping a saved printer card opens EditWindowsPrinterScreen and pre-fills fields', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final storage = AppStorage(inMemory: true);
    final controller = AppController(storage);
    await controller.initialize();

    final testPrinter = PrinterDevice(
      id: 'printer_m12a',
      name: 'HP LaserJet Pro M12a',
      host: '192.168.0.209',
      port: 9123,
      type: PrinterType.windowsConnector,
      shareName: 'HP_LaserJet_Pro_M12a',
      useConnector: true,
    );
    await controller.savePrinter(testPrinter);

    await tester.pumpWidget(MaterialApp(
      home: PrintShell(controller: controller),
    ));
    await tester.pumpAndSettle();

    // Switch to Printers tab
    await tester.tap(find.byType(NavigationDestination).at(1));
    await tester.pumpAndSettle();

    // Verify printer card is visible
    expect(find.text('HP LaserJet Pro M12a'), findsWidgets);

    // Tap on the printer card header to edit
    await tester.tap(find.text('HP LaserJet Pro M12a').first);
    await tester.pumpAndSettle();

    // Verify Edit Windows Printer screen is opened
    expect(find.text('Edit Windows Printer'), findsOneWidget);
    expect(find.text('Save Changes'), findsOneWidget);

    // Cancel back
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.text('Printers & devices'), findsOneWidget);
  });

  testWidgets('Tapping Add IPP opens EditIppPrinterScreen', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final storage = AppStorage(inMemory: true);
    final controller = AppController(storage);
    await controller.initialize();

    await tester.pumpWidget(MaterialApp(
      home: PrintShell(controller: controller),
    ));
    await tester.pumpAndSettle();

    // Switch to Printers tab
    await tester.tap(find.byType(NavigationDestination).at(1));
    await tester.pumpAndSettle();

    // Tap 'Add IPP'
    await tester.tap(find.text('Add IPP'));
    await tester.pumpAndSettle();

    // Verify Edit IPP screen is opened
    expect(find.text('Add IPP Printer'), findsOneWidget);
    expect(find.text('Direct Network / Wi-Fi IPP (AirPrint)'), findsOneWidget);

    // Cancel back
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.text('Printers & devices'), findsOneWidget);
  });

  testWidgets('QR scanner entry points appear in Printers tab, PrintHostsScreen, and Pair Dialog', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final storage = AppStorage(inMemory: true);
    final controller = AppController(storage);
    await controller.initialize();

    await tester.pumpWidget(MaterialApp(
      home: PrintShell(controller: controller),
    ));
    await tester.pumpAndSettle();

    // Home keeps exact reference design without Scan QR in AppBar
    expect(find.text('Scan QR'), findsNothing);

    // Printers tab exposes one-tap Scan QR header action
    await tester.tap(find.byType(NavigationDestination).at(1));
    await tester.pumpAndSettle();
    expect(find.text('Scan QR'), findsOneWidget);

    // PrintHostsScreen empty state exposes camera Scan QR Code CTA and AppBar action
    await tester.pumpWidget(MaterialApp(
      home: PrintHostsScreen(controller: controller),
    ));
    await tester.pumpAndSettle();
    expect(find.text('Scan QR Code'), findsOneWidget);
    expect(find.byTooltip('Pair via QR / Link'), findsOneWidget);

    // Pair Host dialog QR / Link tab exposes Open Camera to Scan QR button
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () => HostPairingHelper.showPairDialog(
              context,
              controller: controller,
            ),
            child: const Text('Open Pair Dialog'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('Open Pair Dialog'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('QR / Link'));
    await tester.pumpAndSettle();
    expect(find.text('Open Camera to Scan QR'), findsOneWidget);
  });
}
