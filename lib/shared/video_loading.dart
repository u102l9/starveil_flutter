import 'dart:async';
import 'package:flutter/material.dart';
import 'package:media_kit/media_kit.dart';
import '../theme.dart';
import 'widgets.dart';

/// 视频加载阶段。黑屏的根因是：`Video()` 在解析地址 / 首帧渲染之前
/// 只会画一块纯黑，用户不知道是卡了还是在加载。这里按阶段给反馈。
enum VideoLoadPhase { resolving, connecting, buffering }

/// 加载遮罩：海报打底 + 旋转光环 + 跳动光点 + 流光进度条 + 慢速提示。
///
/// 不用任何第三方动画库；淡入淡出用 AnimatedSwitcher 由外层控制。
/// 超过 8 秒会自动出现「网络有点慢」与重试 / 换线路按钮，不再让人干等。
class VideoLoadingOverlay extends StatefulWidget {
  const VideoLoadingOverlay({
    super.key,
    required this.phase,
    this.poster = '',
    this.origin = '',
    this.onRetry,
    this.onSwitchSource,
    this.compact = false,
  });

  final VideoLoadPhase phase;
  final String poster;
  final String origin;
  final VoidCallback? onRetry;
  final VoidCallback? onSwitchSource;
  final bool compact;

  @override
  State<VideoLoadingOverlay> createState() => _VideoLoadingOverlayState();
}

