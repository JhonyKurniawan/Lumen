import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../theme/lumen_theme.dart';
import 'lumen_icons.dart';
import 'lumen_motion.dart';

class LumenSegmentedOption<T> {
  const LumenSegmentedOption(this.value, this.label);
  final T value;
  final String label;
}

class LumenSegmentedTabs<T> extends StatefulWidget {
  const LumenSegmentedTabs({
    super.key,
    required this.options,
    required this.selected,
    required this.onSelect,
  });

  final List<LumenSegmentedOption<T>> options;
  final T selected;
  final ValueChanged<T> onSelect;

  @override
  State<LumenSegmentedTabs<T>> createState() => _LumenSegmentedTabsState<T>();
}

class _LumenSegmentedTabsState<T> extends State<LumenSegmentedTabs<T>> {
  final GlobalKey _trackKey = GlobalKey();
  final ScrollController _scrollCtrl = ScrollController();
  List<GlobalKey> _itemKeys = const [];
  double _pillLeft = 0;
  double _pillWidth = 0;
  bool _hasMeasured = false;
  bool _animateNext = false;

  @override
  void initState() {
    super.initState();
    _syncKeys();
    _scheduleMeasure(animate: false);
  }

  @override
  void dispose() {
    _scrollCtrl.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant LumenSegmentedTabs<T> oldWidget) {
    super.didUpdateWidget(oldWidget);
    final optionsChanged = oldWidget.options.length != widget.options.length ||
        !_sameLabels(oldWidget.options, widget.options);
    if (optionsChanged) {
      _syncKeys();
      _scheduleMeasure(animate: false);
    } else if (oldWidget.selected != widget.selected) {
      _scheduleMeasure(animate: true);
    }
  }

  bool _sameLabels(
    List<LumenSegmentedOption<T>> a,
    List<LumenSegmentedOption<T>> b,
  ) {
    for (var i = 0; i < a.length; i++) {
      if (a[i].value != b[i].value || a[i].label != b[i].label) return false;
    }
    return true;
  }

  void _syncKeys() {
    _itemKeys = List<GlobalKey>.generate(
      widget.options.length,
      (_) => GlobalKey(),
    );
  }

