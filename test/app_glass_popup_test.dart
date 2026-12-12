import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:universal_print/theme/app_theme.dart';
import 'package:universal_print/widgets/app_glass_popup.dart';
import 'package:universal_print/widgets/app_transitions.dart';

void main() {
  testWidgets('AppConfirmDialog uses frosted BackdropFilter surface and returns decision',
      (tester) async {
    bool? result;

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: Builder(
          builder: (ctx) => Scaffold(
            body: Center(
              child: FilledButton(
                onPressed: () async {
                  result = await AppModal.showSmoothDialog<bool>(
                    context: ctx,
                    builder: (_) => const AppConfirmDialog(
                      title: 'Remove printer?',
                      message: 'Remove "HP LaserJet Pro M12a"?',
                      confirmLabel: 'Remove',
                      isDestructive: true,
                    ),
                  );
                },
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();

    expect(find.byType(BackdropFilter), findsOneWidget);
    expect(find.byType(AppGlassSurface), findsOneWidget);
    expect(find.text('Remove printer?'), findsOneWidget);
    expect(find.text('Cancel'), findsOneWidget);
    expect(find.text('Remove'), findsOneWidget);

    await tester.tap(find.text('Remove'));
    await tester.pumpAndSettle();

    expect(result, isTrue);
  });

  testWidgets('AppGlassDialog and showGlassBottomSheet render cleanly on 320x568 at 1.35x dark mode',
      (tester) async {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark(),
        home: Builder(
          builder: (ctx) => MediaQuery(
            data: MediaQuery.of(ctx).copyWith(
              textScaler: const TextScaler.linear(1.35),
            ),
            child: Scaffold(
              body: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  ElevatedButton(
                    onPressed: () => AppModal.showSmoothDialog<void>(
                      context: ctx,
                      builder: (dCtx) => AppGlassDialog(
                        title: 'Diagnostics',
                        subtitle: 'HP LaserJet Pro M12a',
                        icon: Icons.check_circle_rounded,
                        accentColor: AppColors.success,
                        content: const AppGlassTile(
                          child: Text('Protocol: IPP/1.1'),
                        ),
                        actions: FilledButton(
                          onPressed: () => Navigator.pop(dCtx),
                          child: const Text('Close'),
                        ),
                      ),
                    ),
                    child: const Text('Dialog'),
                  ),
                  ElevatedButton(
                    onPressed: () => AppModal.showGlassBottomSheet<void>(
                      context: ctx,
                      builder: (_) => const Padding(
                        padding: EdgeInsets.all(20),
                        child: Text('Frosted Sheet Body'),
                      ),
                    ),
                    child: const Text('Sheet'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Verify glass dialog at 320x568 + 1.35x
    await tester.tap(find.text('Dialog'));
    await tester.pumpAndSettle();
    expect(find.text('Protocol: IPP/1.1'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();

    // Verify glass bottom sheet at 320x568 + 1.35x
    await tester.tap(find.text('Sheet'));
    await tester.pumpAndSettle();
    expect(find.byType(BackdropFilter), findsOneWidget);
    expect(find.text('Frosted Sheet Body'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
