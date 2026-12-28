class HostSnapshot {
  HostSnapshot({
    required this.serviceStatus,
    required this.isInstalled,
    required this.isAgentResponding,
    required this.preferredIp,
    required this.connectionInfo,
    required this.adapters,
    required this.pairing,
    required this.security,
    required this.printers,
    this.peerHosts = const [],
    required this.sharedFolders,
    required this.jobs,
    required this.settings,
  });

  final String serviceStatus;
  final bool isInstalled;
  final bool isAgentResponding;
  final String preferredIp;
  final HostConnectionSummary connectionInfo;
  final List<NetworkAdapterItem> adapters;
  final HostPairingState pairing;
  final HostSecurityState security;
  final List<HostPrinterItem> printers;
  final List<HostPeerConnection> peerHosts;
  final List<HostSharedFolder> sharedFolders;
  final List<HostJobItem> jobs;
  final HostSettingsData settings;

  bool get isServiceRunning =>
      serviceStatus.toLowerCase() == 'running';

  factory HostSnapshot.fromJson(Map<String, dynamic> json) {
    final adaptersJson = (json['adapters'] as List?) ?? const [];
    final printersJson = (json['printers'] as List?) ?? const [];
    final peerHostsJson = (json['peerHosts'] as List?) ?? const [];
    final sharesJson = (json['sharedFolders'] as List?) ?? const [];
    final jobsJson = (json['jobs'] as List?) ?? const [];

    return HostSnapshot(
      serviceStatus: json['serviceStatus']?.toString() ?? 'Unknown',
      isInstalled: json['isInstalled'] == true,
      isAgentResponding: json['isAgentResponding'] == true,
      preferredIp: json['preferredIp']?.toString() ?? '127.0.0.1',
      connectionInfo: HostConnectionSummary.fromJson(
        (json['connectionInfo'] as Map?)?.cast<String, dynamic>() ?? const {},
      ),
      adapters: adaptersJson
          .whereType<Map>()
          .map((m) => NetworkAdapterItem.fromJson(m.cast<String, dynamic>()))
          .toList(),
      pairing: HostPairingState.fromJson(
        (json['pairing'] as Map?)?.cast<String, dynamic>() ?? const {},
      ),
      security: json['security'] is Map
          ? HostSecurityState.fromJson(
              (json['security'] as Map).cast<String, dynamic>(),
            )
          : HostSecurityState.empty(),
      printers: printersJson
          .whereType<Map>()
          .map((m) => HostPrinterItem.fromJson(m.cast<String, dynamic>()))
          .toList(),
      peerHosts: peerHostsJson
          .whereType<Map>()
          .map((m) => HostPeerConnection.fromJson(m.cast<String, dynamic>()))
          .toList(),
      sharedFolders: sharesJson
          .whereType<Map>()
          .map((m) => HostSharedFolder.fromJson(m.cast<String, dynamic>()))
          .toList(),
      jobs: jobsJson
          .whereType<Map>()
          .map((m) => HostJobItem.fromJson(m.cast<String, dynamic>()))
          .toList(),
      settings: HostSettingsData.fromJson(
        (json['settings'] as Map?)?.cast<String, dynamic>() ?? const {},
      ),
    );
  }
}

class HostConnectionSummary {
  HostConnectionSummary({
    required this.machineName,
    required this.osVersion,
    required this.httpsPort,
    required this.discoveryPort,
    required this.certificateSha256,
    required this.ipAddresses,
    required this.serviceStatus,
    required this.isAgentResponding,
    required this.activePairingCode,
    required this.pairedDevicesCount,
    required this.printersCount,
  });

  final String machineName;
  final String osVersion;
  final int httpsPort;
  final int discoveryPort;
  final String certificateSha256;
  final List<String> ipAddresses;
  final String serviceStatus;
  final bool isAgentResponding;
  final String activePairingCode;
  final int pairedDevicesCount;
  final int printersCount;