class _VideoLoadingOverlayState extends State<VideoLoadingOverlay>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1800),
  )..repeat();
  Timer? _timer;
  int _seconds = 0;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      setState(() => _seconds++);
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    _c.dispose();
    super.dispose();
  }

  String get _label {
    if (_seconds >= 8) return '网络有点慢，还在努力加载';
    switch (widget.phase) {
      case VideoLoadPhase.resolving:
        return _seconds >= 3 ? '正在获取播放地址…' : '正在准备播放…';
      case VideoLoadPhase.connecting:
        return _seconds >= 3 ? '正在连接视频…' : '马上就好…';
      case VideoLoadPhase.buffering:
        return '缓冲中，马上继续播放';
    }
  }

  String get _subLabel {
    if (_seconds >= 8) {
      return '可以点「重试」，或在选集里换条线路';
    }
    if (widget.phase == VideoLoadPhase.resolving) {
      return '正在为你挑选最快的播放地址';
    }
    return '画面出现后会自动消失';
  }

  @override
  Widget build(BuildContext context) {
    final double ring = widget.compact ? 52 : 74;
    final double icon = widget.compact ? 20 : 28;
    final String poster = resolveImage(widget.poster, widget.origin);
    return Stack(
      fit: StackFit.expand,
      children: <Widget>[
        // 海报打底：就算视频还没出画面，也不是一片死黑
        if (poster.isNotEmpty)
          Image.network(
            poster,
            fit: BoxFit.cover,
            width: double.infinity,
            height: double.infinity,
            errorBuilder: (_, __, ___) => _gradientBg(),
          )
        else
          _gradientBg(),
        Container(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: <Color>[
                Colors.black.withOpacity(0.62),
                Colors.black.withOpacity(0.80),
              ],
            ),
          ),
        ),
        Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              SizedBox(
                width: ring,
                height: ring,
                child: Stack(
                  alignment: Alignment.center,
                  children: <Widget>[
                    RotationTransition(
                      turns: _c,
                      child: Container(
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          gradient: SweepGradient(
                            colors: <Color>[
                              Colors.transparent,
                              Brand.gold.withOpacity(0.15),
                              Brand.gold,
                              Colors.transparent,
                            ],
                            stops: const <double>[0.0, 0.35, 0.72, 1.0],
                          ),
                        ),
                      ),
                    ),
                    Container(
                      width: ring - 10,
                      height: ring - 10,
                      decoration: const BoxDecoration(
                        shape: BoxShape.circle,
                        color: Color(0xE0101010),
                      ),
                    ),
                    ScaleTransition(
                      scale: Tween<double>(begin: 0.88, end: 1.08).animate(
                        CurvedAnimation(
                            parent: _c, curve: const Interval(0.0, 0.5),
                            reverseCurve: const Interval(0.5, 1.0)),
                      ),
                      child: Icon(Icons.play_circle_fill_rounded,
                          size: icon, color: Brand.gold),
                    ),
                  ],
                ),
              ),
              SizedBox(height: widget.compact ? 12 : 18),
              Text(
                _label,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: widget.compact ? 12.5 : 14,
                  color: Colors.white.withOpacity(0.92),
                  fontWeight: FontWeight.w500,
                ),
              ),
              const SizedBox(height: 7),
              _Dots(animation: _c, compact: widget.compact),
              const SizedBox(height: 8),
              Text(
                _subLabel,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: widget.compact ? 10.5 : 11.5,
                  color: Colors.white.withOpacity(0.46),
                ),
              ),
              if (_seconds >= 8 &&
                  (widget.onRetry != null || widget.onSwitchSource != null)) ...<Widget>[
                const SizedBox(height: 14),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    if (widget.onRetry != null)
                      _SmallAction('重试', Icons.refresh_rounded, widget.onRetry!),
                    if (widget.onRetry != null && widget.onSwitchSource != null)
                      const SizedBox(width: 10),
                    if (widget.onSwitchSource != null)
                      _SmallAction('换线路', Icons.swap_horiz_rounded,
                          widget.onSwitchSource!),
                  ],
                ),
              ],
            ],
          ),
        ),
        // 底部流光：表示「还在动」，不是卡死
        Positioned(
          left: 0,
          right: 0,
          bottom: 0,
          height: widget.compact ? 2 : 3,
          child: AnimatedBuilder(
            animation: _c,
            builder: (_, __) => Container(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment(-1.0 + 2.0 * _c.value, 0),
                  end: Alignment(1.0 + 2.0 * _c.value, 0),
                  colors: <Color>[
                    Colors.transparent,
                    Brand.gold.withOpacity(0.85),
                    Colors.transparent,
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _gradientBg() => Container(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: <Color>[Brand.bg, Brand.surface, Colors.black],
          ),
        ),
      );
}

class _Dots extends StatelessWidget {
  const _Dots({required this.animation, required this.compact});
  final Animation<double> animation;
  final bool compact;

  @override
  Widget build(BuildContext context) => Row(
        mainAxisSize: MainAxisSize.min,
        children: List<Widget>.generate(3, (int i) {
          final Animation<double> a = Tween<double>(begin: 0.0, end: -5.0).animate(
            CurvedAnimation(
              parent: animation,
              curve: Interval(0.08 * i, 0.42 + 0.08 * i,
                  curve: Curves.easeOutCubic),
              reverseCurve: Interval(0.5 + 0.08 * i, 0.9,
                  curve: Curves.easeInCubic),
            ),
          );
          return Padding(
            padding: const EdgeInsets.symmetric(horizontal: 3),
            child: AnimatedBuilder(
              animation: animation,
              builder: (_, __) => Transform.translate(
                offset: Offset(0, a.value),
                child: Container(
                  width: compact ? 4.5 : 5.5,
                  height: compact ? 4.5 : 5.5,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: Brand.gold.withOpacity(0.45 + 0.55 * (1 + a.value / 5)),
                  ),
                ),
              ),
            ),
          );
        }),
      );
}

class _SmallAction extends StatelessWidget {
  const _SmallAction(this.label, this.icon, this.onTap);
  final String label;
  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => GestureDetector(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          decoration: BoxDecoration(
            color: Colors.white.withOpacity(0.10),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: Colors.white.withOpacity(0.22)),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Icon(icon, size: 13, color: Colors.white.withOpacity(0.86)),
              const SizedBox(width: 5),
              Text(label,
                  style: TextStyle(
                      fontSize: 11.5, color: Colors.white.withOpacity(0.86))),
            ],
          ),
        ),
      );
}

