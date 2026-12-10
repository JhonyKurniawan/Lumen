import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../src/rust/api/dto.dart';
import '../state/app_controller.dart';
import '../theme/lumen_theme.dart';
import '../widgets/bulk_library_actions.dart';
import '../widgets/challenge_dialog.dart';
import '../widgets/extension_filter_sheet.dart';
import '../widgets/lumen_controls.dart';
import '../widgets/lumen_icons.dart';
import '../widgets/lumen_motion.dart';
import '../widgets/lumen_search_field.dart';
import '../widgets/media_cards.dart';
import '../widgets/pagination_footer.dart';

enum _SourceTab { popular, latest, schedule }

class SourceHomeScreen extends StatefulWidget {
  const SourceHomeScreen({
    super.key,
    required this.controller,
    required this.source,
    required this.onBack,
    required this.onOpenMedia,
    required this.onSearchInSource,
    this.onSearchWithFilters,
    this.initialFilters = const {},
  });

  final AppController controller;
  final InstalledExtensionDto source;
  final VoidCallback onBack;
  final ValueChanged<MediaRefDto> onOpenMedia;
  final ValueChanged<String> onSearchInSource;
  final void Function(String query, Map<String, String> filters)?
      onSearchWithFilters;
  final Map<String, String> initialFilters;

  @override
  State<SourceHomeScreen> createState() => _SourceHomeScreenState();
}

class _SourceHomeScreenState extends State<SourceHomeScreen> {
  final _searchCtrl = TextEditingController();
  final _scrollCtrl = ScrollController();
  _SourceTab _tab = _SourceTab.popular;
  bool _loading = true;
  bool _loadingMore = false;
  bool _hasNext = false;
  int _page = 1;
  int _requestGen = 0;
  DateTime? _lastLoadFinishedAt;
  String? _error;
  String? _loadMoreError;
  List<MediaRefDto> _items = const [];
  List<ScheduleDayDto> _schedule = const [];
  List<FilterDefDto> _filterDefs = const [];
  late Map<String, String> _activeFilters =
      Map<String, String>.from(widget.initialFilters);
  MediaRefDto? _hero;
  bool _selectionMode = false;
  final Map<String, MediaRefDto> _selectedItems = {};

  void _enterSelectionWith(MediaRefDto item) {
    unawaited(HapticFeedback.selectionClick());
    setState(() {
      _selectionMode = true;
      _selectedItems[mediaSelectionKey(item.sourceId, item.id)] = item;
    });
  }

  void _handleItemLongPress(MediaRefDto item) {
    if (_selectionMode) {
      unawaited(HapticFeedback.selectionClick());
      _toggleSelectItem(item);
    } else {
      _enterSelectionWith(item);
    }
  }

  void _toggleSelectionMode() {
    setState(() {
      _selectionMode = !_selectionMode;
      if (!_selectionMode) _selectedItems.clear();
    });
  }

  bool get _isMobileViewport =>
      Platform.isAndroid ||
      MediaQuery.sizeOf(context).width < LumenTokens.breakpointTablet;

  void _toggleSelectItem(MediaRefDto item) {
    final key = mediaSelectionKey(item.sourceId, item.id);
    final autoExit = _isMobileViewport;
    setState(() {
      if (_selectedItems.containsKey(key)) {
        _selectedItems.remove(key);
        if (autoExit && _selectedItems.isEmpty) {
          _selectionMode = false;
        }
      } else {
        _selectedItems[key] = item;
      }
    });
  }

  void _exitSelectionMode() {
    if (!_selectionMode && _selectedItems.isEmpty) return;
    setState(() {
      _selectionMode = false;
      _selectedItems.clear();
    });
  }

  List<MediaRefDto> _visibleSelectableItems() {
    if (_tab == _SourceTab.schedule && _activeFilters.isEmpty) {
      return [for (final d in _schedule) ...d.items];
    }
    return _items;
  }

  Future<void> _bulkAddToLibrary() async {
    if (_selectedItems.isEmpty) return;
    final saved = await addMultipleToLibraryWithFlow(
      context: context,
      controller: widget.controller,
      selectedItems: _selectedItems.values.toList(),
    );
    if (saved > 0 && mounted) {
      _exitSelectionMode();
    }
  }

