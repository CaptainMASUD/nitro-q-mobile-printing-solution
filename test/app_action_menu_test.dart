import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:universal_print/main.dart';
import 'package:universal_print/models/print_host.dart';
import 'package:universal_print/models/printer_device.dart';
import 'package:universal_print/screens/print_hosts_screen.dart';
import 'package:universal_print/services/app_controller.dart';
import 'package:universal_print/services/app_storage.dart';
import 'package:universal_print/theme/app_theme.dart';
import 'package:universal_print/widgets/app_action_menu.dart';

void main() {
  testWidgets('AppActionMenuButton opens custom styled popover and dispatches choice',
      (tester) async {
    String? picked;

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: Scaffold(
          body: Align(
            alignment: Alignment.topRight,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: AppActionMenuButton<String>(
                menuTitle: 'HP LaserJet Pro M12a',
                menuSubtitle: 'Windows • 192.168.15.12',
                menuIcon: Icons.print_rounded,
                items: buildPrinterMenuItems(isDefault: true),
                onSelected: (v) => picked = v,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byIcon(Icons.more_vert_rounded));
    await tester.pumpAndSettle();

    expect(find.text('HP LaserJet Pro M12a'), findsOneWidget);
    expect(find.text('Windows • 192.168.15.12'), findsOneWidget);
    expect(find.text('Default printer'), findsOneWidget);
    expect(find.text('Edit settings'), findsOneWidget);
    expect(find.text('Print test page'), findsOneWidget);
    expect(find.text('Remove printer'), findsOneWidget);

    await tester.tap(find.text('Edit settings'));
    await tester.pumpAndSettle();

    expect(picked, 'edit');
    expect(find.text('Remove printer'), findsNothing);
  });

  testWidgets('Custom printer three-dot menu renders without overflow on compact 320x568 at 1.35x',
      (tester) async {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final storage = AppStorage(inMemory: true);
    final controller = AppController(storage);
    await controller.initialize();
    await controller.savePrinter(const PrinterDevice(
      id: 'win_1',
      name: 'HP LaserJet Pro M12a Very Long Printer Name',
      host: '192.168.15.12',
      port: 9123,
      type: PrinterType.windowsConnector,
      shareName: 'HP_LaserJet_Pro_M12a',
      useConnector: true,
    ));

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark(),
        home: Builder(
          builder: (ctx) => MediaQuery(
            data: MediaQuery.of(ctx).copyWith(
              textScaler: const TextScaler.linear(1.35),
            ),
            child: PrintShell(controller: controller),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('nav_tab_1')));
    await tester.pumpAndSettle();

    final moreIcon = find.byIcon(Icons.more_vert_rounded);
    await tester.scrollUntilVisible(
      moreIcon,
      150,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();

    await tester.tap(moreIcon.first);
    await tester.pumpAndSettle();

    expect(find.text('Default printer'), findsOneWidget);
    expect(find.text('Edit settings'), findsOneWidget);
    expect(find.text('Print test page'), findsOneWidget);
    expect(find.text('Remove printer'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('PrintHostsScreen custom three-dot menu opens and lists host actions cleanly',
      (tester) async {
    final storage = AppStorage(inMemory: true);
    final controller = AppController(storage);
    await controller.initialize();
    await controller.saveHost(const PrintHost(
      id: 'h1',
      name: 'Office Server PC',
      host: '192.168.15.12',
      port: 9123,
    ));

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: PrintHostsScreen(controller: controller),
      ),
    );
    await tester.pumpAndSettle();

    final moreIcon = find.byIcon(Icons.more_vert_rounded);
    await tester.scrollUntilVisible(
      moreIcon,
      150,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();

    await tester.tap(moreIcon.first);
    await tester.pumpAndSettle();

    expect(find.text('Edit Host'), findsOneWidget);
    expect(find.text('Pair with Code'), findsOneWidget);
    expect(find.text('Remove Host'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
