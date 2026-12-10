import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:lumen_app/screens/library_screen.dart';
import 'package:lumen_app/screens/settings_screen.dart';
import 'package:lumen_app/src/rust/api/dto.dart';
import 'package:lumen_app/state/app_controller.dart';
import 'package:lumen_app/state/lumen_backend.dart';
import 'package:lumen_app/theme/lumen_theme.dart';
import 'package:lumen_app/widgets/download_gate.dart';
import 'package:lumen_app/widgets/lumen_controls.dart';
import 'package:lumen_app/widgets/media_cards.dart';

import 'hub_stub_mixin.dart';

class _V0117FakeBackend with HubBackendStub implements LumenBackend {
  final Map<String, String> settings = {
    'theme': 'light',
    'library_view': 'grid',
    'last_kind': 'anime',
    'dl_where_lan': 'ask',
    'dl_where_away': 'queue',
    'hub_close_to_tray': 'false',
  };

  bool serverRunning = false;
  int autostartQueries = 0;
  String? lastTargetOverride;

  @override
  String coreVersion() => 'Lumen Core v0.2.1';
  @override
  Future<void> initCore(String appDir) async {}
  @override
  Future<List<RepoDto>> listRepos() async => const [];
  @override
  Future<RepoDto> addRepo(String url) => throw UnimplementedError();
  @override
  Future<List<AvailableExtensionDto>> listAvailableExtensions() async =>
      const [];
  @override
  Future<List<InstalledExtensionDto>> listInstalledExtensions() async => const [
        InstalledExtensionDto(
          id: 'otakudesu',
          name: 'Otakudesu',
          version: '0.1.0',
          kinds: ['anime'],
          abiVersion: 1,
          enabled: true,
          settings: {},
          health: 'healthy',
        ),
      ];
  @override
  Future<InstalledExtensionDto> installExtension(String extId) =>
      throw UnimplementedError();
  @override
  Future<void> uninstallExtension(String extId) async {}
  @override
  Future<void> setExtensionEnabled(String extId, bool enabled) async {}
  @override
  Future<void> setExtensionSetting(String extId, String k, String v) async {}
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
  Future<MediaPageDto> extSearch(String extId, String q, int page) async =>
      const MediaPageDto(items: [], hasNext: false);
  @override
  Future<List<FilterDefDto>> extFilters(String extId) async => const [];
  @override
  Future<MediaPageDto> extSearchFiltered(
    String extId,
    String query,
    Map<String, String> filters,
    int page,
  ) async =>
      const MediaPageDto(items: [], hasNext: false);
  @override
  Future<List<GlobalSearchGroupDto>> searchGlobal(String k, String q) async =>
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
  Future<CategoryDto> createCategory(String kind, String name) =>
      throw UnimplementedError();
  @override
  Future<void> renameCategory(int categoryId, String newName) async {}
  @override
  Future<void> reorderCategories(String kind, List<int> orderedIds) async {}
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
  Future<List<String>> listLibraryKeys() async => const [];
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
  Future<Map<String, String>> getAllSettings() async => Map.of(settings);
  @override
  Future<void> setSetting(String key, String value) async {
    settings[key] = value;
  }

  @override
  Future<String?> cacheCoverImage(String url) async => null;
  @override
  Future<PlaybackResolutionDto> resolvePlayback(
    MediaRefDto media,
    EpisodeDto episode,
  ) =>
      throw UnimplementedError();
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
  }) async {
    lastTargetOverride = targetOverride;
    return DownloadItemDto(
      id: 1,
      media: media,
      episodeId: episode.id,
      episodeNumber: episode.number,
      location: 'hp',
      state: 'queued',
      bytesDone: 0,
      createdAt: 1000,
    );
  }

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
  Future<HubOverviewDto> hubOverview() async => HubOverviewDto(
        deviceId: 'dev-01',
        serverRunning: serverRunning,
        serverHost: serverRunning ? '192.168.1.5' : null,
        serverPort: serverRunning ? 41777 : null,
        serverPcName: serverRunning ? 'PC Rumah' : null,
        serverPeerCount: 0,
        pairedConnected: false,
        pairedReachable: false,
        waitingPcCount: 0,
      );

  @override
  Future<bool> getWindowsAutostart() async {
    autostartQueries++;
    return false;
  }
}

