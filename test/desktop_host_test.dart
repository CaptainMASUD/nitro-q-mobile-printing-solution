import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:universal_print/desktop_host/bridge/host_bridge.dart';
import 'package:universal_print/desktop_host/desktop_host_shell.dart';
import 'package:universal_print/desktop_host/models/host_models.dart';
import 'package:universal_print/desktop_host/utils/desktop_pdf_converter.dart';
import 'package:universal_print/desktop_host/views/network_view.dart';
import 'package:universal_print/desktop_host/views/security_view.dart';
import 'package:universal_print/desktop_host/views/settings_view.dart';
import 'package:universal_print/desktop_host/widgets/nitro_3d_icons.dart';
import 'package:universal_print/widgets/shadcn_controls.dart';

Future<void> pumpUi(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 350));
}

void main() {
  testWidgets('NitroQDesktopHostApp renders dashboard and switches tabs', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(1672, 941);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    var darkMode = false;
    var fileSharingEnabled = false;
    var pairingPin = '12345678';
    final calledActions = <String>[];
    Map<String, dynamic>? lastPrintParams;
    String? connectedUncPath;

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
                'security': {
                  'fileSharingEnabled': fileSharingEnabled,
                  'defaultFileSessionMinutes': 15,
                  'deviceLimit': {
                    'authorizedCount': 0,
                    'usedSlots': 0,
                    'limitLabel': '5',
                  },
                  'authorizedFolders': [],
                  'devices': [],
                  'auditLogs': [],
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
          case 'set_file_sharing_enabled':
            fileSharingEnabled = params['enabled'] == true;
            return jsonEncode({
              'id': '3b',
              'success': true,
              'data': {'fileSharingEnabled': fileSharingEnabled},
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
          case 'pick_print_file':
            return jsonEncode({
              'id': '5',
              'success': true,
              'data': {
                'cancelled': false,
                'path': r'C:\Users\Public\Documents\Notes.txt',
                'fileName': 'Notes.txt',
                'extension': 'txt',
                'sizeBytes': 32,
              },
            });
          case 'read_local_file_bytes':
            return jsonEncode({
              'id': '6',
              'success': true,
              'data': {
                'fileName': 'Notes.txt',
                'path': r'C:\Users\Public\Documents\Notes.txt',
                'extension': 'txt',
                'sizeBytes': 18,
                'base64': base64Encode(utf8.encode('Hello NitroQ Print')),
              },
            });
          case 'print_local_file':
            lastPrintParams = params;
            return jsonEncode({
              'id': '7',
              'success': true,
              'data': {
                'success': true,
                'queued': false,
                'jobId': 88,
                'message': 'Sent "Notes.txt" to HP LaserJet Pro M12a (Job #88).',
              },
            });
          case 'get_printer_drivers':
            return jsonEncode({
              'id': '8a',
              'success': true,
              'data': {
                'drivers': ['Microsoft IPP Class Driver', 'Generic / Text Only'],
              },
            });
          case 'scan_network_printers':
            return jsonEncode({
              'id': '8b',
              'success': true,
              'data': {
                'printers': [
                  {
                    'name': 'HPLaserJetM12a (on OFFICE-PC)',
                    'kind': 'smb',
                    'host': '192.168.15.12',
                    'port': 445,
                    'uncPath': r'\\192.168.15.12\HPLaserJetM12a',
                    'detail': r'Shared Windows Printer • \\192.168.15.12\HPLaserJetM12a',
                    'suggestedDriver': 'Point and Print',
                  },
                ],
              },
            });
          case 'test_printer_connection':
            return jsonEncode({
              'id': '8c',
              'success': true,
              'data': {
                'success': true,
                'message': 'Verified shared printer "HPLaserJetM12a".',
              },
            });
          case 'connect_shared_printer':
            connectedUncPath = params['uncPath']?.toString();
            return jsonEncode({
              'id': '8d',
              'success': true,
              'data': {
                'connected': true,
                'message': 'Connected shared printer "$connectedUncPath".',
              },
            });
          default:
            return jsonEncode({'id': '9', 'success': true, 'data': {}});
        }
      },
    );

    await tester.pumpWidget(NitroQDesktopHostApp(bridge: fakeBridge));
    await pumpUi(tester);

    expect(find.text('NITROQ-PC'), findsOneWidget);
    expect(find.bySemanticsLabel('NitroQ'), findsOneWidget);
    expect(find.text('1234 5678'), findsOneWidget);
    expect(find.text('Quick phone connection'), findsOneWidget);
    expect(find.text('Recent print activity'), findsOneWidget);
    expect(find.text('Show full QR'), findsOneWidget);
    expect(find.text('View all'), findsOneWidget);

    await tester.tap(find.byTooltip('Printers'));
    await pumpUi(tester);
    expect(find.text('HP LaserJet Pro M12a'), findsWidgets);

    // Connect Printer workflow: Scan -> select SMB Shared PC Printer -> Test -> Connect
    await tester.tap(find.text('Connect Printer'));
    await pumpUi(tester);
    await tester.tap(find.text('Scan Network'));
    await pumpUi(tester);
    expect(find.text('HPLaserJetM12a (on OFFICE-PC)'), findsOneWidget);
    await tester.tap(find.text('Select'));
    await pumpUi(tester);
    await tester.tap(find.text('Test'));
    await pumpUi(tester);
    expect(find.text('Verified shared printer "HPLaserJetM12a".'), findsOneWidget);
    await tester.tap(
      find
          .descendant(
            of: find.byType(Dialog),
            matching: find.text('Connect Printer'),
          )
          .last,
    );
    await pumpUi(tester);
    expect(connectedUncPath, r'\\192.168.15.12\HPLaserJetM12a');

    await tester.tap(find.byTooltip('Shared Folders'));
    await pumpUi(tester);
    expect(find.text('OfficeDocs'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('Windows Shared Folders')).dy,
      lessThan(160),
    );

    await tester.tap(find.byTooltip('Connect Phone'));
    await pumpUi(tester);
    expect(find.text('Pixel 8'), findsOneWidget);
    expect(find.text('Mobile Hotspot • 192.168.137.1'), findsOneWidget);

    await tester.tap(find.byTooltip('Print Queue'));
    await pumpUi(tester);
    expect(find.text('Invoice.pdf'), findsOneWidget);

    await tester.tap(find.byTooltip('Settings').first);
    await pumpUi(tester);
    expect(find.text('Dark Mode Console'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('Check for Updates'),
      200,
      scrollable: find.byType(Scrollable).last,
    );
    expect(find.text('Check for Updates'), findsOneWidget);

    await tester.tap(find.byTooltip('Security & Access'));
    await pumpUi(tester);
    expect(find.text('Security & File Access Control'), findsOneWidget);
    expect(find.text('Allow Phones to Access PC Folders'), findsOneWidget);
    // When disabled, time settings and Grant Folder Access QR generator stay hidden
    expect(find.text('Auto-lock phone folders after:'), findsNothing);
    expect(find.text('Create Folder QR'), findsNothing);

    await tester.tap(find.byType(Switch).first);
    await pumpUi(tester);
    expect(find.text('Auto-lock phone folders after:'), findsOneWidget);
    expect(find.text('15 min'), findsOneWidget);
    expect(find.text('Create Folder QR'), findsOneWidget);

    await tester.scrollUntilVisible(
      find.text('Allow on Phone'),
      220,
      scrollable: find.byType(Scrollable).last,
    );
    expect(find.text('WINDOWS SHARED FOLDERS ON THIS PC (1)'), findsOneWidget);
    expect(find.text('Allow on Phone'), findsOneWidget);

    await tester.scrollUntilVisible(
      find.text('View Files').last,
      220,
      scrollable: find.byType(Scrollable).last,
    );
    await pumpUi(tester);
    await tester.tap(find.text('View Files').last);
    await pumpUi(tester);
    expect(find.text('Tax2026.pdf'), findsOneWidget);
    expect(find.text('Print'), findsOneWidget);

    // Clicking Print inside View Files pre-fills the Print Document dialog
    await tester.tap(find.text('Print'));
    await pumpUi(tester);
    expect(find.text('Tax2026.pdf'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await pumpUi(tester);

    // Open Print document from header bar, choose Notes.txt, customize options & print
    await tester.tap(find.text('Print document').first);
    await pumpUi(tester);
    await tester.tap(find.text('Choose File'));
    await pumpUi(tester);
    expect(find.text('Notes.txt'), findsOneWidget);
    await tester.tap(
      find.descendant(
        of: find.byType(Dialog),
        matching: find.byIcon(Icons.add_rounded),
      ),
    );
    await tester.tap(find.text('Landscape'));
    await tester.tap(find.text('Letter'));
    await tester.tap(find.text('High Priority'));
    await pumpUi(tester);

    await tester.tap(find.text('Print Now'));
    await pumpUi(tester);

    expect(calledActions, contains('get_dashboard_snapshot'));
    expect(calledActions, contains('list_local_folder_entries'));
    expect(calledActions, contains('print_local_file'));
    expect(lastPrintParams, isNotNull);
    expect(lastPrintParams!['printerName'], 'HP LaserJet Pro M12a');
    expect(lastPrintParams!['documentName'], 'Notes.txt');
    expect(lastPrintParams!['copies'], 2);
    expect(lastPrintParams!['orientation'], 'landscape');
    expect(lastPrintParams!['paperSize'], 'Letter');
    expect(lastPrintParams!['priority'], 'High');
    final pdfBytes = base64Decode(lastPrintParams!['pdfBase64'] as String);
    expect(ascii.decode(pdfBytes.sublist(0, 5)), '%PDF-');
  });

  testWidgets('Dashboard renders calm empty print activity illustration cleanly at 1280x720', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 720);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final emptyBridge = HostBridge(
      isAttachedOverride: () => true,
      caller: (action, paramsJson) async {
        if (action == 'get_dashboard_snapshot') {
          return jsonEncode({
            'id': '1',
            'success': true,
            'data': {
              'serviceStatus': 'Running',
              'isInstalled': true,
              'isAgentResponding': true,
              'preferredIp': '192.168.1.78',
              'connectionInfo': {
                'machineName': 'DESKTOP-1PU74OU',
                'osVersion': 'Windows 11',
                'httpsPort': 9123,
                'discoveryPort': 9124,
                'certificateSha256': 'AA:BB',
                'ipAddresses': ['192.168.1.78'],
                'serviceStatus': 'Running',
                'isAgentResponding': true,
                'activePairingCode': '48269031',
                'pairedDevicesCount': 1,
                'printersCount': 4,
              },
              'adapters': [],
              'pairing': {
                'activePairingCode': '48269031',
                'selectedIp': '192.168.1.78',
                'pairingPayload': 'universalprint://pair?code=48269031',
                'qrPngBase64': '',
                'pairedDevices': [],
              },
              'printers': [],
              'sharedFolders': [],
              'jobs': [],
              'settings': {
                'startWithWindows': false,
                'minimizeToTrayOnClose': true,
                'startMinimized': false,
                'agentPort': 9123,
                'discoveryPort': 9124,
                'dataDirectory': r'C:\ProgramData\UniversalPrintAgent',
                'darkMode': false,
              },
            },
          });
        }
        return jsonEncode({'id': '2', 'success': true, 'data': {}});
      },
    );

    await tester.pumpWidget(NitroQDesktopHostApp(bridge: emptyBridge));
    await pumpUi(tester);

    expect(find.text('DESKTOP-1PU74OU'), findsOneWidget);
    expect(find.text('No print jobs yet'), findsOneWidget);
    expect(find.text('4826 9031'), findsOneWidget);
  });

  test('DesktopPdfConverter converts TXT, RTF, and DOC to valid PDF and rejects unsupported files', () async {
    final pdfBytes = await DesktopPdfConverter.preparePrintablePdf(
      fileName: 'readme.txt',
      bytes: Uint8List.fromList(utf8.encode('NitroQ Desktop Print Test')),
    );
    expect(ascii.decode(pdfBytes.sublist(0, 5)), '%PDF-');

    final rtfPdf = await DesktopPdfConverter.preparePrintablePdf(
      fileName: 'letter.rtf',
      bytes: Uint8List.fromList(utf8.encode(r'{\rtf1\ansi Hello Desktop\par}')),
    );
    expect(ascii.decode(rtfPdf.sublist(0, 5)), '%PDF-');

    final docPdf = await DesktopPdfConverter.preparePrintablePdf(
      fileName: 'report.doc',
      bytes: Uint8List.fromList(utf8.encode('<html><body>Desktop HTML DOC</body></html>')),
    );
    expect(ascii.decode(docPdf.sublist(0, 5)), '%PDF-');

    expect(
      () => DesktopPdfConverter.preparePrintablePdf(
        fileName: 'app.exe',
        bytes: Uint8List.fromList([1, 2, 3]),
      ),
      throwsUnsupportedError,
    );
  });

  testWidgets('Connect Printer discovers NitroQ Server PC, pairs with 8-digit PIN, and prints remotely', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(1536, 864);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    var pairedServer = false;
    Map<String, dynamic>? connectPeerParams;
    Map<String, dynamic>? remotePrintParams;

    final bridge = HostBridge(
      isAttachedOverride: () => true,
      caller: (action, paramsJson) async {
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
                'preferredIp': '192.168.15.20',
                'connectionInfo': {
                  'machineName': 'CLIENT-PC',
                  'osVersion': 'Windows 11',
                  'httpsPort': 9123,
                  'discoveryPort': 9124,
                  'certificateSha256': '11:22',
                  'ipAddresses': ['192.168.15.20'],
                  'serviceStatus': 'Running',
                  'isAgentResponding': true,
                  'activePairingCode': '11223344',
                  'pairedDevicesCount': 0,
                  'printersCount': pairedServer ? 1 : 0,
                },
                'adapters': [],
                'pairing': {
                  'activePairingCode': '11223344',
                  'selectedIp': '192.168.15.20',
                  'pairingPayload': 'universalprint://pair?code=11223344',
                  'qrPngBase64': '',
                  'pairedDevices': [],
                },
                'peerHosts': pairedServer
                    ? [
                        {
                          'hostId': 'server-1',
                          'machineName': 'OFFICE-SERVER',
                          'hostIp': '192.168.15.12',
                          'allIps': ['192.168.15.12'],
                          'port': 9123,
                          'certificateSha256': 'AABBCC',
                          'isOnline': true,
                          'printerCount': 1,
                        },
                      ]
                    : [],
                'printers': pairedServer
                    ? [
                        {
                          'name': 'HP LaserJet Pro M12a',
                          'driverName': 'HP LaserJet Pro M12a',
                          'portName': 'OFFICE-SERVER • 192.168.15.12',
                          'isDefault': false,
                          'isShared': false,
                          'status': 'Normal',
                          'isOnline': true,
                          'printerType': 'NitroQ PC',
                          'isRemoteHostPrinter': true,
                          'remoteHostId': 'server-1',
                          'remoteHostName': 'OFFICE-SERVER',
                          'remoteHostIp': '192.168.15.12',
                          'remotePrinterName': 'HP LaserJet Pro M12a',
                        },
                      ]
                    : [],
                'sharedFolders': [],
                'jobs': [],
                'settings': {
                  'startWithWindows': false,
                  'minimizeToTrayOnClose': true,
                  'startMinimized': false,
                  'agentPort': 9123,
                  'discoveryPort': 9124,
                  'dataDirectory': r'C:\ProgramData\UniversalPrintAgent',
                  'darkMode': false,
                },
              },
            });
          case 'discover_peer_hosts':
            return jsonEncode({
              'id': '2',
              'success': true,
              'data': {
                'hosts': [
                  {
                    'machineName': 'OFFICE-SERVER',
                    'osVersion': 'Windows 11',
                    'primaryIp': '192.168.15.12',
                    'ipAddresses': ['192.168.15.12'],
                    'port': 9123,
                    'certificateSha256': 'AABBCC',
                    'alreadyConnected': false,
                  },
                ],
              },
            });
          case 'scan_network_printers':
            return jsonEncode({
              'id': '3',
              'success': true,
              'data': {'printers': []},
            });
          case 'connect_peer_host':
            connectPeerParams = params;
            pairedServer = true;
            return jsonEncode({
              'id': '4',
              'success': true,
              'data': {
                'connected': true,
                'message': 'Connected OFFICE-SERVER (1 printer(s) synced).',
              },
            });
          case 'print_test_page':
            remotePrintParams = params;
            return jsonEncode({
              'id': '5',
              'success': true,
              'data': {
                'success': true,
                'jobId': 42,
                'message': 'Test page sent via OFFICE-SERVER.',
              },
            });
          default:
            return jsonEncode({'id': '9', 'success': true, 'data': {}});
        }
      },
    );

    await tester.pumpWidget(NitroQDesktopHostApp(bridge: bridge));
    await pumpUi(tester);

    await tester.tap(find.byTooltip('Printers'));
    await pumpUi(tester);

    await tester.tap(find.text('Connect Printer'));
    await pumpUi(tester);

    expect(find.text('OFFICE-SERVER'), findsOneWidget);
    expect(find.text('NitroQ Server PC'), findsAtLeastNWidgets(1));

    await tester.enterText(
      find.widgetWithText(TextField, '8-Digit Pairing PIN'),
      '88991122',
    );
    await tester.tap(find.text('Connect Server PC'));
    await pumpUi(tester);

    expect(connectPeerParams, isNotNull);
    expect(connectPeerParams!['hostOrLink'], '192.168.15.12');
    expect(connectPeerParams!['pairingPin'], '88991122');

    expect(find.text('Connected Server PCs (1)'), findsOneWidget);
    expect(find.text('HP LaserJet Pro M12a'), findsOneWidget);
    expect(find.text('Via OFFICE-SERVER'), findsOneWidget);

    await tester.tap(find.text('Test Print'));
    await pumpUi(tester);
    expect(remotePrintParams, isNotNull);
    expect(remotePrintParams!['remoteHostId'], 'server-1');
  });

  testWidgets('ShadSelect opens custom shadcn popover, renders checkmarks, and selects values', (
    WidgetTester tester,
  ) async {
    String selected = 'PrintOnly';

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) => Center(
              child: SizedBox(
                width: 260,
                child: ShadSelect<String>(
                  label: 'Permission Level',
                  value: selected,
                  isExpanded: true,
                  prefixIcon: Icons.lock_open_rounded,
                  items: const [
                    ShadSelectItem(value: 'PrintOnly', label: 'Print Only'),
                    ShadSelectItem(
                      value: 'FilesRead',
                      label: 'View & Print Files',
                      subtitle: 'Browse and print shared folders',
                    ),
                  ],
                  onChanged: (v) => setState(() => selected = v),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    expect(find.text('Permission Level'), findsOneWidget);
    expect(find.text('Print Only'), findsOneWidget);

    await tester.tap(find.text('Print Only'));
    await tester.pumpAndSettle();

    expect(find.text('View & Print Files'), findsOneWidget);
    expect(find.text('Browse and print shared folders'), findsOneWidget);
    expect(find.byIcon(Icons.check_rounded), findsOneWidget);

    await tester.tap(find.text('View & Print Files'));
    await tester.pumpAndSettle();

    expect(selected, 'FilesRead');
    expect(find.text('View & Print Files'), findsOneWidget);
  });

  testWidgets('Drag & drop opens Print Document and prints dropped TXT/PDF bytes cleanly', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(1536, 864);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    Map<String, dynamic>? droppedPrintParams;
    final bridge = HostBridge(
      isAttachedOverride: () => true,
      caller: (action, paramsJson) async {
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
                  'certificateSha256': 'AA:BB',
                  'ipAddresses': ['192.168.1.50'],
                  'serviceStatus': 'Running',
                  'isAgentResponding': true,
                  'activePairingCode': '12345678',
                  'pairedDevicesCount': 0,
                  'printersCount': 1,
                },
                'adapters': [],
                'pairing': {
                  'activePairingCode': '12345678',
                  'selectedIp': '192.168.1.50',
                  'pairingPayload': 'universalprint://pair?code=12345678',
                  'qrPngBase64': '',
                  'pairedDevices': [],
                },
                'printers': [
                  {
                    'name': 'HP LaserJet Pro M12a',
                    'driverName': 'HP LaserJet Pro M12a',
                    'portName': 'USB001',
                    'isDefault': true,
                    'isShared': false,
                    'status': 'Normal',
                    'isOnline': true,
                    'printerType': 'USB',
                  },
                ],
                'sharedFolders': [],
                'jobs': [],
                'settings': {
                  'startWithWindows': false,
                  'minimizeToTrayOnClose': true,
                  'startMinimized': false,
                  'agentPort': 9123,
                  'discoveryPort': 9124,
                  'dataDirectory': r'C:\ProgramData\UniversalPrintAgent',
                  'darkMode': false,
                },
              },
            });
          case 'print_local_file':
            droppedPrintParams = params;
            return jsonEncode({
              'id': '2',
              'success': true,
              'data': {
                'success': true,
                'queued': false,
                'jobId': 99,
                'message': 'Sent "${params['documentName']}" to ${params['printerName']}.',
              },
            });
          default:
            return jsonEncode({'id': '9', 'success': true, 'data': {}});
        }
      },
    );

    await tester.pumpWidget(NitroQDesktopHostApp(bridge: bridge));
    await pumpUi(tester);

    // Drag hover shows overlay banner
    bridge.emitDragActiveForTest(true);
    await pumpUi(tester);
    expect(find.text('Drop file to print'), findsOneWidget);

    // Dropping a TXT file while on Dashboard auto-opens Print Document pre-filled
    bridge.emitDroppedFileForTest(
      fileName: 'Receipt_Drag.txt',
      bytes: Uint8List.fromList(utf8.encode('Drag and drop test receipt')),
    );
    await pumpUi(tester);
    expect(find.text('Print Document'), findsOneWidget);
    expect(find.text('Receipt_Drag.txt'), findsOneWidget);

    // Dropping a PDF file while dialog is already open replaces the file cleanly
    bridge.emitDroppedFileForTest(
      fileName: 'Invoice_Dropped.pdf',
      bytes: Uint8List.fromList(utf8.encode('%PDF-1.4\n%%EOF\n')),
    );
    await pumpUi(tester);
    expect(find.text('Invoice_Dropped.pdf'), findsOneWidget);

    await tester.tap(find.text('Print Now'));
    await pumpUi(tester);

    expect(droppedPrintParams, isNotNull);
    expect(droppedPrintParams!['documentName'], 'Invoice_Dropped.pdf');
    expect(droppedPrintParams!['printerName'], 'HP LaserJet Pro M12a');
    expect(droppedPrintParams!['pdfBase64'], isNotEmpty);
  });

  testWidgets(
    'Shared Folders empty state renders 3D illustration and navigates to mobile access',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1536, 864);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      final bridge = HostBridge(
        isAttachedOverride: () => true,
        caller: (action, paramsJson) async {
          switch (action) {
            case 'get_dashboard_snapshot':
              return jsonEncode({
                'id': '1',
                'success': true,
                'data': {
                  'serviceStatus': 'Running',
                  'serviceStartMode': 'Automatic',
                  'isInstalled': true,
                  'isAgentResponding': true,
                  'isElevated': true,
                  'preferredIp': '192.168.1.78',
                  'connectionInfo': {
                    'machineName': 'DESKTOP-1PU74OU',
                    'primaryIp': '192.168.1.78',
                    'port': 9123,
                    'pairUrl': 'https://192.168.1.78:9123',
                  },
                  'adapters': [],
                  'pairing': {
                    'activePairingCode': '48269031',
                    'selectedIp': '192.168.1.78',
                    'pairingPayload': 'universalprint://pair?code=48269031',
                    'qrPngBase64': '',
                    'pairedDevices': [],
                  },
                  'printers': [],
                  'sharedFolders': [],
                  'jobs': [],
                  'settings': {
                    'startWithWindows': true,
                    'minimizeToTrayOnClose': true,
                    'startMinimized': false,
                    'darkMode': false,
                  },
                },
              });
            default:
              return jsonEncode({'id': '2', 'success': true, 'data': {}});
          }
        },
      );

      await tester.pumpWidget(NitroQDesktopHostApp(bridge: bridge));
      await pumpUi(tester);

      await tester.tap(find.byTooltip('Shared Folders'));
      await pumpUi(tester);

      expect(find.text('Windows Shared Folders'), findsOneWidget);
      expect(find.text('No shared folders yet'), findsOneWidget);
      expect(
        find.text('Choose a folder to share on your network.'),
        findsOneWidget,
      );
      expect(find.text('System Shares'), findsOneWidget);
      expect(find.text('Create Share'), findsOneWidget);

      await tester.tap(find.text('Manage mobile access'));
      await pumpUi(tester);

      expect(find.text('Security & File Access Control'), findsOneWidget);
    },
  );

  testWidgets(
    'HostNetworkView renders 3D illustration icons and clean security card without flat Material icons',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1440, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      String? copied;
      String? usedIp;
      var refreshed = false;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: HostNetworkView(
              connectionInfo: HostConnectionSummary(
                machineName: 'NITROQ-PC',
                osVersion: 'Windows 11',
                httpsPort: 9123,
                discoveryPort: 9124,
                certificateSha256:
                    '84:DA:72:84:39:16:BA:93:B4:2F:88:C6:2E:75:FB:09',
                ipAddresses: const ['192.168.1.225'],
                serviceStatus: 'Running',
                isAgentResponding: true,
                activePairingCode: '12345678',
                pairedDevicesCount: 1,
                printersCount: 1,
              ),
              adapters: [
                NetworkAdapterItem(
                  name: 'Wi-Fi',
                  description: 'Realtek 8821CE Wireless LAN',
                  ipAddress: '192.168.1.225',
                  adapterType: 'Wi-Fi',
                  hasGateway: true,
                  isPreferred: true,
                  isVirtual: false,
                ),
              ],
              onRefresh: () => refreshed = true,
              onCopyText: (v) => copied = v,
              onUseForQr: (ip) => usedIp = ip,
            ),
          ),
        ),
      );
      await pumpUi(tester);

      expect(find.text('Wi-Fi & Connection Info'), findsOneWidget);
      expect(find.text('PC Verification Code'), findsOneWidget);
      expect(find.byType(NitroAnimatedIcon), findsAtLeastNWidgets(8));
      expect(find.byIcon(Icons.https_rounded), findsNothing);
      expect(find.byIcon(Icons.wifi_find_rounded), findsNothing);
      expect(find.byIcon(Icons.copy_rounded), findsNothing);
      expect(find.byIcon(Icons.qr_code_2_rounded), findsNothing);
      expect(find.byIcon(Icons.refresh_rounded), findsNothing);

      await tester.tap(find.text('Refresh Network'));
      await tester.tap(find.text('Copy IP'));
      await tester.tap(find.text('Use in QR'));
      await pumpUi(tester);

      expect(refreshed, isTrue);
      expect(copied, '192.168.1.225');
      expect(usedIp, '192.168.1.225');
    },
  );

  testWidgets(
    'HostSettingsView uses 3D illustration icons for preferences, service, and software updates',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1440, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: HostSettingsView(
              settings: HostSettingsData(
                startWithWindows: true,
                minimizeToTrayOnClose: true,
                startMinimized: false,
                agentPort: 9123,
                discoveryPort: 9124,
                darkMode: false,
                dataDirectory: r'C:\ProgramData\UniversalPrintAgent',
              ),
              serviceStatus: 'Running',
              onSaveSettings: ({
                required bool startWithWindows,
                required bool minimizeToTrayOnClose,
                required bool startMinimized,
                required bool darkMode,
                String? updateManifestUrl,
              }) async {},
              onRestartService: () {},
              onCheckForUpdates: (_) async => HostUpdateCheckResult(
                currentVersion: '2.0.0',
                latestVersion: '2.0.0',
                updateAvailable: false,
                installerUrl: '',
                sha256: '',
                hasVerifiedChecksum: false,
                releaseNotes: '',
              ),
              onLoadLogs: () async => const ['[INFO] Ready'],
            ),
          ),
        ),
      );
      await pumpUi(tester);

      expect(find.text('Host Settings & Preferences'), findsOneWidget);
      expect(find.text('Dark Mode Console'), findsOneWidget);
      expect(find.byType(NitroAnimatedIcon), findsAtLeastNWidgets(8));
      expect(find.byIcon(Icons.dark_mode_rounded), findsNothing);
      expect(find.byIcon(Icons.login_rounded), findsNothing);
      expect(find.byIcon(Icons.minimize_rounded), findsNothing);
      expect(find.byIcon(Icons.notifications_active_rounded), findsNothing);
      expect(find.byIcon(Icons.system_update_alt_rounded), findsNothing);
      expect(find.byIcon(Icons.terminal_rounded), findsNothing);
    },
  );

  testWidgets(
    'HostSecurityView displays Windows shared folders with LAN exposure badges, blocks sensitive paths, and supports permission + unshare actions',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1440, 960);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      String? stoppedShareName;
      String? savedName;
      String? savedPath;

      final snapshot = HostSnapshot.fromJson({
        'serviceStatus': 'Running',
        'isInstalled': true,
        'isAgentResponding': true,
        'preferredIp': '192.168.1.50',
        'connectionInfo': {'machineName': 'OFFICE-PC'},
        'adapters': [],
        'pairing': {'activePairingCode': '11223344'},
        'security': {
          'fileSharingEnabled': true,
          'defaultFileSessionMinutes': 15,
          'deviceLimit': {'authorizedCount': 0, 'usedSlots': 0, 'limitLabel': '5'},
          'authorizedFolders': [],
          'devices': [],
          'auditLogs': [],
        },
        'printers': [],
        'sharedFolders': [
          {
            'name': 'TeamInvoices',
            'path': r'D:\Office\TeamInvoices',
            'description': 'Shared on LAN',
            'isSpecial': false,
            'type': 'Shared Folder',
            'exists': true,
            'accessSummary': 'Everyone (LAN Read Only)',
            'exposesEveryone': true,
            'isSensitiveBlocked': false,
            'securityNote': 'Open to Everyone on your local network.',
          },
          {
            'name': 'UsersLeak',
            'path': r'C:\Users',
            'description': 'Broad root',
            'isSpecial': false,
            'type': 'Shared Folder',
            'exists': true,
            'accessSummary': 'Everyone (LAN Read & Write)',
            'exposesEveryone': true,
            'isSensitiveBlocked': true,
            'securityNote': 'Sensitive OS or user-profile path is blocked from phone access.',
          },
        ],
        'jobs': [],
        'settings': {},
      });

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: HostSecurityView(
              snapshot: snapshot,
              onToggleMasterSharing: (_) async {},
              onSetDeviceLimit: (_) async {},
              onSetSessionTimeout: (_) async {},
              onGenerateSecureQr: ({
                String? targetDeviceId,
                required String permissionLevel,
                int? accessDurationHours,
              }) async =>
                  null,
              onSetDevicePermission: (
                _,
                __, {
                List<String>? allowedFolderIds,
                DateTime? fileAccessExpiresAtUtc,
              }) async {},
              onRevokeFileAccess: (_) async {},
              onSetDeviceBlocked: (_, __) async {},
              onRevokeFullDevice: (_) async {},
              onPickFolder: () async => null,
              onSaveAuthorizedFolder: ({
                String? id,
                required String name,
                required String path,
                required String accessMode,
                List<String> allowedDeviceIds = const [],
              }) async {
                savedName = name;
                savedPath = path;
              },
              onRemoveAuthorizedFolder: (_) async {},
              onClearAudit: () async {},
              onCopyText: (_) {},
              onListFolderEntries: (_, __) async => const [],
              onRemoveWindowsShare: (name) async => stoppedShareName = name,
            ),
          ),
        ),
      );
      await pumpUi(tester);

      await tester.scrollUntilVisible(
        find.text('WINDOWS SHARED FOLDERS ON THIS PC (2)'),
        250,
        scrollable: find.byType(Scrollable).last,
      );
      await pumpUi(tester);

      expect(find.text('TeamInvoices'), findsOneWidget);
      expect(find.text('LAN Open (Everyone)'), findsWidgets);
      expect(find.text('UsersLeak'), findsOneWidget);
      expect(find.text('Blocked (Sensitive Path)'), findsOneWidget);
      // Only TeamInvoices gets Allow on Phone + View Files; UsersLeak stays blocked
      expect(find.text('Allow on Phone'), findsOneWidget);
      expect(find.text('View Files'), findsOneWidget);

      await tester.ensureVisible(find.text('Allow on Phone'));
      await tester.tap(find.text('Allow on Phone'));
      await pumpUi(tester);
      expect(find.text('Share a PC Folder with Mobile'), findsOneWidget);
      await tester.tap(find.text('Save Folder'));
      await pumpUi(tester);

      expect(savedName, 'TeamInvoices');
      expect(savedPath, r'D:\Office\TeamInvoices');

      // Stop Windows network share confirmation
      await tester.ensureVisible(
        find.byTooltip('Stop Windows Network Share').first,
      );
      await tester.tap(find.byTooltip('Stop Windows Network Share').first);
      await pumpUi(tester);
      expect(find.text('Stop Network Share?'), findsOneWidget);
      await tester.tap(find.text('Stop Sharing'));
      await pumpUi(tester);

      expect(stoppedShareName, 'TeamInvoices');
    },
  );
}