  factory HostConnectionSummary.fromJson(Map<String, dynamic> json) {
    final ips = (json['ipAddresses'] as List?) ?? const [];
    return HostConnectionSummary(
      machineName: json['machineName']?.toString() ?? 'Windows PC',
      osVersion: json['osVersion']?.toString() ?? 'Windows',
      httpsPort: (json['httpsPort'] as num?)?.toInt() ?? 9123,
      discoveryPort: (json['discoveryPort'] as num?)?.toInt() ?? 9124,
      certificateSha256: json['certificateSha256']?.toString() ?? 'Unavailable',
      ipAddresses: ips.map((e) => e.toString()).toList(),
      serviceStatus: json['serviceStatus']?.toString() ?? 'Unknown',
      isAgentResponding: json['isAgentResponding'] == true,
      activePairingCode: json['activePairingCode']?.toString() ?? '--------',
      pairedDevicesCount: (json['pairedDevicesCount'] as num?)?.toInt() ?? 0,
      printersCount: (json['printersCount'] as num?)?.toInt() ?? 0,
    );
  }
}

class NetworkAdapterItem {
  NetworkAdapterItem({
    required this.name,
    required this.description,
    required this.ipAddress,
    required this.adapterType,
    required this.hasGateway,
    required this.isVirtual,
    required this.isPreferred,
  });

  final String name;
  final String description;
  final String ipAddress;
  final String adapterType;
  final bool hasGateway;
  final bool isVirtual;
  final bool isPreferred;

  factory NetworkAdapterItem.fromJson(Map<String, dynamic> json) {
    return NetworkAdapterItem(
      name: json['name']?.toString() ?? 'Adapter',
      description: json['description']?.toString() ?? '',
      ipAddress: json['ipAddress']?.toString() ?? '127.0.0.1',
      adapterType: json['adapterType']?.toString() ?? 'Network',
      hasGateway: json['hasGateway'] == true,
      isVirtual: json['isVirtual'] == true,
      isPreferred: json['isPreferred'] == true,
    );
  }
}

class HostPairingState {
  HostPairingState({
    required this.activePairingCode,
    required this.selectedIp,
    required this.pairingPayload,
    required this.qrPngBase64,
    required this.pairedDevices,
  });

  final String activePairingCode;
  final String selectedIp;
  final String pairingPayload;
  final String qrPngBase64;
  final List<HostPairedDevice> pairedDevices;

  factory HostPairingState.fromJson(Map<String, dynamic> json) {
    final devicesJson = (json['pairedDevices'] as List?) ?? const [];
    return HostPairingState(
      activePairingCode: json['activePairingCode']?.toString() ?? '--------',
      selectedIp: json['selectedIp']?.toString() ?? '127.0.0.1',
      pairingPayload: json['pairingPayload']?.toString() ?? '',
      qrPngBase64: json['qrPngBase64']?.toString() ?? '',
      pairedDevices: devicesJson
          .whereType<Map>()
          .map((m) => HostPairedDevice.fromJson(m.cast<String, dynamic>()))
          .toList(),
    );
  }
}

class HostPairedDevice {
  HostPairedDevice({
    required this.deviceId,
    required this.deviceName,
    required this.pairedAt,
    required this.lastUsedAt,
    required this.remoteIp,
  });

  final String deviceId;
  final String deviceName;
  final DateTime? pairedAt;
  final DateTime? lastUsedAt;
  final String remoteIp;

  factory HostPairedDevice.fromJson(Map<String, dynamic> json) {
    return HostPairedDevice(
      deviceId: json['deviceId']?.toString() ?? '',
      deviceName: json['deviceName']?.toString() ?? 'Mobile Device',
      pairedAt: DateTime.tryParse(json['pairedAt']?.toString() ?? ''),
      lastUsedAt: DateTime.tryParse(json['lastUsedAt']?.toString() ?? ''),
      remoteIp: json['remoteIp']?.toString() ?? '',
    );
  }
}

