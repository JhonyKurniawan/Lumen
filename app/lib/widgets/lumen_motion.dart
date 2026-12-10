import 'package:material_ui/material_ui.dart';

import '../theme/lumen_theme.dart';

/// Shared motion helpers grounded in DESIGN.md §7 (140–240ms, cubic-bezier
/// (0.22, 1, 0.36, 1), transform/opacity only, honoring OS reduced motion).
class LumenMotion {
  const LumenMotion._();

  static const Duration tap = Duration(milliseconds: 110);
  static const Duration page = Duration(milliseconds: 220);
  static const Duration sheet = Duration(milliseconds: 240);
  static const Duration sheetReverse = Duration(milliseconds: 190);
  static const Duration imageFade = Duration(milliseconds: 180);

  static Duration resolve(
    BuildContext context, [
    Duration base = LumenTokens.motionNormal,
  ]) {
    return MediaQuery.disableAnimationsOf(context) ? Duration.zero : base;
  }

  /// Smooth GPU-composited image fade-in that skips animation when a frame is
  /// already decoded synchronously from memory cache.
  static Widget fadeImageFrame(
    BuildContext context,
    Widget child,
    int? frame,
    bool wasSynchronouslyLoaded,
  ) {
    if (wasSynchronouslyLoaded) return child;
    final dur = resolve(context, imageFade);
    if (dur == Duration.zero) return child;
    return AnimatedOpacity(
      opacity: frame == null ? 0.0 : 1.0,
      duration: dur,
      curve: LumenTokens.motionCurve,
      child: child,
    );
  }
}

/// Tactile press & optional desktop hover scale wrapper using [Listener] so it
/// never interferes with [InkWell] tap or long-press gesture disambiguation.
class LumenPressScale extends StatefulWidget {
  const LumenPressScale({
    super.key,
    required this.child,
    this.pressScale = 0.97,
    this.hoverScale = 1.0,
    this.enabled = true,
  });

  final Widget child;
  final double pressScale;
  final double hoverScale;
  final bool enabled;

  @override
  State<LumenPressScale> createState() => _LumenPressScaleState();
}

class _LumenPressScaleState extends State<LumenPressScale> {
  bool _pressed = false;
  bool _hovered = false;

  void _setPressed(bool value) {
    if (_pressed == value) return;
    if (mounted) setState(() => _pressed = value);
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.enabled) return widget.child;
    final reduced = MediaQuery.disableAnimationsOf(context);
    if (reduced) return widget.child;

    final scale = _pressed
        ? widget.pressScale
        : (_hovered ? widget.hoverScale : 1.0);
    final duration = _pressed ? LumenMotion.tap : LumenTokens.motionFast;

    Widget inner = Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (_) => _setPressed(true),
      onPointerUp: (_) => _setPressed(false),
      onPointerCancel: (_) => _setPressed(false),
      child: AnimatedScale(
        scale: scale,
        duration: duration,
        curve: LumenTokens.motionCurve,
        child: widget.child,
      ),
    );

    if (widget.hoverScale != 1.0) {
      inner = MouseRegion(
        onEnter: (_) {
          if (!_hovered && mounted) setState(() => _hovered = true);
        },
        onExit: (_) {
          if (_hovered && mounted) setState(() => _hovered = false);
        },
        child: inner,
      );
    }

    return inner;
  }
}

/// One-shot transform + opacity entrance transition for screens, overlays,
/// floating cards, and dialogs. Always settles deterministically.
class LumenEntrance extends StatefulWidget {
  const LumenEntrance({
    super.key,
    required this.child,
    this.duration = LumenMotion.page,
    this.beginOffset = const Offset(0, 0.025),
    this.beginScale = 1.0,
    this.beginOpacity = 0.0,
  });

  final Widget child;
  final Duration duration;
  final Offset beginOffset;
  final double beginScale;
  final double beginOpacity;

  @override
  State<LumenEntrance> createState() => _LumenEntranceState();
}

class _LumenEntranceState extends State<LumenEntrance>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;
  late Animation<double> _curved;
  bool _started = false;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(vsync: this, duration: widget.duration);
    _curved = CurvedAnimation(parent: _ctrl, curve: LumenTokens.motionCurve);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    if (MediaQuery.disableAnimationsOf(context) ||
        widget.duration == Duration.zero) {
      _ctrl.value = 1.0;
    } else {
      _ctrl.forward();
    }
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    Widget result = widget.child;
    if (widget.beginScale != 1.0) {
      result = ScaleTransition(
        scale: Tween<double>(begin: widget.beginScale, end: 1.0).animate(_curved),
        child: result,
      );
    }
    if (widget.beginOffset != Offset.zero) {
      result = SlideTransition(
        position: Tween<Offset>(
          begin: widget.beginOffset,
          end: Offset.zero,
        ).animate(_curved),
        child: result,
      );
    }
    if (widget.beginOpacity < 1.0) {
      result = FadeTransition(
        opacity: Tween<double>(
          begin: widget.beginOpacity,
          end: 1.0,
        ).animate(_curved),
        child: result,
      );
    }
    return result;
  }
}

/// Smoothly reveals or dismisses contextual UI bars (such as [SelectionActionBar])
/// with opacity + subtle vertical slide, removing the child completely when hidden.
class LumenAnimatedReveal extends StatelessWidget {
  const LumenAnimatedReveal({
    super.key,
    required this.visible,
    required this.child,
    this.topSpacing = 10,
  });

  final bool visible;
  final Widget child;
  final double topSpacing;

  @override
  Widget build(BuildContext context) {
    final dur = LumenMotion.resolve(context, LumenTokens.motionNormal);
    return AnimatedSwitcher(
      duration: dur,
      reverseDuration: LumenMotion.resolve(context, LumenTokens.motionFast),
      switchInCurve: LumenTokens.motionCurve,
      switchOutCurve: Curves.easeInCubic,
      transitionBuilder: (widget, animation) {
        return FadeTransition(
          opacity: animation,
          child: SizeTransition(
            sizeFactor: animation,
            alignment: Alignment.topCenter,
            child: SlideTransition(
              position: Tween<Offset>(
                begin: const Offset(0, -0.12),
                end: Offset.zero,
              ).animate(animation),
              child: widget,
            ),
          ),
        );
      },
      child: visible
          ? Padding(
              key: const ValueKey('lumen_reveal_visible'),
              padding: EdgeInsets.only(top: topSpacing),
              child: child,
            )
          : const SizedBox.shrink(key: ValueKey('lumen_reveal_hidden')),
    );
  }
}
