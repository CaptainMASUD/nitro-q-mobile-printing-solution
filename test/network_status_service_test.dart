import 'package:flutter_test/flutter_test.dart';
import 'package:universal_print/services/network_status_service.dart';

void main() {
  group('LocalNetworkStatus', () {
    test('accepts Wi-Fi and VPN transports for local connector traffic', () {
      final wifi = LocalNetworkStatus.fromMap({
        'connected': true,
        'transport': 'wifi',
        'metered': false,
      });
      final vpn = LocalNetworkStatus.fromMap({
        'connected': true,
        'transport': 'vpn',
        'metered': false,
      });

      expect(wifi.canReachLocalDevices, isTrue);
      expect(vpn.canReachLocalDevices, isTrue);
    });

    test('rejects disconnected and cellular-only routes', () {
      final disconnected = LocalNetworkStatus.fromMap({
        'connected': false,
        'transport': 'none',
      });
      final cellular = LocalNetworkStatus.fromMap({
        'connected': true,
        'transport': 'cellular',
        'metered': true,
      });

      expect(disconnected.canReachLocalDevices, isFalse);
      expect(cellular.canReachLocalDevices, isFalse);
      expect(cellular.diagnosticMessage, contains('cellular'));
    });

    test('treats an unknown platform result as diagnostic uncertainty', () {
      final status = LocalNetworkStatus.fromMap(const {});
      expect(status.transport, NetworkTransport.unknown);
      expect(status.canReachLocalDevices, isFalse);
      expect(status.diagnosticMessage, contains('could not be determined'));
    });
  });
}
