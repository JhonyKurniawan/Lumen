import 'package:material_ui/material_ui.dart';

import '../shell/navigation_model.dart';
import '../src/rust/api/dto.dart';
import '../state/app_controller.dart';
import '../theme/lumen_theme.dart';
import '../widgets/lumen_controls.dart';
import '../widgets/lumen_icons.dart';
import '../widgets/lumen_search_field.dart';

class BrowseScreen extends StatefulWidget {
  const BrowseScreen({
    super.key,
    required this.controller,
    required this.onOpenSource,
    required this.onGlobalSearch,
    required this.onOpenExtensions,
  });

  final AppController controller;
  final ValueChanged<InstalledExtensionDto> onOpenSource;
  final ValueChanged<String> onGlobalSearch;
  final VoidCallback onOpenExtensions;

  @override
  State<BrowseScreen> createState() => _BrowseScreenState();
}

class _BrowseScreenState extends State<BrowseScreen> {
  final _searchCtrl = TextEditingController();

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  void _submitSearch() {
    final q = _searchCtrl.text.trim();
    if (q.isEmpty) return;
    widget.onGlobalSearch(q);
  }

  @override
  Widget build(BuildContext context) {
    final colors = LumenColors.of(context);
    return AnimatedBuilder(
      animation: widget.controller,
      builder: (context, _) {
        final kinds = widget.controller.visibleKinds;
        final activeKind = widget.controller.activeKind;
        final kindKey = AppController.kindKey(activeKind);
        final sources = widget.controller.installedExtensions
            .where((e) => e.enabled && e.kinds.contains(kindKey))
            .toList();

        final width = MediaQuery.sizeOf(context).width;
        return SingleChildScrollView(
          padding: LumenTokens.pagePadding(width),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Browse', style: Theme.of(context).textTheme.displaySmall),
              const SizedBox(height: 14),
              LumenSearchField(
                controller: _searchCtrl,
                hintText: 'Cari di semua website ${activeKind.label}',
                onSubmitted: (_) => _submitSearch(),
                height: 46,
                iconSize: 20,
              ),
              if (kinds.length > 1) ...[
                const SizedBox(height: 14),
                LumenSegmentedTabs<ContentKind>(
                  options: [
                    for (final k in kinds) LumenSegmentedOption(k, k.label),
                  ],
                  selected: activeKind,
                  onSelect: widget.controller.setActiveKind,
                ),
              ],
              const SizedBox(height: 24),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Text(
                      'Pilih website',
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.headlineSmall,
                    ),
                  ),
                  TextButton(
                    onPressed: widget.onOpenExtensions,
                    child: Text(
                      'Kelola ekstensi',
                      style: Theme.of(context).textTheme.labelMedium?.copyWith(
                            color: colors.accentInk,
                            fontWeight: FontWeight.w700,
                          ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              if (sources.isEmpty)
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(24),
                  decoration: BoxDecoration(
                    color: colors.surface,
                    borderRadius: BorderRadius.circular(LumenTokens.radiusLg),
                    border: Border.all(color: colors.line),
                  ),
                  child: Column(
                    children: [
                      Text(
                        'Belum ada ekstensi ${activeKind.label} yang terpasang.',
                        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                              color: colors.textMuted,
                            ),
                      ),
                      const SizedBox(height: 12),
                      LumenButton(
                        label: 'Pasang dari menu Ekstensi',
                        onPressed: widget.onOpenExtensions,
                      ),
                    ],
                  ),
                )
              else
                LumenPanel(
                  children: [
                    for (final src in sources)
                      InkWell(
                        onTap: () => widget.onOpenSource(src),
                        child: Padding(
                          padding: const EdgeInsets.all(14),
                          child: Row(
                            children: [
                              LumenSourceMark(
                                id: src.id,
                                name: src.name,
                                iconUrl: src.iconUrl,
                                cacheLoader:
                                    widget.controller.backend.cacheCoverImage,
                              ),
                              const SizedBox(width: 14),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      src.name,
                                      style: Theme.of(context)
                                          .textTheme
                                          .titleMedium,
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      'v${src.version}${src.health == 'degraded' ? ' · Bermasalah' : ''}',
                                      style: Theme.of(context)
                                          .textTheme
                                          .bodySmall,
                                    ),
                                  ],
                                ),
                              ),
                              LumenIcon(
                                LumenIconName.chevron,
                                size: 20,
                                color: colors.textMuted,
                              ),
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
            ],
          ),
        );
      },
    );
  }
}
