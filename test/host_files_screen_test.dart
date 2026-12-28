import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:universal_print/models/print_host.dart';
import 'package:universal_print/screens/host_files_screen.dart';
import 'package:universal_print/services/app_controller.dart';
import 'package:universal_print/services/app_storage.dart';
import 'package:universal_print/services/document_service.dart';
import 'package:universal_print/services/windows_connector_service.dart';

class _FakeFileConnector extends WindowsConnectorService {
  const _FakeFileConnector({this.onRename, this.onDelete, this.onDownload});

  final void Function(String path, String newName)? onRename;
  final void Function(String path)? onDelete;
  final void Function(String path)? onDownload;

  @override
  Future<FileSessionUnlockResult> unlockFileSession(
    PrintHost host, {
    String? deviceId,
    String? filePin,
    String? biometricKey,
    Duration timeout = const Duration(seconds: 8),
  }) async {
    return FileSessionUnlockResult(
      success: true,
      fileSessionToken: 'NFS-testsessiontoken',
      permissionLevel: host.permissionLevel,
      fileSharingEnabled: host.fileSharingEnabled,
      sessionTimeoutMinutes: host.sessionTimeoutMinutes,
    );
  }

  @override
  Future<List<AgentShareFolder>> fetchSharedFolders(
    PrintHost host, {
    String? sessionToken,
    String? deviceId,
    Duration timeout = const Duration(seconds: 6),
  }) async {
    return const [
      AgentShareFolder(
        id: 'f1',
        name: 'OfficeDocs',
        description: 'Department Documents',
        path: r'C:\Users\Public\Documents\OfficeDocs',
        accessMode: 'ReadWrite',
        canWrite: true,
      ),
    ];
  }

  @override
  Future<List<AgentFileItem>> listSharedFiles(
    PrintHost host, {
    required String share,
    String path = '',
    String? sessionToken,
    String? deviceId,
    Duration timeout = const Duration(seconds: 8),
  }) async {
      if (path == 'Invoices') {
      return const [
        AgentFileItem(
          name: 'Q4_Report.pdf',
          relativePath: 'Invoices/Q4_Report.pdf',
          isDirectory: false,
          sizeBytes: 2048,
          extension: 'pdf',
        ),
        AgentFileItem(
          name: 'Old_Sheet.xls',
          relativePath: 'Invoices/Old_Sheet.xls',
          isDirectory: false,
          sizeBytes: 4096,
          extension: 'xls',
        ),
      ];
    }
    return const [
      AgentFileItem(
        name: 'Invoices',
        relativePath: 'Invoices',
        isDirectory: true,
      ),
    ];
  }

  @override
  Future<Uint8List> downloadSharedFile(
    PrintHost host, {
    required String share,
    required String path,
    String? sessionToken,
    String? deviceId,
    Duration timeout = const Duration(seconds: 30),
  }) async {
    onDownload?.call(path);
    return Uint8List.fromList('%PDF-1.4\n'.codeUnits);
  }

  @override
  Future<AgentFileItem> renameSharedEntry(
    PrintHost host, {
    required String share,
    required String path,
    required String newName,
    String? sessionToken,
    String? deviceId,
    Duration timeout = const Duration(seconds: 8),
  }) async {
    onRename?.call(path, newName);
    return AgentFileItem(
      name: newName,
      relativePath: newName,
      isDirectory: false,
      sizeBytes: 2048,
      extension: 'pdf',
    );
  }

  @override
  Future<void> deleteSharedEntry(
    PrintHost host, {
    required String share,
    required String path,
    String? sessionToken,
    String? deviceId,
    Duration timeout = const Duration(seconds: 8),
  }) async {
    onDelete?.call(path);
  }
}