void main() {
  testWidgets(
    'MediaPosterCard, MediaListTile, LumenPanel, and LibraryScreen isolate InkWell inside local Material & ClipRect so hover never bleeds over top bar',
    (tester) async {
      const sampleMedia = MediaRefDto(
        sourceId: 'otakudesu',
        id: 'frieren',
        kind: 'anime',
        title: 'Sousou no Frieren',
        url: 'https://otakudesu.test/frieren',
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: LumenTheme.light(),
          home: Scaffold(
            body: Column(
              children: [
                SizedBox(
                  width: 160,
                  child: MediaPosterCard(
                    media: sampleMedia,
                    meta: 'otakudesu',
                    onTap: () {},
                  ),
                ),
                MediaListTile(
                  media: sampleMedia,
                  subtitle: 'otakudesu',
                  onTap: () {},
                ),
                const LumenPanel(children: [Text('Row')]),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // MediaPosterCard wraps its InkWell in a local Material with transparent hoverColor.
      final posterInkFinder = find.descendant(
        of: find.byType(MediaPosterCard),
        matching: find.byType(InkWell),
      );
      expect(posterInkFinder, findsOneWidget);
      expect(tester.widget<InkWell>(posterInkFinder).hoverColor, Colors.transparent);
      expect(
        find.descendant(
          of: find.byType(MediaPosterCard),
          matching: find.byType(Material),
        ),
        findsOneWidget,
      );

      // MediaListTile wraps its InkWell in a local Material.
      expect(
        find.descendant(
          of: find.byType(MediaListTile),
          matching: find.byType(Material),
        ),
        findsOneWidget,
      );

      // LumenPanel renders a clipped Material surface.
      final panelMat = tester.widget<Material>(
        find.descendant(
          of: find.byType(LumenPanel),
          matching: find.byType(Material),
        ),
      );
      expect(panelMat.clipBehavior, Clip.antiAlias);

      // LibraryScreen clips its scroll area beneath the top header.
      final backend = _V0117FakeBackend();
      final ctrl = AppController(backend: backend);
      await ctrl.bootstrap();
      await tester.pumpWidget(
        MaterialApp(
          theme: LumenTheme.light(),
          home: Scaffold(
            body: LibraryScreen(
              controller: ctrl,
              onOpenMedia: (_) {},
              onOpenBrowse: () {},
              onOpenSearch: () {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('library_scroll_clip')), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'PC Hub & sinkron defaults OFF cleanly, hides Hub download & sync controls until switched ON, and skips autostart query & download target prompt when OFF',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final backend = _V0117FakeBackend();
      final ctrl = AppController(backend: backend);
      await ctrl.bootstrap();

      await tester.pumpWidget(
        MaterialApp(
          theme: LumenTheme.light(),
          home: Scaffold(body: SettingsScreen(controller: ctrl)),
        ),
      );
      await tester.pumpAndSettle();

      // Master switch is OFF by default on fresh installs.
      final hubSwitch = find.byKey(const ValueKey('hub_enabled_switch'));
      expect(hubSwitch, findsOneWidget);
      expect(tester.widget<Switch>(hubSwitch).value, isFalse);

      // Autostart registry query is NOT invoked while PC Hub is OFF.
      expect(backend.autostartQueries, 0);

      // All PC Hub & Hub-download controls are hidden when OFF!
      expect(find.text('Saat satu jaringan dengan PC'), findsNothing);
      expect(find.text('Saat PC tidak terjangkau'), findsNothing);
      expect(find.text('Hubungkan ke PC Hub'), findsNothing);
      expect(find.text('Tampilkan QR'), findsNothing);
      expect(find.text('Tutup ke system tray'), findsNothing);
      expect(find.text('Jalankan saat Windows mulai'), findsNothing);

      // General Download section remains clean and visible.
      expect(find.text('Download'), findsOneWidget);
      expect(find.text('Hapus otomatis setelah ditonton'), findsOneWidget);

      // Toggle PC Hub ON -> reveals Hub controls AND client Hub download routing.
      await tester.tap(hubSwitch);
      await tester.pumpAndSettle();
      expect(backend.settings['hub_enabled'], 'true');
      expect(tester.widget<Switch>(hubSwitch).value, isTrue);
      expect(find.text('Hubungkan ke PC Hub'), findsOneWidget);
      expect(find.text('Saat satu jaringan dengan PC'), findsOneWidget);
      expect(find.text('Saat PC tidak terjangkau'), findsOneWidget);

      // Toggle PC Hub back OFF -> hides all Hub controls again.
      await tester.tap(hubSwitch);
      await tester.pumpAndSettle();
      expect(backend.settings['hub_enabled'], 'false');
      expect(find.text('Hubungkan ke PC Hub'), findsNothing);
      expect(find.text('Saat satu jaringan dengan PC'), findsNothing);
      expect(find.text('Saat PC tidak terjangkau'), findsNothing);

      // When PC Hub is OFF, download gate never asks "Simpan unduhan di mana?"
      // even if a stale hub_paired_host exists in settings.
      await ctrl.updateSetting('hub_paired_host', '192.168.1.5');
      final ctx = tester.element(find.text('Setting'));
      final ok = await startGatedDownload(
        context: ctx,
        controller: ctrl,
        media: const MediaRefDto(
          sourceId: 'otakudesu',
          id: 'frieren',
          kind: 'anime',
          title: 'Frieren',
          url: 'https://otakudesu.test/frieren',
        ),
        episode: const EpisodeDto(id: 'ep-1', number: 1),
      );
      await tester.pumpAndSettle();
      expect(ok, isTrue);
      expect(find.text('Simpan unduhan di mana?'), findsNothing);
      expect(backend.lastTargetOverride, isNull);
      expect(tester.takeException(), isNull);
    },
  );
}
