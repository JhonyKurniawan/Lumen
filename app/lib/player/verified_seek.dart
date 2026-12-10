import 'dart:async';

/// Coordinates a reliable post-open resume / quality-switch seek on remote and
/// local streams without firing premature seeks during initial buffering or
/// cancelling in-flight HTTP Range/HLS seeks.
class VerifiedSeekCoordinator {
  VerifiedSeekCoordinator({
    required this.startAt,
    required this.getDuration,
    required this.getPosition,
    required this.isBuffering,
    required this.performSeek,
    this.onLanded,
    this.now = DateTime.now,
    this.pollInterval = const Duration(milliseconds: 350),
    this.retryCooldown = const Duration(milliseconds: 2500),
    this.landingTolerance = const Duration(seconds: 6),
    this.maxAttempts = 4,
    this.maxWindow = const Duration(seconds: 30),
    this.bufferingGraceAfterDuration = const Duration(milliseconds: 600),
    this.stuckBufferingFallback = const Duration(seconds: 5),
  });

  final Duration startAt;
  final Duration Function() getDuration;
  final Duration Function() getPosition;
  final bool Function() isBuffering;
  final Future<void> Function(Duration target) performSeek;
  final VoidCallback? onLanded;
  final DateTime Function() now;
  final Duration pollInterval;
  final Duration retryCooldown;
  final Duration landingTolerance;
  final int maxAttempts;
  final Duration maxWindow;
  final Duration bufferingGraceAfterDuration;
  final Duration stuckBufferingFallback;

  Timer? _timer;
  bool _disposed = false;
  bool _seekInFlight = false;
  int _attempts = 0;
  DateTime? _startedAt;
  DateTime? _durationReadyAt;
  DateTime? _unbufferedAt;
  DateTime? _lastSeekAt;
  Duration? _computedTarget;

  bool get isActive => !_disposed && _timer != null;
  int get attempts => _attempts;

  void start() {
    if (_disposed) return;
    _startedAt = now();
    _timer?.cancel();
    _timer = Timer.periodic(pollInterval, (_) => evaluate());
    evaluate();
  }

  void cancel() {
    _disposed = true;
    _timer?.cancel();
    _timer = null;
  }

  void onDuration(Duration dur) {
    if (_disposed || dur <= Duration.zero) return;
    _durationReadyAt ??= now();
    evaluate();
  }

  void onPosition(Duration pos) {
    if (_disposed) return;
    final target = _resolveTarget();
    if (target != null && _isWithinTolerance(pos, target)) {
      _finishLanded();
      return;
    }
    evaluate();
  }

  void onBuffering(bool buffering) {
    if (_disposed) return;
    if (!buffering) {
      _unbufferedAt ??= now();
      evaluate();
    } else {
      _unbufferedAt = null;
    }
  }

  Duration? _resolveTarget() {
    if (_computedTarget != null) return _computedTarget;
    final dur = getDuration();
    if (dur <= Duration.zero) return null;
    final maxTarget = dur > const Duration(seconds: 2)
        ? dur - const Duration(seconds: 2)
        : dur;
    final target = startAt > maxTarget ? maxTarget : startAt;
    if (target <= Duration.zero) {
      cancel();
      return null;
    }
    _computedTarget = target;
    return target;
  }

  bool _isWithinTolerance(Duration pos, Duration target) =>
      (pos - target).abs() <= landingTolerance;

  void _finishLanded() {
    if (_disposed) return;
    cancel();
    onLanded?.call();
  }

  void evaluate() {
    if (_disposed || _seekInFlight) return;
    final currentTime = now();
    final started = _startedAt ?? currentTime;
    if (currentTime.difference(started) > maxWindow) {
      cancel();
      return;
    }

    final target = _resolveTarget();
    if (target == null) return;
    _durationReadyAt ??= currentTime;

    final pos = getPosition();
    if (_isWithinTolerance(pos, target)) {
      _finishLanded();
      return;
    }

    if (_attempts >= maxAttempts) {
      cancel();
      return;
    }

    final buffering = isBuffering();
    if (_attempts == 0) {
      // Wait for initial playback readiness instead of sending seek while
      // libmpv is still connecting/probing headers.
      if (buffering) {
        final stuckLongEnough =
            currentTime.difference(_durationReadyAt!) >= stuckBufferingFallback;
        if (!stuckLongEnough) return;
      } else {
        _unbufferedAt ??= currentTime;
        final readyByTick = pos > Duration.zero;
        final readyByGrace = currentTime.difference(_unbufferedAt!) >=
            bufferingGraceAfterDuration;
        if (!readyByTick && !readyByGrace) return;
      }
    } else {
      // Never abort an in-flight network seek while libmpv is actively
      // buffering the target range/segment.
      if (buffering) return;
      final lastSeek = _lastSeekAt;
      if (lastSeek != null &&
          currentTime.difference(lastSeek) < retryCooldown) {
        return;
      }
    }

    _attempts += 1;
    _lastSeekAt = currentTime;
    _seekInFlight = true;
    unawaited(
      performSeek(target).catchError((_) {}).whenComplete(() {
        _seekInFlight = false;
      }),
    );
  }
}

typedef VoidCallback = void Function();
