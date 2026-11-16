import 'dart:async';
import 'package:flutter/material.dart';
import '../models/pairing_qr_payload.dart';
import '../models/print_host.dart';
import '../models/printer_device.dart';
import '../services/app_controller.dart';
import '../services/windows_connector_service.dart';

class PrintHostsScreen extends StatefulWidget {
  const PrintHostsScreen({
    super.key,
    required this.controller,
  });

  final AppController controller;

  @override
  State<PrintHostsScreen> createState() => _PrintHostsScreenState();
}

class _PrintHostsScreenState extends State<PrintHostsScreen> {
  final WindowsConnectorService _connector = const WindowsConnectorService();
  bool _discovering = false;
  final Map<String, bool> _busyHosts = {};
  final Map<String, String> _hostStatusOverride = {};

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_onControllerChange);
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onControllerChange);
    super.dispose();
  }

  void _onControllerChange() {
    if (mounted) setState(() {});
  }

  void _notify(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg),
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 4),
      ),
    );
  }

  Future<void> _discoverHosts() async {
    if (_discovering) return;
    setState(() => _discovering = true);
    _notify('Listening for Windows Print Connector announcements on this network...');

    try {
      final discovered = await _connector.discoverLocalConnectors();
      if (!mounted) return;

      if (discovered.isEmpty) {
        _notify('No Windows Print Connectors discovered automatically. Tap "+" to add manually.');
      } else {
        int addedCount = 0;
        for (final host in discovered) {
          final alreadySaved = widget.controller.hosts.any(
            (h) => h.host.trim() == host.host.trim() && h.port == host.port,
          );
          if (!alreadySaved) {
            await widget.controller.saveHost(host);
            addedCount++;
          }
        }
        _notify(
          addedCount > 0
              ? 'Found and added $addedCount new Windows print host(s)!'
              : 'Scan complete. All ${discovered.length} discovered host(s) are already added.',
        );
      }
    } catch (e) {
      _notify('Scan failed: $e');
    } finally {
      if (mounted) setState(() => _discovering = false);
    }
  }

  Future<void> _pairHost(PrintHost host) async {
    final codeController = TextEditingController();
    final isDark = Theme.of(context).brightness == Brightness.dark;

    final code = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
        title: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  colors: [Color(0xFF0078D4), Color(0xFF2B88D8)],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
                borderRadius: BorderRadius.circular(14),
              ),
              child: const Icon(Icons.key_rounded, color: Colors.white, size: 22),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Pair with ${host.name}',
                    style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 17),
                    overflow: TextOverflow.ellipsis,
                  ),
                  const Text(
                    'Secure Device Pairing',
                    style: TextStyle(fontSize: 11, fontWeight: FontWeight.normal, color: Colors.grey),
                  ),
                ],
              ),
            ),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: isDark ? const Color(0xFF161E30) : const Color(0xFFF1F5F9),
                borderRadius: BorderRadius.circular(14),
              ),
              child: const Row(
                children: [
                  Icon(Icons.shield_outlined, color: Color(0xFF0078D4), size: 18),
                  SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'Enter the 8-digit one-time code shown in the Windows Connector console on your PC (expires in 10 minutes).',
                      style: TextStyle(fontSize: 11, height: 1.3),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 18),
            TextField(
              controller: codeController,
              autofocus: true,
              keyboardType: TextInputType.number,
              maxLength: 8,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontFamily: 'JetBrainsMono',
                fontSize: 26,
                fontWeight: FontWeight.w900,
                letterSpacing: 10,
              ),
              decoration: InputDecoration(
                hintText: '••••••••',
                counterText: '',
                fillColor: isDark ? const Color(0xFF131926) : Colors.white,
                contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(16)),
              ),
            ),
          ],
        ),
        actions: [
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: () => Navigator.pop(ctx),
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                  ),
                  child: const Text('Cancel', style: TextStyle(fontWeight: FontWeight.w700)),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                flex: 2,
                child: FilledButton.icon(
                  onPressed: () => Navigator.pop(ctx, codeController.text.trim()),
                  style: FilledButton.styleFrom(
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                  ),
                  icon: const Icon(Icons.lock_open_rounded, size: 18),
                  label: const Text('Pair Securely', style: TextStyle(fontWeight: FontWeight.w800)),
                ),
              ),
            ],
          ),
        ],
      ),
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      codeController.dispose();
    });
    if (code == null || code.isEmpty) return;
    setState(() => _busyHosts[host.id] = true);
    try {
      final paired = await widget.controller.pairHost(host, code);
      _notify('Paired securely with ${paired.name}.');
      await _testHostHealth(paired);
    } catch (error) {
      _notify('Pairing failed: ${error.toString().replaceFirst('Exception: ', '')}');
    } finally {
      if (mounted) setState(() => _busyHosts[host.id] = false);
    }
  }

  Future<void> _pairViaLinkDialog() async {
    final linkController = TextEditingController();
    final isDark = Theme.of(context).brightness == Brightness.dark;

    final input = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        title: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  colors: [Color(0xFF0078D4), Color(0xFF2B88D8)],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
                borderRadius: BorderRadius.circular(14),
              ),
              child: const Icon(Icons.qr_code_scanner_rounded, color: Colors.white, size: 22),
            ),
            const SizedBox(width: 12),
            const Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Pair via QR / Link',
                    style: TextStyle(fontWeight: FontWeight.w800, fontSize: 17),
                  ),
                  Text(
                    'Universal Print Host pairing',
                    style: TextStyle(fontSize: 11, color: Colors.grey),
                  ),
                ],
              ),
            ),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: isDark ? const Color(0xFF161E30) : const Color(0xFFF1F5F9),
                borderRadius: BorderRadius.circular(14),
              ),
              child: const Row(
                children: [
                  Icon(Icons.info_outline_rounded, color: Color(0xFF0078D4), size: 18),
                  SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'Paste the pairing deep-link or scanned QR code payload from your Windows Desktop Host (e.g. universalprint://pair?code=...&host=...).',
                      style: TextStyle(fontSize: 11, height: 1.3),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: linkController,
              autofocus: true,
              maxLines: 2,
              decoration: InputDecoration(
                labelText: 'Pairing Deep Link or URL',
                hintText: 'universalprint://pair?code=12345678&host=192.168.1.50...',
                prefixIcon: const Icon(Icons.link_rounded),
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(16)),
              ),
            ),
          ],
        ),
        actions: [
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: () => Navigator.pop(ctx),
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                  ),
                  child: const Text('Cancel', style: TextStyle(fontWeight: FontWeight.w700)),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                flex: 2,
                child: FilledButton.icon(
                  onPressed: () => Navigator.pop(ctx, linkController.text.trim()),
                  style: FilledButton.styleFrom(
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                  ),
                  icon: const Icon(Icons.check_circle_rounded, size: 18),
                  label: const Text('Pair Now', style: TextStyle(fontWeight: FontWeight.w800)),
                ),
              ),
            ],
          ),
        ],
      ),
    );

    WidgetsBinding.instance.addPostFrameCallback((_) => linkController.dispose());

    if (input == null || input.isEmpty) return;

    final payload = PairingQrPayload.tryParse(input);
    if (payload == null) {
      _notify('Invalid pairing link or QR payload. Ensure code and host are present.');
      return;
    }

    // Find or create host
    PrintHost host;
    final existing = widget.controller.hosts.where(
      (h) => h.host.toLowerCase() == payload.host.toLowerCase() && h.port == payload.port,
    ).firstOrNull;

    if (existing != null) {
      host = existing.copyWith(
        certificateSha256: payload.certificateSha256.isNotEmpty
            ? payload.certificateSha256
            : existing.certificateSha256,
        secure: true,
      );
    } else {
      host = PrintHost(
        id: 'host_${payload.host.replaceAll('.', '_')}_${payload.port}',
        name: 'Windows PC (${payload.host})',
        host: payload.host,
        port: payload.port,
        secure: true,
        certificateSha256: payload.certificateSha256,
      );
    }

    await widget.controller.saveHost(host);
    setState(() => _busyHosts[host.id] = true);
    try {
      final paired = await widget.controller.pairHost(host, payload.code);
      _notify('Paired securely with ${paired.name}!');
      await _testHostHealth(paired);
      if (mounted) {
        _browseHostQueues(paired);
      }
    } catch (err) {
      _notify('Pairing failed: ${err.toString().replaceFirst('Exception: ', '')}');
    } finally {
      if (mounted) setState(() => _busyHosts[host.id] = false);
    }
  }

  Future<void> _testHostHealth(PrintHost host) async {
    setState(() => _busyHosts[host.id] = true);
    try {
      final token = host.authToken.isNotEmpty
          ? host.authToken
          : await widget.controller.getHostAuthToken(host.id);

      final res = await _connector.checkStatus(
        host.host,
        host.port,
        authToken: token,
        secure: host.secure,
        certificateSha256: host.certificateSha256,
      );

      final newStatus = res.isOnline
          ? HostHealthStatus.online
          : res.isUnauthorized
              ? HostHealthStatus.unauthorized
              : HostHealthStatus.error;

      await widget.controller.updateHostStatus(
        host.id,
        newStatus,
        message: res.message,
        latencyMs: res.latencyMs,
        osInfo: res.osInfo,
        version: res.version,
      );

      setState(() {
        _hostStatusOverride[host.id] = res.message;
      });

      _notify(
        res.isOnline
            ? '${host.name} is ONLINE (${res.latencyMs ?? 0}ms)'
            : 'Check failed: ${res.message}',
      );
    } catch (e) {
      _notify('Host check failed: $e');
    } finally {
      if (mounted) {
        setState(() => _busyHosts[host.id] = false);
      }
    }
  }

  Future<void> _browseHostQueues(PrintHost host) async {
    setState(() => _busyHosts[host.id] = true);
    List<WindowsPrinterInfo> printers = [];
    String? error;

    try {
      final token = host.authToken.isNotEmpty
          ? host.authToken
          : await widget.controller.getHostAuthToken(host.id);

      printers = await _connector.listPrinters(
        host.host,
        host.port,
        authToken: token,
        secure: host.secure,
        certificateSha256: host.certificateSha256,
      );

      await widget.controller.updateHostStatus(
        host.id,
        HostHealthStatus.online,
        discoveredPrinters: printers,
      );
    } catch (e) {
      error = e.toString().replaceFirst('Exception: ', '');
    } finally {
      if (mounted) {
        setState(() => _busyHosts[host.id] = false);
      }
    }

    if (!mounted) return;

    if (error != null) {
      _notify('Could not list printers on ${host.name}: $error');
      return;
    }

    final isDark = Theme.of(context).brightness == Brightness.dark;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheetCtx) => StatefulBuilder(
        builder: (ctx, updateSheet) => SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        gradient: const LinearGradient(
                          colors: [Color(0xFF0078D4), Color(0xFF2B88D8)],
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                        ),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: const Icon(Icons.print_rounded, color: Colors.white, size: 22),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Printer Queues on ${host.name}',
                            style: const TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          Text(
                            '${host.address} • ${host.siteLabel}',
                            style: TextStyle(
                              fontSize: 12,
                              color: Theme.of(context).colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                if (printers.isEmpty)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 28),
                    child: Center(
                      child: Text('No printer queues reported by this Windows host.'),
                    ),
                  )
                else ...[
                  Text(
                    'DISCOVERED PRINTER QUEUES (${printers.length})',
                    style: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 1.1,
                    ),
                  ),
                  const SizedBox(height: 10),
                  ConstrainedBox(
                    constraints: BoxConstraints(
                      maxHeight: MediaQuery.of(context).size.height * 0.45,
                    ),
                    child: ListView.separated(
                      shrinkWrap: true,
                      itemCount: printers.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 8),
                      itemBuilder: (ctx, i) {
                        final p = printers[i];
                        final isAlreadyAdded = widget.controller.printers.any(
                          (saved) =>
                              (saved.shareName.toLowerCase() == p.name.toLowerCase() ||
                                  saved.name.toLowerCase() == p.name.toLowerCase()) &&
                              saved.host == host.host,
                        );

                        return Container(
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                          decoration: BoxDecoration(
                            color: isDark ? const Color(0xFF161E30) : const Color(0xFFF8FAFC),
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(
                              color: isDark ? Colors.white.withValues(alpha: 0.08) : Colors.black.withValues(alpha: 0.06),
                            ),
                          ),
                          child: Row(
                            children: [
                              Container(
                                width: 40,
                                height: 40,
                                decoration: BoxDecoration(
                                  color: (p.isDefault ? const Color(0xFF0078D4) : Colors.grey)
                                      .withValues(alpha: 0.14),
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: Icon(
                                  Icons.print_outlined,
                                  color: p.isDefault ? const Color(0xFF0078D4) : Colors.grey,
                                  size: 20,
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        Flexible(
                                          child: Text(
                                            p.name,
                                            style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
                                          ),
                                        ),
                                        if (p.isDefault) ...[
                                          const SizedBox(width: 6),
                                          Container(
                                            padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                                            decoration: BoxDecoration(
                                              color: const Color(0xFF0078D4).withValues(alpha: 0.15),
                                              borderRadius: BorderRadius.circular(4),
                                            ),
                                            child: const Text(
                                              'Default',
                                              style: TextStyle(
                                                fontSize: 9,
                                                fontWeight: FontWeight.w800,
                                                color: Color(0xFF0078D4),
                                              ),
                                            ),
                                          ),
                                        ],
                                      ],
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      'Driver: ${p.driverName ?? 'Standard'} • Status: ${p.status}',
                                      style: TextStyle(fontSize: 11, color: Theme.of(context).colorScheme.onSurfaceVariant),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 8),
                              isAlreadyAdded
                                  ? Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                      decoration: BoxDecoration(
                                        color: const Color(0xFF10B981).withValues(alpha: 0.12),
                                        borderRadius: BorderRadius.circular(10),
                                      ),
                                      child: const Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Icon(Icons.check_rounded, size: 14, color: Color(0xFF10B981)),
                                          SizedBox(width: 4),
                                          Text('Added', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Color(0xFF10B981))),
                                        ],
                                      ),
                                    )
                                  : FilledButton(
                                      style: FilledButton.styleFrom(
                                        minimumSize: const Size(64, 36),
                                        padding: const EdgeInsets.symmetric(horizontal: 14),
                                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                                      ),
                                      onPressed: () async {
                                        final device = PrinterDevice(
                                          id: DateTime.now().microsecondsSinceEpoch.toString(),
                                          name: p.name,
                                          host: host.host,
                                          port: 445,
                                          type: PrinterType.smb,
                                          shareName: p.shareName ?? p.name,
                                          useConnector: true,
                                          connectorPort: host.port,
                                          hostId: host.id,
                                          authToken: host.authToken,
                                        );
                                        await widget.controller.savePrinter(device);
                                        updateSheet(() {});
                                        _notify('Added "${p.name}" to Saved Printers.');
                                      },
                                      child: const Text('Add', style: TextStyle(fontSize: 12)),
                                    ),
                            ],
                          ),
                        );
                      },
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _editHostDialog({PrintHost? current}) async {
    final form = GlobalKey<FormState>();
    final nameCtrl = TextEditingController(
      text: current?.name ?? 'Office PC',
    );
    final hostCtrl = TextEditingController(
      text: current?.host ?? '192.168.0.209',
    );
    final portCtrl = TextEditingController(
      text: (current?.port ?? 9123).toString(),
    );
    final siteCtrl = TextEditingController(
      text: current?.siteLabel ?? 'Local Office',
    );
    final tokenCtrl = TextEditingController(
      text: current?.authToken ?? '',
    );
    final fingerprintCtrl = TextEditingController(
      text: current?.certificateSha256 ?? '',
    );

    if (current != null && tokenCtrl.text.isEmpty) {
      final savedToken = await widget.controller.getHostAuthToken(current.id);
      if (savedToken != null) tokenCtrl.text = savedToken;
    }
    if (!mounted) return;

    bool obscureToken = true;
    bool secure = current?.secure ?? true;
    bool testing = false;
    String testResult = '';

    final isDark = Theme.of(context).brightness == Brightness.dark;

    final savedResult = await showDialog<({PrintHost host, String token})>(
      context: context,
      barrierDismissible: false,
      builder: (dlgCtx) => StatefulBuilder(
        builder: (ctx, update) => AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
          title: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    colors: [Color(0xFF0078D4), Color(0xFF2B88D8)],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: const Icon(Icons.dns_rounded, color: Colors.white, size: 22),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      current == null ? 'Add Windows Print Host' : 'Edit Print Host',
                      style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 17),
                    ),
                    const Text(
                      'Universal Print Windows Connector',
                      style: TextStyle(fontSize: 11, fontWeight: FontWeight.normal, color: Colors.grey),
                    ),
                  ],
                ),
              ),
            ],
          ),
          content: SizedBox(
            width: 440,
            child: Form(
              key: form,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    TextFormField(
                      controller: nameCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Host display name',
                        hintText: 'e.g. Work Desktop, Warehouse Server',
                        prefixIcon: Icon(Icons.badge_outlined),
                      ),
                      validator: (v) => (v?.trim().isEmpty ?? true) ? 'Required' : null,
                    ),
                    const SizedBox(height: 10),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          flex: 3,
                          child: TextFormField(
                            controller: hostCtrl,
                            decoration: const InputDecoration(
                              labelText: 'IP address or hostname',
                              hintText: 'e.g. 192.168.0.209 or pc.local',
                              prefixIcon: Icon(Icons.lan_outlined),
                            ),
                            validator: (v) {
                              final input = v?.trim() ?? '';
                              if (input.isEmpty ||
                                  input.contains('/') ||
                                  input.contains(' ') ||
                                  input.contains('://')) {
                                return 'Enter IP or hostname only';
                              }
                              return null;
                            },
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          flex: 2,
                          child: TextFormField(
                            controller: portCtrl,
                            keyboardType: TextInputType.number,
                            decoration: const InputDecoration(
                              labelText: 'Port',
                              hintText: '9123',
                              prefixIcon: Icon(Icons.settings_ethernet_rounded),
                            ),
                            validator: (v) {
                              final p = int.tryParse(v ?? '');
                              return p == null || p < 1 || p > 65535 ? '1–65535' : null;
                            },
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    TextFormField(
                      controller: siteCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Network / Site label',
                        hintText: 'e.g. HQ Office, Branch 1, Remote VPN',
                        prefixIcon: Icon(Icons.location_on_outlined),
                      ),
                    ),
                    const SizedBox(height: 10),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                      decoration: BoxDecoration(
                        color: isDark ? const Color(0xFF161E30) : const Color(0xFFF1F5F9),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Material(
                        color: Colors.transparent,
                        child: SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('Pinned HTTPS connector', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                        subtitle: const Text('Required for pairing and protected print credentials.', style: TextStyle(fontSize: 11)),
                        value: secure,
                        onChanged: (value) => update(() => secure = value),
                        ),
                      ),
                    ),
                    if (secure) ...[
                      const SizedBox(height: 10),
                      TextFormField(
                        controller: fingerprintCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Certificate SHA-256 fingerprint',
                          hintText: '64 hex characters from setup_permissions.bat',
                          prefixIcon: Icon(Icons.fingerprint_rounded),
                        ),
                        validator: (value) {
                          if (!secure) return null;
                          final normalized = WindowsConnectorService.normalizeCertificateFingerprint(value ?? '');
                          return normalized.length == 64 ? null : 'Enter 64-character SHA-256 fingerprint';
                        },
                      ),
                    ],
                    const SizedBox(height: 10),
                    TextFormField(
                      controller: tokenCtrl,
                      obscureText: obscureToken,
                      decoration: InputDecoration(
                        labelText: 'Auth Token (X-Print-Auth-Token)',
                        hintText: 'UP-xxxxxxxx (from start_connector.bat)',
                        prefixIcon: const Icon(Icons.vpn_key_outlined),
                        suffixIcon: IconButton(
                          icon: Icon(
                            obscureToken ? Icons.visibility_off : Icons.visibility,
                          ),
                          onPressed: () => update(() => obscureToken = !obscureToken),
                        ),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Tip: The auth token is printed when running start_connector.bat on your Windows PC and saved in connector_config.json.',
                      style: TextStyle(
                        fontSize: 11,
                        color: Theme.of(ctx).colorScheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 12),
                    if (testing)
                      const Center(
                        child: Padding(
                          padding: EdgeInsets.all(8),
                          child: CircularProgressIndicator(),
                        ),
                      )
                    else if (testResult.isNotEmpty)
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: testResult.startsWith('SUCCESS')
                              ? (isDark ? const Color(0xFF0E2A1E) : const Color(0xFFE6F7F0))
                              : (isDark ? const Color(0xFF321315) : const Color(0xFFFEE2E2)),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: (testResult.startsWith('SUCCESS')
                                ? const Color(0xFF10B981)
                                : const Color(0xFFEF4444)).withValues(alpha: 0.3),
                          ),
                        ),
                        child: Text(
                          testResult,
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: testResult.startsWith('SUCCESS')
                                ? (isDark ? const Color(0xFF34D399) : const Color(0xFF065F46))
                                : (isDark ? const Color(0xFFF87171) : const Color(0xFF991B1B)),
                          ),
                        ),
                      ),
                    const SizedBox(height: 10),
                    OutlinedButton.icon(
                      onPressed: testing
                          ? null
                          : () async {
                              if (!form.currentState!.validate()) return;
                              update(() {
                                testing = true;
                                testResult = '';
                              });
                              final targetHost = hostCtrl.text.trim();
                              final targetPort = int.tryParse(portCtrl.text.trim()) ?? 9123;
                              final targetToken = tokenCtrl.text.trim();

                              final res = await _connector.checkStatus(
                                targetHost,
                                targetPort,
                                authToken: targetToken.isNotEmpty ? targetToken : null,
                                secure: secure,
                                certificateSha256: fingerprintCtrl.text.trim(),
                              );

                              update(() {
                                testing = false;
                                testResult = res.isOnline
                                    ? 'SUCCESS: Connected to ${res.hostname ?? targetHost} (${res.latencyMs ?? 0}ms). OS: ${res.osInfo ?? 'Windows'}.'
                                    : 'FAILED: ${res.message}';
                              });
                            },
                      icon: const Icon(Icons.network_check_rounded, size: 18),
                      label: const Text('Test Connection Now'),
                    ),
                  ],
                ),
              ),
            ),
          ),
          actions: [
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: () => Navigator.pop(dlgCtx),
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                    ),
                    child: const Text('Cancel', style: TextStyle(fontWeight: FontWeight.w700)),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  flex: 2,
                  child: FilledButton(
                    onPressed: () async {
                      if (!form.currentState!.validate()) return;
                      final hostId = current?.id ?? DateTime.now().microsecondsSinceEpoch.toString();
                      final newHost = PrintHost(
                        id: hostId,
                        name: nameCtrl.text.trim(),
                        host: hostCtrl.text.trim(),
                        port: int.tryParse(portCtrl.text.trim()) ?? 9123,
                        siteLabel: siteCtrl.text.trim().isNotEmpty ? siteCtrl.text.trim() : 'Local Network',
                        authToken: tokenCtrl.text.trim(),
                        secure: secure,
                        certificateSha256: fingerprintCtrl.text.trim(),
                        status: current?.status ?? HostHealthStatus.unknown,
                        discoveredPrinters: current?.discoveredPrinters ?? const [],
                      );

                      Navigator.pop(dlgCtx, (host: newHost, token: tokenCtrl.text.trim()));
                    },
                    style: FilledButton.styleFrom(
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                    ),
                    child: const Text('Save Host', style: TextStyle(fontWeight: FontWeight.w800)),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );

    WidgetsBinding.instance.addPostFrameCallback((_) {
      nameCtrl.dispose();
      hostCtrl.dispose();
      portCtrl.dispose();
      siteCtrl.dispose();
      tokenCtrl.dispose();
      fingerprintCtrl.dispose();
    });

    if (savedResult != null && mounted) {
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        if (!mounted) return;
        await widget.controller.saveHost(savedResult.host, authToken: savedResult.token);
        _notify('Saved host "${savedResult.host.name}".');
      });
    }
  }

  Future<void> _deleteHost(PrintHost host) async {
    final linkedPrinters = widget.controller.getPrintersForHost(host.id);
    final colors = Theme.of(context).colorScheme;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        title: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: colors.error.withValues(alpha: 0.12),
                shape: BoxShape.circle,
              ),
              child: Icon(Icons.delete_outline_rounded, color: colors.error, size: 22),
            ),
            const SizedBox(width: 12),
            const Text('Remove Print Host?', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 18)),
          ],
        ),
        content: Text(
          linkedPrinters.isNotEmpty
              ? 'Removing "${host.name}" will unlink ${linkedPrinters.length} saved printer(s). Proceed?'
              : 'Remove "${host.name}" (${host.address}) from print hosts?',
          style: TextStyle(color: colors.onSurfaceVariant),
        ),
        actions: [
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: () => Navigator.pop(ctx, false),
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  ),
                  child: const Text('Cancel', style: TextStyle(fontWeight: FontWeight.w700)),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: FilledButton(
                  onPressed: () => Navigator.pop(ctx, true),
                  style: FilledButton.styleFrom(
                    backgroundColor: colors.error,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  ),
                  child: const Text('Remove', style: TextStyle(fontWeight: FontWeight.w800)),
                ),
              ),
            ],
          ),
        ],
      ),
    );

    if (confirmed == true && mounted) {
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        if (!mounted) return;
        await widget.controller.removeHost(host.id);
        _notify('Removed host "${host.name}".');
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final hosts = widget.controller.hosts;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Windows Print Hosts'),
        actions: [
          IconButton(
            tooltip: 'Pair via QR / Link',
            icon: const Icon(Icons.qr_code_scanner_rounded),
            onPressed: _pairViaLinkDialog,
          ),
          IconButton(
            tooltip: 'Discover Connectors on Port 9123',
            icon: _discovering
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                  )
                : const Icon(Icons.radar_rounded),
            onPressed: _discovering ? null : _discoverHosts,
          ),
          IconButton(
            tooltip: 'Add Print Host',
            icon: const Icon(Icons.add_rounded),
            onPressed: () => _editHostDialog(),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
        children: [
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: const Color(0xFF1E5BB8).withAlpha(20),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: const Color(0xFF1E5BB8).withAlpha(50)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(Icons.info_outline_rounded, size: 20, color: Color(0xFF1E5BB8)),
                    const SizedBox(width: 8),
                    Text(
                      'Multi-Host & Multi-Queue Printing',
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.bold,
                        color: const Color(0xFF1E5BB8),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                const Text(
                  'Manage multiple Windows PCs, print servers, and local or VPN sites. '
                  'Multiple computers can use the same connector port (9123) or custom ports because their network addresses differ. '
                  'A single host can manage multiple printer queues (e.g. HP LaserJet Pro M12a, thermal, color).',
                  style: TextStyle(fontSize: 12, height: 1.4),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'CONFIGURED HOSTS (${hosts.length})',
                style: const TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.bold,
                  letterSpacing: 1.2,
                ),
              ),
              TextButton.icon(
                onPressed: _discovering ? null : _discoverHosts,
                icon: const Icon(Icons.refresh_rounded, size: 16),
                label: const Text('Scan Subnet', style: TextStyle(fontSize: 12)),
              ),
            ],
          ),
          const SizedBox(height: 8),
          if (hosts.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 40),
              child: Center(
                child: Column(
                  children: [
                    Icon(Icons.dns_outlined, size: 48, color: colors.outline),
                    const SizedBox(height: 12),
                    const Text(
                      'No Windows print hosts added yet',
                      style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Tap "Add Host" (+) or "Scan Subnet" to connect to a Windows PC running start_connector.bat.',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 13, color: colors.onSurfaceVariant),
                    ),
                    const SizedBox(height: 20),
                    FilledButton.icon(
                      onPressed: () => _editHostDialog(),
                      icon: const Icon(Icons.add_rounded),
                      label: const Text('Add First Host'),
                    ),
                  ],
                ),
              ),
            )
          else
            for (final host in hosts) _buildHostCard(host, colors, theme),
        ],
      ),
    );
  }

  Widget _buildHostCard(PrintHost host, ColorScheme colors, ThemeData theme) {
    final isBusy = _busyHosts[host.id] == true;
    final linkedPrinters = widget.controller.getPrintersForHost(host.id);

    final (statusColor, statusIcon, statusLabel) = switch (host.status) {
      HostHealthStatus.online => (
          const Color(0xFF137333),
          Icons.check_circle_rounded,
          'Online (${host.latencyMs ?? 0}ms)'
        ),
      HostHealthStatus.unauthorized => (
          const Color(0xFFB06000),
          Icons.vpn_key_rounded,
          'Auth Required'
        ),
      HostHealthStatus.error => (
          colors.error,
          Icons.error_outline_rounded,
          'Connection Error'
        ),
      _ => (
          colors.outline,
          Icons.help_outline_rounded,
          'Unchecked'
        ),
    };

    final isDark = theme.brightness == Brightness.dark;
    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF131926) : Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: host.status == HostHealthStatus.online
              ? const Color(0xFF10B981).withValues(alpha: 0.3)
              : (isDark ? Colors.white.withValues(alpha: 0.08) : Colors.black.withValues(alpha: 0.06)),
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.2 : 0.03),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [
                      statusColor.withValues(alpha: 0.2),
                      statusColor.withValues(alpha: 0.08),
                    ],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: statusColor.withValues(alpha: 0.25)),
                ),
                child: Icon(Icons.dns_rounded, color: statusColor, size: 22),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            host.name,
                            style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                          decoration: BoxDecoration(
                            color: const Color(0xFF0078D4).withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            host.siteLabel,
                            style: const TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w800,
                              color: Color(0xFF0078D4),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 3),
                    Text(
                      '${host.secure ? 'https' : 'http'}://${host.address}',
                      style: TextStyle(
                        fontFamily: 'JetBrainsMono',
                        fontSize: 12,
                        color: colors.onSurfaceVariant,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
              PopupMenuButton<String>(
                icon: Icon(Icons.more_vert_rounded, color: colors.onSurfaceVariant),
                onSelected: (val) {
                  if (val == 'edit') {
                    _editHostDialog(current: host);
                  } else if (val == 'pair') {
                    _pairHost(host);
                  } else if (val == 'delete') {
                    _deleteHost(host);
                  }
                },
                itemBuilder: (ctx) => [
                  const PopupMenuItem(
                    value: 'edit',
                    child: Row(
                      children: [
                        Icon(Icons.edit_outlined, size: 18),
                        SizedBox(width: 10),
                        Text('Edit Host'),
                      ],
                    ),
                  ),
                  const PopupMenuItem(
                    value: 'pair',
                    child: Row(
                      children: [
                        Icon(Icons.key_rounded, size: 18),
                        SizedBox(width: 10),
                        Text('Pair with Code'),
                      ],
                    ),
                  ),
                  PopupMenuItem(
                    value: 'delete',
                    child: Row(
                      children: [
                        Icon(Icons.delete_outline_rounded, size: 18, color: colors.error),
                        const SizedBox(width: 10),
                        Text('Remove Host', style: TextStyle(color: colors.error)),
                      ],
                    ),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(color: statusColor, shape: BoxShape.circle),
              ),
              const SizedBox(width: 6),
              Text(
                statusLabel,
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: statusColor),
              ),
              if (host.osInfo != null) ...[
                const SizedBox(width: 8),
                Text(
                  '• ${host.osInfo}',
                  style: TextStyle(fontSize: 12, color: colors.onSurfaceVariant),
                ),
              ],
            ],
          ),
          if (_hostStatusOverride[host.id] != null &&
              _hostStatusOverride[host.id]!.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              _hostStatusOverride[host.id]!,
              style: TextStyle(fontSize: 11, color: colors.onSurfaceVariant),
            ),
          ],
          const SizedBox(height: 12),
          // Linked printers section
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: isDark ? const Color(0xFF182030) : const Color(0xFFF8FAFC),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'LINKED PRINTER QUEUES (${linkedPrinters.length})',
                      style: const TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w900,
                        letterSpacing: 1.0,
                      ),
                    ),
                    Text(
                      '${host.discoveredPrinters.length} detected',
                      style: TextStyle(fontSize: 10, color: colors.outline),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                if (linkedPrinters.isEmpty)
                  Text(
                    'No printers linked yet. Tap "Browse Queues" to add.',
                    style: TextStyle(fontSize: 11, color: colors.onSurfaceVariant),
                  )
                else
                  Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    children: [
                      for (final p in linkedPrinters)
                        Chip(
                          avatar: const Icon(Icons.print, size: 14),
                          label: Text(p.name, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600)),
                          visualDensity: VisualDensity.compact,
                          padding: EdgeInsets.zero,
                          materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                        ),
                    ],
                  ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: isBusy ? null : () => _testHostHealth(host),
                  icon: isBusy
                      ? const SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.network_check_rounded, size: 16),
                  label: const Text('Test Health', style: TextStyle(fontSize: 12)),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size.fromHeight(42),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: FilledButton.tonalIcon(
                  onPressed: isBusy ? null : () => _browseHostQueues(host),
                  icon: const Icon(Icons.list_alt_rounded, size: 16),
                  label: const Text('Browse Queues', style: TextStyle(fontSize: 12)),
                  style: FilledButton.styleFrom(
                    minimumSize: const Size.fromHeight(42),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
