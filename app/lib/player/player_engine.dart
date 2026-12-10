import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

import '../src/rust/api/dto.dart';
import '../theme/lumen_theme.dart';
import 'verified_seek.dart';

const String lumenAudioUrlHeader = 'X-Lumen-Audio-Url';

class ParsedStreamHeaders {
  const ParsedStreamHeaders({
    required this.httpHeaders,
    this.userAgent,
    this.audioUrl,
  });

  final Map<String, String> httpHeaders;
  final String? userAgent;
  final String? audioUrl;
}

/// Splits Lumen-internal stream directives (such as `X-Lumen-Audio-Url` for
/// separated DASH audio streams) and `User-Agent` from standard HTTP headers.
ParsedStreamHeaders parseStreamHeaders(Map<String, String> headers) {
  String? userAgent;
  String? audioUrl;
  final filtered = <String, String>{};
  for (final entry in headers.entries) {
    final lower = entry.key.toLowerCase();
    if (lower == 'user-agent') {
      userAgent = entry.value;
    } else if (lower == 'x-lumen-audio-url') {
      final trimmed = entry.value.trim();
      if (trimmed.isNotEmpty) audioUrl = trimmed;
    } else if (!lower.startsWith('x-lumen-')) {
      filtered[entry.key] = entry.value;
    }
  }
  return ParsedStreamHeaders(
    httpHeaders: filtered,
    userAgent: userAgent,
    audioUrl: audioUrl,
  );
}

enum SubtitleStylePreset {
  shadow('Bayangan'),
  darkBox('Latar gelap'),
  plain('Tanpa latar');

  const SubtitleStylePreset(this.label);
  final String label;
}

abstract class LumenPlayerEngine {
  Stream<Duration> get positionStream;
  Stream<Duration> get durationStream;
  Stream<bool> get playingStream;
  Stream<bool> get bufferingStream;
  Stream<String> get errorStream;

  Duration get position;
  Duration get duration;
  bool get isPlaying;
  double get volume;

  Future<void> open(
    String uri, {
    Map<String, String> headers = const {},
    Duration? startAt,
    String? httpProxy,
  });
  Future<void> play();
  Future<void> pause();
  Future<void> seek(Duration position);
  Future<void> setRate(double rate);
  Future<void> setVolume(double volume0To100);
  Future<void> setSubtitle(SubtitleDto? subtitle);

  Widget buildVideoView({
    required double subtitleFontSize,
    required SubtitleStylePreset subtitleStyle,
  });

  Future<void> dispose();
}

typedef PlayerEngineFactory = LumenPlayerEngine Function();

abstract class VideoDimensionsProvider {
  Stream<Size> get videoSizeStream;
  Size? get videoSize;
}

abstract class LoopablePlayerEngine {
  Future<void> setLoop(bool loop);
}

