import 'dart:async';
import 'dart:io';
import 'package:flutter/services.dart';
import 'package:multicast_dns/multicast_dns.dart';
import '../models/printer_device.dart';

class DiscoveryService {
  static const _channel = MethodChannel('universal_print/multicast');

  /// Discover advertised IPP services on the current local network.
  /// Some routers isolate Wi-Fi clients and block mDNS packets.
  Future<List<PrinterDevice>> scan() async {
    final found = <String, PrinterDevice>{};
    MDnsClient? client;
    try {
      try {
        await _channel.invokeMethod<void>('acquire');
      } on MissingPluginException {
        // Desktop/widget tests do not include the Android Wi-Fi helper.
      }
      client = MDnsClient();
      await client.start();
      for (final type in ['_ipp._tcp.local', '_ipps._tcp.local']) {
        try {
          final ptrs = client
              .lookup<PtrResourceRecord>(ResourceRecordQuery.serverPointer(type))
              .timeout(const Duration(seconds: 3), onTimeout: (sink) => sink.close());
          await for (final ptr in ptrs) {
            try {
              final srv = await client
                  .lookup<SrvResourceRecord>(ResourceRecordQuery.service(ptr.domainName))
                  .first
                  .timeout(const Duration(seconds: 2));
              final host = await _resolveIPv4(client, srv.target);
              final name = ptr.domainName
                  .replaceFirst(RegExp(r'\._ipps?\._tcp\.local\.?$'), '')
                  .replaceAll(r'\032', ' ');
              final item = PrinterDevice(
                id: '${type}_${srv.target}_${srv.port}',
                name: name.isEmpty ? srv.target : name,
                host: host,
                port: srv.port,
                path: '/ipp/print', // May need to be edited to printer's IPP resource path.
                secure: type.startsWith('_ipps'),
                isDiscovered: true,
                serviceIdentity: srv.target,
              );
              found['${item.host}:${item.port}:${item.secure}'] = item;
            } on TimeoutException {
              // An advertisement may disappear during discovery.
            } on SocketException {
              // Ignore one failed device, not the entire scan.
            }
          }
        } on TimeoutException {
          // Try the next DNS-SD service type.
        }
      }
      return found.values.toList();
    } finally {
      client?.stop();
      try {
        await _channel.invokeMethod<void>('release');
      } on MissingPluginException {
        // No Android platform channel in tests/other platforms.
      }
    }
  }

  Future<String> _resolveIPv4(MDnsClient client, String hostname) async {
    try {
      final rec = await client
          .lookup<IPAddressResourceRecord>(
            ResourceRecordQuery.addressIPv4(hostname),
          )
          .first
          .timeout(const Duration(seconds: 2));
      return rec.address.address;
    } catch (_) {
      return hostname.endsWith('.') ? hostname.substring(0, hostname.length - 1) : hostname;
    }
  }
}
