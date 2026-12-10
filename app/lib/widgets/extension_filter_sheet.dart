import 'package:material_ui/material_ui.dart';

import '../src/rust/api/dto.dart';
import '../theme/lumen_theme.dart';
import 'lumen_controls.dart';
import 'lumen_icons.dart';

Future<Map<String, String>?> showExtensionFilterSheet(
  BuildContext context, {
  required String sourceName,
  required List<FilterDefDto> defs,
  required Map<String, String> initialValues,
}) {
  return showLumenSheet<Map<String, String>>(
    context: context,
    builder: (ctx) => _ExtensionFilterSheetBody(
      sourceName: sourceName,
      defs: defs,
      initialValues: initialValues,
    ),
  );
}

class ExtensionFilterButton extends StatelessWidget {
  const ExtensionFilterButton({
    super.key,
    required this.activeCount,
    required this.onTap,
  });

  final int activeCount;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = LumenColors.of(context);
    final hasActive = activeCount > 0;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(LumenTokens.radiusPill),
        child: Ink(
          height: 46,
          padding: const EdgeInsets.symmetric(horizontal: 14),
          decoration: BoxDecoration(
            color: hasActive ? colors.strong : colors.surface,
            borderRadius: BorderRadius.circular(LumenTokens.radiusPill),
            border: Border.all(
              color: hasActive ? colors.strong : colors.line,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              LumenIcon(
                LumenIconName.sort,
                size: 18,
                color: hasActive ? colors.onStrong : colors.text,
              ),
              const SizedBox(width: 8),
              Text(
                hasActive ? 'Filter · $activeCount' : 'Filter',
                style: Theme.of(context).textTheme.labelMedium?.copyWith(
                      color: hasActive ? colors.onStrong : colors.text,
                      fontWeight: FontWeight.w700,
                    ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class ActiveFilterChipsRow extends StatelessWidget {
  const ActiveFilterChipsRow({
    super.key,
    required this.defs,
    required this.activeFilters,
    required this.onRemove,
    required this.onResetAll,
    this.showResetButton = true,
  });

  final List<FilterDefDto> defs;
  final Map<String, String> activeFilters;
  final ValueChanged<String> onRemove;
  final VoidCallback onResetAll;
  final bool showResetButton;

  @override
  Widget build(BuildContext context) {
    if (activeFilters.isEmpty) return const SizedBox.shrink();
    final colors = LumenColors.of(context);
    final defByKey = {for (final d in defs) d.key: d};

    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: SingleChildScrollView(
        key: const ValueKey('active_filter_chips_scroll'),
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            for (final entry in activeFilters.entries) ...[
              _RemovableFilterChip(
                label: formatFilterChipLabel(
                  defByKey[entry.key],
                  entry.key,
                  entry.value,
                ),
                onRemove: () => onRemove(entry.key),
              ),
              const SizedBox(width: 8),
            ],
            if (showResetButton)
              TextButton(
                onPressed: onResetAll,
                style: TextButton.styleFrom(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  minimumSize: const Size(44, 34),
                ),
                child: Text(
                  'Reset filter',
                  style: Theme.of(context).textTheme.labelMedium?.copyWith(
                        color: colors.accentInk,
                        fontWeight: FontWeight.w700,
                      ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

String _humanizeFilterValue(String raw) {
  final trimmed = raw.trim();
  if (trimmed.isEmpty) return trimmed;
  if (!trimmed.contains('-') && !trimmed.contains('_')) return trimmed;
  if (trimmed != trimmed.toLowerCase()) return trimmed;
  return trimmed
      .split(RegExp(r'[-_]+'))
      .where((w) => w.isNotEmpty)
      .map((w) => '${w[0].toUpperCase()}${w.substring(1)}')
      .join(' ');
}

String formatFilterChipLabel(FilterDefDto? def, String key, String value) {
  final prefix = def?.label ?? key;
  if (def == null) return '$prefix: ${_humanizeFilterValue(value)}';
  if (def.kind == 'toggle') return prefix;
  if (def.kind == 'multi_select') {
    final parts = value.split(',').where((s) => s.isNotEmpty).map((v) {
      final match = def.options.where((o) => o.value == v).firstOrNull;
      return match?.label ?? _humanizeFilterValue(v);
    }).toList();
    return '$prefix: ${parts.join(', ')}';
  }
  final match = def.options.where((o) => o.value == value).firstOrNull;
  return '$prefix: ${match?.label ?? _humanizeFilterValue(value)}';
}

class _RemovableFilterChip extends StatelessWidget {
  const _RemovableFilterChip({required this.label, required this.onRemove});

  final String label;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final colors = LumenColors.of(context);
    return InkWell(
      onTap: onRemove,
      borderRadius: BorderRadius.circular(LumenTokens.radiusPill),
      child: Container(
        padding: const EdgeInsets.fromLTRB(12, 6, 8, 6),
        decoration: BoxDecoration(
          color: colors.accent.withValues(alpha: 0.25),
          borderRadius: BorderRadius.circular(LumenTokens.radiusPill),
          border: Border.all(color: colors.accentInk.withValues(alpha: 0.35)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              label,
              style: Theme.of(context).textTheme.labelMedium?.copyWith(
                    color: colors.text,
                    fontWeight: FontWeight.w600,
                  ),
            ),
            const SizedBox(width: 6),
            LumenIcon(LumenIconName.close, size: 14, color: colors.textMuted),
          ],
        ),
      ),
    );
  }
}

class _ExtensionFilterSheetBody extends StatefulWidget {
  const _ExtensionFilterSheetBody({
    required this.sourceName,
    required this.defs,
    required this.initialValues,
  });

  final String sourceName;
  final List<FilterDefDto> defs;
  final Map<String, String> initialValues;

  @override
  State<_ExtensionFilterSheetBody> createState() =>
      _ExtensionFilterSheetBodyState();
}

class _ExtensionFilterSheetBodyState extends State<_ExtensionFilterSheetBody> {
  late final Map<String, String> _draft = Map<String, String>.from(
    widget.initialValues,
  );
  final Map<String, TextEditingController> _textCtrls = {};
  final Map<String, String> _optionQueries = {};

  @override
  void initState() {
    super.initState();
    for (final def in widget.defs) {
      if (def.kind == 'text') {
        _textCtrls[def.key] = TextEditingController(
          text: _draft[def.key] ?? def.defaultValue,
        );
      }
    }
  }

  @override
  void dispose() {
    for (final c in _textCtrls.values) {
      c.dispose();
    }
    super.dispose();
  }

  void _resetAll() {
    setState(() {
      _draft.clear();
      _optionQueries.clear();
      for (final c in _textCtrls.values) {
        c.clear();
      }
    });
  }

  void _clearKey(String key) {
    setState(() {
      _draft.remove(key);
      _textCtrls[key]?.clear();
    });
  }

  Map<String, String> _currentActiveDraft() {
    final active = <String, String>{};
    for (final def in widget.defs) {
      final raw = def.kind == 'text'
          ? (_textCtrls[def.key]?.text.trim() ?? '')
          : (_draft[def.key]?.trim() ?? '');
      if (raw.isNotEmpty && raw != def.defaultValue) {
        active[def.key] = raw;
      }
    }
    return active;
  }

  void _apply() {
    Navigator.of(context).pop(_currentActiveDraft());
  }

  @override
  Widget build(BuildContext context) {
    final activeDraft = _currentActiveDraft();
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Filter · ${widget.sourceName}',
          style: Theme.of(context).textTheme.headlineSmall,
        ),
        if (activeDraft.isNotEmpty) ...[
          ActiveFilterChipsRow(
            key: const ValueKey('filter_sheet_active_strip'),
            defs: widget.defs,
            activeFilters: activeDraft,
            onRemove: _clearKey,
            onResetAll: _resetAll,
            showResetButton: false,
          ),
        ],
        const SizedBox(height: 12),
        Flexible(
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final def in widget.defs) ...[
                  _buildFilterField(context, def),
                  const SizedBox(height: 16),
                ],
              ],
            ),
          ),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: LumenButton(
                label: 'Reset',
                ghost: true,
                expand: true,
                onPressed: _resetAll,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: LumenButton(
                label: 'Terapkan',
                expand: true,
                onPressed: _apply,
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildFilterField(BuildContext context, FilterDefDto def) {
    final colors = LumenColors.of(context);
    if (def.kind == 'toggle') {
      final active = (_draft[def.key] ?? def.defaultValue) == 'true';
      return SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: Text(def.label, style: Theme.of(context).textTheme.titleMedium),
        value: active,
        activeThumbColor: colors.onStrong,
        activeTrackColor: colors.accentInk,
        onChanged: (v) => setState(() {
          if (v) {
            _draft[def.key] = 'true';
          } else {
            _draft.remove(def.key);
          }
        }),
      );
    }

    if (def.kind == 'text') {
      final ctrl = _textCtrls[def.key]!;
      final hasVal = ctrl.text.trim().isNotEmpty &&
          ctrl.text.trim() != def.defaultValue;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _FilterCategoryHeader(
            label: def.label,
            hasActive: hasVal,
            onClear: () => _clearKey(def.key),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: ctrl,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              hintText: def.placeholder ?? 'Masukkan ${def.label.toLowerCase()}',
              isDense: true,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(LumenTokens.radiusSm),
              ),
            ),
          ),
        ],
      );
    }

    final isMulti = def.kind == 'multi_select';
    final selectedVal = _draft[def.key] ?? def.defaultValue;
    final selectedSet = isMulti
        ? selectedVal.split(',').where((s) => s.isNotEmpty).toSet()
        : {selectedVal};
    final effectiveOptions = List<FilterOptionDto>.of(def.options);
    if (!isMulti &&
        selectedVal.isNotEmpty &&
        !effectiveOptions.any((o) => o.value == selectedVal)) {
      final label = selectedVal
          .split(RegExp(r'[-_]+'))
          .where((w) => w.isNotEmpty)
          .map((w) => '${w[0].toUpperCase()}${w.substring(1)}')
          .join(' ');
      effectiveOptions.insert(
        effectiveOptions.isNotEmpty && effectiveOptions.first.value.isEmpty
            ? 1
            : 0,
        FilterOptionDto(value: selectedVal, label: label),
      );
    }
    final query = (_optionQueries[def.key] ?? '').trim().toLowerCase();
    final filtered = query.isEmpty
        ? effectiveOptions
        : effectiveOptions
            .where((o) =>
                o.label.toLowerCase().contains(query) ||
                o.value.toLowerCase().contains(query))
            .toList();

    final chips = Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final opt in filtered)
          _FilterOptionChip(
            label: opt.label,
            selected: isMulti
                ? (opt.value.isEmpty
                    ? selectedSet.isEmpty
                    : selectedSet.contains(opt.value))
                : selectedVal == opt.value,
            onTap: () => setState(() {
              if (isMulti) {
                if (opt.value.isEmpty) {
                  _draft.remove(def.key);
                } else {
                  final next = Set<String>.from(selectedSet);
                  if (!next.remove(opt.value)) next.add(opt.value);
                  if (next.isEmpty) {
                    _draft.remove(def.key);
                  } else {
                    _draft[def.key] = next.join(',');
                  }
                }
              } else {
                if (opt.value.isEmpty) {
                  _draft.remove(def.key);
                } else {
                  _draft[def.key] = opt.value;
                }
              }
            }),
          ),
      ],
    );

    final hasActive =
        selectedVal.isNotEmpty && selectedVal != def.defaultValue;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _FilterCategoryHeader(
          label: def.label,
          hasActive: hasActive,
          onClear: () => _clearKey(def.key),
        ),
        const SizedBox(height: 8),
        if (def.options.length > 10) ...[
          TextField(
            onChanged: (v) => setState(() => _optionQueries[def.key] = v),
            decoration: InputDecoration(
              hintText: def.placeholder ?? 'Cari ${def.label.toLowerCase()}...',
              prefixIcon: Padding(
                padding: const EdgeInsets.all(12),
                child: LumenIcon(
                  LumenIconName.search,
                  size: 18,
                  color: colors.textMuted,
                ),
              ),
              isDense: true,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(LumenTokens.radiusSm),
              ),
            ),
          ),
          const SizedBox(height: 10),
          ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 180),
            child: SingleChildScrollView(child: chips),
          ),
        ] else
          chips,
      ],
    );
  }
}

