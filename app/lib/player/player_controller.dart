import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../platform/system_media_controls.dart';
import '../src/rust/api/dto.dart';
import '../state/app_controller.dart';
import 'player_engine.dart';

/// Parses vertical resolution height (e.g. `1080p` -> `1080`, `1280 × 720` -> `720`,
/// `4K` -> `2160`, `FHD` -> `1080`, `HD`/`MP4HD` -> `720`, `SD` -> `480`) from a label.
int? parseQualityHeight(String? raw) {
  if (raw == null) return null;
  final lower = raw.trim().toLowerCase();
  if (lower.isEmpty) return null;

  // 1. Explicit WxH / W×H dimensions: always use the vertical height (group 2),
  // never the horizontal width (e.g. `1280 × 720` -> 720, not 1280).
  final dimMatch = RegExp(
    r'(?:^|[^0-9])(\d{3,4})\s*[x×]\s*(\d{3,4})(?:[^0-9]|$)',
  ).firstMatch(lower);
  if (dimMatch != null) {
    final h = int.tryParse(dimMatch.group(2)!);
    if (h != null && h >= 144 && h <= 4320) return h;
  }

  // 2. Explicit `<height>p` notation (e.g. `720p`, `1080P`, `x264 720p`, `HD720p`).
  final pMatch = RegExp(r'(?:^|[^0-9])(\d{3,4})\s*p(?![a-z])').firstMatch(lower);
  if (pMatch != null) {
    final h = int.tryParse(pMatch.group(1)!);
    if (h != null && h >= 144 && h <= 4320) return h;
  }

  // 3. Semantic resolution aliases (higher tiers checked before generic `hd`).
  if (RegExp(r'\b4k\b|\buhd\b').hasMatch(lower)) return 2160;
  if (RegExp(r'\b2k\b|\bqhd\b').hasMatch(lower)) return 1440;
  if (RegExp(r'\bfhd\b|full\s*hd').hasMatch(lower)) return 1080;
  if (RegExp(r'mp4hd|\bhd\b|(?:stream|watch7?|odesu|desu)hd\b')
      .hasMatch(lower)) {
    return 720;
  }
  if (RegExp(r'\bsd\b').hasMatch(lower)) return 480;

  // 4. Bare standard heights without `p` suffix (avoids misparsing years or
  // codec numbers like `2026` or `x264` as video resolutions).
  final bareMatch = RegExp(
    r'(?:^|[^0-9])(2160|1440|1080|720|576|540|480|360|240|144)(?:[^0-9]|$)',
  ).firstMatch(lower);
  if (bareMatch != null) {
    return int.tryParse(bareMatch.group(1)!);
  }
  return null;
}

/// Resolves the vertical height of a [VideoSourceDto] from its quality label,
/// falling back to its server label when quality is missing or non-numeric.
int? resolveSourceHeight(VideoSourceDto source) {
  return parseQualityHeight(source.quality) ??
      parseQualityHeight(source.server);
}

