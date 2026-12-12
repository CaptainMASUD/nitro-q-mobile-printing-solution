import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:universal_print/main.dart';
import 'package:universal_print/models/printer_device.dart';
import 'package:universal_print/services/app_controller.dart';
import 'package:universal_print/services/app_storage.dart';
import 'package:universal_print/theme/app_theme.dart';
import 'package:universal_print/widgets/app_loaders.dart';
import 'package:universal_print/widgets/app_transitions.dart';
import 'package:universal_print/widgets/app_ui_kit.dart';

void main() {
  testWidgets('Custom animated loaders render and dispose cleanly across frames', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: const Scaffold(
          body: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              PrinterPulseLoader(size: 80),
              RadarPulseLoader(size: 48),
              InlineSpinner(size: 20, color: AppColors.brand),
            ],
          ),
        ),
      ),
    );

    await tester.pump(const Duration(milliseconds: 250));
    await tester.pump(const Duration(milliseconds: 450));
    expect(tester.takeException(), isNull);

    // Replace widget tree to verify AnimationControllers dispose cleanly
    await tester.pumpWidget(const MaterialApp(home: SizedBox.shrink()));
    await tester.pump();
    expect(tester.takeException(), isNull);
  });

  testWidgets('PrintingProgressOverlay shows loader and stage messages when visible', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark(),
        home: const Scaffold(
          body: Stack(
            children: [
              SizedBox.expand(),
              PrintingProgressOverlay(
                visible: true,
                title: 'Sending to Windows PC...',
                subtitle: 'Spooling invoice.pdf to HP LaserJet Pro M12a.',
              ),
            ],
          ),
        ),
      ),
    );

    await tester.pump(const Duration(milliseconds: 200));
    expect(find.byType(PrinterPulseLoader), findsOneWidget);
    expect(find.text('Sending to Windows PC...'), findsOneWidget);
    expect(find.text('Spooling invoice.pdf to HP LaserJet Pro M12a.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('HeroEmptyState displays oversized HeroIconBadge and action CTA', (tester) async {
    var tapped = false;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: Scaffold(
          body: HeroEmptyState(
            icon: Icons.print_rounded,
            badgeIcon: Icons.qr_code_scanner_rounded,
            title: 'No printers added yet',
            subtitle: 'Scan your Server PC QR code to connect.',
            action: FilledButton(
              onPressed: () => tapped = true,
              child: const Text('Scan QR'),
            ),
          ),
        ),
      ),
    );

    await tester.pumpAndSettle();
    expect(find.byType(HeroIconBadge), findsOneWidget);
    expect(find.text('No printers added yet'), findsOneWidget);
    await tester.tap(find.text('Scan QR'));
    expect(tapped, isTrue);
  });

  testWidgets('PrintShell startup state renders PrinterPulseLoader before initialization', (tester) async {
    final controller = AppController(AppStorage(inMemory: true));

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: PrintShell(controller: controller),
      ),
    );

    await tester.pump(const Duration(milliseconds: 120));
    expect(find.byType(PrinterPulseLoader), findsOneWidget);
    expect(find.text('Loading saved printers & hosts...'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Notifications modal reflects real saved printers and hosts', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final controller = AppController(AppStorage(inMemory: true));
    await controller.initialize();
    await controller.savePrinter(PrinterDevice(
      id: 'p_hp',
      name: 'HP LaserJet Pro M12a',
      host: '192.168.0.209',
      port: 9123,
      type: PrinterType.windowsConnector,
      shareName: 'HP LaserJet Pro M12a',
      useConnector: true,
    ));
    await controller.setDefaultPrinter('p_hp');

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: PrintShell(controller: controller),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Notifications'));
    await tester.pumpAndSettle();

    expect(find.text('System & Printer Status'), findsOneWidget);
    expect(find.text('1 Saved Printer Ready'), findsOneWidget);
    expect(find.text('Default printer: HP LaserJet Pro M12a'), findsOneWidget);
    expect(find.text('No Windows Host Paired'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('AppRoute, AppModal, TappableScale, and runAfterTransition settle smoothly', (tester) async {
    var postTransitionFired = false;

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: Builder(
          builder: (context) => Scaffold(
            body: Column(
              children: [
                TappableScale(
                  child: TextButton(
                    onPressed: () {
                      AppRoute.push<void>(
                        context,
                        Builder(
                          builder: (innerCtx) {
                            runAfterTransition(innerCtx, () {
                              postTransitionFired = true;
                            });
                            return Scaffold(
                              appBar: AppBar(title: const Text('Second Page')),
                              body: TextButton(
                                onPressed: () => AppModal.showSmoothDialog<void>(
                                  context: innerCtx,
                                  builder: (dCtx) => AlertDialog(
                                    title: const Text('Smooth Modal'),
                                    actions: [
                                      TextButton(
                                        onPressed: () => Navigator.pop(dCtx),
                                        child: const Text('Close'),
                                      ),
                                    ],
                                  ),
                                ),
                                child: const Text('Open Modal'),
                              ),
                            );
                          },
                        ),
                      );
                    },
                    child: const Text('Open Route'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Open Route'));
    await tester.pumpAndSettle();

    expect(find.text('Second Page'), findsOneWidget);
    expect(postTransitionFired, isTrue);

    await tester.tap(find.text('Open Modal'));
    await tester.pumpAndSettle();
    expect(find.text('Smooth Modal'), findsOneWidget);

    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();
    expect(find.text('Smooth Modal'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
