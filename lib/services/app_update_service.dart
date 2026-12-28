import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
import '../config/app_release_config.dart';
import 'update_fetcher.dart';

class ReleaseFeature {
  const ReleaseFeature({
    required this.title,
    this.description = '',
    this.platform = 'all',
  });

  final String title;
  final String description;
  final String platform;

  bool appliesTo({required bool isDesktop}) {
    if (platform == 'all') return true;
    return isDesktop ? platform == 'windows' : platform == 'android';
  }

  factory ReleaseFeature.fromDynamic(dynamic raw) {
    if (raw is String) {
      return ReleaseFeature(title: raw.trim());
    }
    if (raw is Map) {
      final p = (raw['platform'] ?? 'all').toString().toLowerCase();
      return ReleaseFeature(
        title: (raw['title'] ?? '').toString().trim(),
        description: (raw['description'] ?? '').toString().trim(),
        platform: (p == 'android' || p == 'windows') ? p : 'all',
      );
    }
    return const ReleaseFeature(title: '');
  }
}

class RemoteReleaseInfo {
  const RemoteReleaseInfo({
    required this.version,
    this.build,
    this.title,
    this.summary,
    this.releasedAt,
    this.features = const [],
    this.androidUrl,
    this.windowsUrl,
    this.releasePageUrl,
  });

  final String version;
  final int? build;
  final String? title;
  final String? summary;
  final String? releasedAt;
  final List<ReleaseFeature> features;
  final String? androidUrl;
  final String? windowsUrl;
  final String? releasePageUrl;

  String? downloadUrlFor({required bool isDesktop}) {
    final primary = isDesktop ? windowsUrl : androidUrl;
    if (primary != null && primary.startsWith('https://')) return primary;
    if (releasePageUrl != null && releasePageUrl!.startsWith('https://')) {
      return releasePageUrl;
    }
    return null;
  }

  List<ReleaseFeature> featuresFor({required bool isDesktop}) {
    final filtered =
        features.where((f) => f.title.isNotEmpty && f.appliesTo(isDesktop: isDesktop)).toList();
    return filtered.isNotEmpty
        ? filtered
        : features.where((f) => f.title.isNotEmpty).toList();
  }

  static RemoteReleaseInfo? tryParse(String rawJson) {
    try {
      final decoded = jsonDecode(rawJson);
      if (decoded is! Map) return null;
      final versionRaw = (decoded['version'] ?? '').toString().trim();
      final version = versionRaw.replaceFirst(RegExp(r'^v', caseSensitive: false), '');
      if (version.isEmpty) return null;

      final buildNum = int.tryParse((decoded['build'] ?? '').toString());
      final rawFeatures = decoded['features'];
      final features = <ReleaseFeature>[];
      if (rawFeatures is List) {
        for (final item in rawFeatures) {
          final parsed = ReleaseFeature.fromDynamic(item);
          if (parsed.title.isNotEmpty) features.add(parsed);
        }
      }

      final androidMap = decoded['android'];
      final windowsMap = decoded['windows'];
      String? pickUrl(dynamic obj, String fallbackKey) {
        if (obj is Map && obj['url'] != null) {
          final u = obj['url'].toString().trim();
          if (u.startsWith('https://')) return u;
        }
        final fb = decoded[fallbackKey]?.toString().trim();
        if (fb != null && fb.startsWith('https://')) return fb;
        return null;
      }

      final pageUrl = decoded['releasePageUrl']?.toString().trim();
      return RemoteReleaseInfo(
        version: version,
        build: buildNum,
        title: decoded['title']?.toString().trim(),
        summary: decoded['summary']?.toString().trim(),
        releasedAt: decoded['releasedAt']?.toString().trim(),
        features: features,
        androidUrl: pickUrl(androidMap, 'android_url'),
        windowsUrl: pickUrl(windowsMap, 'windows_url'),
        releasePageUrl:
            (pageUrl != null && pageUrl.startsWith('https://')) ? pageUrl : null,
      );
    } catch (_) {
      return null;
    }
  }
}

class WhatsNewPayload {
  const WhatsNewPayload({
    required this.version,
    required this.title,
    required this.summary,
    required this.features,
  });

  final String version;
  final String title;
  final String summary;
  final List<ReleaseFeature> features;
}

class AppUpdateService {
  AppUpdateService({
    SharedPreferencesAsync? prefs,
    Future<String?> Function(String url)? fetcher,
  })  : _prefsOverride = prefs,
        _fetcher = fetcher ?? fetchReleaseJson;