void main() {
  testWidgets(
      'HostFilesScreen blocks PrintOnly device with Secure File Access Required',
      (WidgetTester tester) async {
    final controller = AppController(AppStorage(inMemory: true));
    await controller.initialize();
    const host = PrintHost(
      id: 'h_print_only',
      name: 'Office PC',
      host: '192.168.1.50',
      authToken: 'UPD-0123456789abcdef0123456789abcdef',
      permissionLevel: 'PrintOnly',
      fileSharingEnabled: true,
    );
    await controller.saveHost(host, authToken: host.authToken);

    await tester.pumpWidget(
      MaterialApp(
        home: HostFilesScreen(
          controller: controller,
          initialHost: host,
          connector: const _FakeFileConnector(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Secure File Access Required'), findsOneWidget);
    expect(find.text('Scan Secure File Access QR'), findsOneWidget);
    expect(find.text('OfficeDocs'), findsNothing);
  });

  testWidgets(
      'HostFilesScreen unlocks via File PIN, enforces ReadOnly UI, and prints file',
      (WidgetTester tester) async {
    final controller = AppController(AppStorage(inMemory: true));
    await controller.initialize();
    await controller.fileSecurity.setFilePin('4321');
    const host = PrintHost(
      id: 'h1',
      name: 'Office PC',
      host: '192.168.1.50',
      authToken: 'UPD-0123456789abcdef0123456789abcdef',
      permissionLevel: 'FilesRead',
      fileSharingEnabled: true,
    );
    await controller.saveHost(host, authToken: host.authToken);

    SelectedDocument? printedDoc;

    await tester.pumpWidget(
      MaterialApp(
        home: HostFilesScreen(
          controller: controller,
          initialHost: host,
          connector: const _FakeFileConnector(),
          onPrintDocument: (doc) async {
            printedDoc = doc;
          },
        ),
      ),
    );
    await tester.pump();
    await tester.pumpAndSettle();

    expect(find.text('Unlock Shared Files'), findsOneWidget);

    await tester.enterText(find.byType(TextField), '4321');
    await tester.tap(find.text('Unlock with PIN'));
    await tester.pumpAndSettle();

    expect(find.text('OfficeDocs'), findsOneWidget);

    await tester.tap(find.text('OfficeDocs'));
    await tester.pumpAndSettle();
    expect(find.text('Invoices'), findsOneWidget);
    // FilesRead device must not expose Upload or Create Folder actions
    expect(find.byTooltip('Upload file to PC'), findsNothing);
    expect(find.byTooltip('New folder'), findsNothing);

    await tester.tap(find.text('Invoices'));
    await tester.pumpAndSettle();
    expect(find.text('Q4_Report.pdf'), findsOneWidget);

    await tester.tap(find.text('Q4_Report.pdf'));
    await tester.pumpAndSettle();

    expect(printedDoc, isNotNull);
    expect(printedDoc!.name, 'Q4_Report.pdf');
    expect(printedDoc!.bytes, isNotEmpty);
  });

  testWidgets(
      'HostFilesScreen exposes Rename and Delete actions for FilesReadWrite device',
      (WidgetTester tester) async {
    final controller = AppController(AppStorage(inMemory: true));
    await controller.initialize();
    await controller.fileSecurity.setFilePin('4321');
    const host = PrintHost(
      id: 'h_rw',
      name: 'Studio PC',
      host: '192.168.1.51',
      authToken: 'UPD-0123456789abcdef0123456789abcdef',
      permissionLevel: 'FilesReadWrite',
      fileSharingEnabled: true,
    );
    await controller.saveHost(host, authToken: host.authToken);

    String? renamedTarget;
    String? deletedTarget;

    await tester.pumpWidget(
      MaterialApp(
        home: HostFilesScreen(
          controller: controller,
          initialHost: host,
          connector: _FakeFileConnector(
            onRename: (path, newName) => renamedTarget = '$path->$newName',
            onDelete: (path) => deletedTarget = path,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField), '4321');
    await tester.tap(find.text('Unlock with PIN'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('OfficeDocs'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Invoices'));
    await tester.pumpAndSettle();

    expect(find.byTooltip('Upload file to PC'), findsOneWidget);
    expect(find.byTooltip('New folder'), findsOneWidget);

    await tester.tap(find.byIcon(Icons.more_vert_rounded).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Rename'));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField).last, 'Q4_Final.pdf');
    await tester.tap(find.widgetWithText(FilledButton, 'Rename'));
    await tester.pumpAndSettle();
    expect(renamedTarget, equals('Invoices/Q4_Report.pdf->Q4_Final.pdf'));

    await tester.tap(find.byIcon(Icons.more_vert_rounded).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete').last);
    await tester.pumpAndSettle();
    expect(deletedTarget, equals('Invoices/Q4_Report.pdf'));
  });

  testWidgets(
      'HostFilesScreen supports Preview File action and blocks .xls before download',
      (WidgetTester tester) async {
    final controller = AppController(AppStorage(inMemory: true));
    await controller.initialize();
    await controller.fileSecurity.setFilePin('4321');
    const host = PrintHost(
      id: 'h_prev',
      name: 'Office PC',
      host: '192.168.1.52',
      authToken: 'UPD-0123456789abcdef0123456789abcdef',
      permissionLevel: 'FilesRead',
      fileSharingEnabled: true,
    );
    await controller.saveHost(host, authToken: host.authToken);

    SelectedDocument? previewedDoc;
    final downloadedPaths = <String>[];

    await tester.pumpWidget(
      MaterialApp(
        home: HostFilesScreen(
          controller: controller,
          initialHost: host,
          connector: _FakeFileConnector(
            onDownload: downloadedPaths.add,
          ),
          onPreviewDocument: (doc) async {
            previewedDoc = doc;
          },
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField), '4321');
    await tester.tap(find.text('Unlock with PIN'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('OfficeDocs'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Invoices'));
    await tester.pumpAndSettle();

    // Tapping legacy .xls must block upfront without downloading
    await tester.tap(find.text('Old_Sheet.xls'));
    await tester.pumpAndSettle();
    expect(downloadedPaths, isEmpty);

    // Three-dot menu exposes Preview File for supported documents
    await tester.tap(find.byIcon(Icons.more_vert_rounded).first);
    await tester.pumpAndSettle();
    expect(find.text('Preview File'), findsOneWidget);
    await tester.tap(find.text('Preview File'));
    await tester.pumpAndSettle();

    expect(previewedDoc?.name, equals('Q4_Report.pdf'));
    expect(downloadedPaths, equals(['Invoices/Q4_Report.pdf']));
  });
}
