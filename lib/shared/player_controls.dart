import 'dart:async';
import 'package:flutter/material.dart';
import 'package:media_kit/media_kit.dart';
import 'ui/kit.dart';

/// 播放器控件：盖在视频画面上的半透明渐变条，不是画面下方一条不透明工具栏。
///
/// 原来详情页播放器就是这一套（播放/暂停 + 进度条 + 时间 + 全屏），
/// 且 Video 明确 `controls: (state) => const SizedBox.shrink()` 关掉
/// media_kit_video 的自带控件。播放页合并后漏了这两点，点画面弹出来的
/// 会是 SDK 默认控件 + 一条不透明工具栏，跟原来完全不是一回事。
class InlineControls extends StatelessWidget {
  const InlineControls({
    super.key,
    required this.player,
    required this.onFullscreen,
  });
  final Player player;
  final VoidCallback onFullscreen;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.fromLTRB(10, 20, 10, 8),
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            colors: <Color>[Colors.transparent, Color(0xAA000000)],
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
          ),
        ),
        child: Row(
          children: <Widget>[
            StreamBuilder<bool>(
              stream: player.stream.playing,
              initialData: player.state.playing,
              builder: (BuildContext c, AsyncSnapshot<bool> s) =>
                  GestureDetector(
                onTap: () => (s.data == true) ? player.pause() : player.play(),
                child: Icon(
                    s.data == true
                        ? Icons.pause_rounded
                        : Icons.play_arrow_rounded,
                    size: 24,
                    color: Colors.white),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(child: SeekRow(player: player, compact: true)),
            const SizedBox(width: 8),
            GestureDetector(
              onTap: onFullscreen,
              child: const Icon(Icons.fullscreen_rounded,
                  size: 22, color: Colors.white),
            ),
          ],
        ),
      );
}

/// 全屏控件：顶部返回 / 标题 / 实时时钟，底部进度条 + 常用操作。
/// 播放源与选集是两个独立按钮，各自开自己的弹层。
class FullControls extends StatelessWidget {
  const FullControls({
    super.key,
    required this.player,
    required this.title,
    required this.rate,
    required this.danmakuOn,
    required this.onBack,
    required this.onRate,
    required this.onToggleDanmaku,
    required this.onNext,
    required this.onSources,
    required this.onEpisodes,
  });
  final Player player;
  final String title;
  final double rate;
  final bool danmakuOn;
  final VoidCallback onBack;
  final void Function(double) onRate;
  final VoidCallback onToggleDanmaku;
  final VoidCallback onNext;
  final VoidCallback onSources;
  final VoidCallback onEpisodes;