  @override
  void initState() {
    super.initState();
    _scrollCtrl.addListener(_onScroll);
    unawaited(_loadFilters());
    _load();
  }

  Future<void> _loadFilters() async {
    try {
      final defs = await widget.controller.backend.extFilters(widget.source.id);
      if (!mounted) return;
      setState(() => _filterDefs = defs);
    } catch (_) {
      // Non-fatal: extensions without filter support or temporary errors keep tabs usable.
    }
  }

  Future<void> _openFilterSheet() async {
    if (_filterDefs.isEmpty) return;
    final updated = await showExtensionFilterSheet(
      context,
      sourceName: widget.source.name,
      defs: _filterDefs,
      initialValues: _activeFilters,
    );
    if (!mounted || updated == null) return;
    setState(() {
      _activeFilters = updated;
      if (_activeFilters.isNotEmpty && _tab == _SourceTab.schedule) {
        _tab = _SourceTab.popular;
      }
    });
    unawaited(_load());
  }

  void _resetFilters() {
    if (_activeFilters.isEmpty) return;
    setState(() => _activeFilters = const {});
    unawaited(_load());
  }

  Future<void> _solveChallenge() async {
    final ok = await runChallengeVerificationFlow(
      context: context,
      controller: widget.controller,
      sourceId: widget.source.id,
      sourceName: widget.source.name,
    );
    if (ok && mounted) {
      unawaited(_loadFilters());
      unawaited(_load());
    }
  }

  void _submitSearch(String raw) {
    final q = raw.trim();
    if (q.isEmpty) return;
    final withFilters = widget.onSearchWithFilters;
    if (withFilters != null) {
      withFilters(q, Map<String, String>.unmodifiable(_activeFilters));
    } else {
      widget.onSearchInSource(q);
    }
  }

  @override
  void dispose() {
    _scrollCtrl.removeListener(_onScroll);
    _scrollCtrl.dispose();
    _searchCtrl.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (_tab == _SourceTab.schedule) return;
    if (shouldAutoLoadNextPage(
      controller: _scrollCtrl,
      loading: _loading,
      loadingMore: _loadingMore,
      hasNext: _hasNext,
      loadMoreError: _loadMoreError,
      lastLoadFinishedAt: _lastLoadFinishedAt,
    )) {
      unawaited(_loadMore());
    }
  }

  Future<MediaPageDto> _fetchTabPage(
    _SourceTab tab,
    Map<String, String> filters,
    int page,
  ) {
    if (filters.isNotEmpty) {
      return widget.controller.backend.extSearchFiltered(
        widget.source.id,
        '',
        filters,
        page,
      );
    }
    return tab == _SourceTab.popular
        ? widget.controller.backend.extPopular(widget.source.id, page)
        : widget.controller.backend.extLatest(widget.source.id, page);
  }

  Future<void> _load({bool resetHero = false}) async {
    final gen = ++_requestGen;
    final tab = _tab;
    final filters = Map<String, String>.from(_activeFilters);
    setState(() {
      _loading = true;
      _loadingMore = false;
      _hasNext = false;
      _page = 1;
      _lastLoadFinishedAt = null;
      _error = null;
      _loadMoreError = null;
      if (resetHero) _hero = null;
    });
    if (_scrollCtrl.hasClients) {
      _scrollCtrl.jumpTo(0);
    }
    try {
      if (tab == _SourceTab.schedule && filters.isEmpty) {
        final days =
            await widget.controller.backend.extSchedule(widget.source.id);
        if (!mounted || gen != _requestGen) return;
        setState(() {
          _schedule = days;
          _loading = false;
        });
        return;
      }

      final page = await _fetchTabPage(tab, filters, 1);
      if (!mounted || gen != _requestGen) return;
      setState(() {
        _items = page.items;
        _hasNext = page.hasNext && page.items.isNotEmpty;
        _page = 1;
        if (filters.isEmpty) {
          _hero ??= page.items.isNotEmpty ? page.items.first : null;
        }
        _loading = false;
      });
    } catch (e) {
      if (!mounted || gen != _requestGen) return;
      setState(() {
        _error = e.toString();
        _loading = false;
      });
    }
  }