  static const _lastSeenReleaseKey = 'last_seen_release.v1';
  static const _dismissedRemoteKey = 'dismissed_remote_release.v1';

  final SharedPreferencesAsync? _prefsOverride;
  SharedPreferencesAsync? _cachedPrefs;
  final Future<String?> Function(String url) _fetcher;

  SharedPreferencesAsync? _resolvePrefs() {
    if (_prefsOverride != null) return _prefsOverride;
    if (_cachedPrefs != null) return _cachedPrefs;
    try {
      _cachedPrefs = SharedPreferencesAsync();
      return _cachedPrefs;
    } catch (_) {
      return null;
    }
  }

  /// Returns `true` if `remoteVersion (+remoteBuild)` is strictly newer than
  /// `currentVersion (+currentBuild)`.
  static bool isNewerVersion({
    required String remoteVersion,
    int? remoteBuild,
    String currentVersion = AppReleaseConfig.currentVersion,
    int currentBuild = AppReleaseConfig.currentBuild,
  }) {
    final rParts = _parseSemver(remoteVersion);
    final cParts = _parseSemver(currentVersion);
    for (var i = 0; i < 3; i++) {
      if (rParts[i] > cParts[i]) return true;
      if (rParts[i] < cParts[i]) return false;
    }
    if (remoteBuild != null && remoteBuild > currentBuild) {
      return true;
    }
    return false;
  }

  static List<int> _parseSemver(String raw) {
    final clean = raw.replaceFirst(RegExp(r'^v', caseSensitive: false), '').split('+').first;
    final parts = clean.split('.');
    return List<int>.generate(3, (i) {
      if (i >= parts.length) return 0;
      final digits = parts[i].replaceAll(RegExp(r'[^0-9]'), '');
      return int.tryParse(digits) ?? 0;
    });
  }

  /// Checks whether the user just launched a newly updated version and returns
  /// the "What's New" payload to display once.
  Future<WhatsNewPayload?> getPendingWhatsNew({required bool isDesktop}) async {
    try {
      final prefs = _resolvePrefs();
      if (prefs == null) return null;
      final seen = await prefs.getString(_lastSeenReleaseKey);
      final currentTag = AppReleaseConfig.versionTag;
      if (seen == currentTag) return null;

      final bundled = AppReleaseConfig.bundledFeatures
          .map((m) => ReleaseFeature.fromDynamic(m))
          .where((f) => f.title.isNotEmpty && f.appliesTo(isDesktop: isDesktop))
          .toList();

      return WhatsNewPayload(
        version: AppReleaseConfig.currentVersion,
        title: AppReleaseConfig.bundledTitle,
        summary: AppReleaseConfig.bundledSummary,
        features: bundled,
      );
    } catch (_) {
      return null;
    }
  }

  Future<void> markWhatsNewSeen() async {
    try {
      final prefs = _resolvePrefs();
      if (prefs == null) return;
      await prefs.setString(_lastSeenReleaseKey, AppReleaseConfig.versionTag);
    } catch (_) {}
  }

  /// Checks the remote manifest (`latest.json`) and returns release details
  /// if a newer version is available.
  Future<RemoteReleaseInfo?> checkForUpdate({
    bool ignoreDismissed = false,
    String? feedUrl,
  }) async {
    final raw = await _fetcher(feedUrl ?? AppReleaseConfig.releaseFeedUrl);
    if (raw == null) return null;
    final remote = RemoteReleaseInfo.tryParse(raw);
    if (remote == null) return null;

    final newer = isNewerVersion(
      remoteVersion: remote.version,
      remoteBuild: remote.build,
    );
    if (!newer) return null;

    if (!ignoreDismissed) {
      try {
        final prefs = _resolvePrefs();
        final dismissed = prefs == null ? null : await prefs.getString(_dismissedRemoteKey);
        final remoteTag = '${remote.version}+${remote.build ?? 0}';
        if (dismissed == remoteTag) return null;
      } catch (_) {}
    }

    return remote;
  }

  Future<void> dismissRemoteVersion(RemoteReleaseInfo remote) async {
    try {
      final prefs = _resolvePrefs();
      if (prefs == null) return;
      final remoteTag = '${remote.version}+${remote.build ?? 0}';
      await prefs.setString(_dismissedRemoteKey, remoteTag);
    } catch (_) {}
  }
}
