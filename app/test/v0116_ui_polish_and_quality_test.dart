import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:lumen_app/player/player_controller.dart';
import 'package:lumen_app/player/player_engine.dart';
import 'package:lumen_app/screens/extensions_screen.dart';
import 'package:lumen_app/screens/settings_screen.dart';
import 'package:lumen_app/shell/lumen_shell.dart';
import 'package:lumen_app/shell/navigation_model.dart';
import 'package:lumen_app/src/rust/api/dto.dart';
import 'package:lumen_app/state/app_controller.dart';
import 'package:lumen_app/state/lumen_backend.dart';
import 'package:lumen_app/theme/lumen_theme.dart';
import 'package:lumen_app/widgets/lumen_controls.dart';
import 'package:lumen_app/widgets/lumen_dropdown.dart';
import 'package:lumen_app/widgets/lumen_icons.dart';

import 'hub_stub_mixin.dart';

class _FallbackFakeEngine implements LumenPlayerEngine {
  final _pos = StreamController<Duration>.broadcast();
  final _dur = StreamController<Duration>.broadcast();
  final _play = StreamController<bool>.broadcast();
  final _buf = StreamController<bool>.broadcast();
  final _err = StreamController<String>.broadcast();

  final List<String> openedUris = [];
  final Set<String> failingUris;

  _FallbackFakeEngine({this.failingUris = const {}});

  @override
  Stream<Duration> get positionStream => _pos.stream;
  @override
  Stream<Duration> get durationStream => _dur.stream;
  @override
  Stream<bool> get playingStream => _play.stream;
  @override
  Stream<bool> get bufferingStream => _buf.stream;
  @override
  Stream<String> get errorStream => _err.stream;

  @override
  Duration get position => Duration.zero;
  @override
  Duration get duration => const Duration(minutes: 24);
  @override
  bool get isPlaying => true;
  @override
  double get volume => 100;

  @override
  Future<void> open(
    String uri, {
    Map<String, String> headers = const {},
    Duration? startAt,
    String? httpProxy,
  }) async {
    openedUris.add(uri);
    if (failingUris.contains(uri)) {
      scheduleMicrotask(() {
        if (!_err.isClosed) _err.add('Failed to open $uri');
      });
      return;
    }
    _dur.add(const Duration(minutes: 24));
    _pos.add(const Duration(seconds: 2));
    _play.add(true);
  }

  @override
  Future<void> play() async {}
  @override
  Future<void> pause() async {}
  @override
  Future<void> seek(Duration position) async {}
  @override
  Future<void> setRate(double rate) async {}
  @override
  Future<void> setVolume(double volume0To100) async {}
  @override
  Future<void> setSubtitle(SubtitleDto? subtitle) async {}

  @override
  Widget buildVideoView({
    required double subtitleFontSize,
    required SubtitleStylePreset subtitleStyle,
  }) =>
      const ColoredBox(color: Colors.black);

  @override
  Future<void> dispose() async {
    await _pos.close();
    await _dur.close();
    await _play.close();
    await _buf.close();
    await _err.close();
  }
}

class _V0116FakeBackend with HubBackendStub implements LumenBackend {
  final Map<String, String> settings = {
    'theme': 'dark',
    'library_view': 'grid',
    'last_kind': 'anime',
    'player_auto_next': 'true',
    'player_auto_skip': 'false',
    'player_auto_rotate': 'true',
    'player_default_quality': '1080p',
    'player_complete_threshold': '90',
    'player_speed': '1x',
    'dns_provider': 'system',
  };