class HostPrinterItem {
  HostPrinterItem({
    required this.name,
    required this.shareName,
    required this.driverName,
    required this.portName,
    required this.isDefault,
    required this.isShared,
    required this.status,
    required this.isOnline,
    required this.printerType,
    required this.activeJobs,
    this.supportsColor,
    this.supportsDuplex,
    required this.supportedPaperSizes,
    required this.hasPaperJam,
    required this.isPaperOut,
    required this.isDoorOpen,
    required this.isTonerLow,
    required this.isNoToner,
    this.inkTonerStatus,
    required this.faultReasons,
    this.isRemoteHostPrinter = false,
    this.remoteHostId,
    this.remoteHostName,
    this.remoteHostIp,
    this.remotePrinterName,
  });

  final String name;
  final String shareName;
  final String driverName;
  final String portName;
  final bool isDefault;
  final bool isShared;
  final String status;
  final bool isOnline;
  final String printerType;
  final int activeJobs;
  final bool? supportsColor;
  final bool? supportsDuplex;
  final List<String> supportedPaperSizes;
  final bool hasPaperJam;
  final bool isPaperOut;
  final bool isDoorOpen;
  final bool isTonerLow;
  final bool isNoToner;
  final String? inkTonerStatus;
  final List<String> faultReasons;
  final bool isRemoteHostPrinter;
  final String? remoteHostId;
  final String? remoteHostName;
  final String? remoteHostIp;
  final String? remotePrinterName;

  bool get hasWarning =>
      !isOnline ||
      hasPaperJam ||
      isPaperOut ||
      isDoorOpen ||
      isTonerLow ||
      isNoToner ||
      faultReasons.isNotEmpty;

  factory HostPrinterItem.fromJson(Map<String, dynamic> json) {
    return HostPrinterItem(
      name: json['name']?.toString() ?? 'Printer',
      shareName: json['shareName']?.toString() ?? '',
      driverName: json['driverName']?.toString() ?? '',
      portName: json['portName']?.toString() ?? '',
      isDefault: json['isDefault'] == true,
      isShared: json['isShared'] == true,
      status: json['status']?.toString() ?? 'Normal',
      isOnline: json['isOnline'] != false,
      printerType: json['printerType']?.toString() ?? 'Local',
      activeJobs: (json['activeJobs'] as num?)?.toInt() ?? 0,
      supportsColor: json['supportsColor'] as bool?,
      supportsDuplex: json['supportsDuplex'] as bool?,
      supportedPaperSizes: ((json['supportedPaperSizes'] as List?) ?? const [])
          .map((e) => e.toString())
          .toList(),
      hasPaperJam: json['hasPaperJam'] == true,
      isPaperOut: json['isPaperOut'] == true,
      isDoorOpen: json['isDoorOpen'] == true,
      isTonerLow: json['isTonerLow'] == true,
      isNoToner: json['isNoToner'] == true,
      inkTonerStatus: json['inkTonerStatus']?.toString(),
      faultReasons: ((json['faultReasons'] as List?) ?? const [])
          .map((e) => e.toString())
          .toList(),
      isRemoteHostPrinter: json['isRemoteHostPrinter'] == true,
      remoteHostId: json['remoteHostId']?.toString(),
      remoteHostName: json['remoteHostName']?.toString(),
      remoteHostIp: json['remoteHostIp']?.toString(),
      remotePrinterName: json['remotePrinterName']?.toString(),
    );
  }
}

class HostSharedFolder {
  HostSharedFolder({
    required this.name,
    required this.path,
    required this.description,
    required this.isSpecial,
    required this.type,
    required this.exists,
    this.accessSummary = '',
    this.exposesEveryone = false,
    this.isSensitiveBlocked = false,
    this.securityNote,
  });

  final String name;
  final String path;
  final String description;
  final bool isSpecial;
  final String type;
  final bool exists;
  final String accessSummary;
  final bool exposesEveryone;
  final bool isSensitiveBlocked;
  final String? securityNote;

