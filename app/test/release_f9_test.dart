import 'dart:io';
import 'dart:math' as math;

import 'package:flutter_rust_bridge/flutter_rust_bridge_for_generated.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:lumen_app/main.dart';
import 'package:lumen_app/shell/navigation_model.dart';
import 'package:lumen_app/src/rust/api/dto.dart';
import 'package:lumen_app/src/rust/frb_generated.dart';
import 'package:lumen_app/state/app_controller.dart';
import 'package:lumen_app/state/lumen_backend.dart';
import 'package:lumen_app/theme/lumen_theme.dart';
import 'package:lumen_app/widgets/lumen_controls.dart';
import 'package:lumen_app/widgets/lumen_icons.dart';

import 'hub_stub_mixin.dart';

double _contrastRatio(Color fg, Color bg) {
  final l1 = fg.computeLuminance();
  final l2 = bg.computeLuminance();
  final hi = math.max(l1, l2);
  final lo = math.min(l1, l2);
  return (hi + 0.05) / (lo + 0.05);
}

class _LargeLibraryBackend with HubBackendStub implements LumenBackend {
  final List<LibraryItemDto> _items = List.generate(
    500,
    (i) => LibraryItemDto(
      mediaId: i + 1,
      media: MediaRefDto(
        sourceId: 'otakudesu',
        id: 'anime-$i',
        kind: 'anime',
        title: 'Judul Anime Panjang Nomor ${i + 1}',
        url: 'https://otakudesu.blog/anime/anime-$i/',
      ),
      addedAt: 1_700_000_000_000 + i,
      categoryIds: Int64List(0),
      downloadedCount: i % 5 == 0 ? 1 : 0,
    ),
  );
  final Map<String, String> _settings = {
    'theme': 'light',
    'library_view': 'grid',
    'last_kind': 'anime',
  };
  String? exportedTo;
  String? importedFrom;

