import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:universal_print/models/print_job_options.dart';
import 'package:universal_print/models/printer_device.dart';
import 'package:universal_print/models/printer_health.dart';
import 'package:universal_print/screens/tabs/printers_tab.dart';
import 'package:universal_print/services/app_controller.dart';
import 'package:universal_print/services/app_storage.dart';
import 'package:universal_print/services/document_service.dart';
import 'package:universal_print/theme/app_theme.dart';
import 'package:universal_print/widgets/print_options_sheet.dart';

void main() {
  group('Smart Printer Management - Widget Tests', () {
    testWidgets('PrintersTab renders groups, supply strip, paper-jam banner, and failover without overflow on 320x568 at 1.35x', (tester) async {
      tester.view.physicalSize = const Size(320, 568);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final controller = AppController(AppStorage(inMemory: true));
      await controller.initialize();
      await controller.savePrinter(const PrinterDevice(
        id: 'p1',
        name: 'Office Laser',
        host: '192.168.1.20',
        type: PrinterType.windowsConnector,
        useConnector: true,
        isFavorite: true,
        groupName: 'Office',
        capabilities: PrinterCapabilities(
          supportsColor: false,
          supportsDuplex: true,
          supportedPaperSizes: ['A4'],
        ),
      ));
      await controller.savePrinter(const PrinterDevice(
        id: 'p2',
        name: 'Office Laser',
        host: '192.168.1.30',
        type: PrinterType.windowsConnector,
        useConnector: true,
        groupName: 'Warehouse',
      ));

      controller.printerOnlineStatus['p1'] = false;
      controller.printerStatusLabel['p1'] = 'Paper Jam';
      controller.printerHealth['p1'] = const PrinterLiveHealth(
        isOnline: false,
        statusLabel: 'Paper Jam',
        hasPaperJam: true,
        activeJobs: 2,
        supplies: [SupplyLevel(name: 'Black', levelPercent: 78)],
        faultMessages: ['Paper jam detected'],
      );
      controller.printerOnlineStatus['p2'] = true;

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: MediaQuery(
            data: const MediaQueryData(
              size: Size(320, 568),
              textScaler: TextScaler.linear(1.35),
            ),
            child: Scaffold(
              body: PrintersTab(
                controller: controller,
                selected: null,
                discovering: false,
                discoveredHosts: const [],
                discoveredPrinters: const [],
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
        ),
      );
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(
        find.text('SAVED PRINTERS (2)'),
        120,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();

      expect(find.text('SAVED PRINTERS (2)'), findsOneWidget);
      expect(find.text('Favorites'), findsOneWidget);

      await tester.scrollUntilVisible(
        find.textContaining('Backup online on 192.168.1.30'),
        150,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();

      expect(find.text('Black 78%'), findsOneWidget);
      expect(find.textContaining('Paper jam detected'), findsOneWidget);
      expect(find.textContaining('Backup online on 192.168.1.30'), findsOneWidget);

      await tester.scrollUntilVisible(
        find.widgetWithText(FilterChip, 'Office'),
        -150,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();

      final officeChip = find.widgetWithText(FilterChip, 'Office');
      await tester.ensureVisible(officeChip);
      await tester.tap(officeChip);
      await tester.pumpAndSettle();
      expect(find.text('Windows PC • 192.168.1.30'), findsNothing);
      expect(find.text('Windows PC • 192.168.1.20'), findsOneWidget);

      expect(tester.takeException(), isNull);
    });

    testWidgets('PrintOptionsSheet applies presets and surfaces Smart Recommended badge', (tester) async {
      PrintJobOptions? submittedOptions;
      final doc = SelectedDocument(
        name: 'Invoice.pdf',
        bytes: Uint8List.fromList(utf8.encode('%PDF-1.4\n%%EOF')),
      );
      const p1 = PrinterDevice(
        id: 'p1',
        name: 'HP LaserJet Pro M12a',
        host: '192.168.15.12',
        type: PrinterType.windowsConnector,
        useConnector: true,
      );
      const preset = SmartPrintPreset(
        id: 'pre1',
        name: 'Letter Landscape x2',
        optionsJson: {
          'copies': 2,
          'pageRange': '1-2',
          'paperSize': 'letter',
          'landscape': true,
          'scaleMode': 'fit',
          'photosPerPage': 1,
          'priority': 'normal',
        },
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: Scaffold(
            body: PrintOptionsSheet(
              document: doc,
              printers: const [p1],
              defaultPrinterId: 'p1',
              recommendedPrinterId: 'p1',
              printerOnlineStatus: const {'p1': true},
              presets: const [preset],
              onSavePreset: (_) async {},
              onDeletePreset: (_) async {},
              onSelectSystem: (_) {},
              onSelectPrinter: (_, opts) => submittedOptions = opts,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('SMART PRESETS'), findsOneWidget);
      expect(find.text('Letter Landscape x2'), findsOneWidget);
      expect(find.textContaining('Default • Recommended'), findsOneWidget);

      await tester.tap(find.text('Letter Landscape x2'));
      await tester.pumpAndSettle();

      final printerTile = find.text('HP LaserJet Pro M12a');
      await tester.ensureVisible(printerTile);
      await tester.tap(printerTile);
      await tester.pumpAndSettle();

      expect(submittedOptions, isNotNull);
      expect(submittedOptions!.copies, 2);
      expect(submittedOptions!.paperSize, PrintPaperSize.letter);
      expect(submittedOptions!.landscape, isTrue);
      expect(submittedOptions!.pageRange, '1-2');
    });
  });
}
