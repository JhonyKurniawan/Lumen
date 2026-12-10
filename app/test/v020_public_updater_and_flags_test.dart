import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:lumen_app/config/app_config.dart';
import 'package:lumen_app/main.dart';
import 'package:lumen_app/platform/android_platform.dart';
import 'package:lumen_app/platform/public_updater.dart';
import 'package:lumen_app/screens/data_about_settings_section.dart';
import 'package:lumen_app/screens/hub_settings_section.dart';
import 'package:lumen_app/src/rust/api/dto.dart';
import 'package:lumen_app/state/app_controller.dart';
import 'package:lumen_app/state/lumen_backend.dart';
import 'package:lumen_app/theme/lumen_theme.dart';
import 'package:lumen_app/widgets/public_update_dialog.dart';

import 'hub_stub_mixin.dart';

class _RealHttpOverrides extends HttpOverrides {}

class _UpdaterTestBackend with HubBackendStub implements LumenBackend {
  final Map<String, String> _settings = {
    'theme': 'light',
    'hub_enabled': 'true',
  };

  @override
  String coreVersion() => 'Lumen Core v0.2.0';
  @override
  Future<void> initCore(String appDir) async {}
  @override
  Future<List<RepoDto>> listRepos() async => const [];
  @override
  Future<RepoDto> addRepo(String url) async =>
      RepoDto(url: url, name: 'Repo', publicKey: '00');
  @override
  Future<List<AvailableExtensionDto>> listAvailableExtensions() async =>
      const [];
  @override
  Future<List<InstalledExtensionDto>> listInstalledExtensions() async =>
      const [];
  @override
  Future<InstalledExtensionDto> installExtension(String extId) =>
      throw UnimplementedError();
  @override
  Future<void> uninstallExtension(String extId) async {}
  @override
  Future<void> setExtensionEnabled(String extId, bool enabled) async {}
  @override
  Future<void> setExtensionSetting(
    String extId,
    String key,
    String value,
  ) async {}
  @override
  Future<List<HomeSectionDto>> extHome(String extId, int page) async =>
      const [];
  @override
  Future<MediaPageDto> extPopular(String extId, int page) async =>
      const MediaPageDto(items: [], hasNext: false);
  @override
  Future<MediaPageDto> extLatest(String extId, int page) async =>
      const MediaPageDto(items: [], hasNext: false);
  @override
  Future<MediaPageDto> extSearch(String extId, String query, int page) async =>
      const MediaPageDto(items: [], hasNext: false);
  @override
  Future<List<GlobalSearchGroupDto>> searchGlobal(
    String kind,
    String query,
  ) async =>
      const [];
  @override
  Future<MediaDetailsDto> extDetails(String extId, String mediaId) =>
      throw UnimplementedError();
  @override
  Future<List<EpisodeDto>> extEpisodes(String extId, String mediaId) async =>
      const [];
  @override
  Future<List<MediaRefDto>> extRelated(String extId, String mediaId) async =>
      const [];
  @override
  Future<List<ScheduleDayDto>> extSchedule(String extId) async => const [];
  @override
  Future<LibraryViewDto> getLibrary({
    required String kind,
    required String categoryMode,
    int? categoryId,
    required String sort,
    required String downloadFilter,
    String? sourceFilter,
  }) async =>
      const LibraryViewDto(
        items: [],
        categories: [],
        hasVirtualFavorites: false,
      );
  @override
  Future<List<CategoryDto>> listCategories(String kind) async => const [];
  @override
  Future<CategoryDto> createCategory(String kind, String name) async =>
      CategoryDto(id: 1, kind: kind, name: name, sortOrder: 0);
  @override
  Future<void> renameCategory(int categoryId, String newName) async {}
  @override
  Future<void> deleteCategory(int categoryId) async {}
  @override
  Future<int> addToLibrary(MediaRefDto media, List<int> categoryIds) async => 1;
  @override
  Future<void> setMediaCategories(
    String sourceId,
    String remoteId,
    List<int> categoryIds,
  ) async {}
  @override
  Future<List<int>?> getMediaLibraryCategories(
    String sourceId,
    String remoteId,
  ) async =>
      const [];
  @override
  Future<void> removeFromLibrary(
    String sourceId,
    String remoteId, {
    required bool deleteFiles,
  }) async {}
  @override
  Future<List<ContinueWatchingDto>> getContinueWatching(String kind) async =>
      const [];
  @override
  Future<List<HistoryEntryDto>> getLocalHistory(String kind, int page) async =>
      const [];
  @override
  Future<Map<String, String>> getAllSettings() async => Map.of(_settings);
  @override
  Future<void> setSetting(String key, String value) async {
    _settings[key] = value;
  }

