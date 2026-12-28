import 'package:flutter/material.dart';
import '../models/print_host.dart';
import '../models/printer_device.dart';
import '../services/app_controller.dart';
import '../services/smb_service.dart';
import '../services/windows_connector_service.dart';
import '../theme/app_theme.dart';
import '../utils/host_pairing_helper.dart';
import '../widgets/app_loaders.dart';
import '../widgets/app_transitions.dart';
import '../widgets/app_ui_kit.dart';
import '../widgets/nitro_mobile_artwork.dart';
import '../widgets/shadcn_controls.dart';

const Color _winBlue = AppColors.windowsBlue;

class EditWindowsPrinterScreen extends StatefulWidget {
  const EditWindowsPrinterScreen({
    super.key,
    required this.controller,
    this.current,
  });

  final AppController controller;
  final PrinterDevice? current;

  @override
  State<EditWindowsPrinterScreen> createState() => _EditWindowsPrinterScreenState();
}

class _EditWindowsPrinterScreenState extends State<EditWindowsPrinterScreen> {
  final _formKey = GlobalKey<FormState>();
  final SmbService _smb = SmbService();

  late final TextEditingController _nameCtrl;
  late final TextEditingController _groupCtrl;
  late final TextEditingController _hostCtrl;
  late final TextEditingController _shareCtrl;
  late final TextEditingController _domainCtrl;
  late final TextEditingController _usernameCtrl;
  late final TextEditingController _passwordCtrl;
  late final TextEditingController _portCtrl;
  late final TextEditingController _tokenCtrl;

  String? _selectedHostId;
  bool _useConnector = true;
  bool _obscurePassword = true;
  bool _testing = false;
  bool _fetchingQueues = false;
  bool _saving = false;
  String _testResult = '';
  List<WindowsPrinterInfo> _detectedQueues = [];

  @override
  void initState() {
    super.initState();
    final p = widget.current;
    _nameCtrl = TextEditingController(text: p?.name ?? 'HP LaserJet Pro M12a');
    _groupCtrl = TextEditingController(text: p?.groupName ?? '');
    _hostCtrl = TextEditingController(text: p?.host ?? '192.168.0.209');
    final initialShare = p?.shareName.isNotEmpty == true
        ? p!.shareName.replaceAll('_', ' ')
        : 'HP LaserJet Pro M12a';
    _shareCtrl = TextEditingController(text: initialShare);
    _domainCtrl = TextEditingController(text: p?.domain ?? 'WORKGROUP');
    _usernameCtrl = TextEditingController(text: p?.username ?? '');
    _passwordCtrl = TextEditingController();
    _portCtrl = TextEditingController(text: (p?.connectorPort ?? 9123).toString());
    _tokenCtrl = TextEditingController(text: p?.authToken ?? '');

    _selectedHostId = p?.hostId;
    _useConnector = p?.useConnector ?? true;

    // Link with matching host profile
    PrintHost? matched = p != null ? widget.controller.getHostForPrinter(p) : null;
    matched ??= widget.controller.hosts.where((h) => h.host == (p?.host ?? '192.168.0.209')).firstOrNull;
    if (_selectedHostId == null && matched != null) {
      _selectedHostId = matched.id;
    }
    if (matched != null && matched.discoveredPrinters.isNotEmpty) {
      _detectedQueues = List.from(matched.discoveredPrinters);
    }

    runAfterTransition(context, _loadCredentials);
  }

