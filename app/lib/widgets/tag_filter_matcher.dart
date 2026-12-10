import '../src/rust/api/dto.dart';

class TagFilterResolution {
  const TagFilterResolution({
    this.query = '',
    this.filters = const {},
  });

  final String query;
  final Map<String, String> filters;
}

const Set<String> _preferredTagKeys = {
  'genre',
  'genres',
  'category',
  'categories',
  'tag',
  'tags',
};

const Set<String> _nonTopicKeys = {
  'sort',
  'order',
  'orderby',
  'period',
  'date',
  'duration',
  'status',
  'type',
  'movieyear',
  'year',
  'country',
  'quality',
};

String _slugify(String raw) {
  return raw
      .trim()
      .toLowerCase()
      .replaceAll(RegExp(r'^#+'), '')
      .replaceAll(RegExp(r'[^a-z0-9]+'), '-')
      .replaceAll(RegExp(r'^-+|-+$'), '');
}

bool _isNumericIdSelect(FilterDefDto def) {
  final nonEmpty =
      def.options.map((o) => o.value.trim()).where((v) => v.isNotEmpty).toList();
  if (nonEmpty.isEmpty) return false;
  final digitsOnly = RegExp(r'^\d+$');
  return nonEmpty.every(digitsOnly.hasMatch);
}

/// Maps a genre/tag chip clicked in a media description into either:
/// 1. A matching extension select filter option (`{filterKey: optionValue}`),
/// 2. An extension text tag/genre filter (`{filterKey: tag}`),
/// 3. A slug-based topic select filter (`{filterKey: slug}`) when the extension
///    accepts arbitrary genre/category slugs not listed in cached options, or
/// 4. A fallback source-scoped search query (`query: tag`).
TagFilterResolution matchTagToExtensionFilter(
  List<FilterDefDto> defs,
  String rawTag,
) {
  final clean = rawTag.trim().replaceFirst(RegExp(r'^#+'), '').trim();
  if (clean.isEmpty) return const TagFilterResolution();

  final lower = clean.toLowerCase();
  final slug = _slugify(clean);

  final preferredSelects = <FilterDefDto>[
    for (final d in defs)
      if (d.kind == 'select' && _preferredTagKeys.contains(d.key.toLowerCase()))
        d,
  ];
  final orderedSelects = <FilterDefDto>[
    ...preferredSelects,
    for (final d in defs)
      if (d.kind == 'select' &&
          !_preferredTagKeys.contains(d.key.toLowerCase()) &&
          !_nonTopicKeys.contains(d.key.toLowerCase()))
        d,
  ];

  // Pass 1: exact label/value match or normalized slug match in select options.
  for (final def in orderedSelects) {
    for (final opt in def.options) {
      final optVal = opt.value.trim();
      if (optVal.isEmpty) continue;
      final optValLower = optVal.toLowerCase();
      final optLabelLower = opt.label.trim().toLowerCase();
      if (optLabelLower == lower ||
          optValLower == lower ||
          (slug.isNotEmpty &&
              (_slugify(opt.label) == slug || _slugify(optVal) == slug))) {
        return TagFilterResolution(filters: {def.key: optVal});
      }
    }
  }

  // Pass 2: text filter specifically meant for tags/genres/categories.
  for (final def in defs) {
    if (def.kind == 'text' && _preferredTagKeys.contains(def.key.toLowerCase())) {
      return TagFilterResolution(filters: {def.key: clean});
    }
  }

  // Pass 2.5: slug-based genre/category/tag select filter accepts valid slugs
  // directly even if the specific genre wasn't present in the cached dropdown.
  // Numeric-ID selects (e.g. Pornhub `c=101`) are skipped and fall back to search.
  if (slug.isNotEmpty) {
    for (final def in preferredSelects) {
      if (!_isNumericIdSelect(def)) {
        return TagFilterResolution(filters: {def.key: slug});
      }
    }
  }

  // Pass 3: fallback to source-scoped keyword search so every chip remains useful.
  return TagFilterResolution(query: clean);
}