/// Ranks all source indices in priority order according to the user's
/// `player_default_quality` setting (`highest`, `1080p`, `720p`, `480p`, `360p`).
///
/// For a fixed target (e.g. `1080p`), priority is:
/// 1. Exact matches (`height == target`)
/// 2. Highest available below target (`height < target`, descending, e.g. `720p` then `480p`)
/// 3. Closest available above target (`height > target`, ascending)
/// 4. Sources with unknown resolution
/// Ties preserve original source order.
List<int> rankSourceIndices(List<VideoSourceDto> sources, String preference) {
  if (sources.isEmpty) return const [];
  if (sources.length == 1) return const [0];

  final known = <(int index, int height)>[];
  final unknown = <int>[];
  for (var i = 0; i < sources.length; i++) {
    final h = resolveSourceHeight(sources[i]);
    if (h != null) {
      known.add((i, h));
    } else {
      unknown.add(i);
    }
  }
  if (known.isEmpty) {
    return List<int>.generate(sources.length, (i) => i);
  }

  final pref = preference.trim().toLowerCase();
  final target =
      pref == 'highest' || pref.isEmpty ? null : parseQualityHeight(pref);
  if (target == null) {
    known.sort((a, b) {
      final cmp = b.$2.compareTo(a.$2);
      return cmp != 0 ? cmp : a.$1.compareTo(b.$1);
    });
    return [...known.map((e) => e.$1), ...unknown];
  }

  final exact = <int>[];
  final below = <(int index, int height)>[];
  final above = <(int index, int height)>[];
  for (final item in known) {
    if (item.$2 == target) {
      exact.add(item.$1);
    } else if (item.$2 < target) {
      below.add(item);
    } else {
      above.add(item);
    }
  }
  below.sort((a, b) {
    final cmp = b.$2.compareTo(a.$2);
    return cmp != 0 ? cmp : a.$1.compareTo(b.$1);
  });
  above.sort((a, b) {
    final cmp = a.$2.compareTo(b.$2);
    return cmp != 0 ? cmp : a.$1.compareTo(b.$1);
  });

  return [
    ...exact,
    ...below.map((e) => e.$1),
    ...above.map((e) => e.$1),
    ...unknown,
  ];
}

/// Picks the preferred source index according to the user's `player_default_quality`
/// setting (`highest`, `1080p`, `720p`, `480p`, `360p`).
int pickDefaultSourceIndex(List<VideoSourceDto> sources, String preference) {
  final ranked = rankSourceIndices(sources, preference);
  return ranked.isEmpty ? 0 : ranked.first;
}

class LumenPlayerController extends ChangeNotifier {
  LumenPlayerController({
    required this.appController,
    required this.media,
    required this.episodes,
    required int initialEpisodeIndex,
    required PlayerEngineFactory engineFactory,
    this.onMessage,
    bool? enableSnapBackGuard,
  })  : _episodeIndex = initialEpisodeIndex.clamp(0, episodes.length - 1),
        engine = engineFactory(),
        _enableSnapBackGuard = enableSnapBackGuard ?? Platform.isAndroid {
    _rate = _parseSpeed(appController.settings['player_speed'] ?? '1x');
    _bindStreams();
    unawaited(snapshotSystemControls());
  }

  final AppController appController;
  final MediaRefDto media;
  final List<EpisodeDto> episodes;
  final LumenPlayerEngine engine;
  final ValueChanged<String>? onMessage;
  final bool _enableSnapBackGuard;

  int _episodeIndex;
  bool _loading = true;
  String? _error;
  String _origin = 'online';
  String? _httpProxy;
  List<VideoSourceDto> _sources = const [];
  List<int> _fallbackOrder = const [];
  int _fallbackCursor = 0;
  int _selectedSourceIndex = 0;
  SkipMarkDto? _skipMark;
  bool _autoSkipApplied = false;

  Duration _position = Duration.zero;
  Duration _duration = Duration.zero;
  bool _isPlaying = false;
  bool _isBuffering = false;
  double _rate = 1.0;
  double _brightness = 1.0;
  double _volume = 100.0;
  double _lastNonZeroVolume = 100.0;
  bool _hasSystemVolume = false;
  bool _hasSystemBrightness = false;
  double? _savedSystemVolume;
  bool _volumeModified = false;
  bool _brightnessModified = false;
  bool _isLooping = false;
  Size? _videoSize;

  SubtitleDto? _activeSubtitle;
  double _subtitleFontSize = 22.0;
  SubtitleStylePreset _subtitleStyle = SubtitleStylePreset.shadow;

  int? _autoNextCountdown;
  bool _autoNextCancelled = false;
  Timer? _autoNextTimer;
  Timer? _progressTimer;
  Timer? _retryTimer;
  bool _sourceOpenedOk = false;
  bool _recoveryInFlight = false;
  bool _refreshedSourcesOnce = false;
  int _retryCountForSource = 0;
  Duration? _lastRequestedStartAt;
  Duration? _pendingSeekTarget;
  DateTime? _pendingSeekUntil;
  Duration _lastGoodPosition = Duration.zero;
  int _snapBackRecoveries = 0;
  DateTime? _lastUserSeekAt;
  final List<StreamSubscription<dynamic>> _subs = [];
  bool _disposed = false;
  bool _closed = false;