  @override
  Future<String?> cacheCoverImage(String url) async => null;
  @override
  Future<PlaybackResolutionDto> resolvePlayback(
    MediaRefDto media,
    EpisodeDto episode,
  ) async =>
      const PlaybackResolutionDto(
        origin: 'online',
        sources: [],
        resumePositionMs: 0,
        durationMs: 0,
      );
  @override
  Future<void> saveProgress(
    MediaRefDto media,
    EpisodeDto episode,
    int positionMs,
    int durationMs,
  ) async {}
  @override
  Future<void> saveSkipMark(
    String sourceId,
    String remoteId, {
    int? introStartMs,
    int? introEndMs,
    int? outroStartMs,
  }) async {}
  @override
  Future<DownloadItemDto> enqueueDownload(
    MediaRefDto media,
    EpisodeDto episode, {
    String? quality,
    String? server,
    String? targetOverride,
  }) =>
      throw UnimplementedError();
  @override
  Future<List<DownloadItemDto>> listDownloads({String? kind}) async => const [];
  @override
  Future<void> pauseDownload(int downloadId) async {}
  @override
  Future<void> resumeDownload(int downloadId) async {}
  @override
  Future<void> cancelDownload(int downloadId) async {}
  @override
  Future<List<String>> getDownloadedEpisodes(
    String sourceId,
    String remoteId,
  ) async =>
      const [];
  @override
  Future<bool> hasDownloadedFiles(String sourceId, String remoteId) async =>
      false;
  @override
  Future<int> runAutoDeleteNow() async => 0;

  @override
  Future<HubOverviewDto> hubOverview() async => const HubOverviewDto(
        deviceId: 'dev-1',
        serverRunning: false,
        serverPeerCount: 0,
        pairedConnected: true,
        pairedPcName: 'PC Rumah',
        pairedHost: '192.168.0.10',
        pairedPort: 41777,
        pairedReachable: true,
        waitingPcCount: 0,
      );
}

const _sampleManifestJson = '''
{
  "version_name": "0.3.0",
  "notes": "Pembaruan besar v0.3.0",
  "windows": {
    "filename": "Lumen-Setup-0.3.0-x64.exe",
    "url": "https://github.com/JhonyKurniawan/Lumen/releases/download/v0.3.0/Lumen-Setup-0.3.0-x64.exe",
    "sha256": "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa",
    "size_bytes": 52428800
  },
  "android": {
    "arm64-v8a": {
      "filename": "Lumen-0.3.0-android-arm64-v8a.apk",
      "url": "https://github.com/JhonyKurniawan/Lumen/releases/download/v0.3.0/Lumen-0.3.0-android-arm64-v8a.apk",
      "sha256": "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb",
      "size_bytes": 46137344,
      "version_code": 2030
    }
  }
}
''';