  Future<void> _loadMore() async {
    if (_loading ||
        _loadingMore ||
        !_hasNext ||
        (_tab == _SourceTab.schedule && _activeFilters.isEmpty)) {
      return;
    }
    final gen = _requestGen;
    final tab = _tab;
    final filters = Map<String, String>.from(_activeFilters);
    final nextPage = _page + 1;
    setState(() {
      _loadingMore = true;
      _loadMoreError = null;
    });
    try {
      final page = await _fetchTabPage(tab, filters, nextPage);
      if (!mounted || gen != _requestGen) return;
      final seen = _items.map((e) => e.id).toSet();
      final fresh = page.items.where((item) => seen.add(item.id)).toList();
      setState(() {
        _items = [..._items, ...fresh];
        _page = nextPage;
        _hasNext = page.hasNext && fresh.isNotEmpty;
        _loadingMore = false;
        _lastLoadFinishedAt = DateTime.now();
      });
    } catch (e) {
      if (!mounted || gen != _requestGen) return;
      setState(() {
        _loadMoreError = e.toString();
        _loadingMore = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = LumenColors.of(context);
    final isAnime = widget.source.kinds.contains('anime');
    final isVideo = widget.source.kinds.contains('video');
    final width = MediaQuery.sizeOf(context).width;
    final isMobile = Platform.isAndroid || width < LumenTokens.breakpointTablet;
    final minExtent = isVideo
        ? 220.0
        : (width >= LumenTokens.breakpointTablet ? 150.0 : 118.0);

    final isCompact = width < LumenTokens.breakpointTablet;
    final baseHeader = LumenTokens.headerPadding(width);
    final compactHeaderPadding = isCompact
        ? EdgeInsets.fromLTRB(baseHeader.left, 10, baseHeader.right, 0)
        : baseHeader;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: compactHeaderPadding,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  LumenIconButton(
                    icon: LumenIconName.back,
                    tooltip: 'Kembali',
                    onPressed: widget.onBack,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: LumenSearchField(
                      controller: _searchCtrl,
                      hintText: 'Cari di ${widget.source.name}',
                      onSubmitted: _submitSearch,
                      height: 44,
                      iconSize: 18,
                    ),
                  ),
                  const SizedBox(width: 4),
                  if (!isMobile)
                    LumenIconButton(
                      key: const ValueKey('source_select_mode_btn'),
                      icon: LumenIconName.checklist,
                      tooltip: 'Pilih banyak',
                      color: _selectionMode ? colors.accentInk : colors.text,
                      onPressed: _toggleSelectionMode,
                    ),
                  LumenIconButton(
                    icon: LumenIconName.refresh,
                    tooltip: 'Muat ulang',
                    onPressed: () {
                      if (!_loading) unawaited(_load(resetHero: true));
                    },
                  ),
                ],
              ),
              LumenAnimatedReveal(
                visible: _selectionMode,
                child: SelectionActionBar(
                  selectedCount: _selectedItems.length,
                  allSelected: _visibleSelectableItems().isNotEmpty &&
                      _visibleSelectableItems().every(
                        (e) => _selectedItems
                            .containsKey(mediaSelectionKey(e.sourceId, e.id)),
                      ),
                  onCancel: _exitSelectionMode,
                  onToggleSelectAll: () {
                    final all = _visibleSelectableItems();
                    final allPicked = all.isNotEmpty &&
                        all.every(
                          (e) => _selectedItems
                              .containsKey(mediaSelectionKey(e.sourceId, e.id)),
                        );
                    final autoExit = _isMobileViewport;
                    setState(() {
                      if (allPicked) {
                        _selectedItems.clear();
                        if (autoExit) _selectionMode = false;
                      } else {
                        for (final e in all) {
                          _selectedItems[mediaSelectionKey(e.sourceId, e.id)] =
                              e;
                        }
                      }
                    });
                  },
                  actions: [
                    LumenButton(
                      key: const ValueKey('ext_bulk_add_library_btn'),
                      label: 'Tambah ke Library',
                      icon: LumenIconName.bookmark,
                      onPressed:
                          _selectedItems.isEmpty ? null : _bulkAddToLibrary,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Flexible(
                    child: LumenSegmentedTabs<_SourceTab>(
                      options: [
                        const LumenSegmentedOption(
                          _SourceTab.popular,
                          'Populer',
                        ),
                        LumenSegmentedOption(
                          _SourceTab.latest,
                          isAnime ? 'Episode terbaru' : 'Terbaru',
                        ),
                        if (isAnime)
                          const LumenSegmentedOption(
                            _SourceTab.schedule,
                            'Jadwal (perkiraan)',
                          ),
                      ],
                      selected: _tab,
                      onSelect: (t) {
                        setState(() {
                          _tab = t;
                          _activeFilters = const {};
                        });
                        _load();
                      },
                    ),
                  ),
                  if (_filterDefs.isNotEmpty) ...[
                    const SizedBox(width: 8),
                    ExtensionFilterButton(
                      activeCount: _activeFilters.length,
                      onTap: () => unawaited(_openFilterSheet()),
                    ),
                  ],
                ],
              ),
              SizedBox(height: isCompact ? 12 : 16),
            ],
          ),
        ),
        Expanded(
          child: ClipRect(
            child: Material(
              type: MaterialType.transparency,
              child: _loading
                  ? const Center(child: CircularProgressIndicator())
                  : _error != null
                      ? Padding(
                          padding: LumenTokens.contentPadding(width),
                          child: LumenErrorView(
                            message: _error!,
                            onRetry: _load,
                            secondaryLabel: isChallengeError(_error)
                                ? 'Verifikasi di WebView'
                                : null,
                            onSecondaryAction: isChallengeError(_error)
                                ? () => unawaited(_solveChallenge())
                                : null,
                          ),
                        )
                      : _tab == _SourceTab.schedule && _activeFilters.isEmpty
                          ? _buildSchedule(context, width)
                          : _buildGrid(context, minExtent, isVideo, width),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildGrid(
    BuildContext context,
    double minExtent,
    bool isVideo,
    double width,
  ) {
    final colors = LumenColors.of(context);
    if (_items.isEmpty && _activeFilters.isNotEmpty) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'Tidak ada hasil untuk filter yang dipilih.',
              style: Theme.of(context)
                  .textTheme
                  .bodyMedium
                  ?.copyWith(color: colors.textMuted),
            ),
            const SizedBox(height: 12),
            LumenButton(
              label: 'Reset filter',
              ghost: true,
              onPressed: _resetFilters,
            ),
          ],
        ),
      );
    }
    final hero = _hero;
    return AnimatedBuilder(
      animation: widget.controller,
      builder: (context, _) => CustomScrollView(
      controller: _scrollCtrl,
      slivers: [
        SliverPadding(
          padding: LumenTokens.contentPadding(width),
          sliver: SliverMainAxisGroup(
            slivers: [
              if (hero != null &&
                  !isVideo &&
                  _activeFilters.isEmpty &&
                  !_selectionMode)
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: 18),
                    child: _HeroSpotlight(
                      media: hero,
                      inLibrary:
                          widget.controller.isInLibrary(hero.sourceId, hero.id),
                      cacheLoader: widget.controller.backend.cacheCoverImage,
                      onLongPress: () => _handleItemLongPress(hero),
                      onTap: () => widget.onOpenMedia(hero),
                    ),
                  ),
                ),
              SliverGrid(
                gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
                  maxCrossAxisExtent: minExtent + 40,
                  mainAxisSpacing: 18,
                  crossAxisSpacing: 14,
                  childAspectRatio: isVideo ? 0.98 : 0.47,
                ),
                delegate: SliverChildBuilderDelegate(
                  (context, idx) {
                    final item = _items[idx];
                    final key = mediaSelectionKey(item.sourceId, item.id);
                    return MediaPosterCard(
                      media: item,
                      meta: widget.source.name,
                      inLibrary:
                          widget.controller.isInLibrary(item.sourceId, item.id),
                      selectionMode: _selectionMode,
                      selected: _selectedItems.containsKey(key),
                      cacheLoader: widget.controller.backend.cacheCoverImage,
                      onLongPress: () => _handleItemLongPress(item),
                      onTap: () => _selectionMode
                          ? _toggleSelectItem(item)
                          : widget.onOpenMedia(item),
                    );
                  },
                  childCount: _items.length,
                ),
              ),
              SliverToBoxAdapter(
                child: LumenPaginationFooter(
                  currentPage: _page,
                  hasNext: _hasNext,
                  loadingMore: _loadingMore,
                  error: _loadMoreError,
                  hasItems: _items.isNotEmpty,
                  onLoadMore: () => unawaited(_loadMore()),
                ),
              ),
            ],
          ),
        ),
      ],
      ),
    );
  }

  Widget _buildSchedule(BuildContext context, double width) {
    return ListView(
      padding: LumenTokens.contentPadding(width),
      children: [
        const LumenNoteBanner(
          text:
              'Jadwal di sini bersifat perkiraan dari halaman situs. Notifikasi hanya dikirim setelah episode benar-benar terdeteksi.',
        ),
        const SizedBox(height: 16),
        for (final day in _schedule) ...[
          Text(day.weekday, style: Theme.of(context).textTheme.headlineSmall),
          const SizedBox(height: 8),
          LumenPanel(
            children: [
              for (final item in day.items)
                MediaListTile(
                  media: item,
                  subtitle: widget.source.name,
                  selectionMode: _selectionMode,
                  selected: _selectedItems
                      .containsKey(mediaSelectionKey(item.sourceId, item.id)),
                  cacheLoader: widget.controller.backend.cacheCoverImage,
                  onLongPress: () => _handleItemLongPress(item),
                  onTap: () => _selectionMode
                      ? _toggleSelectItem(item)
                      : widget.onOpenMedia(item),
                ),
            ],
          ),
          const SizedBox(height: 18),
        ],
      ],
    );
  }
}