  EpisodeDto get currentEpisode => episodes[_episodeIndex];
  bool get hasNextEpisode => _episodeIndex + 1 < episodes.length;
  EpisodeDto? get nextEpisode =>
      hasNextEpisode ? episodes[_episodeIndex + 1] : null;

  bool get loading => _loading;
  String? get error => _error;
  String get origin => _origin;
  List<VideoSourceDto> get sources => _sources;
  int get selectedSourceIndex => _selectedSourceIndex;
  VideoSourceDto? get activeSource =>
      _sources.isNotEmpty ? _sources[_selectedSourceIndex] : null;
  SkipMarkDto? get skipMark => _skipMark;

  Duration get position => _position;
  Duration get duration => _duration;
  bool get isPlaying => _isPlaying;
  bool get isBuffering => _isBuffering;
  double get rate => _rate;
  double get brightness => _brightness;
  bool get usesNativeBrightness => _hasSystemBrightness;
  double get volume => _volume;
  double get maxVolume => Platform.isAndroid ? 200.0 : 100.0;
  bool get isMuted => _volume <= 0.01;
  bool get isLooping => _isLooping;
  Size? get videoSize => _videoSize;
  bool get isPortraitVideo =>
      _videoSize != null && _videoSize!.height > _videoSize!.width;
  SubtitleDto? get activeSubtitle => _activeSubtitle;
  double get subtitleFontSize => _subtitleFontSize;
  SubtitleStylePreset get subtitleStyle => _subtitleStyle;
  int? get autoNextCountdown => _autoNextCountdown;

  bool get autoNextEnabled =>
      (appController.settings['player_auto_next'] ?? 'true') == 'true';
  bool get autoSkipEnabled =>
      (appController.settings['player_auto_skip'] ?? 'false') == 'true';
  bool get autoRotateEnabled =>
      (appController.settings['player_auto_rotate'] ?? 'true') == 'true';
  String get defaultQualityPreference =>
      appController.settings['player_default_quality'] ?? 'highest';

  bool get showSkipIntroPill {
    if (media.kind == 'video' || _loading || _error != null) return false;
    final posMs = _position.inMilliseconds;
    final mark = _skipMark;
    if (mark != null && mark.introStartMs != null && mark.introEndMs != null) {
      return posMs >= mark.introStartMs! - 3000 &&
          posMs < mark.introEndMs! - 2000;
    }
    return posMs <= 180_000;
  }

  String get skipIntroLabel {
    final mark = _skipMark;
    if (mark != null && mark.introEndMs != null) {
      final deltaSec =
          ((mark.introEndMs! - _position.inMilliseconds) / 1000).round();
      if (deltaSec > 0 && deltaSec <= 240) {
        return 'Lewati intro +$deltaSec dtk';
      }
      return 'Lewati intro';
    }
    return 'Lewati intro +85 dtk';
  }

