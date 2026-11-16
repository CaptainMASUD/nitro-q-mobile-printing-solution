import 'dart:io';

import 'package:flutter/services.dart';

enum NetworkTransport { wifi, vpn, ethernet, cellular, none, unknown }

class LocalNetworkStatus {
  const LocalNetworkStatus({
    required this.connected,
    required this.transport,
    required this.metered,
  });

  final bool connected;
  final NetworkTransport transport;
  final bool metered;

  factory LocalNetworkStatus.fromMap(Map<Object?, Object?> value) {
    final rawTransport = value['transport'] as String? ?? 'unknown';
    final transport = NetworkTransport.values.firstWhere(
      (item) => item.name == rawTransport,
      orElse: () => NetworkTransport.unknown,
    );
    return LocalNetworkStatus(
      connected: value['connected'] as bool? ?? false,
      transport: transport,
      metered: value['metered'] as bool? ?? false,
    );
  }

  bool get canReachLocalDevices =>
      connected &&
      (transport == NetworkTransport.wifi ||
          transport == NetworkTransport.vpn ||
          transport == NetworkTransport.ethernet);

  String get diagnosticMessage {
    if (transport == NetworkTransport.unknown) {
      return 'The active Android network could not be determined.';
    }
    if (!connected || transport == NetworkTransport.none) {
      return 'Android is not connected to a network.';
    }
    if (transport == NetworkTransport.cellular) {
      return 'Android is using cellular data only. Connect to the printer Wi-Fi or an authorized VPN.';
    }
    if (!canReachLocalDevices) {
      return 'The active ${transport.name} network is not suitable for local printer access.';
    }
    return 'Local printer access is available over ${transport.name}.';
  }
}

class NetworkStatusService {
  const NetworkStatusService();

  static const _methodChannel = MethodChannel('universal_print/network');
  static const _eventChannel = EventChannel('universal_print/network_changes');

  Future<LocalNetworkStatus> current() async {
    if (!Platform.isAndroid) {
      return const LocalNetworkStatus(
        connected: true,
        transport: NetworkTransport.ethernet,
        metered: false,
      );
    }
    try {
      final value = await _methodChannel.invokeMapMethod<Object?, Object?>(
        'getState',
      );
      return LocalNetworkStatus.fromMap(value ?? const {});
    } on MissingPluginException {
      return const LocalNetworkStatus(
        connected: false,
        transport: NetworkTransport.unknown,
        metered: false,
      );
    }
  }

  Stream<LocalNetworkStatus> get changes {
    if (!Platform.isAndroid) return const Stream.empty();
    return _eventChannel.receiveBroadcastStream().map((event) {
      final map = Map<Object?, Object?>.from(event as Map);
      return LocalNetworkStatus.fromMap(map);
    });
  }

  Future<void> ensureSuitableForLocalConnector() async {
    final status = await current();
    if (!status.canReachLocalDevices) {
      throw SocketException(status.diagnosticMessage);
    }
  }
}
