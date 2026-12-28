import 'package:flutter/material.dart';

import '../../theme/app_theme.dart';
import '../../widgets/app_glass_popup.dart';
import '../../widgets/app_transitions.dart';
import '../../widgets/shadcn_controls.dart';
import '../bridge/host_bridge.dart';
import '../models/host_models.dart';
import '../theme/nitro_neumorphic.dart';
import 'nitro_3d_icons.dart';

/// Opens the Connect Printer modal allowing PC users to pair directly with
/// another NitroQ Server PC (1-click scan + 8-digit PIN or Pairing Link),
/// or attach Wi-Fi / LAN, Windows SMB shared, or USB printers.
Future<String?> showHostConnectPrinterDialog(
  BuildContext context, {
  required HostBridge bridge,
}) {
  return AppModal.showSmoothDialog<String>(
    context: context,
    barrierDismissible: false,
    builder: (ctx) => _ConnectPrinterDialogBody(bridge: bridge),
  );
}

class _ConnectPrinterDialogBody extends StatefulWidget {
  const _ConnectPrinterDialogBody({required this.bridge});

  final HostBridge bridge;

  @override
  State<_ConnectPrinterDialogBody> createState() =>
      _ConnectPrinterDialogBodyState();
}

class _ConnectPrinterDialogBodyState extends State<_ConnectPrinterDialogBody> {
  // 0 = NitroQ Server PC (Recommended), 1 = Wi-Fi / Network IP,
  // 2 = Windows SMB Share, 3 = USB Printer
  int _selectedTab = 0;

  // NitroQ Server PC pairing state
  bool _peerLinkMode = false; // false = IP + PIN, true = Paste Pairing Link
  final _peerHostCtrl = TextEditingController();
  final _peerPortCtrl = TextEditingController(text: '9123');
  final _peerPinCtrl = TextEditingController();
  final _peerLinkCtrl = TextEditingController();
  final _peerPinFocus = FocusNode();
  String? _selectedPeerCert;

  // Direct Wi-Fi / Network (IPP / RAW) & SMB state
  String _protocol = 'ipp';
  final _hostCtrl = TextEditingController();
  final _portCtrl = TextEditingController(text: '631');
  final _nameCtrl = TextEditingController();
  final _uncCtrl = TextEditingController();

  List<String> _drivers = [
    'Microsoft IPP Class Driver',
    'Generic / Text Only',
  ];
  String _selectedDriver = 'Microsoft IPP Class Driver';

  bool _scanning = false;
  bool _scanComplete = false;
  List<HostDiscoveredPeerPc> _discoveredPeers = const [];
  List<HostDiscoveredPrinter> _discovered = const [];

  bool _testing = false;
  bool? _testPassed;
  String? _testMessage;

  bool _connecting = false;
  String? _errorMsg;

  @override
  void initState() {
    super.initState();
    widget.bridge.getPrinterDrivers().then((list) {
      if (!mounted || list.isEmpty) return;
      setState(() {
        _drivers = list;
        if (!_drivers.contains(_selectedDriver)) {
          _selectedDriver = _drivers.first;
        }
      });
    }).catchError((_) {});

    _runAllScans();
  }

  @override
  void dispose() {
    _peerHostCtrl.dispose();
    _peerPortCtrl.dispose();
    _peerPinCtrl.dispose();
    _peerLinkCtrl.dispose();
    _peerPinFocus.dispose();
    _hostCtrl.dispose();
    _portCtrl.dispose();
    _nameCtrl.dispose();
    _uncCtrl.dispose();
    super.dispose();
  }

  Future<void> _runAllScans() async {
    if (!mounted) return;
    setState(() {
      _scanning = true;
      _scanComplete = false;
      _errorMsg = null;
    });

    List<HostDiscoveredPeerPc> peers = const [];
    List<HostDiscoveredPrinter> printers = const [];
    String? scanErr;

    await Future.wait([
      widget.bridge.discoverPeerHosts().then((res) {
        peers = res;
      }).catchError((_) {}),
      widget.bridge.scanNetworkPrinters().then((res) {
        printers = res;
      }).catchError((Object e) {
        scanErr = e.toString().replaceFirst('HostBridgeException: ', '');
      }),
    ]);

    if (!mounted) return;
    setState(() {
      _discoveredPeers = peers;
      _discovered = printers;
      _scanning = false;
      _scanComplete = true;
      if (peers.isEmpty && printers.isEmpty && scanErr != null) {
        _errorMsg = scanErr;
      }
      // Pre-fill the first newly found NitroQ Server PC automatically if none typed yet
      if (_peerHostCtrl.text.trim().isEmpty && peers.isNotEmpty) {
        final preferred = peers.where((p) => !p.alreadyConnected).firstOrNull ??
            peers.first;
        _peerHostCtrl.text = preferred.primaryIp;
        _peerPortCtrl.text = '${preferred.port > 0 ? preferred.port : 9123}';
        _selectedPeerCert = preferred.certificateSha256;
      }
    });
  }