  void _bindStreams() {
    _subs.add(engine.positionStream.listen(_onPosition));
    _subs.add(engine.durationStream.listen((d) {
      _duration = d;
      if (d > Duration.zero) {
        _sourceOpenedOk = true;
        _recoveryInFlight = false;
        _error = null;
      }
      _notify();
    }));
    _subs.add(engine.playingStream.listen((p) {
      final wasPlaying = _isPlaying;
      _isPlaying = p;
      // Note: do NOT set `_sourceOpenedOk = true` here; `media_kit` emits
      // `playing = true` synchronously inside `open(play: true)` BEFORE the
      // network stream actually connects.
      if (wasPlaying && !p) {
        unawaited(saveProgressNow());
      }
      _notify();
    }));
    _subs.add(engine.bufferingStream.listen((b) {
      final wasBuffering = _isBuffering;
      _isBuffering = b;
      if (_pendingSeekTarget != null && (b || wasBuffering)) {
        final extended = DateTime.now().add(const Duration(seconds: 12));
        if (_pendingSeekUntil == null || extended.isAfter(_pendingSeekUntil!)) {
          _pendingSeekUntil = extended;
        }
      }
      _notify();
    }));
    _subs.add(engine.errorStream.listen(_onEngineError));
    if (engine case final VideoDimensionsProvider dims) {
      _videoSize = dims.videoSize;
      _subs.add(dims.videoSizeStream.listen((sz) {
        if (sz.width > 0 && sz.height > 0 && sz != _videoSize) {
          _videoSize = sz;
          _notify();
        }
      }));
    }

    _progressTimer = Timer.periodic(
      const Duration(seconds: 10),
      (_) => unawaited(saveProgressNow()),
    );
  }

  Future<void> loadCurrentEpisode() async {
    _cancelAutoNextTimer();
    _autoNextCancelled = false;
    _autoSkipApplied = false;
    _refreshedSourcesOnce = false;
    _recoveryInFlight = false;
    _lastGoodPosition = Duration.zero;
    _snapBackRecoveries = 0;
    _lastUserSeekAt = null;
    _loading = true;
    _isBuffering = false;
    _error = null;
    _notify();

    try {
      final res = await appController.backend.resolvePlayback(
        media,
        currentEpisode,
      );
      if (_disposed) return;

      _origin = res.origin;
      _httpProxy = res.httpProxy;
      _sources = res.sources;
      _fallbackOrder = rankSourceIndices(_sources, defaultQualityPreference);
      _fallbackCursor = 0;
      _selectedSourceIndex =
          _fallbackOrder.isEmpty ? 0 : _fallbackOrder.first;
      _skipMark = res.skipMark;
      if (res.durationMs > 0) {
        _duration = Duration(milliseconds: res.durationMs);
      }

      if (_sources.isEmpty) {
        _error = 'Tidak ada sumber video yang dapat diputar.';
        _loading = false;
        _notify();
        return;
      }

      final resumeMs = res.resumePositionMs;
      final nearEndMarginMs = res.durationMs > 0
          ? math.min(15_000, res.durationMs ~/ 10)
          : 15_000;
      final startAt = (resumeMs > 0 &&
              (res.durationMs <= 0 || resumeMs < res.durationMs - nearEndMarginMs))
          ? Duration(milliseconds: resumeMs)
          : Duration.zero;
      _position = startAt;

      await _openSource(_selectedSourceIndex, startAt: startAt);
      _loading = false;
      _notify();
    } catch (e) {
      if (_disposed) return;
      _error = e.toString();
      _loading = false;
      _notify();
    }
  }

  Future<void> switchSource(int index) async {
    if (index < 0 || index >= _sources.length) return;
    final resume = _position > Duration.zero
        ? _position
        : (_pendingSeekTarget ?? _lastRequestedStartAt ?? Duration.zero);
    _selectedSourceIndex = index;
    _fallbackOrder = [
      index,
      ..._fallbackOrder.where((i) => i != index && i >= 0 && i < _sources.length),
    ];
    _fallbackCursor = 0;
    _notify();
    await _openSource(index, startAt: resume);
  }

  Future<void> _openSource(
    int index, {
    Duration? startAt,
    bool isRetry = false,
  }) async {
    _retryTimer?.cancel();
    _retryTimer = null;
    _sourceOpenedOk = false;
    _recoveryInFlight = false;
    if (!isRetry) {
      _retryCountForSource = 0;
    }
    final validStart = startAt != null && startAt > Duration.zero ? startAt : null;
    _lastRequestedStartAt = validStart;
    if (validStart != null) {
      _pendingSeekTarget = validStart;
      _pendingSeekUntil = DateTime.now().add(const Duration(seconds: 20));
      _position = validStart;
    } else {
      _pendingSeekTarget = null;
      _pendingSeekUntil = null;
    }
    final src = _sources[index];
    _activeSubtitle = src.subtitles.isNotEmpty ? src.subtitles.first : null;
    await engine.open(
      src.url,
      headers: src.headers,
      startAt: validStart,
      httpProxy: _httpProxy,
    );
    await engine.setRate(_rate);
    if (engine case final LoopablePlayerEngine loopable) {
      await loopable.setLoop(_isLooping);
    }
    if (_activeSubtitle != null) {
      await engine.setSubtitle(_activeSubtitle);
    }
  }

