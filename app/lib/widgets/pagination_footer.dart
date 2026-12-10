import 'package:material_ui/material_ui.dart';

import '../theme/lumen_theme.dart';
import 'lumen_controls.dart';
import 'lumen_icons.dart';

const double kAutoLoadTriggerExtent = 300;
const Duration kAutoLoadCooldown = Duration(milliseconds: 800);

/// Returns true when the scroll viewport is near the bottom and safe to auto-fetch
/// the next page without risking rapid duplicate requests on fast drags.
bool shouldAutoLoadNextPage({
  required ScrollController controller,
  required bool loading,
  required bool loadingMore,
  required bool hasNext,
  required String? loadMoreError,
  required DateTime? lastLoadFinishedAt,
  DateTime? now,
}) {
  if (loading || loadingMore || !hasNext || loadMoreError != null) {
    return false;
  }
  if (!controller.hasClients) return false;
  final pos = controller.position;
  if (pos.maxScrollExtent <= 0) return false;
  if (pos.pixels < pos.maxScrollExtent - kAutoLoadTriggerExtent) return false;
  if (lastLoadFinishedAt != null) {
    final current = now ?? DateTime.now();
    if (current.difference(lastLoadFinishedAt) < kAutoLoadCooldown) {
      return false;
    }
  }
  return true;
}

class LumenPaginationFooter extends StatelessWidget {
  const LumenPaginationFooter({
    super.key,
    required this.currentPage,
    required this.hasNext,
    required this.loadingMore,
    required this.error,
    required this.hasItems,
    required this.onLoadMore,
  });

  final int currentPage;
  final bool hasNext;
  final bool loadingMore;
  final String? error;
  final bool hasItems;
  final VoidCallback onLoadMore;

  @override
  Widget build(BuildContext context) {
    final colors = LumenColors.of(context);
    if (!hasItems) return const SizedBox.shrink();

    Widget child;
    if (loadingMore) {
      child = Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const SizedBox(
            width: 18,
            height: 18,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
          const SizedBox(width: 10),
          Text(
            'Loading...',
            style: Theme.of(context)
                .textTheme
                .bodySmall
                ?.copyWith(color: colors.textMuted),
          ),
        ],
      );
    } else if (error != null) {
      child = Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            'Gagal memuat halaman berikutnya: $error',
            textAlign: TextAlign.center,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context)
                .textTheme
                .bodySmall
                ?.copyWith(color: colors.danger),
          ),
          const SizedBox(height: 10),
          LumenButton(
            label: 'Coba lagi',
            icon: LumenIconName.refresh,
            ghost: true,
            onPressed: onLoadMore,
          ),
        ],
      );
    } else if (hasNext) {
      child = LumenButton(
        label: 'Muat lebih banyak',
        ghost: true,
        onPressed: onLoadMore,
      );
    } else if (currentPage > 1) {
      child = Text(
        'Semua halaman sudah dimuat.',
        style: Theme.of(context)
            .textTheme
            .bodySmall
            ?.copyWith(color: colors.textMuted),
      );
    } else {
      return const SizedBox.shrink();
    }

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 22),
      child: Center(child: child),
    );
  }
}
