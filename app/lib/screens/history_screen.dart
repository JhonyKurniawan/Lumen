import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../shell/navigation_model.dart';
import '../src/rust/api/dto.dart';
import '../state/app_controller.dart';
import '../theme/lumen_theme.dart';
import '../widgets/lumen_controls.dart';
import '../widgets/lumen_icons.dart';
import '../widgets/media_cards.dart';

enum _HistoryTab { local, account }

class HistoryScreen extends StatefulWidget {
  const HistoryScreen({
    super.key,
    required this.controller,
    required this.onOpenMedia,
    this.onOpenSettings,
  });

  final AppController controller;
  final ValueChanged<MediaRefDto> onOpenMedia;
  final VoidCallback? onOpenSettings;

  @override
  State<HistoryScreen> createState() => _HistoryScreenState();
}

class _HistoryScreenState extends State<HistoryScreen> {
  _HistoryTab _tab = _HistoryTab.local;
  bool _loading = true;
  String? _error;
  List<HistoryEntryDto> _entries = const [];

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_onControllerChanged);
    unawaited(_load());
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onControllerChanged);
    super.dispose();
  }

  void _onControllerChanged() {
    if (_tab == _HistoryTab.local) {
      unawaited(_load());
    }
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final kind = AppController.kindKey(widget.controller.activeKind);
      final list = await widget.controller.backend.getLocalHistory(kind, 1);
      if (!mounted) return;
      setState(() {
        _entries = list;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = LumenColors.of(context);
    final width = MediaQuery.sizeOf(context).width;
    final contentPad = LumenTokens.contentPadding(width);
    final kinds = widget.controller.visibleKinds;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: LumenTokens.headerPadding(width),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('History', style: Theme.of(context).textTheme.displaySmall),
              const SizedBox(height: 14),
              LumenSegmentedTabs<_HistoryTab>(
                options: const [
                  LumenSegmentedOption(_HistoryTab.local, 'Di aplikasi'),
                  LumenSegmentedOption(
                    _HistoryTab.account,
                    'Dari akun website',
                  ),
                ],
                selected: _tab,
                onSelect: (t) {
                  setState(() => _tab = t);
                  if (t == _HistoryTab.local) {
                    unawaited(_load());
                  }
                },
              ),
              if (kinds.length > 1) ...[
                const SizedBox(height: 10),
                LumenSegmentedTabs<ContentKind>(
                  options: [
                    for (final k in kinds) LumenSegmentedOption(k, k.label),
                  ],
                  selected: widget.controller.activeKind,
                  onSelect: widget.controller.setActiveKind,
                ),
              ],
              const SizedBox(height: 18),
            ],
          ),
        ),
        Expanded(
          child: ClipRect(
            child: Material(
              type: MaterialType.transparency,
              child: _tab == _HistoryTab.account
                  ? _buildAccountTab(colors, contentPad)
                  : _loading
                      ? const Center(child: CircularProgressIndicator())
                      : _error != null
                          ? Padding(
                              padding: contentPad,
                              child: LumenErrorView(
                                message: _error!,
                                onRetry: _load,
                              ),
                            )
                          : _entries.isEmpty
                              ? Center(
                                  child: Text(
                                    'Belum ada riwayat tontonan di aplikasi.',
                                    style: Theme.of(context)
                                        .textTheme
                                        .bodyMedium
                                        ?.copyWith(color: colors.textMuted),
                                  ),
                                )
                              : ListView.builder(
                                  padding: contentPad,
                                  itemCount: _entries.length,
                                  itemBuilder: (context, idx) {
                                    final item = _entries[idx];
                                    final epLabel = item.media.kind == 'anime'
                                        ? 'Episode ${_fmtEp(item.episodeNumber)}'
                                        : item.media.sourceId;
                                    return MediaListTile(
                                      media: item.media,
                                      subtitle: epLabel,
                                      cacheLoader: widget
                                          .controller.backend.cacheCoverImage,
                                      onTap: () =>
                                          widget.onOpenMedia(item.media),
                                    );
                                  },
                                ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildAccountTab(LumenColors colors, EdgeInsets contentPad) {
    return Padding(
      padding: contentPad,
      child: _AccountNoticeCard(
        colors: colors,
        badge: 'Segera hadir',
        title: 'Riwayat akun website segera hadir',
        desc:
            'Sinkronisasi riwayat dari akun masing-masing situs sedang disiapkan untuk pembaruan mendatang. Saat ini seluruh riwayat tontonan tersimpan rapi di tab Di aplikasi.',
      ),
    );
  }

  String _fmtEp(double n) =>
      n == n.truncateToDouble() ? n.toInt().toString() : n.toStringAsFixed(1);
}

class _AccountNoticeCard extends StatelessWidget {
  const _AccountNoticeCard({
    required this.colors,
    required this.title,
    required this.desc,
    this.badge,
  });

  final LumenColors colors;
  final String title;
  final String desc;
  final String? badge;

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.topLeft,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 540),
        child: LumenPanel(
          children: [
            Padding(
              padding: const EdgeInsets.all(18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      LumenIcon(
                        LumenIconName.user,
                        size: 24,
                        color: colors.textMuted,
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (badge != null) ...[
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 3,
                                ),
                                decoration: BoxDecoration(
                                  color: colors.surface2,
                                  borderRadius: BorderRadius.circular(
                                    LumenTokens.radiusPill,
                                  ),
                                  border: Border.all(color: colors.line),
                                ),
                                child: Text(
                                  badge!,
                                  style: Theme.of(context)
                                      .textTheme
                                      .labelMedium
                                      ?.copyWith(
                                        color: colors.accentInk,
                                        fontWeight: FontWeight.w700,
                                      ),
                                ),
                              ),
                              const SizedBox(height: 8),
                            ],
                            Text(
                              title,
                              style: Theme.of(context).textTheme.titleMedium,
                            ),
                            const SizedBox(height: 4),
                            Text(
                              desc,
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