  factory HostSharedFolder.fromJson(Map<String, dynamic> json) {
    return HostSharedFolder(
      name: json['name']?.toString() ?? '',
      path: json['path']?.toString() ?? '',
      description: json['description']?.toString() ?? '',
      isSpecial: json['isSpecial'] == true,
      type: json['type']?.toString() ?? 'Shared Folder',
      exists: json['exists'] != false,
      accessSummary: json['accessSummary']?.toString() ?? '',
      exposesEveryone: json['exposesEveryone'] == true,
      isSensitiveBlocked: json['isSensitiveBlocked'] == true,
      securityNote: json['securityNote']?.toString(),
    );
  }
}

class HostJobItem {
  HostJobItem({
    required this.id,
    required this.jobId,
    required this.documentName,
    required this.printerName,
    required this.clientName,
    required this.submittedAt,
    required this.sizeBytes,
    required this.status,
    required this.priority,
    required this.copies,
    required this.totalPages,
    required this.pagesPrinted,
    this.optionsSummary,
    required this.canPause,
    required this.canResume,
    required this.canCancel,
    this.errorMessage,
    this.statusMessage,
  });

  final String id;
  final int jobId;
  final String documentName;
  final String printerName;
  final String clientName;
  final DateTime? submittedAt;
  final int sizeBytes;
  final String status;
  final String priority;
  final int copies;
  final int totalPages;
  final int pagesPrinted;
  final String? optionsSummary;
  final bool canPause;
  final bool canResume;
  final bool canCancel;
  final String? errorMessage;
  final String? statusMessage;

  bool get isActive {
    final s = status.toLowerCase();
    return s == 'queued' ||
        s == 'scheduled' ||
        s == 'processing' ||
        s == 'printing' ||
        s == 'paused';
  }

  bool get isFailed {
    final s = status.toLowerCase();
    return s == 'failed' || s == 'cancelled';
  }

  factory HostJobItem.fromJson(Map<String, dynamic> json) {
    return HostJobItem(
      id: json['id']?.toString() ?? '',
      jobId: (json['jobId'] as num?)?.toInt() ?? 0,
      documentName: json['documentName']?.toString() ?? 'Document',
      printerName: json['printerName']?.toString() ?? '',
      clientName: json['clientName']?.toString() ?? 'Client',
      submittedAt: DateTime.tryParse(json['submittedAt']?.toString() ?? ''),
      sizeBytes: (json['sizeBytes'] as num?)?.toInt() ?? 0,
      status: json['status']?.toString() ?? 'Completed',
      priority: json['priority']?.toString() ?? 'Normal',
      copies: (json['copies'] as num?)?.toInt() ?? 1,
      totalPages: (json['totalPages'] as num?)?.toInt() ?? 0,
      pagesPrinted: (json['pagesPrinted'] as num?)?.toInt() ?? 0,
      optionsSummary: json['optionsSummary']?.toString(),
      canPause: json['canPause'] == true,
      canResume: json['canResume'] == true,
      canCancel: json['canCancel'] == true,
      errorMessage: json['errorMessage']?.toString(),
      statusMessage: json['statusMessage']?.toString(),
    );
  }
}

class HostSettingsData {
  HostSettingsData({
    required this.startWithWindows,
    required this.minimizeToTrayOnClose,
    required this.startMinimized,
    required this.agentPort,
    required this.discoveryPort,
    required this.dataDirectory,
    required this.darkMode,
    this.updateManifestUrl = '',
  });

  final bool startWithWindows;
  final bool minimizeToTrayOnClose;
  final bool startMinimized;
  final int agentPort;
  final int discoveryPort;
  final String dataDirectory;
  final bool darkMode;
  final String updateManifestUrl;

  factory HostSettingsData.fromJson(Map<String, dynamic> json) {
    return HostSettingsData(
      startWithWindows: json['startWithWindows'] == true,
      minimizeToTrayOnClose: json['minimizeToTrayOnClose'] != false,
      startMinimized: json['startMinimized'] == true,
      agentPort: (json['agentPort'] as num?)?.toInt() ?? 9123,
      discoveryPort: (json['discoveryPort'] as num?)?.toInt() ?? 9124,
      dataDirectory: json['dataDirectory']?.toString() ??
          r'C:\ProgramData\UniversalPrintAgent',
      darkMode: json['darkMode'] == true,
      updateManifestUrl: json['updateManifestUrl']?.toString() ?? '',
    );
  }
}

