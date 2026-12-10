import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:lumen_app/player/player_screen.dart';
import 'package:lumen_app/screens/detail_screen.dart';
import 'package:lumen_app/screens/settings_screen.dart';
import 'package:lumen_app/src/rust/api/dto.dart';
import 'package:lumen_app/state/app_controller.dart';
import 'package:lumen_app/state/lumen_backend.dart';
import 'package:lumen_app/theme/lumen_theme.dart';

import 'hub_stub_mixin.dart';

class _EpisodeProgressTestBackend with HubBackendStub implements LumenBackend {
  final Map<String, String> settingsMap = {
    'theme': 'light',
    'player_complete_threshold': '90',
  };
  List<EpisodeDto> episodes = const [];
  List<EpisodeProgressDto> progressList = const [];
  MediaDetailsDto? details;

  @override
  String coreVersion() => 'lumen-core 0.1.11';
  @override
  Future<void> initCore(String appDir) async {}
  @override
  Future<List<RepoDto>> listRepos() async => const [];
  @override
  Future<RepoDto> addRepo(String url) async =>
      throw UnimplementedError('unused');
  @override
  Future<List<AvailableExtensionDto>> listAvailableExtensions() async =>
      const [];
  @override
  Future<List<InstalledExtensionDto>> listInstalledExtensions() async =>
      const [];
  @override
  Future<InstalledExtensionDto> installExtension(String extId) async =>
      throw UnimplementedError('unused');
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
  Future<MediaDetailsDto> extDetails(String extId, String mediaId) async =>
      details!;
  @override
  Future<List<EpisodeDto>> extEpisodes(String extId, String mediaId) async =>
      episodes;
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
      throw UnimplementedError('unused');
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
      null;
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
  Future<List<EpisodeProgressDto>> getMediaEpisodeProgress(
    String sourceId,
    String remoteId,
  ) async =>
      progressList;
  @override
  Future<List<HistoryEntryDto>> getLocalHistory(String kind, int page) async =>
      const [];
  @override
  Future<Map<String, String>> getAllSettings() async => Map.of(settingsMap);
  @override
  Future<void> setSetting(String key, String value) async {
    settingsMap[key] = value;
  }

  @override
  Future<String?> cacheCoverImage(String url) async => null;
  @override
  Future<PlaybackResolutionDto> resolvePlayback(
    MediaRefDto media,
    EpisodeDto episode,
  ) async =>
      throw UnimplementedError('unused');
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
  }) async =>
      throw UnimplementedError('unused');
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
}