  Future<void> _runTest() async {
    setState(() {
      _testing = true;
      _testPassed = null;
      _testMessage = null;
      _errorMsg = null;
    });
    try {
      final target =
          _selectedTab == 2 ? _uncCtrl.text.trim() : _hostCtrl.text.trim();
      final port = int.tryParse(_portCtrl.text.trim()) ??
          (_protocol == 'raw' ? 9100 : 631);
      final res = await widget.bridge.testPrinterConnection(
        hostOrUnc: target,
        port: port,
        protocol: _selectedTab == 2 ? 'smb' : _protocol,
      );
      if (!mounted) return;
      setState(() {
        _testing = false;
        _testPassed = res.success;
        _testMessage = res.message;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _testing = false;
        _testPassed = false;
        _testMessage = e.toString().replaceFirst('HostBridgeException: ', '');
      });
    }
  }

  Future<void> _submitConnect() async {
    setState(() => _errorMsg = null);

    if (_selectedTab == 3) {
      await widget.bridge.openWindowsPrinters();
      if (mounted) {
        Navigator.of(context).pop('Opened Windows Printers & Scanners setup.');
      }
      return;
    }

    if (_selectedTab == 0) {
      setState(() => _connecting = true);
      try {
        final msg = _peerLinkMode
            ? await widget.bridge.connectPeerHost(
                hostOrLink: _peerLinkCtrl.text.trim(),
              )
            : await widget.bridge.connectPeerHost(
                hostOrLink: _peerHostCtrl.text.trim(),
                pairingPin: _peerPinCtrl.text.trim(),
                port: int.tryParse(_peerPortCtrl.text.trim()) ?? 9123,
                certificateSha256: _selectedPeerCert,
              );
        if (mounted) Navigator.of(context).pop(msg);
      } catch (e) {
        if (!mounted) return;
        setState(() {
          _connecting = false;
          _errorMsg = e.toString().replaceFirst('HostBridgeException: ', '');
        });
      }
      return;
    }

    if (_selectedTab == 2) {
      final unc = _uncCtrl.text.trim();
      if (!unc.startsWith(r'\\') || !unc.substring(2).contains(r'\')) {
        setState(
          () => _errorMsg =
              r'Enter a valid shared printer path like \\Office-PC\HPLaserJet',
        );
        return;
      }
      setState(() => _connecting = true);
      try {
        final msg = await widget.bridge.connectSharedPrinter(uncPath: unc);
        if (mounted) Navigator.of(context).pop(msg);
      } catch (e) {
        if (!mounted) return;
        setState(() {
          _connecting = false;
          _errorMsg = e.toString().replaceFirst('HostBridgeException: ', '');
        });
      }
      return;
    }

    final host = _hostCtrl.text.trim();
    if (host.isEmpty) {
      setState(() => _errorMsg = 'Enter the printer IP address or hostname.');
      return;
    }
    final port = int.tryParse(_portCtrl.text.trim()) ??
        (_protocol == 'raw' ? 9100 : 631);
    final name = _nameCtrl.text.trim().isEmpty
        ? (_protocol == 'ipp'
            ? 'Wi-Fi Printer ($host)'
            : 'Network Printer ($host)')
        : _nameCtrl.text.trim();

    setState(() => _connecting = true);
    try {
      final msg = await widget.bridge.connectNetworkPrinter(
        host: host,
        port: port,
        protocol: _protocol,
        printerName: name,
        driverName: _selectedDriver,
      );
      if (mounted) Navigator.of(context).pop(msg);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _connecting = false;
        _errorMsg = e.toString().replaceFirst('HostBridgeException: ', '');
      });
    }
  }

  void _applyPeerHost(HostDiscoveredPeerPc peer) {
    setState(() {
      _selectedTab = 0;
      _peerLinkMode = false;
      _peerHostCtrl.text = peer.primaryIp;
      _peerPortCtrl.text = '${peer.port > 0 ? peer.port : 9123}';
      _selectedPeerCert = peer.certificateSha256;
      _errorMsg = null;
      _testPassed = null;
      _testMessage = null;
    });
    _peerPinFocus.requestFocus();
  }

  void _applyCandidate(HostDiscoveredPrinter p) {
    setState(() {
      _errorMsg = null;
      _testPassed = null;
      _testMessage = null;
      if (p.kind == 'smb') {
        _selectedTab = 2;
        _uncCtrl.text = p.uncPath;
      } else if (p.kind == 'usb') {
        _selectedTab = 3;
      } else {
        _selectedTab = 1;
        _protocol = p.kind == 'raw' ? 'raw' : 'ipp';
        _hostCtrl.text = p.host;
        _portCtrl.text =
            '${p.port > 0 ? p.port : (_protocol == 'raw' ? 9100 : 631)}';
        _nameCtrl.text = p.name;
        if (_drivers.contains(p.suggestedDriver)) {
          _selectedDriver = p.suggestedDriver;
        }
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final colors = Theme.of(context).colorScheme;

    return AppGlassDialog(
      title: 'Connect Printer',
      subtitle: 'Pair a Server PC, Wi-Fi printer, or USB printer.',
      icon: Icons.add_to_queue_rounded,
      accentColor: NitroNeuColors.primaryPurple,
      maxWidth: 650,
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Nearby NitroQ PCs & Network Printers Discovery Card
            NitroNeuWell(
              borderRadius: 20,
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const NitroAnimatedIcon(
                        kind: NitroIconKind.wifi,
                        size: 24,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          'Nearby PCs & Printers',
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w800,
                            color: colors.onSurface,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      FilledButton.tonalIcon(
                        onPressed: _scanning || _connecting ? null : _runAllScans,
                        icon: _scanning
                            ? const SizedBox(
                                width: 14,
                                height: 14,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : const Icon(Icons.radar_rounded, size: 16),
                        label: Text(_scanning ? 'Scanning...' : 'Scan Network'),
                      ),
                    ],
                  ),
                  if (_scanComplete &&
                      _discoveredPeers.isEmpty &&
                      _discovered.isEmpty) ...[
                    const SizedBox(height: 8),
                    Text(
                      'Nothing found nearby. Connect manually below.',
                      style: TextStyle(
                        fontSize: 12,
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ] else if (_discoveredPeers.isNotEmpty ||
                      _discovered.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxHeight: 185),
                      child: ListView(
                        shrinkWrap: true,
                        children: [
                          for (final peer in _discoveredPeers)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 6),
                              child: InkWell(
                                borderRadius: BorderRadius.circular(16),
                                onTap: () => _applyPeerHost(peer),
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 9,
                                  ),
                                  decoration: BoxDecoration(
                                    color: isDark
                                        ? Colors.white.withValues(alpha: 0.06)
                                        : Colors.white.withValues(alpha: 0.78),
                                    borderRadius: BorderRadius.circular(16),
                                    border: Border.all(
                                      color: NitroNeuColors.primaryPurple
                                          .withValues(alpha: 0.25),
                                    ),
                                  ),
                                  child: Row(
                                    children: [
                                      NitroAnimatedIcon(
                                        kind: NitroIconKind.pairedDevices,
                                        size: 26,
                                        isDark: isDark,
                                      ),
                                      const SizedBox(width: 10),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Row(
                                              children: [
                                                Flexible(
                                                  child: Text(
                                                    peer.machineName,
                                                    maxLines: 1,
                                                    overflow:
                                                        TextOverflow.ellipsis,
                                                    style: const TextStyle(
                                                      fontSize: 13,
                                                      fontWeight:
                                                          FontWeight.w800,
                                                    ),
                                                  ),
                                                ),
                                                const SizedBox(width: 6),
                                                Container(
                                                  padding: const EdgeInsets
                                                      .symmetric(
                                                    horizontal: 8,
                                                    vertical: 2,
                                                  ),
                                                  decoration: BoxDecoration(
                                                    color: (peer.alreadyConnected
                                                            ? AppColors.success
                                                            : NitroNeuColors
                                                                .primaryPurple)
                                                        .withValues(
                                                            alpha: 0.14),
                                                    borderRadius:
                                                        BorderRadius.circular(
                                                            999),
                                                  ),
                                                  child: Text(
                                                    peer.alreadyConnected
                                                        ? 'Connected'
                                                        : 'NitroQ Server PC',
                                                    style: TextStyle(
                                                      fontSize: 10.5,
                                                      fontWeight:
                                                          FontWeight.w700,
                                                      color: peer
                                                              .alreadyConnected
                                                          ? AppColors.success
                                                          : NitroNeuColors
                                                              .primaryPurple,
                                                    ),
                                                  ),
                                                ),
                                              ],
                                            ),
                                            Text(
                                              '${peer.primaryIp} • Ready to pair',
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(
                                                fontSize: 11,
                                                color: colors.onSurfaceVariant,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      OutlinedButton(
                                        style: OutlinedButton.styleFrom(
                                          minimumSize: const Size(0, 32),
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 12,
                                          ),
                                        ),
                                        onPressed: () => _applyPeerHost(peer),
                                        child: Text(
                                          peer.alreadyConnected
                                              ? 'Re-pair'
                                              : 'Select',
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          for (final item in _discovered)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 6),
                              child: InkWell(
                                borderRadius: BorderRadius.circular(16),
                                onTap: () => _applyCandidate(item),
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 8,
                                  ),
                                  decoration: BoxDecoration(
                                    color: isDark
                                        ? Colors.white.withValues(alpha: 0.05)
                                        : Colors.white.withValues(alpha: 0.72),
                                    borderRadius: BorderRadius.circular(16),
                                    border: Border.all(
                                      color: colors.outlineVariant
                                          .withValues(alpha: 0.45),
                                    ),
                                  ),
                                  child: Row(
                                    children: [
                                      NitroAnimatedIcon(
                                        kind: item.kind == 'smb'
                                            ? NitroIconKind.sharedFolders
                                            : NitroIconKind.printers,
                                        size: 24,
                                        isDark: isDark,
                                      ),
                                      const SizedBox(width: 10),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              item.name,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: const TextStyle(
                                                fontSize: 13,
                                                fontWeight: FontWeight.w700,
                                              ),
                                            ),
                                            Text(
                                              item.detail,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(
                                                fontSize: 11,
                                                color: colors.onSurfaceVariant,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      OutlinedButton(
                                        style: OutlinedButton.styleFrom(
                                          minimumSize: const Size(0, 32),
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 12,
                                          ),
                                        ),
                                        onPressed: () => _applyCandidate(item),
                                        child: Text(
                                          item.kind == 'usb'
                                              ? 'Inspect'
                                              : 'Select',
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),

            const SizedBox(height: 16),

            // Connection Mode Tabs
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                ChoiceChip(
                  label: const Text('NitroQ Server PC'),
                  avatar: Icon(
                    Icons.hub_rounded,
                    size: 16,
                    color: _selectedTab == 0
                        ? NitroNeuColors.primaryPurple
                        : colors.onSurfaceVariant,
                  ),
                  selected: _selectedTab == 0,
                  onSelected: _connecting
                      ? null
                      : (_) => setState(() {
                            _selectedTab = 0;
                            _errorMsg = null;
                            _testPassed = null;
                            _testMessage = null;
                          }),
                ),
                ChoiceChip(
                  label: const Text('Wi-Fi Printer'),
                  avatar: Icon(
                    Icons.wifi_rounded,
                    size: 16,
                    color: _selectedTab == 1
                        ? NitroNeuColors.primaryPurple
                        : colors.onSurfaceVariant,
                  ),
                  selected: _selectedTab == 1,
                  onSelected: _connecting
                      ? null
                      : (_) => setState(() {
                            _selectedTab = 1;
                            _errorMsg = null;
                            _testPassed = null;
                            _testMessage = null;
                          }),
                ),
                ChoiceChip(
                  label: const Text('Windows Share'),
                  avatar: Icon(
                    Icons.desktop_windows_rounded,
                    size: 16,
                    color: _selectedTab == 2
                        ? NitroNeuColors.primaryPurple
                        : colors.onSurfaceVariant,
                  ),
                  selected: _selectedTab == 2,
                  onSelected: _connecting
                      ? null
                      : (_) => setState(() {
                            _selectedTab = 2;
                            _errorMsg = null;
                            _testPassed = null;
                            _testMessage = null;
                          }),
                ),
                ChoiceChip(
                  label: const Text('USB'),
                  avatar: Icon(
                    Icons.usb_rounded,
                    size: 16,
                    color: _selectedTab == 3
                        ? NitroNeuColors.primaryPurple
                        : colors.onSurfaceVariant,
                  ),
                  selected: _selectedTab == 3,
                  onSelected: _connecting
                      ? null
                      : (_) => setState(() {
                            _selectedTab = 3;
                            _errorMsg = null;
                          }),
                ),
              ],
            ),

            const SizedBox(height: 14),

            if (_selectedTab == 0) ...[
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  ChoiceChip(
                    label: const Text('IP + PIN'),
                    selected: !_peerLinkMode,
                    onSelected: _connecting
                        ? null
                        : (_) => setState(() {
                              _peerLinkMode = false;
                              _errorMsg = null;
                            }),
                  ),
                  ChoiceChip(
                    label: const Text('Pairing Link'),
                    selected: _peerLinkMode,
                    onSelected: _connecting
                        ? null
                        : (_) => setState(() {
                              _peerLinkMode = true;
                              _errorMsg = null;
                            }),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              if (_peerLinkMode) ...[
                TextField(
                  controller: _peerLinkCtrl,
                  enabled: !_connecting,
                  style: const TextStyle(fontSize: 13),
                  decoration: const InputDecoration(
                    isDense: true,
                    labelText: 'Pairing Link',
                    hintText: 'Paste link from Server PC (universalprint://...)',
                    prefixIcon: Icon(Icons.link_rounded, size: 18),
                  ),
                ),
              ] else ...[
                Row(
                  children: [
                    Expanded(
                      flex: 3,
                      child: TextField(
                        controller: _peerHostCtrl,
                        enabled: !_connecting,
                        style: const TextStyle(fontSize: 13),
                        decoration: const InputDecoration(
                          isDense: true,
                          labelText: 'Server PC IP',
                          hintText: 'e.g. 192.168.15.12',
                          prefixIcon: Icon(Icons.computer_rounded, size: 17),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextField(
                        controller: _peerPortCtrl,
                        enabled: !_connecting,
                        keyboardType: TextInputType.number,
                        style: const TextStyle(fontSize: 13),
                        decoration: const InputDecoration(
                          isDense: true,
                          labelText: 'Port',
                          hintText: '9123',
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _peerPinCtrl,
                  focusNode: _peerPinFocus,
                  enabled: !_connecting,
                  keyboardType: TextInputType.number,
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 1.5,
                  ),
                  decoration: const InputDecoration(
                    isDense: true,
                    labelText: '8-Digit Pairing PIN',
                    hintText: 'PIN shown on Server PC',
                    prefixIcon: Icon(Icons.pin_rounded, size: 18),
                  ),
                ),
              ],
            ] else if (_selectedTab == 1) ...[
              Row(
                children: [
                  Expanded(
                    flex: 3,
                    child: TextField(
                      controller: _hostCtrl,
                      enabled: !_connecting,
                      style: const TextStyle(fontSize: 13),
                      decoration: const InputDecoration(
                        isDense: true,
                        labelText: 'Printer IP or Hostname',
                        hintText: 'e.g. 192.168.1.120',
                        prefixIcon: Icon(Icons.lan_rounded, size: 17),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TextField(
                      controller: _portCtrl,
                      enabled: !_connecting,
                      keyboardType: TextInputType.number,
                      style: const TextStyle(fontSize: 13),
                      decoration: const InputDecoration(
                        isDense: true,
                        labelText: 'Port',
                        hintText: '631',
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  ChoiceChip(
                    label: const Text('Wi-Fi / IPP (Recommended)'),
                    selected: _protocol == 'ipp',
                    onSelected: _connecting
                        ? null
                        : (_) => setState(() {
                              _protocol = 'ipp';
                              _portCtrl.text = '631';
                              if (_drivers.contains(
                                  'Microsoft IPP Class Driver')) {
                                _selectedDriver = 'Microsoft IPP Class Driver';
                              }
                            }),
                  ),
                  ChoiceChip(
                    label: const Text('Standard TCP / 9100'),
                    selected: _protocol == 'raw',
                    onSelected: _connecting
                        ? null
                        : (_) => setState(() {
                              _protocol = 'raw';
                              _portCtrl.text = '9100';
                            }),
                  ),
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(0, 34),
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                    ),
                    onPressed: _testing || _connecting ? null : _runTest,
                    icon: _testing
                        ? const SizedBox(
                            width: 13,
                            height: 13,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.network_check_rounded, size: 15),
                    label: const Text('Test'),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _nameCtrl,
                enabled: !_connecting,
                style: const TextStyle(fontSize: 13),
                decoration: const InputDecoration(
                  isDense: true,
                  labelText: 'Printer Name (shown in NitroQ)',
                  hintText: 'e.g. Office Wi-Fi Printer',
                  prefixIcon: Icon(Icons.print_rounded, size: 17),
                ),
              ),
              const SizedBox(height: 10),
              ShadSelect<String>(
                label: 'Windows Printer Driver',
                value: _drivers.contains(_selectedDriver)
                    ? _selectedDriver
                    : _drivers.first,
                isExpanded: true,
                enabled: !_connecting,
                prefixIcon: Icons.settings_suggest_rounded,
                items: _drivers
                    .map(
                      (d) => ShadSelectItem<String>(
                        value: d,
                        label: d,
                      ),
                    )
                    .toList(),
                onChanged: _connecting
                    ? null
                    : (v) => setState(() => _selectedDriver = v),
              ),
            ] else if (_selectedTab == 2) ...[
              Text(
                'Use only if the other PC does not have NitroQ.',
                style: TextStyle(
                  fontSize: 12,
                  color: colors.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _uncCtrl,
                      enabled: !_connecting,
                      style: const TextStyle(fontSize: 13),
                      decoration: const InputDecoration(
                        isDense: true,
                        labelText: 'Shared Printer Path',
                        hintText: r'\\192.168.15.12\HPLaserJetM12a',
                        prefixIcon: Icon(Icons.folder_shared_rounded, size: 17),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(0, 42),
                    ),
                    onPressed: _testing || _connecting ? null : _runTest,
                    icon: _testing
                        ? const SizedBox(
                            width: 14,
                            height: 14,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.network_check_rounded, size: 16),
                    label: const Text('Test'),
                  ),
                ],
              ),
            ] else ...[
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: AppColors.windowsBlue.withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(
                    color: isDark
                        ? Colors.white.withValues(alpha: 0.08)
                        : const Color(0xFFD6DCF2),
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Add a USB Printer',
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      '1. Plug in and turn on the printer.\n'
                      '2. Close this dialog and click Refresh.\n'
                      '3. Still missing? Open Windows Settings below.',
                      style: TextStyle(
                        fontSize: 12.5,
                        height: 1.45,
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            ],

            if (_testMessage != null) ...[
              const SizedBox(height: 10),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: (_testPassed == true
                          ? AppColors.success
                          : AppColors.warning)
                      .withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Text(
                  _testMessage!,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: _testPassed == true
                        ? AppColors.successDeep
                        : colors.onSurface,
                  ),
                ),
              ),
            ],

            if (_errorMsg != null) ...[
              const SizedBox(height: 10),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: AppColors.danger.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: AppColors.danger.withValues(alpha: 0.3),
                  ),
                ),
                child: Text(
                  _errorMsg!,
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: AppColors.danger,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
      actions: Row(
        mainAxisAlignment: MainAxisAlignment.end,
        children: [
          TextButton(
            onPressed: _connecting ? null : () => Navigator.of(context).pop(),
            child: const Text('Cancel'),
          ),
          const SizedBox(width: 10),
          NitroPrimaryGradientButton(
            onPressed: _connecting ? null : _submitConnect,
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 11),
            icon: _connecting
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Colors.white,
                    ),
                  )
                : Icon(
                    _selectedTab == 3
                        ? Icons.open_in_new_rounded
                        : (_selectedTab == 0
                            ? Icons.hub_rounded
                            : Icons.add_link_rounded),
                    size: 17,
                    color: Colors.white,
                  ),
            label: _selectedTab == 3
                ? 'Open Windows Settings'
                : _connecting
                    ? 'Connecting...'
                    : (_selectedTab == 0
                        ? 'Connect Server PC'
                        : 'Connect Printer'),
          ),
        ],
      ),
    );
  }
}
