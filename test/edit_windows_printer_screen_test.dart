import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:universal_print/models/print_host.dart';
import 'package:universal_print/models/printer_device.dart';
import 'package:universal_print/screens/edit_windows_printer_screen.dart';
import 'package:universal_print/services/app_controller.dart';
import 'package:universal_print/services/app_storage.dart';
import 'package:universal_print/services/windows_connector_service.dart';

void main() {
  testWidgets('EditWindowsPrinterScreen renders all fields with global theme', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final storage = AppStorage(inMemory: true);
    final controller = AppController(storage);
    await controller.initialize();

    // 1 host in controller
    final host = PrintHost(
      id: 'h1',
      name: 'Host PC',
      host: '192.168.0.209',
      port: 9123,
      secure: true,
      discoveredPrinters: [
        WindowsPrinterInfo(name: 'HP LaserJet Pro M12a', shareName: 'HP_M12a', isDefault: true, status: 'Normal'),
      ],
    );
    await controller.saveHost(host);

    final appTheme = ThemeData(
      useMaterial3: true,
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(0, 50),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(0, 50),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        ),
      ),
    );

    // Test 1: Add Windows Printer (current = null)
    await tester.pumpWidget(MaterialApp(
      theme: appTheme,
      home: EditWindowsPrinterScreen(
        controller: controller,
        current: null,
      ),
    ));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text('Add Windows Printer'), findsOneWidget);
    expect(find.text('Printer display name'), findsOneWidget);
    expect(find.text('Windows PC IP address or hostname'), findsOneWidget);
    expect(find.text('Printer share name / queue'), findsOneWidget);
    expect(find.text('Detect'), findsOneWidget);
    expect(find.text('Windows Print Connector'), findsOneWidget);
    expect(find.text('Scan QR'), findsOneWidget);
    expect(find.text('Pair PIN / Link'), findsOneWidget);
    expect(find.text('Test Connection Now'), findsOneWidget);
    expect(find.text('Save Printer'), findsOneWidget);

    // Test 2: Edit Windows Printer with existing printer
    final existing = PrinterDevice(
      id: 'p1',
      name: 'HP LaserJet Pro M12a',
      host: '192.168.0.209',
      port: 445,
      type: PrinterType.smb,
      shareName: 'HP_M12a',
      useConnector: true,
      connectorPort: 9123,
      hostId: 'h1',
    );

    await tester.pumpWidget(MaterialApp(
      theme: appTheme,
      home: EditWindowsPrinterScreen(
        controller: controller,
        current: existing,
      ),
    ));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text('Edit Windows Printer'), findsOneWidget);
    expect(find.text('Printer display name'), findsOneWidget);
    expect(find.text('Windows PC IP address or hostname'), findsOneWidget);
    expect(find.text('Printer share name / queue'), findsOneWidget);
    expect(find.text('Detect'), findsOneWidget);
    expect(find.text('Save Changes'), findsOneWidget);

    // Test 3: Edit with mismatched hostId (orphan host)
    final orphan = PrinterDevice(
      id: 'p2',
      name: 'Orphan Printer',
      host: '10.0.0.99',
      port: 445,
      type: PrinterType.smb,
      shareName: 'OrphanShare',
      useConnector: true,
      connectorPort: 9123,
      hostId: 'deleted_host_id_999',
    );

    await tester.pumpWidget(MaterialApp(
      theme: appTheme,
      home: EditWindowsPrinterScreen(
        controller: controller,
        current: orphan,
      ),
    ));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text('Edit Windows Printer'), findsOneWidget);
    expect(find.text('Printer display name'), findsOneWidget);
    expect(find.text('Save Changes'), findsOneWidget);
  });
}