void main() {
  testWidgets(
    'Anime DetailScreen defaults newest-first, shows progress bars & Selesai, and launches chronological playback',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(375, 812));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final backend = _EpisodeProgressTestBackend();
      const animeRef = MediaRefDto(
        sourceId: 'otakudesu',
        id: 'frieren',
        kind: 'anime',
        title: 'Sousou no Frieren',
        url: 'https://otakudesu.blog/anime/frieren',
      );
      backend.details = const MediaDetailsDto(
        reference: animeRef,
        synopsis: 'Kisah perjalanan penyihir elf.',
        genres: ['Fantasy', 'Adventure'],
        status: 'Ongoing',
        year: 2024,
      );
      backend.episodes = const [
        EpisodeDto(id: 'ep-1', number: 1, title: 'Akhir Perjalanan'),
        EpisodeDto(id: 'ep-2', number: 2, title: 'Tidak Harus Sihir'),
        EpisodeDto(id: 'ep-3', number: 3, title: 'Sihir Pembunuh'),
      ];
      backend.progressList = const [
        EpisodeProgressDto(
          episodeId: 'ep-1',
          positionMs: 864000, // 14:24 / 24:00 = 60%
          durationMs: 1440000,
          progressPercent: 60,
          completed: true,
        ),
        EpisodeProgressDto(
          episodeId: 'ep-2',
          positionMs: 360000, // 06:00 / 24:00 = 25%
          durationMs: 1440000,
          progressPercent: 25,
          completed: false,
        ),
      ];

      final controller = AppController(backend: backend);
      PlayerLaunchRequest? launched;

      await tester.pumpWidget(
        MaterialApp(
          theme: LumenTheme.light(),
          home: Scaffold(
            body: DetailScreen(
              controller: controller,
              media: animeRef,
              onBack: () {},
              onPlay: (req) => launched = req,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Default order: newest on top (Episode 3 above Episode 2 above Episode 1).
      final yEp3 = tester.getTopLeft(find.text('Episode 3')).dy;
      final yEp2 = tester.getTopLeft(find.text('Episode 2')).dy;
      final yEp1 = tester.getTopLeft(find.text('Episode 1')).dy;
      expect(yEp3, lessThan(yEp2));
      expect(yEp2, lessThan(yEp1));

      // Progress text, bars, completed badge, and smart CTA.
      expect(find.text('14:24 / 24:00 · 60%'), findsOneWidget);
      expect(find.text('06:00 / 24:00 · 25%'), findsOneWidget);
      expect(find.text('Selesai'), findsOneWidget);
      expect(find.text('1 selesai'), findsOneWidget);
      expect(find.text('Lanjutkan Ep 2'), findsOneWidget);
      expect(find.byKey(const ValueKey('episode_progress_bar_ep-1')), findsOneWidget);
      expect(find.byKey(const ValueKey('episode_progress_bar_ep-2')), findsOneWidget);

      // Tapping Episode 1 in newest-first view MUST still launch chronological [Ep 1, Ep 2, Ep 3]
      // with initialEpisodeIndex == 0 so Auto-Next advances forward to Episode 2!
      await tester.ensureVisible(find.text('Episode 1'));
      await tester.tap(find.text('Episode 1'));
      await tester.pump();
      expect(launched, isNotNull);
      expect(launched!.episodes.map((e) => e.id).toList(), ['ep-1', 'ep-2', 'ep-3']);
      expect(launched!.initialEpisodeIndex, 0);

      // Toggle sort to Terlama -> Episode 1 moves above Episode 3.
      await tester.ensureVisible(find.byKey(const ValueKey('episode_sort_toggle')));
      await tester.tap(find.byKey(const ValueKey('episode_sort_toggle')));
      await tester.pumpAndSettle();
      expect(find.text('Terlama'), findsOneWidget);
      expect(
        tester.getTopLeft(find.text('Episode 1')).dy,
        lessThan(tester.getTopLeft(find.text('Episode 3')).dy),
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Single-item Film DetailScreen renders watched duration, progress bar, and Selesai badge at 375px',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(375, 812));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final backend = _EpisodeProgressTestBackend();
      const filmRef = MediaRefDto(
        sourceId: 'ngefilm21',
        id: 'dune-2',
        kind: 'film',
        title: 'Dune: Part Two',
        url: 'https://ngefilm21.test/dune-2',
      );
      backend.details = const MediaDetailsDto(
        reference: filmRef,
        synopsis: 'Film fiksi ilmiah epik.',
        genres: ['Sci-Fi'],
        year: 2024,
      );
      backend.episodes = const [
        EpisodeDto(id: 'dune-2', number: 1, title: 'Dune: Part Two'),
      ];
      backend.progressList = const [
        EpisodeProgressDto(
          episodeId: 'dune-2',
          positionMs: 4320000, // 1:12:00 / 2:00:00 = 60%
          durationMs: 7200000,
          progressPercent: 60,
          completed: true,
        ),
      ];

      final controller = AppController(backend: backend);
      await tester.pumpWidget(
        MaterialApp(
          theme: LumenTheme.light(),
          home: Scaffold(
            body: DetailScreen(
              controller: controller,
              media: filmRef,
              onBack: () {},
              onPlay: (_) {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('film_progress_card')), findsOneWidget);
      expect(find.byKey(const ValueKey('film_progress_bar')), findsOneWidget);
      expect(find.text('1:12:00 / 2:00:00 · 60%'), findsOneWidget);
      expect(find.text('Selesai'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'SettingsScreen shows Anime & Film auto-complete threshold dropdown at 375px and persists value',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(375, 812));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final backend = _EpisodeProgressTestBackend();
      final controller = AppController(backend: backend);
      await controller.bootstrap();

      await tester.pumpWidget(
        MaterialApp(
          theme: LumenTheme.light(),
          home: Scaffold(body: SettingsScreen(controller: controller)),
        ),
      );
      await tester.pumpAndSettle();

      final dropdownFinder =
          find.byKey(const ValueKey('player_complete_threshold_dropdown'));
      await tester.scrollUntilVisible(
        dropdownFinder,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();

      expect(find.text('Tandai selesai otomatis (Anime & Film)'), findsOneWidget);
      expect(dropdownFinder, findsOneWidget);

      await tester.tap(dropdownFinder);
      await tester.pumpAndSettle();
      await tester.tap(find.text('60%').last);
      await tester.pumpAndSettle();

      expect(backend.settingsMap['player_complete_threshold'], '60');
      expect(controller.settings['player_complete_threshold'], '60');
      expect(tester.takeException(), isNull);
    },
  );
}
