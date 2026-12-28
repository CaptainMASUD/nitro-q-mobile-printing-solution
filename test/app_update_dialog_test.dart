import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:universal_print/config/app_release_config.dart';
import 'package:universal_print/services/app_update_service.dart';
import 'package:universal_print/theme/app_theme.dart';
import 'package:universal_print/widgets/app_update_dialog.dart';

void main() {
  WhatsNewPayload samplePayload() => WhatsNewPayload(
        version: AppReleaseConfig.currentVersion,
        title: AppReleaseConfig.bundledTitle,
        summary: AppReleaseConfig.bundledSummary,
        features: AppReleaseConfig.bundledFeatures
            .map(ReleaseFeature.fromDynamic)
            .toList(),
      );

  group('AppUpdateDialog responsive layout', () {
    testWidgets(
      'showWhatsNewDialog does not overflow on mobile landscape (800x360) and keeps Got it tappable',
      (tester) async {
        tester.view.physicalSize = const Size(800, 360);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light(),
            home: Builder(
              builder: (context) => Scaffold(
                body: Center(
                  child: FilledButton(
                    onPressed: () {
                      showWhatsNewDialog(
                        context,
                        payload: samplePayload(),
                        isDesktop: false,
                      );
                    },
                    child: const Text('Open'),
                  ),
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.text('Open'));
        await tester.pumpAndSettle();

        expect(find.text('UPDATED · v2.0.0'), findsOneWidget);
        expect(find.text('Got it'), findsOneWidget);
        expect(tester.takeException(), isNull);

        await tester.tap(find.text('Got it'));
        await tester.pumpAndSettle();
        expect(find.text('Got it'), findsNothing);
      },
    );

    testWidgets(
      'showUpdateAvailableDialog handles extreme short landscape (640x320) with large text scale without overflow',
      (tester) async {
        tester.view.physicalSize = const Size(640, 320);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        const release = RemoteReleaseInfo(
          version: '2.1.0',
          title: 'NitroQ v2.1 — Faster Printing & Fixes',
          summary:
              'Includes responsive dialog improvements, landscape print fixes, and automatic printer recovery.',
          features: [
            ReleaseFeature(
              title: 'Landscape Support',
              description: 'Clean scrolling dialogs in any orientation.',
            ),
            ReleaseFeature(
              title: 'Instant Sync',
              description: 'Faster host reconnection across Wi-Fi networks.',
            ),
          ],
          androidUrl: 'https://example.com/nitroq.apk',
        );

        var laterCalled = false;

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light(),
            home: MediaQuery(
              data: const MediaQueryData(
                size: Size(640, 320),
                textScaler: TextScaler.linear(1.25),
              ),
              child: Builder(
                builder: (context) => Scaffold(
                  body: Center(
                    child: FilledButton(
                      onPressed: () {
                        showUpdateAvailableDialog(
                          context,
                          release: release,
                          isDesktop: false,
                          onLater: () => laterCalled = true,
                        );
                      },
                      child: const Text('Check'),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.text('Check'));
        await tester.pumpAndSettle();

        expect(find.text('Later'), findsOneWidget);
        expect(find.text('Copy Download Link'), findsOneWidget);
        expect(tester.takeException(), isNull);

        await tester.tap(find.text('Later'));
        await tester.pumpAndSettle();
        expect(laterCalled, isTrue);
      },
    );
  });
}