  @override
  Widget build(BuildContext context) => Stack(
        children: <Widget>[
          Positioned(
            left: 0,
            right: 0,
            top: 0,
            child: Container(
              padding: const EdgeInsets.fromLTRB(12, 8, 16, 24),
              decoration: const BoxDecoration(
                gradient: LinearGradient(
                  colors: <Color>[Color(0xAA000000), Colors.transparent],
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                ),
              ),
              child: SafeArea(
                bottom: false,
                child: Row(
                  children: <Widget>[
                    GestureDetector(
                      onTap: onBack,
                      child: const Icon(Icons.arrow_back_ios_new_rounded,
                          size: 20, color: Colors.white),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Text(title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                              fontSize: UiTokens.t15, color: Colors.white)),
                    ),
                    // 右上角实时时钟（24 小时制，时分秒），取代原来的 90 秒快进。
                    const _ClockText(),
                  ],
                ),
              ),
            ),
          ),
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: Container(
              padding: const EdgeInsets.fromLTRB(12, 24, 12, 10),
              decoration: const BoxDecoration(
                gradient: LinearGradient(
                  colors: <Color>[Colors.transparent, Color(0xCC000000)],
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                ),
              ),
              child: SafeArea(
                top: false,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    SeekRow(player: player),
                    const SizedBox(height: 4),
                    Row(
                      children: <Widget>[
                        StreamBuilder<bool>(
                          stream: player.stream.playing,
                          initialData: player.state.playing,
                          builder: (BuildContext c, AsyncSnapshot<bool> s) =>
                              GestureDetector(
                            onTap: () =>
                                (s.data == true) ? player.pause() : player.play(),
                            child: Icon(
                                s.data == true
                                    ? Icons.pause_rounded
                                    : Icons.play_arrow_rounded,
                                size: 28,
                                color: Colors.white),
                          ),
                        ),
                        const SizedBox(width: 10),
                        GestureDetector(
                          onTap: onNext,
                          child: const Icon(Icons.skip_next_rounded,
                              size: 25, color: Colors.white),
                        ),
                        const SizedBox(width: 10),
                        GestureDetector(
                          onTap: onToggleDanmaku,
                          child: Icon(
                              danmakuOn
                                  ? Icons.subtitles_rounded
                                  : Icons.subtitles_off_rounded,
                              size: 21,
                              color: danmakuOn ? Colors.white : Colors.white54),
                        ),
                        const Spacer(),
                        PopupMenuButton<double>(
                          initialValue: rate,
                          color: const Color(0xFF2A2A2A),
                          onSelected: onRate,
                          itemBuilder: (_) => <PopupMenuEntry<double>>[
                            const PopupMenuItem<double>(
                                value: 0.75, child: Text('0.75×',
                                    style: TextStyle(color: Colors.white))),
                            const PopupMenuItem<double>(
                                value: 1.0, child: Text('1.0×',
                                    style: TextStyle(color: Colors.white))),
                            const PopupMenuItem<double>(
                                value: 1.25, child: Text('1.25×',
                                    style: TextStyle(color: Colors.white))),
                            const PopupMenuItem<double>(
                                value: 1.5, child: Text('1.5×',
                                    style: TextStyle(color: Colors.white))),
                            const PopupMenuItem<double>(
                                value: 2.0, child: Text('2.0×',
                                    style: TextStyle(color: Colors.white))),
                          ],
                          child: _TopBtn(
                              label: '${rate == rate.toInt() ? rate.toInt() : rate}×'),
                        ),
                        const SizedBox(width: 6),
                        GestureDetector(
                          onTap: onSources,
                          child: _TopBtn(label: '播放源'),
                        ),
                        const SizedBox(width: 6),
                        GestureDetector(
                          onTap: onEpisodes,
                          child: _TopBtn(label: '选集'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      );
}

/// 24 小时制实时时钟：全屏看片时不用来回切出去看时间。
class _ClockText extends StatefulWidget {
  const _ClockText();

  @override
  State<_ClockText> createState() => _ClockTextState();
}

class _ClockTextState extends State<_ClockText> {
  late String _text = _now();
  Timer? _timer;

  static String _now() {
    final DateTime t = DateTime.now();
    String two(int v) => v.toString().padLeft(2, '0');
    return '${two(t.hour)}:${two(t.minute)}:${two(t.second)}';
  }

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      final String next = _now();
      if (next != _text) setState(() => _text = next);
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
        decoration: BoxDecoration(
          color: Colors.white12,
          borderRadius: BorderRadius.circular(6),
          border: Border.all(color: Colors.white24),
        ),
        child: Text(_text,
            style: const TextStyle(fontSize: 12, color: Colors.white)),
      );
}

class _TopBtn extends StatelessWidget {
  const _TopBtn({required this.label});
  final String label;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
        decoration: BoxDecoration(
          color: Colors.white12,
          borderRadius: BorderRadius.circular(6),
          border: Border.all(color: Colors.white24),
        ),
        child: Text(label,
            style: const TextStyle(fontSize: 11, color: Colors.white)),
      );
}

/// 进度条：position / duration 两条流各自订阅，拖动时先本地暂存。
class SeekRow extends StatefulWidget {
  const SeekRow({
    super.key,
    required this.player,
    this.compact = false,
  });
  final Player player;
  final bool compact;

  @override
  State<SeekRow> createState() => _SeekRowState();
}

class _SeekRowState extends State<SeekRow> {
  double? _dragging;

  static String _fmt(Duration d) {
    final int m = d.inMinutes.remainder(60);
    final int s = d.inSeconds.remainder(60);
    return '${d.inHours > 0 ? '${d.inHours}:' : ''}'
        '${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) => StreamBuilder<Duration>(
        stream: widget.player.stream.duration,
        initialData: widget.player.state.duration,
        builder: (BuildContext c, AsyncSnapshot<Duration> durSnap) {
          final Duration dur = durSnap.data ?? Duration.zero;
          final double max = dur.inMilliseconds.toDouble();
          return StreamBuilder<Duration>(
            stream: widget.player.stream.position,
            initialData: widget.player.state.position,
            builder: (BuildContext c2, AsyncSnapshot<Duration> posSnap) {
              final double pos = (posSnap.data ?? Duration.zero)
                  .inMilliseconds
                  .toDouble()
                  .clamp(0.0, max > 0 ? max : 1.0);
              final double value = (_dragging ?? pos)
                  .clamp(0.0, max > 0 ? max : 1.0);
              if (widget.compact) {
                return Row(
                  children: <Widget>[
                    Text(_fmt(posSnap.data ?? Duration.zero),
                        style: const TextStyle(
                            fontSize: 11, color: Colors.white)),
                    Expanded(child: _slider(context, value, max)),
                    Text(_fmt(dur),
                        style: const TextStyle(
                            fontSize: 11, color: Colors.white70)),
                  ],
                );
              }
              return Column(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  _slider(context, value, max),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    child: Row(
                      children: <Widget>[
                        Text(_fmt(posSnap.data ?? Duration.zero),
                            style: const TextStyle(
                                fontSize: 12, color: Colors.white)),
                        const Spacer(),
                        Text(_fmt(dur),
                            style: const TextStyle(
                                fontSize: 12, color: Colors.white70)),
                      ],
                    ),
                  ),
                ],
              );
            },
          );
        },
      );

  Widget _slider(BuildContext context, double value, double max) =>
      SliderTheme(
        data: SliderTheme.of(context).copyWith(
          trackHeight: widget.compact ? 2 : 2.5,
          thumbShape: RoundSliderThumbShape(
              enabledThumbRadius: widget.compact ? 6 : 7),
          overlayShape: SliderComponentShape.noOverlay,
        ),
        child: Slider(
          value: value,
          max: max > 0 ? max : 1.0,
          activeColor: Colors.white,
          inactiveColor: Colors.white38,
          onChanged: (double v) => setState(() => _dragging = v),
          onChangeEnd: (double v) {
            _dragging = null;
            widget.player.seek(Duration(milliseconds: v.toInt()));
          },
        ),
      );
}