class HostUpdateCheckResult {
  HostUpdateCheckResult({
    required this.currentVersion,
    required this.latestVersion,
    required this.updateAvailable,
    required this.installerUrl,
    required this.sha256,
    required this.hasVerifiedChecksum,
    required this.releaseNotes,
  });

  final String currentVersion;
  final String latestVersion;
  final bool updateAvailable;
  final String installerUrl;
  final String sha256;
  final bool hasVerifiedChecksum;
  final String releaseNotes;

  factory HostUpdateCheckResult.fromJson(Map<String, dynamic> json) {
    return HostUpdateCheckResult(
      currentVersion: json['currentVersion']?.toString() ?? '2.0.0',
      latestVersion: json['latestVersion']?.toString() ?? '',
      updateAvailable: json['updateAvailable'] == true,
      installerUrl: json['installerUrl']?.toString() ?? '',
      sha256: json['sha256']?.toString() ?? '',
      hasVerifiedChecksum: json['hasVerifiedChecksum'] == true,
      releaseNotes: json['releaseNotes']?.toString() ?? '',
    );
  }
}

class HostDeviceLimitSummary {
  HostDeviceLimitSummary({
    this.maxFileDevices,
    required this.authorizedCount,
    required this.usedSlots,
    this.availableSlots,
    required this.isUnlimited,
    required this.limitLabel,
  });

  final int? maxFileDevices;
  final int authorizedCount;
  final int usedSlots;
  final int? availableSlots;
  final bool isUnlimited;
  final String limitLabel;

  factory HostDeviceLimitSummary.empty() => HostDeviceLimitSummary(
        maxFileDevices: 5,
        authorizedCount: 0,
        usedSlots: 0,
        availableSlots: 5,
        isUnlimited: false,
        limitLabel: '5',
      );

  factory HostDeviceLimitSummary.fromJson(Map<String, dynamic> json) {
    final maxVal = (json['maxFileDevices'] as num?)?.toInt();
    final used = (json['usedSlots'] as num?)?.toInt() ?? 0;
    final avail = (json['availableSlots'] as num?)?.toInt();
    final isUnlim = json['isUnlimited'] == true || maxVal == null;
    return HostDeviceLimitSummary(
      maxFileDevices: maxVal,
      authorizedCount: (json['authorizedCount'] as num?)?.toInt() ?? used,
      usedSlots: used,
      availableSlots: avail,
      isUnlimited: isUnlim,
      limitLabel: json['limitLabel']?.toString() ??
          (maxVal == null ? 'Unlimited' : maxVal.toString()),
    );
  }
}

class HostAuthorizedFolderRule {
  HostAuthorizedFolderRule({
    required this.id,
    required this.name,
    required this.path,
    required this.accessMode,
    required this.allowedDeviceIds,
    this.createdAtUtc,
  });

  final String id;
  final String name;
  final String path;
  final String accessMode;
  final List<String> allowedDeviceIds;
  final DateTime? createdAtUtc;

  bool get isReadWrite => accessMode.toLowerCase() == 'readwrite';

  factory HostAuthorizedFolderRule.fromJson(Map<String, dynamic> json) {
    return HostAuthorizedFolderRule(
      id: json['id']?.toString() ?? '',
      name: json['name']?.toString() ?? '',
      path: json['path']?.toString() ?? '',
      accessMode: json['accessMode']?.toString() ?? 'ReadOnly',
      allowedDeviceIds: ((json['allowedDeviceIds'] as List?) ?? const [])
          .map((e) => e.toString())
          .toList(),
      createdAtUtc: DateTime.tryParse(json['createdAtUtc']?.toString() ?? ''),
    );
  }
}