  List<InstalledExtensionDto> installed = [
    const InstalledExtensionDto(
      id: 'bilibili',
      name: 'Bilibili',
      version: '0.1.1',
      kinds: ['video'],
      abiVersion: 1,
      enabled: true,
      settings: {'base_url': 'https://www.bilibili.tv/id'},
      health: 'healthy',
    ),
    const InstalledExtensionDto(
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

  List<AvailableExtensionDto> available = const [
    AvailableExtensionDto(
      id: 'bilibili',
      name: 'Bilibili',
      version: '0.1.2',
      kinds: ['video'],
      abiVersion: 1,
      sha256: 'new-sha',
      repoUrl: 'hub://MyPC',
    ),
  ];

  List<VideoSourceDto> playbackSources = const [];
  final List<(String, bool)> enabledCalls = [];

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
      available;
  @override
  Future<List<InstalledExtensionDto>> listInstalledExtensions() async =>
      List.of(installed);
  @override
  Future<InstalledExtensionDto> installExtension(String extId) =>
      throw UnimplementedError();
  @override
  Future<void> uninstallExtension(String extId) async {}

  @override
  Future<void> setExtensionEnabled(String extId, bool enabled) async {
    enabledCalls.add((extId, enabled));
    installed = [
      for (final e in installed)
        if (e.id == extId)
          InstalledExtensionDto(
            id: e.id,
            name: e.name,
            version: e.version,
            kinds: e.kinds,
            abiVersion: e.abiVersion,
            enabled: enabled,
            settings: e.settings,
            health: e.health,
            iconUrl: e.iconUrl,
            sha256: e.sha256,
          )
        else
          e,
    ];
  }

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
      null;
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
  ) async =>
      PlaybackResolutionDto(
        origin: 'online',
        sources: playbackSources,
        resumePositionMs: 0,
        durationMs: 1_440_000,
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
}

VideoSourceDto _src(String url, String server, String? quality) =>
    VideoSourceDto(
      url: url,
      kind: 'mp4',
      server: server,
      quality: quality,
      headers: const {},
      subtitles: const [],
    );

void main() {
  testWidgets(
    'ExtensionsScreen removes inline switch, prevents vertical text collapse with Perbarui, and moves switch into gear settings (mobile 375px & desktop 1280px)',
    (tester) async {
      for (final viewport in const [Size(375, 812), Size(1280, 800)]) {
        tester.view.physicalSize = viewport;
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final backend = _V0116FakeBackend();
        final ctrl = AppController(backend: backend);
        await ctrl.bootstrap();

        await tester.pumpWidget(
          MaterialApp(
            key: ValueKey(viewport),
            theme: LumenTheme.dark(),
            home: Scaffold(body: ExtensionsScreen(controller: ctrl)),
          ),
        );
        await tester.pumpAndSettle();

        // No inline Switch on installed extension rows on either mobile or desktop.
        expect(find.byType(Switch), findsNothing);
        expect(find.text('Perbarui'), findsOneWidget);

        // Title and subtitle stay cleanly single-line (never vertically stacked).
        final titleRect =
            tester.getRect(find.byKey(const ValueKey('ext_title_bilibili')));
        final subRect =
            tester.getRect(find.byKey(const ValueKey('ext_subtitle_bilibili')));
        expect(titleRect.height, lessThan(32));
        expect(subRect.height, lessThan(26));
        expect(titleRect.width, greaterThan(45));

        // Open gear settings and verify enable/disable Switch lives inside.
        await tester.tap(
          find.byKey(const ValueKey('ext_settings_btn_bilibili')),
        );
        await tester.pumpAndSettle();

        final toggleFinder =
            find.byKey(const ValueKey('ext_settings_enabled_switch'));
        expect(toggleFinder, findsOneWidget);
        expect(tester.widget<Switch>(toggleFinder).value, isTrue);

        await tester.tap(toggleFinder);
        await tester.pumpAndSettle();
        expect(backend.enabledCalls, contains(('bilibili', false)));
        expect(tester.widget<Switch>(toggleFinder).value, isFalse);

        await tester.tap(find.text('Batal'));
        await tester.pumpAndSettle();

        expect(find.textContaining('Nonaktif'), findsOneWidget);
        expect(tester.takeException(), isNull);
      }
    },
  );

  testWidgets(
    'LumenSegmentedTabs keeps rounded pill capsule outside scrollable viewport even when middle tab is active',
    (tester) async {
      tester.view.physicalSize = const Size(375, 812);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      var selected = 'latest';
      await tester.pumpWidget(
        MaterialApp(
          theme: LumenTheme.dark(),
          home: Scaffold(
            body: Padding(
              padding: const EdgeInsets.all(16),
              child: Row(
                children: [
                  Flexible(
                    child: StatefulBuilder(
                      builder: (ctx, setState) => LumenSegmentedTabs<String>(
                        options: const [
                          LumenSegmentedOption('popular', 'Populer'),
                          LumenSegmentedOption('latest', 'Episode terbaru'),
                          LumenSegmentedOption('schedule', 'Jadwal (perkiraan)'),
                        ],
                        selected: selected,
                        onSelect: (v) => setState(() => selected = v),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  const SizedBox(width: 96, height: 44),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final capsuleFinder = find.byKey(const ValueKey('segmented_tabs_capsule'));
      final viewportFinder =
          find.byKey(const ValueKey('segmented_tabs_viewport'));
      expect(capsuleFinder, findsOneWidget);
      expect(viewportFinder, findsOneWidget);

      final capsule = tester.widget<Container>(capsuleFinder);
      final deco = capsule.decoration! as BoxDecoration;
      expect(deco.borderRadius, BorderRadius.circular(LumenTokens.radiusPill));

      final clip = tester.widget<ClipRRect>(viewportFinder);
      expect(clip.borderRadius, BorderRadius.circular(LumenTokens.radiusPill));

      // ScrollView is inside the rounded pill capsule, not outside it.
      expect(
        find.descendant(
          of: viewportFinder,
          matching: find.byType(SingleChildScrollView),
        ),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'LumenShell mobile bottom nav pill aligns cleanly behind icon and never overlaps label text',
    (tester) async {
      tester.view.physicalSize = const Size(375, 812);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      var dest = NavDestination.library;
      await tester.pumpWidget(
        MaterialApp(
          theme: LumenTheme.dark(),
          home: StatefulBuilder(
            builder: (ctx, setState) => LumenShell(
              destination: dest,
              libraryKind: ContentKind.anime,
              onSelectDestination: (d) => setState(() => dest = d),
              onSelectLibraryKind: (_) {},
              body: const SizedBox.expand(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final pillBoxFinder =
          find.byKey(const ValueKey('bottom_nav_sliding_pill_box'));
      expect(pillBoxFinder, findsOneWidget);

      final pillRect = tester.getRect(pillBoxFinder);
      final labelRect = tester.getRect(find.text('Library'));

      // Pill sits strictly above the label text with clean separation and full 32px height.
      expect(pillRect.height, closeTo(32.0, 0.5));
      expect(pillRect.bottom, lessThanOrEqualTo(labelRect.top));
      expect(pillRect.bottom, lessThan(812.0));

      // Switch to Ekstensi and verify pill moves cleanly horizontally while keeping exact top/height.
      await tester.tap(find.text('Ekstensi'));
      await tester.pumpAndSettle();
      final nextPillRect = tester.getRect(pillBoxFinder);
      final extLabelRect = tester.getRect(find.text('Ekstensi'));
      expect(nextPillRect.left, greaterThan(pillRect.left));
      expect(nextPillRect.top, closeTo(pillRect.top, 0.5));
      expect(nextPillRect.bottom, lessThanOrEqualTo(extLabelRect.top));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'LumenDropdown renders custom styled menu and SettingsScreen uses zero raw DropdownButton widgets',
    (tester) async {
      tester.view.physicalSize = const Size(375, 812);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final backend = _V0116FakeBackend();
      final ctrl = AppController(backend: backend);
      await ctrl.bootstrap();

      await tester.pumpWidget(
        MaterialApp(
          theme: LumenTheme.light(),
          home: Scaffold(body: SettingsScreen(controller: ctrl)),
        ),
      );
      await tester.pumpAndSettle();

      // All raw Material DropdownButtons have been replaced with LumenDropdown.
      expect(find.byType(DropdownButton<String>), findsNothing);
      expect(find.byType(LumenDropdown<String>), findsWidgets);

      final thresholdFinder =
          find.byKey(const ValueKey('player_complete_threshold_dropdown'));
      await tester.scrollUntilVisible(
        thresholdFinder,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();

      await tester.tap(thresholdFinder);
      await tester.pumpAndSettle();

      // Custom rounded Lumen popup menu is visible with check icon on active item.
      expect(find.byKey(const ValueKey('lumen_dropdown_menu')), findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('lumen_dropdown_menu')),
          matching: find.byWidgetPredicate(
            (w) => w is LumenIcon && w.name == LumenIconName.check,
          ),
        ),
        findsOneWidget,
      );

      await tester.tap(find.text('75%').last);
      await tester.pumpAndSettle();
      expect(backend.settings['player_complete_threshold'], '75');
      expect(tester.takeException(), isNull);
    },
  );

  group('Default resolution selection & quality-ranked fallback', () {
    test('parseQualityHeight parses dimensions, p-labels, codecs, and aliases accurately', () {
      expect(parseQualityHeight('1280 × 720'), 720);
      expect(parseQualityHeight('1920x1080'), 1080);
      expect(parseQualityHeight('854x480'), 480);
      expect(parseQualityHeight('x264 720p'), 720);
      expect(parseQualityHeight('2026 720p'), 720);
      expect(parseQualityHeight('HD720p'), 720);
      expect(parseQualityHeight('1080p60'), 1080);
      expect(parseQualityHeight('FHD'), 1080);
      expect(parseQualityHeight('Full HD'), 1080);
      expect(parseQualityHeight('MP4HD'), 720);
      expect(parseQualityHeight('VIP HD'), 720);
      expect(parseQualityHeight('otakuwatch7hd'), 720);
      expect(parseQualityHeight('SD'), 480);
      expect(parseQualityHeight('4K'), 2160);
      expect(parseQualityHeight('Original'), isNull);
    });

    test('1080p preference selects 720p over 480p across label formats', () {
      // Standard labels: [480p, 720p] -> picks 720p.
      expect(
        pickDefaultSourceIndex(
          [
            _src('https://a.test/480.mp4', 'odstream', '480p'),
            _src('https://a.test/720.mp4', 'pdrain', '720p'),
          ],
          '1080p',
        ),
        1,
      );

      // WxH dimension labels: `1280 × 720` must be parsed as 720 (below 1080), not 1280!
      expect(
        pickDefaultSourceIndex(
          [
            _src('https://a.test/480.mp4', 'serverA', '854 × 480'),
            _src('https://a.test/720.mp4', 'serverB', '1280 × 720'),
          ],
          '1080p',
        ),
        1,
      );

      // Server label fallback when quality is null/non-numeric.
      expect(
        pickDefaultSourceIndex(
          [
            _src('https://a.test/480.mp4', 'odstream', '480p'),
            _src('https://a.test/720.mp4', 'VIP HD', null),
          ],
          '1080p',
        ),
        1,
      );

      // Rank order puts ALL 720p mirrors before 480p mirrors.
      expect(
        rankSourceIndices(
          [
            _src('https://a.test/0.mp4', 'odstream', '480p'),
            _src('https://a.test/1.mp4', 'vidhide', '720p'),
            _src('https://a.test/2.mp4', 'ondesu', '480p'),
            _src('https://a.test/3.mp4', 'pdrain', '720p'),
          ],
          '1080p',
        ),
        [1, 3, 0, 2],
      );
    });

    test('LumenPlayerController falls back to remaining 720p mirrors before dropping to 480p', () async {
      final backend = _V0116FakeBackend()
        ..settings['player_default_quality'] = '1080p'
        ..playbackSources = [
          _src('https://cdn.test/480-default.mp4', 'odstream', '480p'),
          _src('https://cdn.test/720-broken.mp4', 'vidhide', '720p'),
          _src('https://cdn.test/480-mirror.mp4', 'ondesu', '480p'),
          _src('https://cdn.test/720-working.mp4', 'pdrain', '720p'),
        ];
      final appCtrl = AppController(backend: backend);
      await appCtrl.bootstrap();

      final engine = _FallbackFakeEngine(
        failingUris: {'https://cdn.test/720-broken.mp4'},
      );
      final player = LumenPlayerController(
        appController: appCtrl,
        media: const MediaRefDto(
          sourceId: 'otakudesu',
          id: 'anime-1',
          kind: 'anime',
          title: 'Anime Test',
          url: 'https://otakudesu.test/anime-1',
        ),
        episodes: const [
          EpisodeDto(
            id: 'ep-1',
            title: 'Episode 1',
            number: 1,
          ),
        ],
        initialEpisodeIndex: 0,
        engineFactory: () => engine,
        enableSnapBackGuard: false,
      );

      await player.loadCurrentEpisode();
      // Wait for initial fail + 450ms single retry + fallback to 720-working.mp4.
      await Future<void>.delayed(const Duration(milliseconds: 700));

      expect(player.selectedSourceIndex, 3);
      expect(player.activeSource?.quality, '720p');
      expect(player.activeSource?.server, 'pdrain');
      expect(
        engine.openedUris,
        [
          'https://cdn.test/720-broken.mp4',
          'https://cdn.test/720-broken.mp4',
          'https://cdn.test/720-working.mp4',
        ],
      );

      await player.close();
    });
  });
}
