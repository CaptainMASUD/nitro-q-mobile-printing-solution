/// Single source of truth for NitroQ app version, update feed URL,
/// and bundled "What's New" highlights shown right after an update.
class AppReleaseConfig {
  const AppReleaseConfig._();

  static const String currentVersion = String.fromEnvironment(
    'NITROQ_APP_VERSION',
    defaultValue: '2.0.0',
  );

  static const int currentBuild = int.fromEnvironment(
    'NITROQ_APP_BUILD',
    defaultValue: 2,
  );

  /// Defaults directly to GitHub Releases `latest.json`.
  /// Can be overridden at build time with:
  ///   --dart-define=NITROQ_RELEASE_FEED_URL=https://your-site.vercel.app/api/latest
  static const String releaseFeedUrl = String.fromEnvironment(
    'NITROQ_RELEASE_FEED_URL',
    defaultValue:
        'https://github.com/CaptainMASUD/nitro-q-mobile-printing-solution/releases/latest/download/latest.json',
  );

  static String get versionTag => '$currentVersion+$currentBuild';

  static const String bundledTitle = 'NitroQ v2.0 — Smarter Wireless Printing';
  static const String bundledSummary =
      'Seamless Android & Windows printing with QR pairing, drag-and-drop host control, and synced release updates.';

  static const List<Map<String, String>> bundledFeatures = [
    {
      'title': 'Instant QR + 8-Digit PIN Pairing',
      'description':
          'Pair your Android phone with the Windows Print Host securely in one scan.',
      'platform': 'all',
    },
    {
      'title': 'Built-in Auto-Update & What\'s New',
      'description':
          'Both Android and Windows apps now notify you of new releases and highlight new features right after updating.',
      'platform': 'all',
    },
    {
      'title': 'Drag-and-Drop Windows Host Queue',
      'description':
          'Drop PDF, Word, Excel, or image files directly onto the Windows Desktop Host to print.',
      'platform': 'windows',
    },
    {
      'title': 'Live Printer Discovery & Health Checks',
      'description':
          'Automatically discover nearby Wi-Fi, IPP, and Windows-shared printers with live readiness badges.',
      'platform': 'android',
    },
  ];
}