  Future<void> toggleLoop() async {
    _isLooping = !_isLooping;
    if (_isLooping) {
      _cancelAutoNextTimer();
    }
    if (engine case final LoopablePlayerEngine loopable) {
      await loopable.setLoop(_isLooping);
    }
    _notify();
    onMessage?.call(
      _isLooping ? 'Ulangi pemutaran aktif' : 'Ulangi pemutaran nonaktif',
    );
  }

  Future<void> _refreshOnlineSourcesAndRetry() async {
    try {
      final res = await appController.backend.resolvePlayback(
        media,
        currentEpisode,
      );
      if (_disposed || _closed) return;
      if (res.sources.isNotEmpty) {
        _origin = res.origin;
        _httpProxy = res.httpProxy;
        _sources = res.sources;
        _fallbackOrder = rankSourceIndices(_sources, defaultQualityPreference);
        _fallbackCursor = 0;
        _selectedSourceIndex =
            _fallbackOrder.isEmpty ? 0 : _fallbackOrder.first;
        _retryCountForSource = 0;
        _notify();
        await _openSource(_selectedSourceIndex, startAt: _lastRequestedStartAt);
        return;
      }
    } catch (_) {
      // Fall through to clean user-facing error below.
    }
    if (_disposed || _closed) return;
    _recoveryInFlight = false;
    const msg =
        'Gagal membuka stream video dari server. Coba muat ulang atau pilih kualitas lain.';
    _error = msg;
    _notify();
    onMessage?.call(msg);
  }

  String _formatFriendlyError(String raw) {
    if (raw.contains('Failed to open http://') ||
        raw.contains('Failed to open https://')) {
      return 'Gagal membuka stream video dari server. Coba muat ulang atau pilih kualitas lain.';
    }
    return 'Kesalahan pemutar: $raw';
  }

  void _onEngineError(String err) {
    final trimmed = err.trim();
    if (trimmed.isEmpty || _disposed || _closed) return;
    if (!_sourceOpenedOk && _sources.isNotEmpty) {
      if (_recoveryInFlight) return;
      if (_retryCountForSource == 0) {
        _retryCountForSource = 1;
        _recoveryInFlight = true;
        _retryTimer?.cancel();
        _retryTimer = Timer(const Duration(milliseconds: 450), () {
          if (_disposed || _closed || _sourceOpenedOk) return;
          unawaited(
            _openSource(
              _selectedSourceIndex,
              startAt: _lastRequestedStartAt,
              isRetry: true,
            ),
          );
        });
        return;
      }
      if (_fallbackCursor + 1 < _fallbackOrder.length) {
        _fallbackCursor += 1;
        _selectedSourceIndex = _fallbackOrder[_fallbackCursor];
        _retryCountForSource = 0;
        _recoveryInFlight = true;
        final label = activeSource?.quality ?? activeSource?.server ?? 'cadangan';
        onMessage?.call('Mencoba sumber cadangan ($label)...');
        _notify();
        unawaited(
          _openSource(
            _selectedSourceIndex,
            startAt: _lastRequestedStartAt,
          ),
        );
        return;
      }
      if (!_refreshedSourcesOnce && _origin == 'online') {
        _refreshedSourcesOnce = true;
        _recoveryInFlight = true;
        onMessage?.call('Memuat ulang tautan video...');
        unawaited(_refreshOnlineSourcesAndRetry());
        return;
      }
      final friendly = _formatFriendlyError(trimmed);
      _error = friendly;
      _notify();
      onMessage?.call(friendly);
      return;
    }
    onMessage?.call(_formatFriendlyError(trimmed));
  }