class HostSecurityDevice {
  HostSecurityDevice({
    required this.deviceId,
    required this.deviceName,
    required this.pairedAt,
    required this.lastUsedAt,
    required this.remoteIp,
    required this.permissionLevel,
    required this.isBlocked,
    this.fileAccessAuthorizedAtUtc,
    this.fileAccessExpiresAtUtc,
    required this.allowedFolderIds,
    required this.hasActiveFileAccess,
    required this.hasActiveFileSession,
  });

  final String deviceId;
  final String deviceName;
  final DateTime? pairedAt;
  final DateTime? lastUsedAt;
  final String remoteIp;
  final String permissionLevel;
  final bool isBlocked;
  final DateTime? fileAccessAuthorizedAtUtc;
  final DateTime? fileAccessExpiresAtUtc;
  final List<String> allowedFolderIds;
  final bool hasActiveFileAccess;
  final bool hasActiveFileSession;

  String get permissionDisplayLabel => switch (permissionLevel) {
        'FilesRead' => 'Files Read',
        'FilesReadWrite' => 'Files Read & Write',
        _ => 'Print Only',
      };

  factory HostSecurityDevice.fromJson(Map<String, dynamic> json) {
    return HostSecurityDevice(
      deviceId: json['deviceId']?.toString() ?? '',
      deviceName: json['deviceName']?.toString() ?? 'Mobile Device',
      pairedAt: DateTime.tryParse(json['pairedAt']?.toString() ?? ''),
      lastUsedAt: DateTime.tryParse(json['lastUsedAt']?.toString() ?? ''),
      remoteIp: json['remoteIp']?.toString() ?? '',
      permissionLevel: json['permissionLevel']?.toString() ?? 'PrintOnly',
      isBlocked: json['isBlocked'] == true,
      fileAccessAuthorizedAtUtc: DateTime.tryParse(
          json['fileAccessAuthorizedAtUtc']?.toString() ?? ''),
      fileAccessExpiresAtUtc:
          DateTime.tryParse(json['fileAccessExpiresAtUtc']?.toString() ?? ''),
      allowedFolderIds: ((json['allowedFolderIds'] as List?) ?? const [])
          .map((e) => e.toString())
          .toList(),
      hasActiveFileAccess: json['hasActiveFileAccess'] == true,
      hasActiveFileSession: json['hasActiveFileSession'] == true,
    );
  }
}

class HostSecurityAuditEntry {
  HostSecurityAuditEntry({
    required this.id,
    required this.timestampUtc,
    required this.eventType,
    required this.deviceId,
    required this.deviceName,
    required this.remoteIp,
    required this.action,
    required this.target,
    required this.outcome,
    required this.details,
  });

  final String id;
  final DateTime? timestampUtc;
  final String eventType;
  final String deviceId;
  final String deviceName;
  final String remoteIp;
  final String action;
  final String target;
  final String outcome;
  final String details;

  factory HostSecurityAuditEntry.fromJson(Map<String, dynamic> json) {
    return HostSecurityAuditEntry(
      id: json['id']?.toString() ?? '',
      timestampUtc: DateTime.tryParse(json['timestampUtc']?.toString() ?? ''),
      eventType: json['eventType']?.toString() ?? '',
      deviceId: json['deviceId']?.toString() ?? '',
      deviceName: json['deviceName']?.toString() ?? '',
      remoteIp: json['remoteIp']?.toString() ?? '',
      action: json['action']?.toString() ?? '',
      target: json['target']?.toString() ?? '',
      outcome: json['outcome']?.toString() ?? '',
      details: json['details']?.toString() ?? '',
    );
  }
}

class HostSecurityState {
  HostSecurityState({
    required this.fileSharingEnabled,
    required this.defaultFileSessionMinutes,
    required this.deviceLimit,
    required this.authorizedFolders,
    required this.devices,
    required this.auditLogs,
  });

