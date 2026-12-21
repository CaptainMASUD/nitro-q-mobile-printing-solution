import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:universal_print/desktop_host/bridge/host_bridge.dart';
import 'package:universal_print/desktop_host/desktop_host_shell.dart';

void main() {
  testWidgets('NitroQDesktopHostApp renders dashboard and switches tabs', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 820);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    var darkMode = false;
    var pairingPin = '12345678';
    final calledActions = <String>[];

    final fakeBridge = HostBridge(
      isAttachedOverride: () => true,
      caller: (action, paramsJson) async {
        calledActions.add(action);
        final params = jsonDecode(paramsJson) as Map<String, dynamic>;
        switch (action) {
          case 'get_dashboard_snapshot':
            return jsonEncode({
              'id': '1',
              'success': true,
              'data': {
                'serviceStatus': 'Running',
                'isInstalled': true,
                'isAgentResponding': true,
                'preferredIp': '192.168.1.50',
                'connectionInfo': {
                  'machineName': 'NITROQ-PC',
                  'osVersion': 'Windows 11',
                  'httpsPort': 9123,
                  'discoveryPort': 9124,
                  'certificateSha256': 'AA:BB:CC:DD',
                  'ipAddresses': ['192.168.1.50', '192.168.137.1'],
                  'serviceStatus': 'Running',
                  'isAgentResponding': true,
                  'activePairingCode': pairingPin,
                  'pairedDevicesCount': 1,
                  'printersCount': 1,
                },
                'adapters': [
                  {
                    'name': 'Wi-Fi',
                    'description': 'Intel Wi-Fi 6',
                    'ipAddress': '192.168.1.50',
                    'adapterType': 'Wi-Fi',
                    'hasGateway': true,
                    'isVirtual': false,
                    'isPreferred': true,
                  },
                  {
                    'name': 'Local Area Connection* 10',
                    'description': 'Microsoft Wi-Fi Direct Virtual Adapter',
                    'ipAddress': '192.168.137.1',
                    'adapterType': 'Mobile Hotspot',
                    'hasGateway': false,
                    'isVirtual': false,
                    'isPreferred': false,
                  },
                ],
                'pairing': {
                  'activePairingCode': pairingPin,
                  'selectedIp': params['ip'] ?? '192.168.1.50',
                  'pairingPayload':
                      'universalprint://pair?code=$pairingPin&host=${params['ip'] ?? '192.168.1.50'}&port=9123&cert=AA',
                  'qrPngBase64': '',
                  'pairedDevices': [
                    {
                      'deviceId': 'dev-1',
                      'deviceName': 'Pixel 8',
                      'remoteIp': '192.168.1.127',
                    },
                  ],
                },
                'printers': [
                  {
                    'name': 'HP LaserJet Pro M12a',
                    'shareName': 'HPLaserJetM12a',
                    'driverName': 'HP LaserJet Pro M12a',
                    'portName': 'USB001',
                    'isDefault': true,
                    'isShared': true,
                    'status': 'Normal',
                    'isOnline': true,
                    'printerType': 'USB',
                    'activeJobs': 0,
                  },
                ],
                'sharedFolders': [
                  {
                    'name': 'OfficeDocs',
                    'path': r'C:\Users\Public\Documents',
                    'description': 'Shared Docs',
                    'isSpecial': false,
                    'type': 'Shared Folder',
                    'exists': true,
                  },
                ],
                'jobs': [
                  {
                    'id': 'job-1',
                    'jobId': 12,
                    'documentName': 'Invoice.pdf',
                    'printerName': 'HP LaserJet Pro M12a',
                    'clientName': 'Pixel 8',
                    'sizeBytes': 12000,
                    'status': 'Completed',
                    'priority': 'Normal',
                    'copies': 1,
                  },
                ],
                'settings': {
                  'startWithWindows': true,
                  'minimizeToTrayOnClose': true,
                  'startMinimized': false,
                  'agentPort': 9123,
                  'discoveryPort': 9124,
                  'dataDirectory': r'C:\ProgramData\UniversalPrintAgent',
                  'darkMode': darkMode,
                },
              },
            });
          case 'rotate_pairing_code':
            pairingPin = '87654321';
            return jsonEncode({
              'id': '2',
              'success': true,
              'data': {
                'activePairingCode': pairingPin,
                'selectedIp': '192.168.1.50',
                'pairingPayload': 'universalprint://pair?code=87654321',
                'qrPngBase64': '',
                'pairedDevices': [],
              },
            });
          case 'save_settings':
            darkMode = params['darkMode'] == true;
            return jsonEncode({
              'id': '3',
              'success': true,
              'data': {
                'startWithWindows': params['startWithWindows'] == true,
                'minimizeToTrayOnClose': params['minimizeToTrayOnClose'] != false,
                'startMinimized': params['startMinimized'] == true,
                'agentPort': 9123,
                'discoveryPort': 9124,
                'dataDirectory': r'C:\ProgramData\UniversalPrintAgent',
                'darkMode': darkMode,
              },
            });
          case 'list_local_folder_entries':
            return jsonEncode({
              'id': '4',
              'success': true,
              'data': {
                'currentPath': r'C:\Users\Public\Documents',
                'entries': [
                  {
                    'name': 'Tax2026.pdf',
                    'relativePath': 'Tax2026.pdf',
                    'isDirectory': false,
                    'sizeBytes': 4096,
                    'extension': 'pdf',
                  },
                ],
              },
            });
          default:
            return jsonEncode({'id': '9', 'success': true, 'data': {}});
        }
      },
    );

    await tester.pumpWidget(NitroQDesktopHostApp(bridge: fakeBridge));
    await tester.pumpAndSettle();

    expect(find.text('NITROQ-PC'), findsOneWidget);
    expect(find.text('1234 5678'), findsOneWidget);

    await tester.tap(find.text('Printers').first);
    await tester.pumpAndSettle();
    expect(find.text('HP LaserJet Pro M12a'), findsWidgets);

    await tester.tap(find.text('Shared Folders').first);
    await tester.pumpAndSettle();
    expect(find.text('OfficeDocs'), findsOneWidget);

    await tester.tap(find.text('Device Pairing'));
    await tester.pumpAndSettle();
    expect(find.text('Pixel 8'), findsOneWidget);
    expect(find.text('Mobile Hotspot • 192.168.137.1'), findsOneWidget);

    await tester.tap(find.text('Jobs & History'));
    await tester.pumpAndSettle();
    expect(find.text('Invoice.pdf'), findsOneWidget);

    await tester.tap(find.text('Settings'));
    await tester.pumpAndSettle();
    expect(find.text('Dark Mode Console'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('Check for Updates'),
      200,
      scrollable: find.byType(Scrollable).last,
    );
    expect(find.text('Check for Updates'), findsOneWidget);

    await tester.tap(find.text('Security & Access'));
    await tester.pumpAndSettle();
    expect(find.text('Security & File Access Control'), findsOneWidget);
    expect(find.text('Allow Phones to Access PC Folders'), findsOneWidget);
    expect(find.text('Create Folder QR'), findsOneWidget);

    await tester.scrollUntilVisible(
      find.text('Allow on Phone'),
      220,
      scrollable: find.byType(Scrollable).last,
    );
    expect(find.text('WINDOWS SHARED FOLDERS ON THIS PC (1)'), findsOneWidget);
    expect(find.text('Allow on Phone'), findsOneWidget);

    await tester.ensureVisible(find.text('View Files').last);
    await tester.tap(find.text('View Files').last);
    await tester.pumpAndSettle();
    expect(find.text('Tax2026.pdf'), findsOneWidget);
    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();

    expect(calledActions, contains('get_dashboard_snapshot'));
    expect(calledActions, contains('list_local_folder_entries'));
  });
}
