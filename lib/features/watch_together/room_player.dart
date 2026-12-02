import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:provider/provider.dart';
import '../../core/network/api_response.dart';
import '../../shared/player_seek_gesture.dart';
import '../../shared/video_loading.dart';
import '../../state/app_state.dart';
import '../../theme.dart';
import 'room_client.dart';

/// 房间内嵌播放器。
///
/// 进房间就直接播，不再跳去原来的详情播放页：视频在上、房间消息在下。
/// 锚点同步沿用详情页那套分级策略（<0.3 不纠偏 / 1.5 内倍速 / 大偏差 seek），
/// 但只在房主切换媒体时提交新锚点，观众加入不会把房间进度重置成 0。
class RoomVideoPane extends StatefulWidget {
  const RoomVideoPane({
    super.key,
    required this.session,
  });
  final WatchSession session;

  @override
  State<RoomVideoPane> createState() => _RoomVideoPaneState();
}

class _RoomVideoPaneState extends State<RoomVideoPane>
    with WidgetsBindingObserver {
  late final Player _player = Player();
  late final VideoController _controller = VideoController(_player);
  Timer? _syncTimer;
  Timer? _pollTimer;
  String _error = '';
  bool _loading = true;
  bool _syncRateActive = false;
  bool _dragging = false;
  double _dragValue = 0;
  /// 画面左右滑动期间也让锚点同步让路（不与进度条 Slider 的 _dragging 混用）。
  bool _gestureDragging = false;
  final double _rate = 1.0;
  bool _fullscreen = false;
  String _mediaKey = '';
  Duration _position = Duration.zero;
  Duration _duration = Duration.zero;
  bool _playing = false;
  bool _controlsVisible = true;
  int _surfaceEpoch = 0;
  Timer? _hideTimer;

  WatchSession get _s => widget.session;

  @override
  void initState() {
    super.initState();
    _s.addListener(_onSession);
    _mediaKey = _key();
    _resolveAndOpen();
    _syncTimer = Timer.periodic(
        const Duration(milliseconds: 500), (_) => _applyWatchSync());
    _pollTimer = Timer.periodic(
        const Duration(milliseconds: 200), (_) => _pollState());
    WidgetsBinding.instance.addObserver(this);
    _resetHideTimer();
  }

  void _resetHideTimer() {
    _hideTimer?.cancel();
    _hideTimer = Timer(const Duration(seconds: 4), () {
      if (mounted && _controlsVisible) {
        setState(() => _controlsVisible = false);
      }
    });
  }

  void _showControls() {
    if (!_controlsVisible && mounted) {
      setState(() => _controlsVisible = true);
    }
    _resetHideTimer();
  }

  void _toggleControlsVisibility() {
    if (_controlsVisible) {
      _hideTimer?.cancel();
      if (mounted) setState(() => _controlsVisible = false);
    } else {
      _showControls();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.inactive) {
      try {
        _player.pause();
      } catch (_) {}
      return;
    }
    if (state != AppLifecycleState.resumed || !mounted) return;
    // 后台回来重建视频纹理（Player 保留，不会从头播），再向房间要一次
    // 最新锚点，由 _applyWatchSync 把位置拉回同步点，避免全黑。
    setState(() => _surfaceEpoch++);
    _s.requestSync();
    _showControls();
  }

  @override
  void dispose() {
    _syncTimer?.cancel();
    _pollTimer?.cancel();
    _hideTimer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    _s.removeListener(_onSession);
    if (_fullscreen) _restoreOrientation();
    try {
      _player.dispose();
    } catch (_) {}
    super.dispose();
  }

  String _key() {
    final Map<String, dynamic> m = _s.media;
    return <String>[
      '${m['vod_id'] ?? ''}',
      '${m['sid'] ?? ''}',
      '${m['nid'] ?? ''}',
      '${m['gi'] ?? ''}',
      '${m['ei'] ?? ''}',
      '${m['url'] ?? ''}',
    ].join('|');
  }

  void _onSession() {
    if (!mounted) return;
    if (!_s.inRoom) {
      try {
        _player.pause();
      } catch (_) {}
      return;
    }
    final String k = _key();
    if (k != _mediaKey) {
      _mediaKey = k;
      _resolveAndOpen();
    }
  }

  Future<void> _resolveAndOpen() async {
    if (!mounted) return;
    setState(() {
      _loading = true;
      _error = '';
    });
    final Map<String, dynamic> m = _s.media;
    final int vodId =
        m['vod_id'] is int ? m['vod_id'] as int : int.tryParse('${m['vod_id'] ?? 0}') ?? 0;
    final int sid =
        m['sid'] is int ? m['sid'] as int : int.tryParse('${m['sid'] ?? 0}') ?? 0;
    final int nid =
        m['nid'] is int ? m['nid'] as int : int.tryParse('${m['nid'] ?? 0}') ?? 0;
    final String source = (m['source_key'] ?? '').toString();
    final String mode = (m['mode'] ?? 'direct').toString();
    String url = '';
    String ua = (m['ua'] ?? '').toString();
    final api = context.read<AppState>().api;
    if (api != null && vodId > 0 && nid > 0) {
      try {
        final env = await api.parsePlay(
          vodId: vodId,
          sid: sid,
          nid: nid,
          source: source,
          mode: mode,
        );
        final Map<String, dynamic> d = asMap(env.payload);
        url = (d['url'] ?? '').toString().trim();
        final String u = (d['ua'] ?? '').toString();
        if (u.isNotEmpty) ua = u;
      } on ApiException catch (_) {
        // 老后端没解析接口：继续回退
      } catch (_) {}
    }
    if (url.isEmpty && api != null && vodId > 0 && nid > 0) {
      try {
        final env = await api.playUrl(vodId, sid, nid);
        url = (asMap(env.payload)['url'] ?? '').toString().trim();
      } catch (_) {}
    }
    if (url.isEmpty) url = (m['url'] ?? '').toString().trim();
    if (!mounted) return;
    if (url.isEmpty) {
      setState(() {
        _loading = false;
        _error = '这一集暂时没有可用的播放地址';
      });
      return;
    }
    _openMedia(url, ua);
    setState(() {
      _loading = false;
      _error = '';
    });
    // 只有房主在「换片 / 换线路 / 换集」时提交新锚点；
    // 观众进来只按房间现有锚点对齐，绝不把进度清零。
    if (_s.isOwner && _s.inRoom) {
      _s.submitAnchor(playing: false, t: 0);
    } else {
      _s.requestSync();
    }
  }

  void _openMedia(String url, String ua) {
    final Map<String, String> headers = <String, String>{};
    if (ua.trim().isNotEmpty) headers['User-Agent'] = ua.trim();
    if (headers.isNotEmpty) {
      try {
        final Media media = Function.apply(
          Media.new,
          <dynamic>[url],
          <Symbol, dynamic>{#httpHeaders: headers},
        ) as Media;
        _player.open(media);
        return;
      } catch (_) {}
    }
    try {
      _player.open(Media(url));
    } catch (_) {}
  }

  void _pollState() {
    if (!mounted) return;
    try {
      final st = _player.state;
      final Duration p = st.position;
      final Duration d = st.duration;
      final bool playing = st.playing;
      if (p != _position || d != _duration || playing != _playing) {
        setState(() {
          _position = p;
          _duration = d;
          _playing = playing;
        });
      }
    } catch (_) {}
  }

  /// 锚点同步：本地插值 + 分级微调，缓冲/拖动时让路。
  void _applyWatchSync() {
    if (!_s.inRoom || _loading || _error.isNotEmpty || _dragging ||
        _gestureDragging) return;
    final WatchAnchor? a = _s.anchor;
    if (a == null) return;
    try {
      if (_player.state.buffering) return;
    } catch (_) {
      return;
    }
    final double expected = _s.expectedMediaTime();
    final double actual = _position.inMilliseconds / 1000.0;
    final double diff = expected - actual;
    if (diff.abs() < 0.3) {
      if (_syncRateActive) {
        _player.setRate(_rate);
        _syncRateActive = false;
      }
    } else if (diff.abs() <= 1.5) {
      _syncRateActive = true;
      _player.setRate(diff > 0 ? 1.08 : 0.92);
    } else {
      final int ms = (expected * 1000).clamp(0, 2147483000).toInt();
      _player.seek(Duration(milliseconds: ms));
      if (_syncRateActive) {
        _player.setRate(_rate);
        _syncRateActive = false;
      }
    }
    if (a.playing != _playing) {
      if (a.playing) {
        _player.play();
      } else {
        _player.pause();
      }
    }
  }

  void _submitAnchor({bool? playing, double? t}) {
    if (!_s.inRoom) return;
    final double cur = t ?? _position.inMilliseconds / 1000.0;
    _s.submitAnchor(playing: playing ?? _playing, t: cur);
  }

  void _togglePlay() {
    final bool next = !_playing;
    try {
      if (next) {
        _player.play();
      } else {
        _player.pause();
      }
    } catch (_) {}
    _submitAnchor(playing: next);
  }

  void _seekBy(int sec) {
    final int ms = (_position.inMilliseconds + sec * 1000)
        .clamp(0, 2147483000)
        .toInt();
    try {
      _player.seek(Duration(milliseconds: ms));
    } catch (_) {}
    _submitAnchor(t: ms / 1000.0);
  }

  /// 左右滑动松手：seek 一次并向房间提交新锚点，拖动中不逐帧发。
  void _seekTo(Duration target) {
    try {
      _player.seek(target);
    } catch (_) {}
    _submitAnchor(t: target.inMilliseconds / 1000.0);
  }

  void _setFullscreen(bool value) {
    _showControls();
    setState(() => _fullscreen = value);
    try {
      SystemChrome.setEnabledSystemUIMode(value
          ? SystemUiMode.immersiveSticky
          : SystemUiMode.edgeToEdge);
      SystemChrome.setPreferredOrientations(value
          ? <DeviceOrientation>[
              DeviceOrientation.landscapeLeft,
              DeviceOrientation.landscapeRight,
            ]
          : <DeviceOrientation>[DeviceOrientation.portraitUp]);
    } catch (_) {}
  }

  void _restoreOrientation() {
    try {
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
      SystemChrome.setPreferredOrientations(
          <DeviceOrientation>[DeviceOrientation.portraitUp]);
    } catch (_) {}
  }

  String _fmt(Duration d) {
    final int total = d.inSeconds.clamp(0, 86400);
    final String mm = (total ~/ 60).toString().padLeft(2, '0');
    final String ss = (total % 60).toString().padLeft(2, '0');
    return '$mm:$ss';
  }

  @override
  Widget build(BuildContext context) {
    final String origin = context.read<AppState>().origin;
    final String poster = (_s.media['vod_pic'] ?? '').toString();
    if (_fullscreen) {
      return Scaffold(
        backgroundColor: Colors.black,
        body: Stack(
          fit: StackFit.expand,
          children: <Widget>[
            _videoLayer(origin, poster),
            if (_controlsVisible)
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: _controls(full: true),
              ),
            Positioned(
              top: 18,
              left: 14,
              child: GestureDetector(
                onTap: () => _setFullscreen(false),
                child: Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: Colors.black.withOpacity(0.5),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: const Icon(Icons.arrow_back_rounded,
                      size: 20, color: Colors.white),
                ),
              ),
            ),
          ],
        ),
      );
    }
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        AspectRatio(
          aspectRatio: 16 / 9,
          child: _videoLayer(origin, poster),
        ),
        if (_controlsVisible) _controls(full: false),
      ],
    );
  }

  Widget _videoLayer(String origin, String poster) => Container(
        color: Colors.black,
        child: Stack(
          fit: StackFit.expand,
          children: <Widget>[
            Positioned.fill(
              child: PlayerSeekGesture(
                player: _player,
                onTap: _toggleControlsVisibility,
                onDoubleTap: _togglePlay,
                onSeek: _seekTo,
                onDragStart: () {
                  _gestureDragging = true;
                  _showControls();
                },
                onDragEnd: () => _gestureDragging = false,
                child: VideoLoadWatcher(
                  player: _player,
                  poster: poster,
                  origin: origin,
                  resolving: _loading,
                  enabled: _error.isEmpty,
                  compact: true,
                  onRetry: _resolveAndOpen,
                  onSwitchSource: () {
                    final dynamic v = _s.media['vod_id'];
                    final int id = v is int ? v : int.tryParse('$v') ?? 0;
                    if (id > 0) context.push('/detail/$id');
                  },
                  child: Video(
                    key: ValueKey<int>(_surfaceEpoch),
                    controller: _controller,
                    controls: (state) => const SizedBox.shrink(),
                  ),
                ),
              ),
            ),
            if (_error.isNotEmpty)
              Center(
                child: Padding(
                  padding: const EdgeInsets.all(18),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      Text(_error,
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                              fontSize: 12.5, color: Colors.white70)),
                      const SizedBox(height: 12),
                      GestureDetector(
                        onTap: _resolveAndOpen,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 15, vertical: 8),
                          decoration: BoxDecoration(
                            color: Colors.white12,
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: const Text('重新加载',
                              style: TextStyle(
                                  fontSize: 12, color: Colors.white)),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      );

  Widget _controls({required bool full}) {
    final int totalMs = _duration.inMilliseconds;
    final double sliderValue = _dragging
        ? _dragValue
        : (totalMs > 0
            ? (_position.inMilliseconds / totalMs).clamp(0.0, 1.0)
            : 0.0);
    return Container(
      padding: EdgeInsets.fromLTRB(full ? 22 : 10, 4, full ? 22 : 10, 6),
      color: full ? Colors.black.withOpacity(0.55) : Brand.surface,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Row(
            children: <Widget>[
              SizedBox(
                width: 40,
                child: Text(_fmt(_position),
                    style: TextStyle(
                        fontSize: 10.5,
                        color: full ? Colors.white70 : Brand.sub)),
              ),
              Expanded(
                child: Slider(
                  value: sliderValue,
                  activeColor: Brand.gold,
                  inactiveColor: full
                      ? Colors.white24
                      : Brand.line,
                  onChanged: (double v) {
                    _dragging = true;
                    _dragValue = v;
                    setState(() {});
                  },
                  onChangeEnd: (double v) {
                    _dragging = false;
                    final int ms = totalMs > 0
                        ? (v * totalMs).round()
                        : _position.inMilliseconds;
                    try {
                      _player.seek(Duration(milliseconds: ms));
                    } catch (_) {}
                    _submitAnchor(t: ms / 1000.0);
                    setState(() {});
                  },
                ),
              ),
              SizedBox(
                width: 40,
                child: Text(_fmt(_duration),
                    textAlign: TextAlign.right,
                    style: TextStyle(
                        fontSize: 10.5,
                        color: full ? Colors.white70 : Brand.sub)),
              ),
            ],
          ),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: <Widget>[
              _Ctl(Icons.replay_10_rounded, () => _seekBy(-10)),
              _Ctl(
                _playing
                    ? Icons.pause_circle_filled_rounded
                    : Icons.play_circle_filled_rounded,
                _togglePlay,
                big: true,
              ),
              _Ctl(Icons.forward_10_rounded, () => _seekBy(10)),
              _Ctl(Icons.fullscreen_rounded, () => _setFullscreen(!_fullscreen)),
            ],
          ),
        ],
      ),
    );
  }
}

class _Ctl extends StatelessWidget {
  const _Ctl(this.icon, this.onTap, {this.big = false});
  final IconData icon;
  final VoidCallback onTap;
  final bool big;

  @override
  Widget build(BuildContext context) => GestureDetector(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
          child: Icon(
            icon,
            size: big ? 32 : 22,
            color: Brand.sub,
          ),
        ),
      );
}