  final bool fileSharingEnabled;
  final int defaultFileSessionMinutes;
  final HostDeviceLimitSummary deviceLimit;
  final List<HostAuthorizedFolderRule> authorizedFolders;
  final List<HostSecurityDevice> devices;
  final List<HostSecurityAuditEntry> auditLogs;

  factory HostSecurityState.empty() => HostSecurityState(
        fileSharingEnabled: false,
        defaultFileSessionMinutes: 15,
        deviceLimit: HostDeviceLimitSummary.empty(),
        authorizedFolders: const [],
        devices: const [],
        auditLogs: const [],
      );

  factory HostSecurityState.fromJson(Map<String, dynamic> json) {
    final foldersJson = (json['authorizedFolders'] as List?) ?? const [];
    final devsJson = (json['devices'] as List?) ?? const [];
    final auditJson = (json['auditLogs'] as List?) ?? const [];
    return HostSecurityState(
      fileSharingEnabled: json['fileSharingEnabled'] == true,
      defaultFileSessionMinutes:
          (json['defaultFileSessionMinutes'] as num?)?.toInt() ?? 15,
      deviceLimit: HostDeviceLimitSummary.fromJson(
        (json['deviceLimit'] as Map?)?.cast<String, dynamic>() ?? const {},
      ),
      authorizedFolders: foldersJson
          .whereType<Map>()
          .map((m) =>
              HostAuthorizedFolderRule.fromJson(m.cast<String, dynamic>()))
          .toList(),
      devices: devsJson
          .whereType<Map>()
          .map((m) => HostSecurityDevice.fromJson(m.cast<String, dynamic>()))
          .toList(),
      auditLogs: auditJson
          .whereType<Map>()
          .map(
              (m) => HostSecurityAuditEntry.fromJson(m.cast<String, dynamic>()))
          .toList(),
    );
  }
}

class HostSecureQrIssue {
  HostSecureQrIssue({
    required this.tokenId,
    required this.targetDeviceId,
    required this.permissionLevel,
    required this.createdAtUtc,
    required this.expiresAtUtc,
    required this.qrPayload,
    required this.qrPngBase64,
    required this.verifiedAdmin,
  });

  final String tokenId;
  final String? targetDeviceId;
  final String permissionLevel;
  final DateTime createdAtUtc;
  final DateTime expiresAtUtc;
  final String qrPayload;
  final String qrPngBase64;
  final String verifiedAdmin;

  factory HostSecureQrIssue.fromJson(Map<String, dynamic> json) {
    return HostSecureQrIssue(
      tokenId: json['tokenId']?.toString() ?? '',
      targetDeviceId: json['targetDeviceId']?.toString(),
      permissionLevel: json['permissionLevel']?.toString() ?? 'FilesRead',
      createdAtUtc:
          DateTime.tryParse(json['createdAtUtc']?.toString() ?? '') ??
              DateTime.now().toUtc(),
      expiresAtUtc:
          DateTime.tryParse(json['expiresAtUtc']?.toString() ?? '') ??
              DateTime.now().toUtc().add(const Duration(seconds: 60)),
      qrPayload: json['qrPayload']?.toString() ?? '',
      qrPngBase64: json['qrPngBase64']?.toString() ?? '',
      verifiedAdmin: json['verifiedAdmin']?.toString() ?? 'Administrator',
    );
  }
}

class HostFolderItem {
  HostFolderItem({
    required this.name,
    required this.relativePath,
    required this.isDirectory,
    required this.sizeBytes,
    this.lastModifiedUtc,
    this.extension = '',
  });

  final String name;
  final String relativePath;
  final bool isDirectory;
  final int sizeBytes;
  final DateTime? lastModifiedUtc;
  final String extension;

  factory HostFolderItem.fromJson(Map<String, dynamic> json) {
    return HostFolderItem(
      name: json['name']?.toString() ?? '',
      relativePath: json['relativePath']?.toString() ?? '',
      isDirectory: json['isDirectory'] == true,
      sizeBytes: (json['sizeBytes'] as num?)?.toInt() ?? 0,
      lastModifiedUtc: json['lastModifiedUtc'] != null
          ? DateTime.tryParse(json['lastModifiedUtc'].toString())
          : null,
      extension: json['extension']?.toString() ?? '',
    );
  }
}

