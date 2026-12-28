import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:universal_print/main.dart';
import 'package:universal_print/models/print_record.dart';
import 'package:universal_print/models/printer_device.dart';
import 'package:universal_print/screens/print_hosts_screen.dart';
import 'package:universal_print/services/app_controller.dart';
import 'package:universal_print/services/app_storage.dart';
import 'package:universal_print/utils/host_pairing_helper.dart';
import 'package:universal_print/widgets/feature_card.dart';
import 'package:universal_print/widgets/nitro_mobile_artwork.dart';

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
    expect(find.text('Print anywhere\non your network'), findsOneWidget);
    expect(find.text('Choose Document'), findsOneWidget);
    expect(find.text('Quick tools'), findsOneWidget);
    expect(find.text('Print activity'), findsOneWidget);

    // 2. Tap floating nav 'Printers' (index 1)
    await tester.tap(find.byKey(const Key('nav_tab_1')));
    await tester.pumpAndSettle();

    // Verify Printers tab is shown
    expect(find.text('Printers & devices'), findsOneWidget);
    expect(find.text('SAVED PRINTERS (0)'), findsOneWidget);

    // 3. Tap floating nav 'History' (index 2)
    await tester.tap(find.byKey(const Key('nav_tab_2')));
    await tester.pumpAndSettle();

    // Verify History tab is shown
    expect(find.text('Print history'), findsOneWidget);

    // 4. Tap floating nav 'Settings' (index 3)
    await tester.tap(find.byKey(const Key('nav_tab_3')));
    await tester.pumpAndSettle();

    // Verify Settings tab is shown
    expect(find.text('Preferences'), findsOneWidget);

    // 5. Tap floating nav 'Home' (index 0)
    await tester.tap(find.byKey(const Key('nav_tab_0')));
    await tester.pumpAndSettle();

    // Verify back on Home
    expect(find.text('Quick tools'), findsOneWidget);

    // 6. Tap 'PRINT DESTINATION' card -> switches to Printers tab via sheet or direct tap
    await tester.tap(find.text('Choose printer'));
    await tester.pumpAndSettle();
    expect(find.text('Printers & devices'), findsOneWidget);

    // 7. Go back to Home and tap 'View all' on Print activity -> switches to History tab
    await tester.tap(find.byKey(const Key('nav_tab_0')));
    await tester.pumpAndSettle();
    expect(find.text('Print activity'), findsOneWidget);

    await tester.tap(find.text('View all'));
    await tester.pumpAndSettle();
    expect(find.text('Print history'), findsOneWidget);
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

    // Top AppBar & actions
    expect(find.bySemanticsLabel('NitroQ'), findsOneWidget);
    expect(find.byTooltip('Notifications'), findsOneWidget);
    expect(find.byTooltip('Settings'), findsWidgets);

    // Hero banner & destination selector
    expect(find.text('Print anywhere\non your network'), findsOneWidget);
    expect(find.text('Wi-Fi, Windows PC & USB'), findsOneWidget);
    expect(find.text('Choose Document'), findsOneWidget);
    expect(find.text('Add a printer'), findsOneWidget);
    expect(find.text('Choose printer'), findsOneWidget);

    // Quick tools
    expect(find.text('Quick tools'), findsOneWidget);
    expect(find.text('Files'), findsOneWidget);
    expect(find.text('Photos'), findsOneWidget);
    expect(find.text('PC folders'), findsOneWidget);
    expect(find.text('Scan QR'), findsOneWidget);

    // Print activity
    expect(find.text('Print activity'), findsOneWidget);
    expect(find.text('View all'), findsOneWidget);

    // Floating Bottom Navigation Bar items + Quick Print CTA
    expect(find.text('Home'), findsOneWidget);
    expect(find.text('Printers'), findsOneWidget);
    expect(find.text('History'), findsOneWidget);
    expect(find.byTooltip('Quick Print'), findsOneWidget);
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
    await tester.tap(find.byKey(const Key('nav_tab_1')));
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
    await tester.tap(find.byKey(const Key('nav_tab_1')));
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
    await tester.tap(find.byKey(const Key('nav_tab_1')));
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

    // Home includes the Quick tools Scan QR tile; Printers tab also exposes Scan QR header action
    expect(find.text('Scan QR'), findsOneWidget);

    // Printers tab exposes one-tap Scan QR header action
    await tester.tap(find.byKey(const Key('nav_tab_1')));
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

  testWidgets('Home Print activity renders live job progress, badges, and Change printer sheet', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final storage = AppStorage(inMemory: true);
    final controller = AppController(storage);
    await controller.initialize();

    await controller.savePrinter(const PrinterDevice(
      id: 'p_office',
      name: 'Office printer',
      host: '192.168.1.50',
      port: 631,
      type: PrinterType.ipp,
    ));
    await controller.savePrinter(const PrinterDevice(
      id: 'p_backup',
      name: 'Reception HP',
      host: '192.168.1.51',
      port: 631,
      type: PrinterType.ipp,
    ));
    await controller.setDefaultPrinter('p_office');

    await controller.addRecord(PrintRecord(
      id: 'j_active',
      fileName: 'Project brief.pdf',
      destination: 'Office printer',
      date: DateTime.now(),
      status: 'Printing',
      pageCount: 4,
      pagesPrinted: 2,
      progressPercent: 50,
      canPause: true,
    ));
    await controller.addRecord(PrintRecord(
      id: 'j_docx',
      fileName: 'Notes.docx',
      destination: 'Office printer',
      date: DateTime.now(),
      status: 'Completed',
      confirmedPrinted: true,
    ));
    await controller.addRecord(PrintRecord(
      id: 'j_xlsx',
      fileName: 'Budget.xlsx',
      destination: 'Office printer',
      date: DateTime.now().subtract(const Duration(days: 1)),
      status: 'Completed',
      confirmedPrinted: true,
    ));

    await tester.pumpWidget(MaterialApp(
      home: PrintShell(controller: controller),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));

    expect(find.text('Office printer'), findsOneWidget);
    expect(find.text('Change printer'), findsOneWidget);
    expect(find.text('Project brief.pdf'), findsWidgets);
    expect(find.text('Printing • 2 of 4 pages'), findsOneWidget);
    expect(find.text('PDF'), findsOneWidget);
    expect(find.text('Notes.docx'), findsOneWidget);
    expect(find.text('DOCX'), findsOneWidget);
    await tester.drag(find.byType(ListView).first, const Offset(0, -180));
    await tester.pump(const Duration(milliseconds: 250));
    expect(find.text('Budget.xlsx'), findsOneWidget);
    expect(find.text('XLSX'), findsOneWidget);
    expect(find.text('Yesterday'), findsOneWidget);
    expect(find.text('Printed'), findsNWidgets(2));
    expect(find.byIcon(Icons.pause_rounded), findsOneWidget);

    await tester.drag(find.byType(ListView).first, const Offset(0, 180));
    await tester.pump(const Duration(milliseconds: 250));
    await tester.tap(find.text('Change printer'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(find.text('Choose print destination'), findsOneWidget);
    expect(find.text('Reception HP'), findsOneWidget);
    expect(find.byType(MobilePrinterClayIcon), findsNWidgets(3));
    expect(find.byType(MobileHostClayIcon), findsOneWidget);
    expect(find.byIcon(Icons.desktop_windows_rounded), findsNothing);
    expect(find.byIcon(Icons.print_outlined), findsNothing);
    await tester.tap(find.text('Reception HP'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));

    expect(controller.defaultPrinterId, 'p_backup');
    expect(find.text('Reception HP'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