void main() {
  test('compareSemver orders versions accurately across prefixes and build suffixes', () {
    expect(compareSemver('0.2.0', '0.1.18'), greaterThan(0));
    expect(compareSemver('v0.2.0', '0.2.0'), 0);
    expect(compareSemver('0.2.0+20', '0.2.0'), 0);
    expect(compareSemver('1.0.0', '0.9.99'), greaterThan(0));
    expect(compareSemver('0.1.9', '0.2.0'), lessThan(0));
  });

  test('PublicUpdater.checkLatestUpdate detects Windows & Android updates and skips same/older', () async {
    final winUpdate = await PublicUpdater.checkLatestUpdate(
      fetchText: (_) async => _sampleManifestJson,
      currentVersionOverride: '0.2.0',
      isWindowsOverride: true,
      isAndroidOverride: false,
    );
    expect(winUpdate, isNotNull);
    expect(winUpdate!.latestVersion, '0.3.0');
    expect(winUpdate.isWindows, isTrue);
    expect(winUpdate.artifact.filename, 'Lumen-Setup-0.3.0-x64.exe');

    final winSame = await PublicUpdater.checkLatestUpdate(
      fetchText: (_) async => _sampleManifestJson,
      currentVersionOverride: '0.3.0',
      isWindowsOverride: true,
      isAndroidOverride: false,
    );
    expect(winSame, isNull);

    final androidUpdate = await PublicUpdater.checkLatestUpdate(
      fetchText: (_) async => _sampleManifestJson,
      isWindowsOverride: false,
      isAndroidOverride: true,
      androidInfoLoader: () async => const AndroidAppBuildInfo(
        versionName: '0.2.0',
        versionCode: 2020,
        abi: 'arm64-v8a',
        apkSha256: '1111',
      ),
    );
    expect(androidUpdate, isNotNull);
    expect(androidUpdate!.isWindows, isFalse);
    expect(androidUpdate.artifact.versionCode, 2030);

    final androidSameSha = await PublicUpdater.checkLatestUpdate(
      fetchText: (_) async => _sampleManifestJson,
      isWindowsOverride: false,
      isAndroidOverride: true,
      androidInfoLoader: () async => const AndroidAppBuildInfo(
        versionName: '0.2.0',
        versionCode: 2020,
        abi: 'arm64-v8a',
        apkSha256:
            'bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb',
      ),
    );
    expect(androidSameSha, isNull);
  });

  test('PublicUpdater.downloadArtifact verifies SHA-256 and deletes tampered downloads', () async {
    await HttpOverrides.runWithHttpOverrides(() async {
      final payload =
          utf8.encode('Lumen installer binary test payload 1234567890');
      final goodHash = sha256.convert(payload).toString();
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));

      server.listen((req) {
        req.response.statusCode = HttpStatus.ok;
        req.response.headers.contentLength = payload.length;
        req.response.add(payload);
        req.response.close();
      });

      final tmpDir = await Directory.systemTemp.createTemp('lumen_upd_test_');
      addTearDown(() async {
        if (tmpDir.existsSync()) await tmpDir.delete(recursive: true);
      });

      var progressCalls = 0;
      final goodPath = await PublicUpdater.downloadArtifact(
        PublicReleaseArtifact(
          filename: 'Lumen-Setup-0.3.0-x64.exe',
          url: 'http://127.0.0.1:${server.port}/installer.exe',
          sha256: goodHash,
          sizeBytes: payload.length,
        ),
        targetDir: tmpDir,
        onProgress: (received, total) {
          if (received > 0 && total == payload.length) progressCalls++;
        },
      );
      expect(File(goodPath).existsSync(), isTrue);
      expect(progressCalls, greaterThan(0));

      await expectLater(
        PublicUpdater.downloadArtifact(
          PublicReleaseArtifact(
            filename: 'tampered.exe',
            url: 'http://127.0.0.1:${server.port}/tampered.exe',
            sha256: 'deadbeef' * 8,
            sizeBytes: payload.length,
          ),
          targetDir: tmpDir,
        ),
        throwsA(isA<FormatException>()),
      );
      expect(
        File('${tmpDir.path}${Platform.pathSeparator}tampered.exe')
            .existsSync(),
        isFalse,
      );
    }, _RealHttpOverrides());
  });

  testWidgets(
      'PublicUpdateCoordinator downloads Windows installer, launches it, and exits cleanly',
      (tester) async {
    PublicUpdateCoordinator.resetForTest();
    final ctrl = AppController(backend: _UpdaterTestBackend());
    await ctrl.bootstrap();

    await tester.pumpWidget(LumenApp(controller: ctrl));
    await tester.pumpAndSettle();

    final launchedPaths = <String>[];
    var exited = false;
    final ctx = tester.element(find.byType(Scaffold).first);

    final fut = PublicUpdateCoordinator.checkAndPrompt(
      context: ctx,
      manual: true,
      checker: () async => const PendingPublicUpdate(
        currentVersion: '0.2.0',
        latestVersion: '0.3.0',
        notes: 'Perbaikan performa & auto-update',
        artifact: PublicReleaseArtifact(
          filename: 'Lumen-Setup-0.3.0-x64.exe',
          url: 'https://example.invalid/Lumen-Setup-0.3.0-x64.exe',
          sha256: 'abcd',
          sizeBytes: 50 * 1024 * 1024,
        ),
        platformLabel: 'Windows x64',
        isWindows: true,
      ),
      downloader: (artifact, {onProgress}) async {
        onProgress?.call(artifact.sizeBytes, artifact.sizeBytes);
        return r'C:\Temp\Lumen-Setup-0.3.0-x64.exe';
      },
      windowsInstaller: (exePath) async {
        launchedPaths.add(exePath);
      },
      exitApp: () {
        exited = true;
      },
    );
    await tester.pumpAndSettle();

    expect(find.text('Pembaruan Lumen tersedia'), findsOneWidget);
    expect(find.textContaining('v0.3.0'), findsOneWidget);
    expect(find.text('Perbaikan performa & auto-update'), findsOneWidget);

    await tester.tap(find.text('Unduh & pasang'));
    await tester.pumpAndSettle();
    await fut;

    expect(launchedPaths, [r'C:\Temp\Lumen-Setup-0.3.0-x64.exe']);
    expect(exited, isTrue);
  });

  testWidgets(
      'Public builds expose Cek pembaruan in Tentang and hide PC Hub dev APK update button',
      (tester) async {
    expect(kEnableDevHubUpdate, isFalse);

    final ctrl = AppController(backend: _UpdaterTestBackend());
    await ctrl.bootstrap();

    await tester.pumpWidget(
      MaterialApp(
        theme: LumenTheme.light(),
        home: Scaffold(
          body: SingleChildScrollView(
            child: Column(
              children: [
                HubSettingsSection(controller: ctrl),
                DataAboutSettingsSection(controller: ctrl),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('about_check_update_btn')), findsOneWidget);
    expect(find.textContaining('v$kAppVersion'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('hub_dev_check_update_btn')),
      findsNothing,
    );
  });
}