class HostDiscoveredPrinter {
  HostDiscoveredPrinter({
    required this.name,
    required this.kind,
    required this.host,
    required this.port,
    required this.uncPath,
    required this.detail,
    required this.suggestedDriver,
  });

  final String name;
  final String kind; // ipp, raw, smb, usb
  final String host;
  final int port;
  final String uncPath;
  final String detail;
  final String suggestedDriver;

  factory HostDiscoveredPrinter.fromJson(Map<String, dynamic> json) {
    return HostDiscoveredPrinter(
      name: json['name']?.toString() ?? 'Network Printer',
      kind: json['kind']?.toString() ?? 'ipp',
      host: json['host']?.toString() ?? '',
      port: (json['port'] as num?)?.toInt() ?? 0,
      uncPath: json['uncPath']?.toString() ?? '',
      detail: json['detail']?.toString() ?? '',
      suggestedDriver:
          json['suggestedDriver']?.toString() ?? 'Microsoft IPP Class Driver',
    );
  }
}

class HostDiscoveredPeerPc {
  HostDiscoveredPeerPc({
    required this.machineName,
    required this.osVersion,
    required this.primaryIp,
    required this.ipAddresses,
    required this.port,
    required this.certificateSha256,
    required this.alreadyConnected,
  });

  final String machineName;
  final String osVersion;
  final String primaryIp;
  final List<String> ipAddresses;
  final int port;
  final String certificateSha256;
  final bool alreadyConnected;

  factory HostDiscoveredPeerPc.fromJson(Map<String, dynamic> json) {
    return HostDiscoveredPeerPc(
      machineName: json['machineName']?.toString() ?? 'Windows PC',
      osVersion: json['osVersion']?.toString() ?? 'Windows',
      primaryIp: json['primaryIp']?.toString() ?? '',
      ipAddresses: ((json['ipAddresses'] as List?) ?? const [])
          .map((e) => e.toString())
          .toList(),
      port: (json['port'] as num?)?.toInt() ?? 9123,
      certificateSha256: json['certificateSha256']?.toString() ?? '',
      alreadyConnected: json['alreadyConnected'] == true,
    );
  }
}

class HostPeerConnection {
  HostPeerConnection({
    required this.hostId,
    required this.machineName,
    required this.hostIp,
    required this.allIps,
    required this.port,
    required this.certificateSha256,
    required this.isOnline,
    required this.printerCount,
    this.connectedAtUtc,
    this.lastSyncedAtUtc,
    this.lastError,
  });

  final String hostId;
  final String machineName;
  final String hostIp;
  final List<String> allIps;
  final int port;
  final String certificateSha256;
  final bool isOnline;
  final int printerCount;
  final DateTime? connectedAtUtc;
  final DateTime? lastSyncedAtUtc;
  final String? lastError;

  factory HostPeerConnection.fromJson(Map<String, dynamic> json) {
    return HostPeerConnection(
      hostId: json['hostId']?.toString() ?? '',
      machineName: json['machineName']?.toString() ?? 'Server PC',
      hostIp: json['hostIp']?.toString() ?? '',
      allIps: ((json['allIps'] as List?) ?? const [])
          .map((e) => e.toString())
          .toList(),
      port: (json['port'] as num?)?.toInt() ?? 9123,
      certificateSha256: json['certificateSha256']?.toString() ?? '',
      isOnline: json['isOnline'] != false,
      printerCount: (json['printerCount'] as num?)?.toInt() ?? 0,
      connectedAtUtc:
          DateTime.tryParse(json['connectedAtUtc']?.toString() ?? ''),
      lastSyncedAtUtc:
          DateTime.tryParse(json['lastSyncedAtUtc']?.toString() ?? ''),
      lastError: json['lastError']?.toString(),
    );
  }
}