  void _scheduleMeasure({required bool animate}) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _measureSelected(animate: animate);
    });
  }

  void _measureSelected({required bool animate}) {
    final idx = widget.options.indexWhere((o) => o.value == widget.selected);
    if (idx < 0 || idx >= _itemKeys.length) return;
    final trackCtx = _trackKey.currentContext;
    final itemCtx = _itemKeys[idx].currentContext;
    if (trackCtx == null || itemCtx == null) return;
    final trackBox = trackCtx.findRenderObject() as RenderBox?;
    final itemBox = itemCtx.findRenderObject() as RenderBox?;
    if (trackBox == null ||
        itemBox == null ||
        !trackBox.hasSize ||
        !itemBox.hasSize) {
      return;
    }
    final offset = itemBox.localToGlobal(Offset.zero, ancestor: trackBox);
    final nextLeft = offset.dx;
    final nextWidth = itemBox.size.width;
    if (_scrollCtrl.hasClients) {
      final pos = _scrollCtrl.position;
      if (pos.maxScrollExtent > 0) {
        final target = (nextLeft + nextWidth / 2 - pos.viewportDimension / 2)
            .clamp(0.0, pos.maxScrollExtent);
        if ((target - pos.pixels).abs() > 1.0) {
          final scrollDur = animate && _hasMeasured
              ? LumenMotion.resolve(context, LumenTokens.motionNormal)
              : Duration.zero;
          if (scrollDur == Duration.zero) {
            _scrollCtrl.jumpTo(target);
          } else {
            unawaited(
              _scrollCtrl.animateTo(
                target,
                duration: scrollDur,
                curve: LumenTokens.motionCurve,
              ),
            );
          }
        }
      }
    }
    if ((nextLeft - _pillLeft).abs() < 0.5 &&
        (nextWidth - _pillWidth).abs() < 0.5 &&
        _hasMeasured) {
      return;
    }
    setState(() {
      _animateNext = animate && _hasMeasured;
      _pillLeft = nextLeft;
      _pillWidth = nextWidth;
      _hasMeasured = true;
    });
  }

  @override
  Widget build(BuildContext context) {
    final colors = LumenColors.of(context);
    final duration = LumenMotion.resolve(context, LumenTokens.motionNormal);
    final pillDuration = _animateNext ? duration : Duration.zero;

    return Container(
      key: const ValueKey('segmented_tabs_capsule'),
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: colors.surface2,
        borderRadius: BorderRadius.circular(LumenTokens.radiusPill),
      ),
      child: ClipRRect(
        key: const ValueKey('segmented_tabs_viewport'),
        borderRadius: BorderRadius.circular(LumenTokens.radiusPill),
        child: SingleChildScrollView(
          controller: _scrollCtrl,
          scrollDirection: Axis.horizontal,
          child: Stack(
            key: _trackKey,
            children: [
              if (_hasMeasured && _pillWidth > 0)
                AnimatedPositioned(
                  key: const ValueKey('segmented_sliding_pill'),
                  duration: pillDuration,
                  curve: LumenTokens.motionCurve,
                  left: _pillLeft,
                  top: 0,
                  bottom: 0,
                  width: _pillWidth,
                  child: IgnorePointer(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: colors.surface,
                        borderRadius:
                            BorderRadius.circular(LumenTokens.radiusPill),
                        boxShadow: colors.cardShadow,
                      ),
                    ),
                  ),
                ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (var i = 0; i < widget.options.length; i++)
                    _SegmentedTabItem(
                      key: _itemKeys[i],
                      label: widget.options[i].label,
                      active: widget.options[i].value == widget.selected,
                      showFallbackPill: !_hasMeasured,
                      duration: duration,
                      onTap: () => widget.onSelect(widget.options[i].value),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SegmentedTabItem extends StatelessWidget {
  const _SegmentedTabItem({
    super.key,
    required this.label,
    required this.active,
    required this.showFallbackPill,
    required this.duration,
    required this.onTap,
  });

  final String label;
  final bool active;
  final bool showFallbackPill;
  final Duration duration;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = LumenColors.of(context);
    final textStyle = Theme.of(context).textTheme.labelMedium?.copyWith(
          fontSize: 14,
          fontWeight: FontWeight.w600,
          color: active ? colors.text : colors.textMuted,
        );
    return Semantics(
      button: true,
      selected: active,
      label: label,
      child: LumenPressScale(
        pressScale: 0.96,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: Container(
            constraints: const BoxConstraints(minHeight: 40, minWidth: 44),
            alignment: Alignment.center,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            decoration: showFallbackPill && active
                ? BoxDecoration(
                    color: colors.surface,
                    borderRadius: BorderRadius.circular(LumenTokens.radiusPill),
                    boxShadow: colors.cardShadow,
                  )
                : null,
            child: AnimatedDefaultTextStyle(
              duration: duration,
              curve: LumenTokens.motionCurve,
              style: textStyle ?? const TextStyle(fontSize: 14),
              child: Text(label, maxLines: 1, softWrap: false),
            ),
          ),
        ),
      ),
    );
  }
}

class LumenCategoryChip extends StatelessWidget {
  const LumenCategoryChip({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
    this.dashed = false,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;
  final bool dashed;

  @override
  Widget build(BuildContext context) {
    final colors = LumenColors.of(context);
    final dur = LumenMotion.resolve(context, LumenTokens.motionFast);
    final bg = selected ? colors.strong : colors.surface;
    final fg = selected ? colors.onStrong : colors.textMuted;

    final inner = Semantics(
      button: true,
      selected: selected,
      label: label,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(LumenTokens.radiusPill),
        child: AnimatedContainer(
          duration: dur,
          curve: LumenTokens.motionCurve,
          constraints: const BoxConstraints(minHeight: 44, minWidth: 44),
          alignment: Alignment.center,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(LumenTokens.radiusPill),
            border: dashed || selected ? null : Border.all(color: colors.line),
          ),
          child: AnimatedDefaultTextStyle(
            duration: dur,
            curve: LumenTokens.motionCurve,
            style: Theme.of(context).textTheme.labelMedium?.copyWith(color: fg) ??
                TextStyle(color: fg),
            child: Text(label),
          ),
        ),
      ),
    );

    if (!dashed || selected) {
      return LumenPressScale(
        pressScale: 0.96,
        child: Material(color: Colors.transparent, child: inner),
      );
    }

    return LumenPressScale(
      pressScale: 0.96,
      child: CustomPaint(
        painter: _DashedPillPainter(color: colors.line),
        child: Material(color: Colors.transparent, child: inner),
      ),
    );
  }
}

class _DashedPillPainter extends CustomPainter {
  const _DashedPillPainter({required this.color});
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 1.2
      ..style = PaintingStyle.stroke;
    final rrect = RRect.fromRectAndRadius(
      Offset.zero & size,
      Radius.circular(size.height / 2),
    );
    final path = Path()..addRRect(rrect);
    for (final metric in path.computeMetrics()) {
      var dist = 0.0;
      while (dist < metric.length) {
        final next = (dist + 5.0).clamp(0.0, metric.length);
        canvas.drawPath(metric.extractPath(dist, next), paint);
        dist += 9.0;
      }
    }
  }

  @override
  bool shouldRepaint(covariant _DashedPillPainter oldDelegate) =>
      oldDelegate.color != color;
}

class LumenPanel extends StatelessWidget {
  const LumenPanel({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final colors = LumenColors.of(context);
    return Material(
      color: colors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(LumenTokens.radiusLg),
        side: BorderSide(color: colors.line),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < children.length; i++) ...[
            if (i > 0) Divider(height: 1, color: colors.line),
            children[i],
          ],
        ],
      ),
    );
  }
}