  Future<void> togglePlayPause() async {
    if (_isPlaying) {
      await engine.pause();
    } else {
      await engine.play();
    }
  }

  Future<void> seekRelative(Duration delta) async {
    _pendingSeekTarget = null;
    _pendingSeekUntil = null;
    var target = _position + delta;
    if (target < Duration.zero) target = Duration.zero;
    if (_duration > Duration.zero && target > _duration) target = _duration;
    _lastUserSeekAt = DateTime.now();
    _lastGoodPosition = target;
    _snapBackRecoveries = 0;
    _position = target;
    _notify();
    await engine.seek(target);
  }

  Future<void> seekTo(Duration target) async {
    _pendingSeekTarget = null;
    _pendingSeekUntil = null;
    var clamped = target;
    if (clamped < Duration.zero) clamped = Duration.zero;
    if (_duration > Duration.zero && clamped > _duration) clamped = _duration;
    _lastUserSeekAt = DateTime.now();
    _lastGoodPosition = clamped;
    _snapBackRecoveries = 0;
    _position = clamped;
    _notify();
    await engine.seek(clamped);
  }

  Future<void> skipIntro() async {
    final startMs = _position.inMilliseconds;
    final mark = _skipMark;
    final targetMs = (mark != null &&
            mark.introEndMs != null &&
            mark.introEndMs! > startMs)
        ? mark.introEndMs!
        : startMs + 85_000;

    await seekTo(Duration(milliseconds: targetMs));

    if (startMs <= 180_000) {
      final savedStart = mark?.introStartMs ?? startMs;
      _skipMark = SkipMarkDto(
        introStartMs: savedStart,
        introEndMs: targetMs,
        outroStartMs: mark?.outroStartMs,
      );
      try {
        await appController.backend.saveSkipMark(
          media.sourceId,
          media.id,
          introStartMs: savedStart,
          introEndMs: targetMs,
        );
      } catch (_) {}
      onMessage?.call(
        'Intro dilewati. Posisi ini akan ditawarkan lagi di episode berikutnya',
      );
    }
    _notify();
  }

  Future<void> setPlaybackRate(double newRate) async {
    _rate = newRate;
    await engine.setRate(newRate);
    _notify();
  }

  Future<void> setSubtitle(SubtitleDto? sub) async {
    _activeSubtitle = sub;
    await engine.setSubtitle(sub);
    _notify();
  }

  void setSubtitleFontSize(double size) {
    _subtitleFontSize = size;
    _notify();
  }

  void setSubtitleStyle(SubtitleStylePreset style) {
    _subtitleStyle = style;
    _notify();
  }

  /// Reads the current device system volume and screen brightness so the player
  /// starts synchronized with the OS and can restore both upon exiting playback
  /// or fullscreen.
  Future<void> snapshotSystemControls() async {
    final sysVol = await SystemMediaControls.getSystemVolume();
    final sysBright = await SystemMediaControls.getSystemBrightness();
    if (_disposed || _closed) return;
    var changed = false;
    if (sysVol != null) {
      _hasSystemVolume = true;
      _savedSystemVolume = sysVol;
      _volumeModified = false;
      _volume = (sysVol * 100.0).clamp(0.0, 100.0);
      if (_volume > 0.01) {
        _lastNonZeroVolume = _volume;
      }
      // Keep libmpv at unity gain (100%) when OS volume handles 0..100% so
      // audio is not double-attenuated.
      unawaited(engine.setVolume(_volume <= 0.01 ? 0.0 : 100.0));
      changed = true;
    }
    if (sysBright != null) {
      _hasSystemBrightness = true;
      _brightnessModified = false;
      _brightness = sysBright.clamp(0.01, 1.0);
      changed = true;
    }
    if (changed) _notify();
  }

