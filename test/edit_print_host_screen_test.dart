import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:universal_print/models/print_host.dart';
import 'package:universal_print/screens/edit_print_host_screen.dart';
import 'package:universal_print/screens/print_hosts_screen.dart';
import 'package:universal_print/services/app_controller.dart';
import 'package:universal_print/services/app_storage.dart';
import 'package:universal_print/theme/app_theme.dart';

void main() {
  testWidgets('Tapping Add First Host opens full-screen EditPrintHostScreen', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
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
        home: PrintHostsScreen(controller: controller),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Add First Host'));
    await tester.pumpAndSettle();

    expect(find.byType(EditPrintHostScreen), findsOneWidget);
    expect(find.text('Add Print Host'), findsOneWidget);
    expect(find.text('Windows PC Connection'), findsOneWidget);
    expect(find.text('Quick Auto-Setup'), findsOneWidget);
    expect(find.text('Scan QR'), findsOneWidget);
    expect(find.text('Pair with PIN'), findsOneWidget);
    expect(find.text('PC display name'), findsOneWidget);
    expect(find.text('IP address or hostname'), findsOneWidget);
    expect(find.text('Test Connection Now'), findsOneWidget);
    expect(find.text('Save Host'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.text('Windows Print Hosts'), findsOneWidget);
  });

  testWidgets('EditPrintHostScreen saves updated host and preserves existing metadata', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final controller = AppController(AppStorage(inMemory: true));
    await controller.initialize();

    const fingerprint =
        '0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef';
    await controller.saveHost(
      const PrintHost(
        id: 'host_1',
        name: 'Office PC',
        host: '192.168.15.12',
        port: 9123,
        siteLabel: 'Local Office',
        secure: true,
        certificateSha256: fingerprint,
      ),
      authToken: 'UPD-TEST-TOKEN',
    );

    final existing = controller.getHost('host_1')!;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: EditPrintHostScreen(
          controller: controller,
          current: existing,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Edit Print Host'), findsOneWidget);
    expect(find.text('Save Changes'), findsOneWidget);

    await tester.enterText(
      find.widgetWithText(TextFormField, 'Office PC'),
      'Warehouse PC',
    );
    await tester.tap(find.text('Save Changes'));
    await tester.pumpAndSettle();

    expect(controller.getHost('host_1')?.name, 'Warehouse PC');
    expect(controller.getHost('host_1')?.host, '192.168.15.12');
    expect(tester.takeException(), isNull);
  });

  testWidgets('EditPrintHostScreen renders cleanly on 320x568 with 1.35x scale', (tester) async {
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
        home: MediaQuery(
          data: const MediaQueryData(
            textScaler: TextScaler.linear(1.35),
            size: Size(320, 568),
          ),
          child: EditPrintHostScreen(controller: controller),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Add Print Host'), findsOneWidget);
    await tester.drag(find.byType(SingleChildScrollView), const Offset(0, -240));
    await tester.pumpAndSettle();
    expect(find.text('Port (Default: 9123)'), findsOneWidget);
    expect(find.text('Save Host'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