class LumenSourceMark extends StatefulWidget {
  const LumenSourceMark({
    super.key,
    required this.id,
    required this.name,
    this.iconUrl,
    this.cacheLoader,
  });

  final String id;
  final String name;
  final String? iconUrl;
  final Future<String?> Function(String url)? cacheLoader;

  @override
  State<LumenSourceMark> createState() => _LumenSourceMarkState();
}

class _LumenSourceMarkState extends State<LumenSourceMark> {
  static final Map<String, String> _memoryPaths = {};
  String? _localPath;

  @override
  void initState() {
    super.initState();
    unawaited(_resolveIcon());
  }

  @override
  void didUpdateWidget(covariant LumenSourceMark oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.iconUrl != widget.iconUrl) {
      _localPath = null;
      unawaited(_resolveIcon());
    }
  }

  Future<void> _resolveIcon() async {
    final url = widget.iconUrl?.trim();
    if (url == null || url.isEmpty) return;
    final cached = _memoryPaths[url];
    if (cached != null && File(cached).existsSync()) {
      if (mounted) setState(() => _localPath = cached);
      return;
    }
    if (cached != null) {
      _memoryPaths.remove(url);
    }
    final loader = widget.cacheLoader;
    if (loader == null) return;
    try {
      final path = await loader(url);
      if (path != null && path.isNotEmpty) {
        _memoryPaths[url] = path;
        if (mounted) setState(() => _localPath = path);
      }
    } catch (_) {
      // Fallback initial letter remains visible if icon download fails.
    }
  }

  Widget _buildLetterFallback(BuildContext context, LumenColors colors) {
    final letter = widget.name.isNotEmpty ? widget.name[0].toUpperCase() : '?';
    return Container(
      width: 44,
      height: 44,
      decoration: BoxDecoration(
        color: colors.accent.withValues(alpha: 0.3),
        borderRadius: BorderRadius.circular(LumenTokens.radiusMd),
      ),
      alignment: Alignment.center,
      child: Text(
        letter,
        style: Theme.of(context).textTheme.titleMedium?.copyWith(
              fontSize: 18,
              fontWeight: FontWeight.w800,
              color: colors.accentInk,
            ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = LumenColors.of(context);
    final local = _localPath;
    if (local != null && File(local).existsSync()) {
      return Container(
        width: 44,
        height: 44,
        decoration: BoxDecoration(
          color: colors.surface2,
          borderRadius: BorderRadius.circular(LumenTokens.radiusMd),
          border: Border.all(color: colors.line),
        ),
        clipBehavior: Clip.antiAlias,
        child: Image.file(
          File(local),
          width: 44,
          height: 44,
          fit: BoxFit.contain,
          filterQuality: FilterQuality.medium,
          frameBuilder: LumenMotion.fadeImageFrame,
          errorBuilder: (_, _, _) => _buildLetterFallback(context, colors),
        ),
      );
    }
    return _buildLetterFallback(context, colors);
  }
}

class LumenButton extends StatelessWidget {
  const LumenButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.ghost = false,
    this.danger = false,
    this.expand = false,
  });

  final String label;
  final VoidCallback? onPressed;
  final LumenIconName? icon;
  final bool ghost;
  final bool danger;
  final bool expand;

  @override
  Widget build(BuildContext context) {
    final colors = LumenColors.of(context);
    final bg = ghost ? colors.surface2 : colors.strong;
    final fg = danger
        ? colors.danger
        : (ghost ? colors.text : colors.onStrong);

    final child = Semantics(
      button: true,
      enabled: onPressed != null,
      label: label,
      child: LumenPressScale(
        pressScale: 0.97,
        enabled: onPressed != null,
        child: Material(
          color: bg,
          borderRadius: BorderRadius.circular(LumenTokens.radiusPill),
          child: InkWell(
            onTap: onPressed,
            borderRadius: BorderRadius.circular(LumenTokens.radiusPill),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 44, minWidth: 44),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 11),
                child: Row(
                  mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    if (icon != null) ...[
                      LumenIcon(icon!, size: 18, color: fg),
                      const SizedBox(width: 8),
                    ],
                    Flexible(
                      child: Text(
                        label,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.labelLarge?.copyWith(
                              fontWeight: FontWeight.w700,
                              color: fg,
                            ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
    return expand ? SizedBox(width: double.infinity, child: child) : child;
  }
}

class LumenIconButton extends StatelessWidget {
  const LumenIconButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    this.color,
    this.background,
  });

  final LumenIconName icon;
  final String tooltip;
  final VoidCallback onPressed;
  final Color? color;
  final Color? background;

  @override
  Widget build(BuildContext context) {
    final colors = LumenColors.of(context);
    return Semantics(
      button: true,
      label: tooltip,
      child: Tooltip(
        message: tooltip,
        child: LumenPressScale(
          pressScale: 0.92,
          child: Material(
            color: background ?? Colors.transparent,
            borderRadius: BorderRadius.circular(12),
            child: InkWell(
              onTap: onPressed,
              borderRadius: BorderRadius.circular(12),
              hoverColor: colors.surface2,
              child: SizedBox(
                width: 44,
                height: 44,
                child: Center(
                  child: LumenIcon(
                    icon,
                    size: 22,
                    color: color ?? colors.text,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class LumenNoteBanner extends StatelessWidget {
  const LumenNoteBanner({super.key, required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final colors = LumenColors.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: colors.accent.withValues(alpha: 0.2),
        borderRadius: BorderRadius.circular(LumenTokens.radiusMd),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          LumenIcon(LumenIconName.info, size: 18, color: colors.accentInk),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              text,
              style: Theme.of(context)
                  .textTheme
                  .bodySmall
                  ?.copyWith(color: colors.text),
            ),
          ),
        ],
      ),
    );
  }
}

class LumenErrorView extends StatelessWidget {
  const LumenErrorView({
    super.key,
    required this.message,
    required this.onRetry,
    this.title = 'Gagal memuat data',
    this.secondaryLabel,
    this.onSecondaryAction,
  });

  final String title;
  final String message;
  final VoidCallback onRetry;
  final String? secondaryLabel;
  final VoidCallback? onSecondaryAction;

  @override
  Widget build(BuildContext context) {
    final colors = LumenColors.of(context);
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 440),
        child: Container(
          padding: const EdgeInsets.all(24),
          decoration: BoxDecoration(
            color: colors.surface,
            borderRadius: BorderRadius.circular(LumenTokens.radiusLg),
            border: Border.all(color: colors.line),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              LumenIcon(LumenIconName.info, size: 32, color: colors.danger),
              const SizedBox(height: 12),
              Text(title, style: Theme.of(context).textTheme.titleMedium),
              const SizedBox(height: 6),
              Text(
                message,
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodySmall,
              ),
              const SizedBox(height: 16),
              Wrap(
                spacing: 10,
                runSpacing: 10,
                alignment: WrapAlignment.center,
                children: [
                  if (secondaryLabel != null && onSecondaryAction != null)
                    LumenButton(
                      label: secondaryLabel!,
                      icon: LumenIconName.browse,
                      onPressed: onSecondaryAction,
                    ),
                  LumenButton(
                    label: 'Coba lagi',
                    icon: LumenIconName.refresh,
                    ghost: secondaryLabel != null && onSecondaryAction != null,
                    onPressed: onRetry,
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

Future<T?> showLumenSheet<T>({
  required BuildContext context,
  required WidgetBuilder builder,
}) {
  final width = MediaQuery.sizeOf(context).width;
  final colors = LumenColors.of(context);
  final reduced = MediaQuery.disableAnimationsOf(context);

  if (width >= LumenTokens.breakpointTablet) {
    return showGeneralDialog<T>(
      context: context,
      barrierDismissible: true,
      barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
      barrierColor: colors.scrim,
      transitionDuration: reduced ? Duration.zero : LumenMotion.page,
      pageBuilder: (ctx, _, _) => Dialog(
        backgroundColor: colors.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(24),
        ),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 500, maxHeight: 680),
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: builder(ctx),
          ),
        ),
      ),
      transitionBuilder: (ctx, animation, _, child) {
        if (reduced) return child;
        final curved = CurvedAnimation(
          parent: animation,
          curve: LumenTokens.motionCurve,
          reverseCurve: Curves.easeInCubic,
        );
        return FadeTransition(
          opacity: curved,
          child: SlideTransition(
            position: Tween<Offset>(
              begin: const Offset(0, 0.03),
              end: Offset.zero,
            ).animate(curved),
            child: ScaleTransition(
              scale: Tween<double>(begin: 0.95, end: 1.0).animate(curved),
              child: child,
            ),
          ),
        );
      },
    );
  }

  final maxHeight = MediaQuery.sizeOf(context).height * 0.88;
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    constraints: BoxConstraints(maxHeight: maxHeight),
    barrierColor: colors.scrim,
    backgroundColor: colors.surface,
    sheetAnimationStyle: AnimationStyle(
      duration: reduced ? Duration.zero : LumenMotion.sheet,
      reverseDuration: reduced ? Duration.zero : LumenMotion.sheetReverse,
      curve: LumenTokens.motionCurve,
      reverseCurve: Curves.easeInCubic,
    ),
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (ctx) => SafeArea(
      top: false,
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          20,
          10,
          20,
          16 + MediaQuery.viewInsetsOf(ctx).bottom,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 42,
              height: 5,
              margin: const EdgeInsets.only(bottom: 14),
              decoration: BoxDecoration(
                color: colors.line,
                borderRadius: BorderRadius.circular(9),
              ),
            ),
            Flexible(child: builder(ctx)),
          ],
        ),
      ),
    ),
  );
}