class _HeroSpotlight extends StatelessWidget {
  const _HeroSpotlight({
    required this.media,
    required this.cacheLoader,
    required this.onTap,
    this.onLongPress,
    this.inLibrary = false,
  });

  final MediaRefDto media;
  final CoverCacheLoader cacheLoader;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;
  final bool inLibrary;

  @override
  Widget build(BuildContext context) {
    final colors = LumenColors.of(context);
    return Material(
      color: Colors.transparent,
      borderRadius: BorderRadius.circular(LumenTokens.radiusLg),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        onLongPress: onLongPress,
        hoverColor: Colors.transparent,
        borderRadius: BorderRadius.circular(LumenTokens.radiusLg),
        child: ClipRRect(
        borderRadius: BorderRadius.circular(LumenTokens.radiusLg),
        child: SizedBox(
          height: 210,
          width: double.infinity,
          child: Stack(
            fit: StackFit.expand,
            children: [
              CachedCoverImage(
                title: media.title,
                url: media.coverUrl,
                cacheLoader: cacheLoader,
                aspectRatio: 21 / 9,
                borderRadius: LumenTokens.radiusLg,
              ),
              DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      inLibrary
                          ? Colors.black.withValues(alpha: 0.35)
                          : Colors.transparent,
                      const Color(0xFF141C28).withValues(alpha: 0.8),
                    ],
                  ),
                ),
              ),
              if (inLibrary)
                Positioned(
                  top: 14,
                  left: 14,
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(
                      color: colors.accentInk,
                      borderRadius:
                          BorderRadius.circular(LumenTokens.radiusPill),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        LumenIcon(
                          LumenIconName.bookmarked,
                          size: 13,
                          color: colors.bg,
                        ),
                        const SizedBox(width: 5),
                        Text(
                          'Di Library',
                          style: Theme.of(context).textTheme.labelMedium?.copyWith(
                                color: colors.bg,
                                fontWeight: FontWeight.w700,
                              ),
                        ),
                      ],
                    ),
                  ),
                ),
              Positioned(
                left: 20,
                right: 20,
                bottom: 18,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Sorotan',
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                            color: Colors.white.withValues(alpha: 0.85),
                          ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      media.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                            color: Colors.white,
                            fontWeight: FontWeight.w800,
                          ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
      ),
    );
  }
}