  /// Restores OS volume and screen brightness to the values captured before the
  /// player modified them.
  Future<void> restoreSystemControls({bool notify = true}) async {
    var changed = false;
    if (_brightnessModified) {
      _brightnessModified = false;
      changed = true;
      await SystemMediaControls.restoreWindowBrightness();
      final sysBright = await SystemMediaControls.getSystemBrightness();
      if (sysBright != null) {
        _brightness = sysBright.clamp(0.01, 1.0);
      }
    }
    if (_volumeModified && _savedSystemVolume != null) {
      final restored = _savedSystemVolume!;
      _volumeModified = false;
      changed = true;
      await SystemMediaControls.setSystemVolume(restored);
      _volume = (restored * 100.0).clamp(0.0, 100.0);
      if (!_disposed) {
        unawaited(engine.setVolume(_volume <= 0.01 ? 0.0 : 100.0));
      }
    }
    if (notify && changed) _notify();
  }

  void adjustBrightness(double delta) {
    final minVal = _hasSystemBrightness ? 0.01 : 0.2;
    _brightness = (_brightness + delta).clamp(minVal, 1.0);
    if (_hasSystemBrightness) {
      _brightnessModified = true;
      unawaited(SystemMediaControls.setWindowBrightness(_brightness));
    }
    _notify();
  }

  Future<void> setVolume(double value) async {
    _volume = value.clamp(0.0, maxVolume);
    if (_volume > 0.01) {
      _lastNonZeroVolume = _volume;
    }
    if (_hasSystemVolume) {
      _volumeModified = true;
      if (_volume <= 100.0) {
        await SystemMediaControls.setSystemVolume(_volume / 100.0);
        await engine.setVolume(_volume <= 0.01 ? 0.0 : 100.0);
      } else {
        await SystemMediaControls.setSystemVolume(1.0);
        await engine.setVolume(_volume);
      }
    } else {
      await engine.setVolume(_volume);
    }
    _notify();
  }

  Future<void> adjustVolume(double delta) => setVolume(_volume + delta);

  Future<void> toggleMute() {
    if (isMuted) {
      final restored = _lastNonZeroVolume > 0.01 ? _lastNonZeroVolume : 100.0;
      return setVolume(restored);
    }
    _lastNonZeroVolume = _volume;
    return setVolume(0.0);
  }

  Future<void> playNextEpisode() async {
    if (!hasNextEpisode) return;
    await saveProgressNow();
    _episodeIndex += 1;
    await loadCurrentEpisode();
  }

  void cancelAutoNext() {
    _autoNextCancelled = true;
    _cancelAutoNextTimer();
    _notify();
  }

  bool get _awaitingDeferredSeek {
    final target = _pendingSeekTarget;
    final until = _pendingSeekUntil;
    if (target == null || until == null) return false;
    if (DateTime.now().isAfter(until)) {
      _pendingSeekTarget = null;
      _pendingSeekUntil = null;
      return false;
    }
    return true;
  }

  Future<void> saveProgressNow() async {
    if (_disposed || _loading || _error != null || _awaitingDeferredSeek) return;
    final posMs = _position.inMilliseconds;
    final durMs = _duration.inMilliseconds;
    if (posMs <= 0) return;
    try {
      await appController.backend.saveProgress(
        media,
        currentEpisode,
        posMs,
        durMs,
      );
      appController.bumpLibraryRevision();
    } catch (_) {}
  }