  @override
  String coreVersion() => 'Lumen Core v0.1.0';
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
      LibraryViewDto(
        items: _items,
        categories: const [
          CategoryDto(id: 1, kind: 'anime', name: 'Ongoing', sortOrder: 0),
        ],
        hasVirtualFavorites: true,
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
  Future<String> exportBackupToFile(String outputPath) async {
    exportedTo = outputPath;
    return outputPath;
  }

  @override
  Future<RestoreSummaryDto> importBackupFromFile(String inputPath) async {
    importedFrom = inputPath;
    return const RestoreSummaryDto(
      categories: 2,
      libraryEntries: 5,
      progressItems: 3,
      historyItems: 4,
      skipMarks: 1,
      repos: 1,
      settings: 6,
    );
  }
}

void main() {
  test('F9 a11y: WCAG AA contrast check on LumenColors light & dark', () {
    for (final (label, c) in [
      ('light', LumenColors.light),
      ('dark', LumenColors.dark),
    ]) {
      expect(
        _contrastRatio(c.text, c.bg),
        greaterThanOrEqualTo(4.5),
        reason: '$label text on bg',
      );
      expect(
        _contrastRatio(c.text, c.surface),
        greaterThanOrEqualTo(4.5),
        reason: '$label text on surface',
      );
      expect(
        _contrastRatio(c.textMuted, c.surface),
        greaterThanOrEqualTo(4.5),
        reason: '$label textMuted on surface',
      );
      expect(
        _contrastRatio(c.accentInk, c.surface),
        greaterThanOrEqualTo(4.5),
        reason: '$label accentInk on surface',
      );
      expect(
        _contrastRatio(c.onStrong, c.strong),
        greaterThanOrEqualTo(4.5),
        reason: '$label onStrong on strong',
      );
      expect(
        _contrastRatio(c.danger, c.surface),
        greaterThanOrEqualTo(4.5),
        reason: '$label danger on surface',
      );
    }
  });

  testWidgets(
    'F9 a11y + perf: 44px touch targets, Semantics labels, 500-item library scroll, Backup/Folder/About UI',
    (tester) async {
      final semHandle = tester.ensureSemantics();

      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final backend = _LargeLibraryBackend();
      final ctrl = AppController(backend: backend);
      await ctrl.bootstrap();

      await tester.pumpWidget(
        LumenApp(controller: ctrl, initialDestination: NavDestination.library),
      );
      await tester.pumpAndSettle();

      // Verify all LumenIconButton & LumenCategoryChip touch targets >= 44x44.
      for (final w in tester.widgetList<LumenIconButton>(
        find.byType(LumenIconButton),
      )) {
        final sz = tester.getSize(find.byWidget(w));
        expect(sz.width, greaterThanOrEqualTo(44));
        expect(sz.height, greaterThanOrEqualTo(44));
      }
      for (final w in tester.widgetList<LumenCategoryChip>(
        find.byType(LumenCategoryChip),
      )) {
        final sz = tester.getSize(find.byWidget(w));
        expect(sz.height, greaterThanOrEqualTo(44));
      }
      expect(tester.getSemantics(find.byTooltip('Cari')).label, contains('Cari'));

      // Verify 500-item grid scrolls lazily without building all 500 tiles up front.
      expect(find.text('Judul Anime Panjang Nomor 1'), findsOneWidget);
      expect(find.text('Judul Anime Panjang Nomor 500'), findsNothing);
      await tester.drag(find.byType(Scrollable).first, const Offset(0, -1200));
      await tester.pump();

      // Navigate to Settings -> Data & backup + Tentang.
      await tester.tap(find.text('Setting').first);
      await tester.pumpAndSettle();

      expect(find.text('Data & backup'), findsOneWidget);
      expect(find.text('Folder download'), findsOneWidget);
      expect(find.text('Folder backup'), findsOneWidget);
      expect(find.text('Tentang Lumen'), findsOneWidget);

      // Verify all LumenButton targets >= 44px height.
      for (final w in tester.widgetList<LumenButton>(find.byType(LumenButton))) {
        final sz = tester.getSize(find.byWidget(w));
        expect(sz.height, greaterThanOrEqualTo(44));
      }

      // Edit download folder dialog (inside Download section).
      final dlBtn = find.byKey(const ValueKey('setting_download_folder_btn'));
      await tester.ensureVisible(dlBtn);
      await tester.tap(dlBtn);
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), r'D:\Video\Lumen');
      await tester.tap(find.text('Simpan'));
      await tester.pumpAndSettle();
      expect(backend._settings['dl_dir'], r'D:\Video\Lumen');

      // Export & import backup dialogs.
      await tester.ensureVisible(find.text('Cadangkan'));
      await tester.tap(find.text('Cadangkan'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cadangkan').last);
      await tester.pumpAndSettle();
      expect(backend.exportedTo, isNotNull);

      await tester.tap(find.text('Pulihkan'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Pulihkan').last);
      await tester.pumpAndSettle();
      expect(backend.importedFrom, isNotNull);
      expect(
        find.text('Dipulihkan: 5 judul, 2 kategori, 3 progress'),
        findsOneWidget,
      );

      // Open Tentang dialog with LumenLogo SVG.
      await tester.ensureVisible(find.text('Detail'));
      await tester.tap(find.text('Detail'));
      await tester.pumpAndSettle();
      expect(find.byType(LumenLogo), findsWidgets);
      expect(find.text('Lisensi'), findsOneWidget);
      await tester.tap(find.text('Tutup'));
      await tester.pumpAndSettle();
      semHandle.dispose();
    },
  );

  test(
    'F9 live Rust DLL: backup Device A -> restore Device B restores library, categories & progress',
    () async {
      final dll = File('../core/target/debug/lumen_core.dll');
      if (!dll.existsSync()) {
        markTestSkipped('lumen_core.dll belum dibangun');
        return;
      }
      try {
        await RustLib.init(
          externalLibrary: ExternalLibrary.open(dll.absolute.path),
        );
      } catch (_) {}

      final dirA = Directory.systemTemp.createTempSync('lumen_devA_');
      final dirB = Directory.systemTemp.createTempSync('lumen_devB_');
      final backupFile = File('${dirA.path}${Platform.pathSeparator}devA.json');
      addTearDown(() {
        try {
          dirA.deleteSync(recursive: true);
          dirB.deleteSync(recursive: true);
        } catch (_) {}
      });

      final backend = RustLumenBackend();
      // Device A: create category, add title, save progress, export backup.
      await backend.initCore(dirA.path);
      final cat = await backend.createCategory('anime', 'Lagi ditonton');
      const media = MediaRefDto(
        sourceId: 'otakudesu',
        id: 'frieren-s2',
        kind: 'anime',
        title: 'Frieren S2',
        url: 'https://otakudesu.blog/anime/frieren-s2/',
      );
      await backend.addToLibrary(media, [cat.id.toInt()]);
      await backend.saveProgress(
        media,
        const EpisodeDto(id: 'ep-4', number: 4),
        500000,
        1440000,
      );
      await backend.exportBackupToFile(backupFile.path);
      expect(backupFile.existsSync(), isTrue);

      // Device B: fresh empty DB -> import backup -> verify restored!
      await backend.initCore(dirB.path);
      final summary = await backend.importBackupFromFile(backupFile.path);
      expect(summary.categories, 1);
      expect(summary.libraryEntries, 1);
      expect(summary.progressItems, 1);

      final libB = await backend.getLibrary(
        kind: 'anime',
        categoryMode: 'all',
        sort: 'name',
        downloadFilter: 'all',
      );
      expect(libB.items.length, 1);
      expect(libB.items.first.media.title, 'Frieren S2');
      expect(libB.categories.first.name, 'Lagi ditonton');

      final contB = await backend.getContinueWatching('anime');
      expect(contB.length, 1);
      expect(contB.first.positionMs.toInt(), 500000);
    },
  );
}