class MediaKitPlayerEngine
    implements LumenPlayerEngine, VideoDimensionsProvider, LoopablePlayerEngine {
  MediaKitPlayerEngine() {
    _player = Player(
      configuration: const PlayerConfiguration(
        bufferSize: 32 * 1024 * 1024,
      ),
    );
    final platform = _player.platform;
    if (platform is NativePlayer) {
      if (Platform.isAndroid) {
        // Prefer Android native AudioTrack over media_kit's opensles default so
        // system media loudness/speaker enhancement matches Chrome/YouTube.
        unawaited(platform.setProperty('ao', 'audiotrack,opensles'));
        unawaited(platform.setProperty('audio-normalize-downmix', 'yes'));
      }
      unawaited(platform.setProperty('volume-max', '200'));
      unawaited(platform.setProperty('network-timeout', '30'));
      unawaited(platform.setProperty('hr-seek', 'yes'));
      unawaited(
        platform.setProperty(
          'stream-lavf-o',
          'reconnect=1,reconnect_streamed=1,reconnect_on_network_error=1,reconnect_delay_max=2',
        ),
      );
    }
    _videoController = VideoController(_player);
    _widthSub = _player.stream.width.listen((w) {
      _lastWidth = w;
      _emitVideoSize();
    });
    _heightSub = _player.stream.height.listen((h) {
      _lastHeight = h;
      _emitVideoSize();
    });
  }

  late final Player _player;
  late final VideoController _videoController;
  VerifiedSeekCoordinator? _seekCoordinator;
  StreamSubscription<Duration>? _seekDurSub;
  StreamSubscription<Duration>? _seekPosSub;
  StreamSubscription<bool>? _seekBufSub;
  StreamSubscription<Duration>? _trackLoadSub;
  int _openGen = 0;
  bool _fileLoadedForGen = false;
  String? _pendingAudioUrl;
  bool _audioAttachedForGen = false;
  SubtitleDto? _pendingSubtitle;
  StreamSubscription<int?>? _widthSub;
  StreamSubscription<int?>? _heightSub;
  final StreamController<Size> _videoSizeCtrl =
      StreamController<Size>.broadcast();
  int? _lastWidth;
  int? _lastHeight;

  void _emitVideoSize() {
    final w = _lastWidth ?? _player.state.width;
    final h = _lastHeight ?? _player.state.height;
    if (w != null && h != null && w > 0 && h > 0 && !_videoSizeCtrl.isClosed) {
      _videoSizeCtrl.add(Size(w.toDouble(), h.toDouble()));
    }
  }

  @override
  Stream<Size> get videoSizeStream => _videoSizeCtrl.stream;

  @override
  Size? get videoSize {
    final w = _lastWidth ?? _player.state.width;
    final h = _lastHeight ?? _player.state.height;
    if (w != null && h != null && w > 0 && h > 0) {
      return Size(w.toDouble(), h.toDouble());
    }
    return null;
  }

  @override
  Stream<Duration> get positionStream => _player.stream.position;

  @override
  Stream<Duration> get durationStream => _player.stream.duration;

  @override
  Stream<bool> get playingStream => _player.stream.playing;

  @override
  Stream<bool> get bufferingStream => _player.stream.buffering;

  @override
  Stream<String> get errorStream => _player.stream.error;

  @override
  Duration get position => _player.state.position;

  @override
  Duration get duration => _player.state.duration;

  @override
  bool get isPlaying => _player.state.playing;

  @override
  double get volume => _player.state.volume;

  Future<void> _cancelPendingSeek() async {
    _seekCoordinator?.cancel();
    _seekCoordinator = null;
    final durSub = _seekDurSub;
    _seekDurSub = null;
    final posSub = _seekPosSub;
    _seekPosSub = null;
    final bufSub = _seekBufSub;
    _seekBufSub = null;
    await durSub?.cancel();
    await posSub?.cancel();
    await bufSub?.cancel();
  }

  Future<void> _cancelTrackLoadSub() async {
    final sub = _trackLoadSub;
    _trackLoadSub = null;
    await sub?.cancel();
  }

  void _clearNativeStartOption() {
    final platform = _player.platform;
    if (platform is NativePlayer) {
      unawaited(platform.setProperty('start', 'none'));
    }
  }

  void _applyPendingTracksIfLoaded(int gen) {
    if (gen != _openGen || !_fileLoadedForGen) return;
    final audioUrl = _pendingAudioUrl;
    if (audioUrl != null && !_audioAttachedForGen) {
      _audioAttachedForGen = true;
      unawaited(
        _player
            .setAudioTrack(
              AudioTrack.uri(audioUrl, title: 'Audio', language: 'auto'),
            )
            .catchError((_) {}),
      );
    }
    final sub = _pendingSubtitle;
    if (sub != null) {
      unawaited(
        _player
            .setSubtitleTrack(
              SubtitleTrack.uri(
                sub.url,
                title: sub.label,
                language: sub.lang,
              ),
            )
            .catchError((_) {}),
      );
    }
  }

  void _watchFileLoadedForExternalTracks(int gen) {
    if (_player.state.duration > Duration.zero) {
      _fileLoadedForGen = true;
      _applyPendingTracksIfLoaded(gen);
      return;
    }
    _trackLoadSub = _player.stream.duration.listen((dur) {
      if (gen != _openGen || dur <= Duration.zero) return;
      if (!_fileLoadedForGen) {
        _fileLoadedForGen = true;
        _applyPendingTracksIfLoaded(gen);
        unawaited(_cancelTrackLoadSub());
      }
    });
  }

  void _startVerifiedSeek(int gen, Duration startAt) {
    final coord = VerifiedSeekCoordinator(
      startAt: startAt,
      getDuration: () => _player.state.duration,
      getPosition: () => _player.state.position,
      isBuffering: () => _player.state.buffering,
      performSeek: (target) async {
        if (gen != _openGen) return;
        await _player.seek(target);
      },
      onLanded: () {
        if (gen == _openGen) {
          _clearNativeStartOption();
        }
        unawaited(_cancelPendingSeek());
      },
    );
    _seekCoordinator = coord;
    _seekDurSub = _player.stream.duration.listen((dur) {
      if (gen != _openGen) return;
      coord.onDuration(dur);
    });
    _seekPosSub = _player.stream.position.listen((pos) {
      if (gen != _openGen) return;
      coord.onPosition(pos);
    });
    _seekBufSub = _player.stream.buffering.listen((buf) {
      if (gen != _openGen) return;
      coord.onBuffering(buf);
    });
    coord.start();
  }

  @override
  Future<void> open(
    String uri, {
    Map<String, String> headers = const {},
    Duration? startAt,
    String? httpProxy,
  }) async {
    final gen = ++_openGen;
    await _cancelPendingSeek();
    await _cancelTrackLoadSub();
    _fileLoadedForGen = false;
    _audioAttachedForGen = false;
    _pendingSubtitle = null;

    final isRemote = uri.startsWith('http://') || uri.startsWith('https://');
    final wantSeek = startAt != null && startAt > Duration.zero;
    final parsed = parseStreamHeaders(headers);
    _pendingAudioUrl = parsed.audioUrl;

    final platform = _player.platform;
    if (platform is NativePlayer) {
      if (isRemote) {
        await platform.setProperty('cache', 'yes');
        await platform.setProperty('cache-pause', 'yes');
        await platform.setProperty('network-timeout', '30');
        await platform.setProperty('http-proxy', httpProxy ?? '');
        await platform.setProperty(
          'stream-lavf-o',
          'reconnect=1,reconnect_streamed=1,reconnect_on_network_error=1,reconnect_delay_max=2',
        );
      } else {
        // Local downloaded files should decode straight from disk without
        // waiting on a network demuxer prefill buffer.
        await platform.setProperty('cache', 'no');
        await platform.setProperty('cache-pause', 'no');
        await platform.setProperty('http-proxy', '');
        await platform.setProperty('stream-lavf-o', '');
      }
      if (parsed.userAgent != null && parsed.userAgent!.isNotEmpty) {
        await platform.setProperty('user-agent', parsed.userAgent!);
      }
      if (!wantSeek) {
        await platform.setProperty('start', 'none');
      }
    }

    // Pass native mpv `start` so seekable MP4/HLS streams open directly at the
    // resume timestamp, and back it up with VerifiedSeekCoordinator in case a
    // server starts playback at 00:00 anyway.
    await _player.open(
      Media(
        uri,
        httpHeaders: parsed.httpHeaders.isEmpty ? null : parsed.httpHeaders,
        start: wantSeek ? startAt : null,
      ),
      play: true,
    );
    if (gen != _openGen) return;
    _watchFileLoadedForExternalTracks(gen);
    if (wantSeek) {
      _startVerifiedSeek(gen, startAt);
    }
  }

  @override
  Future<void> play() => _player.play();

  @override
  Future<void> pause() => _player.pause();

  @override
  Future<void> seek(Duration position) async {
    await _cancelPendingSeek();
    _clearNativeStartOption();
    await _player.seek(position);
  }

  @override
  Future<void> setRate(double rate) => _player.setRate(rate);

  @override
  Future<void> setVolume(double volume0To200) =>
      _player.setVolume(volume0To200.clamp(0.0, 200.0));

  @override
  Future<void> setLoop(bool loop) =>
      _player.setPlaylistMode(loop ? PlaylistMode.single : PlaylistMode.none);

  @override
  Future<void> setSubtitle(SubtitleDto? subtitle) async {
    _pendingSubtitle = subtitle;
    if (subtitle == null) {
      await _player.setSubtitleTrack(SubtitleTrack.no());
      return;
    }
    if (_fileLoadedForGen) {
      await _player.setSubtitleTrack(
        SubtitleTrack.uri(
          subtitle.url,
          title: subtitle.label,
          language: subtitle.lang,
        ),
      );
    }
  }

  @override
  Widget buildVideoView({
    required double subtitleFontSize,
    required SubtitleStylePreset subtitleStyle,
  }) {
    final bgColor = switch (subtitleStyle) {
      SubtitleStylePreset.darkBox => Colors.black.withValues(alpha: 0.72),
      SubtitleStylePreset.shadow => Colors.transparent,
      SubtitleStylePreset.plain => Colors.transparent,
    };
    final shadows = subtitleStyle == SubtitleStylePreset.shadow
        ? const [
            Shadow(
              color: Colors.black,
              blurRadius: 6,
              offset: Offset(0, 1),
            ),
          ]
        : const <Shadow>[];

    return Video(
      controller: _videoController,
      controls: NoVideoControls,
      fill: LumenTokens.playerBg,
      subtitleViewConfiguration: SubtitleViewConfiguration(
        style: TextStyle(
          fontSize: subtitleFontSize,
          color: Colors.white,
          fontWeight: FontWeight.w600,
          backgroundColor: bgColor,
          shadows: shadows,
        ),
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 48),
      ),
    );
  }

  @override
  Future<void> dispose() async {
    _openGen++;
    await _cancelPendingSeek();
    await _cancelTrackLoadSub();
    await _widthSub?.cancel();
    await _heightSub?.cancel();
    _widthSub = null;
    _heightSub = null;
    await _videoSizeCtrl.close();
    await _player.dispose();
  }
}