/// 包在 `Video()` 外面：自动判断「解析中 / 首帧前 / 缓冲中」并盖住黑屏。
///
/// 只读取 detail_page / player_page 已经在用的 PlayerState 字段
/// （buffering / playing / position），不依赖任何版本不定的 stream API。
/// 15 秒兜底强制揭盖，绝不会出现「动画一直盖着视频」。
class VideoLoadWatcher extends StatefulWidget {
  const VideoLoadWatcher({
    super.key,
    required this.player,
    required this.child,
    this.poster = '',
    this.origin = '',
    this.resolving = false,
    this.onRetry,
    this.onSwitchSource,
    this.compact = false,
    this.enabled = true,
  });

  final Player player;
  final Widget child;
  final String poster;
  final String origin;
  final bool resolving;
  final VoidCallback? onRetry;
  final VoidCallback? onSwitchSource;
  final bool compact;
  /// 外部已经有错误页 / 不需要遮罩时置 false。
  final bool enabled;

  @override
  State<VideoLoadWatcher> createState() => _VideoLoadWatcherState();
}

class _VideoLoadWatcherState extends State<VideoLoadWatcher> {
  bool _cover = true;
  VideoLoadPhase _phase = VideoLoadPhase.connecting;
  bool _sawBuffering = false;
  bool _started = false;
  Timer? _poll;
  Timer? _force;

  @override
  void initState() {
    super.initState();
    _phase = widget.resolving
        ? VideoLoadPhase.resolving
        : VideoLoadPhase.connecting;
    _poll = Timer.periodic(const Duration(milliseconds: 200), (_) => _check());
    _force = Timer(const Duration(seconds: 15), () {
      if (mounted && _cover) {
        setState(() => _cover = false);
      }
    });
  }

  @override
  void didUpdateWidget(VideoLoadWatcher old) {
    super.didUpdateWidget(old);
    if (widget.resolving && !old.resolving) {
      _cover = true;
      _sawBuffering = false;
      _started = false;
      _phase = VideoLoadPhase.resolving;
    } else if (!widget.resolving && old.resolving) {
      _phase = VideoLoadPhase.connecting;
    }
  }

  void _check() {
    if (!mounted) return;
    if (!widget.enabled) {
      if (_cover) setState(() => _cover = false);
      return;
    }
    if (widget.resolving) {
      return; // 还没拿到播放地址，遮罩必须留着
    }
    late final bool buffering;
    late final bool playing;
    late final int ms;
    try {
      final st = widget.player.state;
      buffering = st.buffering;
      playing = st.playing;
      ms = st.position.inMilliseconds;
    } catch (_) {
      return;
    }
    if (buffering) {
      _sawBuffering = true;
      if (_started && (!_cover || _phase != VideoLoadPhase.buffering)) {
        _cover = true;
        _phase = VideoLoadPhase.buffering;
        setState(() {});
      } else if (!_cover) {
        _cover = true;
        _phase = VideoLoadPhase.buffering;
        setState(() {});
      }
      return;
    }
    // 观察到过缓冲结束，或已经开始播放 / 位置前进：认为首帧已出
    final bool ready = (_sawBuffering || playing || ms > 0) && !buffering;
    if (ready && _cover) {
      _started = true;
      _cover = false;
      _phase = VideoLoadPhase.connecting;
      setState(() {});
    }
  }

  @override
  void dispose() {
    _poll?.cancel();
    _force?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Stack(
        fit: StackFit.expand,
        children: <Widget>[
          widget.child,
          AnimatedSwitcher(
            duration: const Duration(milliseconds: 320),
            child: (_cover && widget.enabled)
                ? VideoLoadingOverlay(
                    key: ValueKey<String>('cover_$_phase'),
                    phase: _phase,
                    poster: widget.poster,
                    origin: widget.origin,
                    onRetry: widget.onRetry,
                    onSwitchSource: widget.onSwitchSource,
                    compact: widget.compact,
                  )
                : const SizedBox.shrink(),
          ),
        ],
      );
}
