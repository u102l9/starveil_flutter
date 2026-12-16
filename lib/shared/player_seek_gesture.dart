import 'package:flutter/material.dart';
import 'package:media_kit/media_kit.dart';
import 'ui/kit.dart';

/// 播放器手势层：单击显隐控件、双击播放/暂停、**左右滑动快进/后退**。
///
/// 三处播放器（详情 / 独立播放页 / 一起看房间）共用这一层，保证行为一致：
/// - 滑动过程中只更新本地提示浮层，不逐帧 seek、不逐帧发房间锚点；
/// - 松手才回调 [onSeek] 一次，由调用方决定 seek + 同步锚点 + 上报进度；
/// - 水平拖动会在手势竞技场赢过 onTap，所以不会误触「显隐控件 / 双击暂停」；
/// - 目标位置按总时长夹紧，不会拖出负数或片尾之外。
///
/// 提示浮层用 IgnorePointer 包住，不抢控件层的点击。
class PlayerSeekGesture extends StatefulWidget {
  const PlayerSeekGesture({
    super.key,
    required this.player,
    required this.child,
    this.onTap,
    this.onDoubleTap,
    this.onSeek,
    this.onDragStart,
    this.onDragEnd,
    this.secondsPerPixel = 0.25,
  });

  final Player player;
  final Widget child;
  final VoidCallback? onTap;
  final VoidCallback? onDoubleTap;
  final ValueChanged<Duration>? onSeek;
  final VoidCallback? onDragStart;
  final VoidCallback? onDragEnd;

  /// 每像素对应秒数。默认 4px ≈ 1s：手机一屏约 90 秒，桌面宽屏约 3 分钟。
  /// 想要更灵敏可传更大值，想要长片精调可传更小值。
  final double secondsPerPixel;

  @override
  State<PlayerSeekGesture> createState() => _PlayerSeekGestureState();
}

class _PlayerSeekGestureState extends State<PlayerSeekGesture> {
  bool _dragging = false;
  double _accumDx = 0;
  Duration _base = Duration.zero;
  Duration _target = Duration.zero;
  Duration _duration = Duration.zero;

  Duration _safePosition() {
    try {
      return widget.player.state.position;
    } catch (_) {
      return Duration.zero;
    }
  }

  Duration _safeDuration() {
    try {
      return widget.player.state.duration;
    } catch (_) {
      return Duration.zero;
    }
  }

  void _start(DragStartDetails details) {
    _base = _safePosition();
    _duration = _safeDuration();
    _accumDx = 0;
    _target = _base;
    _dragging = true;
    if (widget.onDragStart != null) widget.onDragStart!();
    setState(() {});
  }

  void _update(DragUpdateDetails details) {
    _accumDx += details.delta.dx;
    final int deltaSec = (_accumDx * widget.secondsPerPixel).round();
    final int maxMs = _duration.inMilliseconds > 0
        ? _duration.inMilliseconds
        : 2147483000;
    final int ms = (_base.inMilliseconds + deltaSec * 1000)
        .clamp(0, maxMs)
        .toInt();
    _target = Duration(milliseconds: ms);
    setState(() {});
  }

  void _end(DragEndDetails details) {
    final Duration target = _target;
    _dragging = false;
    _accumDx = 0;
    setState(() {});
    if (widget.onSeek != null) widget.onSeek!(target);
    if (widget.onDragEnd != null) widget.onDragEnd!();
  }

  void _cancel() {
    _dragging = false;
    _accumDx = 0;
    setState(() {});
    if (widget.onDragEnd != null) widget.onDragEnd!();
  }

  static String _fmt(Duration d) {
    final int h = d.inHours;
    final int m = d.inMinutes.remainder(60);
    final int s = d.inSeconds.remainder(60);
    return '${h > 0 ? '$h:' : ''}'
        '${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) => GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        onDoubleTap: widget.onDoubleTap,
        onHorizontalDragStart: _start,
        onHorizontalDragUpdate: _update,
        onHorizontalDragEnd: _end,
        onHorizontalDragCancel: _cancel,
        child: Stack(
          fit: StackFit.expand,
          children: <Widget>[
            widget.child,
            if (_dragging)
              Center(
                child: IgnorePointer(
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 24, vertical: 16),
                    decoration: BoxDecoration(
                      color: Colors.black.withOpacity(0.74),
                      borderRadius: BorderRadius.circular(UiTokens.rXs),
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        Text(
                          '${_target >= _base ? '» 前进' : '« 后退'} '
                          '${_fmt(Duration(milliseconds: (_target.inMilliseconds - _base.inMilliseconds).abs()))}',
                          style: const TextStyle(
                              fontSize: UiTokens.t16,
                              fontWeight: FontWeight.w500,
                              color: Colors.white),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          '${_fmt(_target)} / ${_fmt(_duration)}',
                          style: const TextStyle(
                              fontSize: UiTokens.t12, color: Colors.white70),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        ),
      );
}
