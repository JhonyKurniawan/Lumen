/// Current application version shown in Tentang and compared during public updates.
const String kAppVersion = '0.2.0';

/// GitHub repository (`OWNER/REPO`) hosting official Lumen releases.
const String kReleaseRepo = String.fromEnvironment(
  'LUMEN_RELEASE_REPO',
  defaultValue: 'JhonyKurniawan/Lumen',
);

/// Direct URL to the latest `release-manifest.json` published on GitHub Releases.
String get kReleaseManifestUrl =>
    'https://github.com/$kReleaseRepo/releases/latest/download/release-manifest.json';

/// Compile-time flag that enables local PC Hub APK OTA update checks
/// (`--dart-define=LUMEN_DEV_HUB_UPDATE=true`). Always `false` in public releases.
const bool kEnableDevHubUpdate = bool.fromEnvironment(
  'LUMEN_DEV_HUB_UPDATE',
  defaultValue: false,
);