  Future<void> _loadCredentials() async {
    try {
      if (widget.current != null) {
        final pwd = await widget.controller.getPrinterPassword(widget.current!.id);
        if (pwd != null && mounted) {
          setState(() => _passwordCtrl.text = pwd);
        }
        if (_selectedHostId != null && _tokenCtrl.text.isEmpty) {
          final token = await widget.controller.getHostAuthToken(_selectedHostId!);
          if (token != null && token.isNotEmpty && mounted) {
            setState(() => _tokenCtrl.text = token);
          }
        }
      } else if (_selectedHostId != null && _tokenCtrl.text.isEmpty) {
        final token = await widget.controller.getHostAuthToken(_selectedHostId!);
        if (token != null && token.isNotEmpty && mounted) {
          setState(() => _tokenCtrl.text = token);
        }
      }
    } catch (_) {}
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _groupCtrl.dispose();
    _hostCtrl.dispose();
    _shareCtrl.dispose();
    _domainCtrl.dispose();
    _usernameCtrl.dispose();
    _passwordCtrl.dispose();
    _portCtrl.dispose();
    _tokenCtrl.dispose();
    super.dispose();
  }

  static Widget _sectionHeader(String title) {
    return Padding(
      padding: const EdgeInsets.only(top: 8, bottom: 8),
      child: Text(
        title,
        style: const TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w800,
          letterSpacing: 1.1,
          color: Colors.grey,
        ),
      ),
    );
  }

  Future<void> _fetchQueues() async {
    final host = _hostCtrl.text.trim();
    if (host.isEmpty) {
      _showSnack('Please enter a PC IP address or hostname first.', isError: true);
      return;
    }
    final port = int.tryParse(_portCtrl.text.trim()) ?? 9123;
    final token = _tokenCtrl.text.trim();
    final activeHost = _selectedHostId != null
        ? widget.controller.getHost(_selectedHostId!)
        : widget.controller.hosts.where((h) => h.host == host).firstOrNull;

    final isSecure = activeHost?.secure ?? widget.current?.connectorSecure ?? true;
    final certSha = (activeHost?.certificateSha256.isNotEmpty == true)
        ? activeHost!.certificateSha256
        : (widget.current?.connectorCertificateSha256 ?? '');
    final tokenToUse = token.isNotEmpty
        ? token
        : ((activeHost?.authToken.isNotEmpty == true) ? activeHost!.authToken : null);

    setState(() => _fetchingQueues = true);
    try {
      if (isSecure &&
          WindowsConnectorService.normalizeCertificateFingerprint(certSha)
                  .length !=
              64) {
        if (!mounted) return;
        setState(() => _fetchingQueues = false);
        await _pairWindowsPc(
          reasonMessage:
              'Pair with this Windows PC once using its 8-digit PIN or QR link to auto-detect queues.',
        );
        return;
      }

      final queues = await _smb.connector.listPrinters(
        host,
        port,
        authToken: tokenToUse,
        secure: isSecure,
        certificateSha256: certSha,
      );
      if (!mounted) return;
      setState(() {
        _detectedQueues = queues;
        _fetchingQueues = false;
      });
      _showSnack('Found ${queues.length} printer queue(s) on $host.');
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _fetchingQueues = false;
        _testResult = 'Failed to fetch queues: $e';
      });
      _showSnack('Failed to fetch printer queues: $e', isError: true);
    }
  }

  Future<void> _scanAndPairWithCamera() async {
    final paired = await HostPairingHelper.scanAndPairWithCamera(
      context,
      controller: widget.controller,
      connector: _smb.connector,
    );
    if (paired == null || !mounted) return;
    _applyPairedHost(paired);
  }

  Future<void> _pairWindowsPc({String? reasonMessage}) async {
    if (reasonMessage != null) {
      _showSnack(reasonMessage);
    }
    final activeHost = _selectedHostId != null
        ? widget.controller.getHost(_selectedHostId!)
        : widget.controller.hosts
            .where((h) => h.host == _hostCtrl.text.trim())
            .firstOrNull;

    final paired = await HostPairingHelper.showPairDialog(
      context,
      controller: widget.controller,
      initialHost: activeHost,
      initialIp: _hostCtrl.text.trim(),
      initialPort: int.tryParse(_portCtrl.text.trim()) ?? 9123,
      connector: _smb.connector,
    );
    if (paired == null || !mounted) return;
    _applyPairedHost(paired);
  }

  void _applyPairedHost(PrintHost paired) {
    setState(() {
      _selectedHostId = paired.id;
      _hostCtrl.text = paired.host;
      _portCtrl.text = paired.port.toString();
      _tokenCtrl.text = paired.authToken;
      _useConnector = true;
      _detectedQueues = List.from(paired.discoveredPrinters);
      _testResult =
          'SUCCESS: Paired securely with ${paired.name} (${paired.host}). Found ${paired.discoveredPrinters.length} printer queue(s).';
    });
    _showSnack('Paired with ${paired.name}! Select your printer queue below.');
  }

  Future<void> _testConnection() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() {
      _testing = true;
      _testResult = '';
    });

    final host = _hostCtrl.text.trim();
    final activeHost = _selectedHostId != null
        ? widget.controller.getHost(_selectedHostId!)
        : widget.controller.hosts.where((h) => h.host == host).firstOrNull;
    final isSecure = activeHost?.secure ?? widget.current?.connectorSecure ?? true;
    final certSha = (activeHost?.certificateSha256.isNotEmpty == true)
        ? activeHost!.certificateSha256
        : (widget.current?.connectorCertificateSha256 ?? '');
    final tokenToUse = _tokenCtrl.text.trim().isNotEmpty
        ? _tokenCtrl.text.trim()
        : ((activeHost?.authToken.isNotEmpty == true) ? activeHost!.authToken : null);

    if (_useConnector &&
        isSecure &&
        WindowsConnectorService.normalizeCertificateFingerprint(certSha)
                .length !=
            64) {
      setState(() => _testing = false);
      await _pairWindowsPc(
        reasonMessage:
            'Pair with $host once using the 8-digit PIN or QR link before testing.',
      );
      return;
    }

    final candidate = PrinterDevice(
      id: widget.current?.id ?? 'test_probe',
      name: _nameCtrl.text.trim(),
      host: host,
      port: 445,
      type: PrinterType.smb,
      shareName: _shareCtrl.text.trim(),
      domain: _domainCtrl.text.trim(),
      username: _usernameCtrl.text.trim(),
      useConnector: _useConnector,
      connectorPort: int.tryParse(_portCtrl.text.trim()) ?? 9123,
      connectorSecure: isSecure,
      connectorCertificateSha256: certSha,
      hostId: _selectedHostId ?? activeHost?.id,
      authToken: tokenToUse,
    );

    final result = await _smb.testConnection(candidate);
    if (!mounted) return;
    setState(() {
      _testing = false;
      _testResult = result.isReachable
          ? 'SUCCESS: ${result.statusMessage}'
          : 'FAILED: ${result.statusMessage}';
    });
  }

  Future<void> _savePrinter() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _saving = true);

    final host = _hostCtrl.text.trim();
    final key = widget.current?.id ?? DateTime.now().microsecondsSinceEpoch.toString();
    final activeHost = _selectedHostId != null
        ? widget.controller.getHost(_selectedHostId!)
        : widget.controller.hosts.where((h) => h.host == host).firstOrNull;
    final isSecure = activeHost?.secure ?? widget.current?.connectorSecure ?? true;
    final certSha = (activeHost?.certificateSha256.isNotEmpty == true)
        ? activeHost!.certificateSha256
        : (widget.current?.connectorCertificateSha256 ?? '');
    final tokenToUse = _tokenCtrl.text.trim().isNotEmpty
        ? _tokenCtrl.text.trim()
        : ((activeHost?.authToken.isNotEmpty == true) ? activeHost!.authToken : null);

    final matchedQueue = _detectedQueues
        .where((q) =>
            (q.shareName ?? q.name).toLowerCase() ==
                _shareCtrl.text.trim().toLowerCase() ||
            q.name.toLowerCase() == _nameCtrl.text.trim().toLowerCase())
        .firstOrNull;
    final device = PrinterDevice(
      id: key,
      name: _nameCtrl.text.trim(),
      host: host,
      port: 445,
      type: PrinterType.smb,
      shareName: _shareCtrl.text.trim(),
      domain: _domainCtrl.text.trim(),
      username: _usernameCtrl.text.trim(),
      useConnector: _useConnector,
      connectorPort: int.tryParse(_portCtrl.text.trim()) ?? 9123,
      connectorSecure: isSecure,
      connectorCertificateSha256: certSha,
      hostId: _selectedHostId ?? activeHost?.id,
      authToken: tokenToUse,
      isFavorite: widget.current?.isFavorite ?? false,
      groupName: _groupCtrl.text.trim(),
      serviceIdentity: widget.current?.serviceIdentity,
      capabilities: matchedQueue?.toCapabilities() ?? widget.current?.capabilities,
    );

    final pwd = _passwordCtrl.text.isNotEmpty ? _passwordCtrl.text : null;
    await widget.controller.savePrinter(device, password: pwd);
    if (!mounted) return;

    Navigator.pop(context, true);
  }

  void _showSnack(String msg, {bool isError = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg),
        behavior: SnackBarBehavior.floating,
        backgroundColor: isError ? const Color(0xFFEF4444) : const Color(0xFF10B981),
        duration: const Duration(seconds: 4),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final colors = Theme.of(context).colorScheme;
    final isEdit = widget.current != null;

    return Scaffold(
      appBar: AppBar(
        toolbarHeight: 64,
        title: RepaintBoundary(
          child: BrandedAppBarTitle(
            icon: Icons.desktop_windows_rounded,
            iconWidget: const MobilePrinterClayIcon(
              kind: MobilePrinterIconKind.printerDeviceWindows,
              size: 28,
            ),
            title: isEdit ? 'Edit Windows Printer' : 'Add Windows Printer',
            subtitle: 'PC Shared Printer',
            gradient: const [_winBlue, AppColors.windowsSky],
          ),
        ),
      ),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: RepaintBoundary(
                child: Form(
                  key: _formKey,
                  child: SingleChildScrollView(
                    keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                    padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                    // Host Profile Picker
                    if (widget.controller.hosts.isNotEmpty) ...[
                      _sectionHeader('PRINT HOST PROFILE'),
                      ShadSelect<String?>(
                        key: ValueKey(widget.controller.hosts.any((h) => h.id == _selectedHostId) ? _selectedHostId : null),
                        label: 'Windows Print Host',
                        value: widget.controller.hosts.any((h) => h.id == _selectedHostId) ? _selectedHostId : null,
                        isExpanded: true,
                        prefixIcon: Icons.dns_rounded,
                        items: [
                          const ShadSelectItem<String?>(
                            value: null,
                            label: 'Custom PC / Manual IP Entry',
                          ),
                          for (final h in widget.controller.hosts)
                            ShadSelectItem<String?>(
                              value: h.id,
                              label: '${h.name} (${h.address}) • ${h.siteLabel}',
                            ),
                        ],
                        onChanged: (val) {
                          setState(() {
                            _selectedHostId = val;
                            if (val != null) {
                              final h = widget.controller.getHost(val);
                              if (h != null) {
                                _hostCtrl.text = h.host;
                                _portCtrl.text = h.port.toString();
                                _useConnector = true;
                                if (h.authToken.isNotEmpty) {
                                  _tokenCtrl.text = h.authToken;
                                }
                                if (h.discoveredPrinters.isNotEmpty) {
                                  _detectedQueues = List.from(h.discoveredPrinters);
                                }
                              }
                            }
                          });
                        },
                      ),
                      const SizedBox(height: 16),
                    ],

                    _sectionHeader('PRINTER IDENTITY'),
                    TextFormField(
                      controller: _nameCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Printer display name',
                        hintText: 'e.g. HP LaserJet Pro M12a',
                        prefixIcon: Icon(Icons.print_outlined, size: 18),
                      ),
                      validator: (v) => (v?.trim().isEmpty ?? true) ? 'Required' : null,
                    ),
                    const SizedBox(height: 10),
                    TextFormField(
                      controller: _groupCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Group / location (optional)',
                        hintText: 'e.g. Office, Accounts, Home',
                        prefixIcon: Icon(Icons.workspaces_outlined, size: 18),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        for (final presetGroup in {
                          ...widget.controller.printerGroups,
                          'Office',
                          'Home',
                          'Accounts',
                          'Warehouse',
                        })
                          ActionChip(
                            label: Text(
                              presetGroup,
                              style: const TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            visualDensity: VisualDensity.compact,
                            onPressed: () =>
                                setState(() => _groupCtrl.text = presetGroup),
                          ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    TextFormField(
                      controller: _hostCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Windows PC IP address or hostname',
                        hintText: 'e.g. 192.168.0.209',
                        prefixIcon: Icon(Icons.lan_outlined, size: 18),
                      ),
                      validator: (v) {
                        final input = v?.trim() ?? '';
                        if (input.isEmpty || input.contains('/') || input.contains(' ') || input.contains('://')) {
                          return 'Enter IP address or hostname only';
                        }
                        return null;
                      },
                    ),
                    const SizedBox(height: 10),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: TextFormField(
                            controller: _shareCtrl,
                            decoration: const InputDecoration(
                              labelText: 'Printer share name / queue',
                              hintText: 'e.g. HP_LaserJet_Pro_M12a',
                              prefixIcon: Icon(Icons.folder_shared_outlined, size: 18),
                            ),
                            validator: (v) => (v?.trim().isEmpty ?? true) ? 'Required' : null,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Tooltip(
                          message: 'Auto-detect installed Windows printer queues',
                          child: FilledButton.tonal(
                            style: FilledButton.styleFrom(
                              minimumSize: const Size(0, 52),
                              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                            ),
                            onPressed: _fetchingQueues ? null : _fetchQueues,
                            child: _fetchingQueues
                                ? const InlineSpinner(size: 20)
                                : const Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(Icons.refresh_rounded, size: 18),
                                      SizedBox(width: 6),
                                      Text('Detect', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
                                    ],
                                  ),
                          ),
                        ),
                      ],
                    ),

                    if (_detectedQueues.isNotEmpty) ...[
                      const SizedBox(height: 10),
                      Text(
                        'Detected queues on PC (tap to select):',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                          color: colors.primary,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          for (final q in _detectedQueues)
                            ActionChip(
                              label: Text(q.name, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                              avatar: const Icon(Icons.print_outlined, size: 16),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                              onPressed: () {
                                setState(() {
                                  _shareCtrl.text = q.shareName ?? q.name;
                                  if (_nameCtrl.text.isEmpty || _nameCtrl.text == 'HP LaserJet Pro M12a') {
                                    _nameCtrl.text = q.name;
                                  }
                                });
                              },
                            ),
                        ],
                      ),
                    ],

                    const SizedBox(height: 18),
                    _sectionHeader('WINDOWS AUTHENTICATION (SMB)'),
                    TextFormField(
                      controller: _domainCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Domain / Workgroup',
                        hintText: 'WORKGROUP',
                        prefixIcon: Icon(Icons.workspaces_outlined, size: 18),
                      ),
                    ),
                    const SizedBox(height: 10),
                    TextFormField(
                      controller: _usernameCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Username (Optional)',
                        hintText: 'Windows username',
                        prefixIcon: Icon(Icons.person_outline_rounded, size: 18),
                      ),
                    ),
                    const SizedBox(height: 10),
                    TextFormField(
                      controller: _passwordCtrl,
                      obscureText: _obscurePassword,
                      decoration: InputDecoration(
                        labelText: 'Password (Stored securely)',
                        hintText: 'Windows account password',
                        prefixIcon: const Icon(Icons.lock_outline_rounded, size: 18),
                        suffixIcon: IconButton(
                          icon: Icon(
                            _obscurePassword ? Icons.visibility_off_rounded : Icons.visibility_rounded,
                            size: 18,
                          ),
                          onPressed: () => setState(() => _obscurePassword = !_obscurePassword),
                        ),
                      ),
                    ),

                    const SizedBox(height: 18),
                    _sectionHeader('WINDOWS DRIVER ACCELERATION'),
                    Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: isDark ? const Color(0xFF141C2E) : const Color(0xFFF6F8FC),
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(
                          color: isDark ? Colors.white.withValues(alpha: 0.08) : Colors.black.withValues(alpha: 0.06),
                        ),
                      ),
                      child: Material(
                        color: Colors.transparent,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            SwitchListTile(
                            contentPadding: EdgeInsets.zero,
                            title: const Text(
                              'Windows Print Connector',
                              style: TextStyle(fontWeight: FontWeight.w800, fontSize: 14),
                            ),
                            subtitle: const Padding(
                              padding: EdgeInsets.only(top: 4),
                              child: Text(
                                'Recommended for USB printers connected to your PC.',
                                style: TextStyle(fontSize: 12, height: 1.35),
                              ),
                            ),
                            value: _useConnector,
                            onChanged: (v) => setState(() => _useConnector = v),
                          ),
                          AnimatedSize(
                            duration: const Duration(milliseconds: 180),
                            curve: Curves.easeOutCubic,
                            alignment: Alignment.topCenter,
                            child: !_useConnector
                                ? const SizedBox(width: double.infinity)
                                : Column(
                                    children: [
                                      const SizedBox(height: 10),
                                      TextFormField(
                                        controller: _portCtrl,
                                        keyboardType: TextInputType.number,
                                        decoration: const InputDecoration(
                                          labelText: 'Connector Port (Default: 9123)',
                                          hintText: '9123',
                                          prefixIcon: Icon(Icons.settings_ethernet_rounded, size: 18),
                                        ),
                                        validator: (v) {
                                          final p = int.tryParse(v ?? '');
                                          return p == null || p < 1 || p > 65535 ? '1–65535' : null;
                                        },
                                      ),
                                      const SizedBox(height: 10),
                                      TextFormField(
                                        controller: _tokenCtrl,
                                        obscureText: true,
                                        decoration: const InputDecoration(
                                          labelText: 'Auth Token / Secret',
                                          hintText: 'Paired automatically via 8-digit PIN or QR',
                                          prefixIcon: Icon(Icons.vpn_key_outlined, size: 18),
                                        ),
                                      ),
                                      const SizedBox(height: 12),
                                      Row(
                                        children: [
                                          Expanded(
                                            child: FilledButton.tonalIcon(
                                              onPressed: _scanAndPairWithCamera,
                                              style: FilledButton.styleFrom(
                                                minimumSize: const Size(0, 44),
                                                padding: const EdgeInsets.symmetric(horizontal: 10),
                                                shape: RoundedRectangleBorder(
                                                    borderRadius: BorderRadius.circular(14)),
                                              ),
                                              icon: const Icon(Icons.qr_code_scanner_rounded, size: 18),
                                              label: const FittedBox(
                                                fit: BoxFit.scaleDown,
                                                child: Text(
                                                  'Scan QR',
                                                  style: TextStyle(fontWeight: FontWeight.w700, fontSize: 12.5),
                                                ),
                                              ),
                                            ),
                                          ),
                                          const SizedBox(width: 8),
                                          Expanded(
                                            child: OutlinedButton.icon(
                                              onPressed: () => _pairWindowsPc(),
                                              style: OutlinedButton.styleFrom(
                                                minimumSize: const Size(0, 44),
                                                padding: const EdgeInsets.symmetric(horizontal: 10),
                                                shape: RoundedRectangleBorder(
                                                    borderRadius: BorderRadius.circular(14)),
                                              ),
                                              icon: const Icon(Icons.pin_outlined, size: 18),
                                              label: FittedBox(
                                                fit: BoxFit.scaleDown,
                                                child: Text(
                                                  _tokenCtrl.text.trim().isEmpty
                                                      ? 'Pair PIN / Link'
                                                      : 'Re-Pair PC',
                                                  style: const TextStyle(
                                                      fontWeight: FontWeight.w700, fontSize: 12.5),
                                                ),
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ],
                                  ),
                          ),
                        ],
                      ),
                    ),
                  ),

                    const SizedBox(height: 18),
                    _sectionHeader('LIVE DIAGNOSTICS'),
                    OutlinedButton.icon(
                      onPressed: _testing ? null : _testConnection,
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size.fromHeight(48),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                      ),
                      icon: _testing
                          ? const InlineSpinner(size: 18)
                          : const Icon(Icons.network_check_rounded, size: 20),
                      label: Text(
                        _testing ? 'Testing Connection...' : 'Test Connection Now',
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                    ),

                    if (_testResult.isNotEmpty) ...[
                      const SizedBox(height: 12),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                        decoration: BoxDecoration(
                          color: _testResult.startsWith('SUCCESS')
                              ? (isDark ? const Color(0xFF0E2A1E) : const Color(0xFFE6F7F0))
                              : (isDark ? const Color(0xFF321315) : const Color(0xFFFEE2E2)),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: (_testResult.startsWith('SUCCESS')
                                ? const Color(0xFF10B981)
                                : const Color(0xFFEF4444)).withValues(alpha: 0.35),
                          ),
                        ),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Icon(
                              _testResult.startsWith('SUCCESS')
                                  ? Icons.check_circle_rounded
                                  : Icons.error_outline_rounded,
                              color: _testResult.startsWith('SUCCESS')
                                  ? const Color(0xFF10B981)
                                  : const Color(0xFFEF4444),
                              size: 20,
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                _testResult,
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  height: 1.35,
                                  color: _testResult.startsWith('SUCCESS')
                                      ? (isDark ? const Color(0xFF34D399) : const Color(0xFF065F46))
                                      : (isDark ? const Color(0xFFF87171) : const Color(0xFF991B1B)),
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
              ),
              ),
            ),

            // Fixed Bottom Action Bar
            RepaintBoundary(
              child: Container(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
                decoration: BoxDecoration(
                  color: AppColors.cardFill(isDark),
                  border: Border(
                    top: BorderSide(color: AppColors.cardBorder(isDark)),
                  ),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () => Navigator.pop(context),
                        style: OutlinedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(vertical: 15),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(999)),
                        ),
                        child: const Text('Cancel', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      flex: 2,
                      child: Container(
                        height: 50,
                        decoration: BoxDecoration(
                          gradient: const LinearGradient(
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                            colors: [Color(0xFF3282FF), Color(0xFF1745DF)],
                          ),
                          borderRadius: BorderRadius.circular(999),
                          boxShadow: [
                            BoxShadow(
                              color: const Color(0xFF1745DF).withValues(alpha: 0.24),
                              blurRadius: 10,
                              offset: const Offset(0, 4),
                            ),
                          ],
                        ),
                        child: Material(
                          type: MaterialType.transparency,
                          child: InkWell(
                            borderRadius: BorderRadius.circular(999),
                            onTap: _saving ? null : _savePrinter,
                            child: Center(
                              child: _saving
                                  ? const InlineSpinner(size: 20, color: Colors.white)
                                  : Text(
                                      isEdit ? 'Save Changes' : 'Save Printer',
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontWeight: FontWeight.w800,
                                        fontSize: 15,
                                      ),
                                    ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