  void _onPosition(Duration pos) {
    final pendingTarget = _pendingSeekTarget;
    if (pendingTarget != null) {
      if ((pos - pendingTarget).abs() <= const Duration(seconds: 6)) {
        _pendingSeekTarget = null;
        _pendingSeekUntil = null;
        if (pos >= const Duration(seconds: 5)) {
          _lastGoodPosition = pos;
        }
      } else if (_awaitingDeferredSeek &&
          pos < pendingTarget - const Duration(seconds: 6)) {
        // Ignore transient 00:00..00:02 ticks emitted by libmpv while opening a
        // remote stream before the verified resume/quality-switch seek lands.
        if (pos > Duration.zero) {
          _sourceOpenedOk = true;
          _recoveryInFlight = false;
        }
        return;
      }
    } else if (_enableSnapBackGuard &&
        pos < const Duration(milliseconds: 1500) &&
        _lastGoodPosition >= const Duration(seconds: 5) &&
        _snapBackRecoveries < 2 &&
        !_isLooping) {
      final recentUserSeek = _lastUserSeekAt != null &&
          DateTime.now().difference(_lastUserSeekAt!) <=
              const Duration(seconds: 2);
      final nearEnd = _duration > Duration.zero &&
          _lastGoodPosition >= _duration - const Duration(seconds: 5);
      if (!recentUserSeek && !nearEnd) {
        // Recover from unexpected Android surface-reattach snap-back to 00:00
        // without flashing 00:00 or clobbering saved progress in SQLite.
        _snapBackRecoveries += 1;
        final target = _lastGoodPosition;
        _pendingSeekTarget = target;
        _pendingSeekUntil = DateTime.now().add(const Duration(seconds: 12));
        _position = target;
        unawaited(engine.seek(target));
        _notify();
        return;
      }
    }
    _position = pos;
    if (pos >= const Duration(seconds: 5)) {
      _lastGoodPosition = pos;
      _snapBackRecoveries = 0;
    }
    if (pos > Duration.zero) {
      _sourceOpenedOk = true;
      _recoveryInFlight = false;
    }
    _checkAutoSkip(pos);
    _checkAutoNext(pos);
    _notify();
  }

  void _checkAutoSkip(Duration pos) {
    if (_autoSkipApplied || !autoSkipEnabled) return;
    final mark = _skipMark;
    if (mark == null || mark.introStartMs == null || mark.introEndMs == null) {
      return;
    }
    final ms = pos.inMilliseconds;
    if (ms >= mark.introStartMs! && ms < mark.introEndMs! - 1500) {
      _autoSkipApplied = true;
      unawaited(seekTo(Duration(milliseconds: mark.introEndMs!)));
      onMessage?.call('Intro dilewati otomatis');
    }
  }

  void _checkAutoNext(Duration pos) {
    if (_isLooping || _autoNextCancelled || !autoNextEnabled || !hasNextEpisode) {
      return;
    }
    if (_autoNextTimer != null) return;
    final durMs = _duration.inMilliseconds;
    if (durMs <= 10_000) return;

    final outroMs = _skipMark?.outroStartMs ?? (durMs - 5_000);
    if (pos.inMilliseconds >= outroMs) {
      _autoNextCountdown = 5;
      _autoNextTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
        if (_disposed) {
          timer.cancel();
          return;
        }
        final left = (_autoNextCountdown ?? 1) - 1;
        if (left <= 0) {
          timer.cancel();
          _autoNextTimer = null;
          _autoNextCountdown = null;
          unawaited(playNextEpisode());
        } else {
          _autoNextCountdown = left;
          _notify();
        }
      });
    }
  }

  void _cancelAutoNextTimer() {
    _autoNextTimer?.cancel();
    _autoNextTimer = null;
    _autoNextCountdown = null;
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    unawaited(engine.pause());
    await saveProgressNow();
    await restoreSystemControls();
    _disposed = true;
    _cancelAutoNextTimer();
    _progressTimer?.cancel();
    _retryTimer?.cancel();
    for (final s in _subs) {
      await s.cancel();
    }
    await engine.dispose();
  }

  @override
  void dispose() {
    if (!_closed) {
      _closed = true;
      _disposed = true;
      unawaited(restoreSystemControls());
      _cancelAutoNextTimer();
      _progressTimer?.cancel();
      _retryTimer?.cancel();
      for (final s in _subs) {
        unawaited(s.cancel());
      }
      unawaited(engine.dispose());
    }
    super.dispose();
  }

  static double _parseSpeed(String label) {
    final cleaned = label.replaceAll('x', '').trim();
    return double.tryParse(cleaned) ?? 1.0;
  }
}