class _FilterCategoryHeader extends StatelessWidget {
  const _FilterCategoryHeader({
    required this.label,
    required this.hasActive,
    required this.onClear,
  });

  final String label;
  final bool hasActive;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    final colors = LumenColors.of(context);
    return Row(
      children: [
        Expanded(
          child: Text(label, style: Theme.of(context).textTheme.titleMedium),
        ),
        if (hasActive)
          TextButton(
            onPressed: onClear,
            style: TextButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              minimumSize: const Size(36, 28),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            child: Text(
              'Hapus',
              style: Theme.of(context).textTheme.labelMedium?.copyWith(
                    color: colors.accentInk,
                    fontWeight: FontWeight.w700,
                  ),
            ),
          ),
      ],
    );
  }
}

class _FilterOptionChip extends StatelessWidget {
  const _FilterOptionChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = LumenColors.of(context);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(LumenTokens.radiusPill),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: selected ? colors.strong : colors.surface2,
          borderRadius: BorderRadius.circular(LumenTokens.radiusPill),
          border: Border.all(
            color: selected ? colors.strong : colors.line,
          ),
        ),
        child: Text(
          label,
          style: Theme.of(context).textTheme.labelMedium?.copyWith(
                color: selected ? colors.onStrong : colors.text,
              ),
        ),
      ),
    );
  }
}
