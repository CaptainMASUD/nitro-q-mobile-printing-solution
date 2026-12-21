import 'package:flutter_test/flutter_test.dart';
import 'package:universal_print/models/print_host.dart';
import 'package:universal_print/services/app_controller.dart';
import 'package:universal_print/services/app_storage.dart';
import 'package:universal_print/services/windows_connector_service.dart';

void main() {
  group('Mobile File Security & Migration Tests', () {
    test('FileSecurityService enforces File PIN validation and 5-attempt lockout',
        () async {
      final storage = AppStorage(inMemory: true);
      final controller = AppController(storage);
      await controller.initialize();

      expect(await controller.fileSecurity.hasFilePin(), isFalse);
      expect(await controller.fileSecurity.setFilePin('12'), isNotNull);
      expect(await controller.fileSecurity.setFilePin('567890'), isNull);
      expect(await controller.fileSecurity.hasFilePin(), isTrue);

      for (var i = 0; i < 4; i++) {
        final bad = await controller.fileSecurity.verifyFilePin('000000');
        expect(bad.success, isFalse);
        expect(bad.lockedOut, isFalse);
      }

      // 5th wrong attempt triggers lockout
      final locked = await controller.fileSecurity.verifyFilePin('000000');
      expect(locked.success, isFalse);
      expect(locked.lockedOut, isTrue);

      // Even correct PIN is blocked while locked out
      final blockedCorrect =
          await controller.fileSecurity.verifyFilePin('567890');
      expect(blockedCorrect.success, isFalse);
      expect(blockedCorrect.lockedOut, isTrue);
    });

    test(
        'Legacy PrintHost deserialization defaults to PrintOnly & rediscovery never escalates permissions',
        () async {
      final legacyHost = PrintHost.fromJson({
        'id': 'h_legacy',
        'name': 'Old Server',
        'host': '192.168.1.50',
        'port': 9123,
        'certificateSha256':
            'AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA',
      });
      expect(legacyHost.permissionLevel, equals('PrintOnly'));
      expect(legacyHost.fileSharingEnabled, isFalse);
      expect(legacyHost.hasFileAccess, isFalse);

      final storage = AppStorage(inMemory: true);
      final controller = AppController(storage);
      await controller.initialize();
      await controller.saveHost(
        legacyHost.copyWith(authToken: 'UPD-token'),
        authToken: 'UPD-token',
      );

      // Rediscovery updates DHCP IP without escalating permissions
      final updatedCount = await controller.reconcileDiscoveredHosts([
        const PrintHost(
          id: 'beacon_1',
          name: 'Old Server',
          host: '192.168.15.99',
          port: 9123,
          certificateSha256:
              'AA:AA:AA:AA:AA:AA:AA:AA:AA:AA:AA:AA:AA:AA:AA:AA:AA:AA:AA:AA:AA:AA:AA:AA:AA:AA:AA:AA:AA:AA:AA:AA',
          permissionLevel: 'FilesReadWrite',
          fileSharingEnabled: true,
        ),
      ]);

      expect(updatedCount, equals(1));
      final updatedHost = controller.getHost('h_legacy')!;
      expect(updatedHost.host, equals('192.168.15.99'));
      expect(updatedHost.permissionLevel, equals('PrintOnly'));
      expect(updatedHost.fileSharingEnabled, isFalse);
    });

    test(
        'Biometric unlock key persists securely and pairHostForFileAccess rejects unpaired host',
        () async {
      final storage = AppStorage(inMemory: true);
      final controller = AppController(storage);
      await controller.initialize();

      final k1 = await controller.fileSecurity.getOrCreateBiometricUnlockKey();
      final k2 = await controller.fileSecurity.getOrCreateBiometricUnlockKey();
      expect(k1.length, equals(64));
      expect(k1, equals(k2));

      await controller.fileSecurity.clearFilePin();
      expect(await controller.fileSecurity.getBiometricUnlockKey(), isNull);

      const unpaired = PrintHost(
        id: 'h_unpaired',
        name: 'PC',
        host: '192.168.1.90',
        port: 9123,
        certificateSha256:
            'BBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBB',
      );
      await expectLater(
        () => controller.pairHostForFileAccess(unpaired, qrToken: 'SFQR-test'),
        throwsA(isA<FileAccessSecurityException>().having(
          (e) => e.code,
          'code',
          equals('PAIR_FIRST_REQUIRED'),
        )),
      );
    });
  });
}
