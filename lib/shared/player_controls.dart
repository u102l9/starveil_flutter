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
        padding: const EdgeInsets.fromLTRB(12, 24, 12, 8),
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

/// 全屏控件：顶部返回 / 标题 / 实时时钟，底部细进度条 + 播放/暂停 + 二级面板。
/// 倍速 / 播放源 / 选集 / 下一集 / 弹幕都收进面板，不在控制条上平铺。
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
              padding: const EdgeInsets.fromLTRB(
                  UiTokens.s3, UiTokens.s2, UiTokens.s4, UiTokens.s6),
              decoration: const BoxDecoration(
                gradient: LinearGradient(
                  colors: <Color>[Color(0xB30E0F12), Color(0x000E0F12)],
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
                    const SizedBox(width: UiTokens.s3),
                    Expanded(
                      child: Text(title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                              fontSize: UiTokens.t14,
                              fontWeight: FontWeight.w500,
                              color: Colors.white)),
                    ),
                    // 右上角实时时钟（24 小时制，时分秒）。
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
              padding: const EdgeInsets.fromLTRB(
                  UiTokens.s3, UiTokens.s6, UiTokens.s3, UiTokens.s2),
              decoration: const BoxDecoration(
                gradient: LinearGradient(
                  colors: <Color>[Color(0x000E0F12), Color(0xCC0E0F12)],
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
                    const SizedBox(width: double.infinity, height: UiTokens.s1),
                    Row(
                      children: <Widget>[
                        StreamBuilder<bool>(
                          stream: player.stream.playing,
                          initialData: player.state.playing,
                          builder: (BuildContext c, AsyncSnapshot<bool> st) =>
                              GestureDetector(
                            onTap: () => (st.data == true)
                                ? player.pause()
                                : player.play(),
                            child: Icon(
                                st.data == true
                                    ? Icons.pause_rounded
                                    : Icons.play_arrow_rounded,
                                size: 24,
                                color: Colors.white),
                          ),
                        ),
                        const Spacer(),
                        // 二级面板入口：其余操作不与控制条平铺。
                        GestureDetector(
                          onTap: () => _openMore(context),
                          child: const _TopBtn(label: '更多'),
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

  void _openMore(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      builder: (BuildContext c) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
              UiTokens.s4, UiTokens.s4, UiTokens.s4, UiTokens.s6),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              const Text('播放设置',
                  style: TextStyle(
                      fontSize: UiTokens.t16,
                      fontWeight: FontWeight.w600,
                      color: Colors.white)),
              const SizedBox(height: UiTokens.s4),
              Wrap(
                spacing: UiTokens.s2,
                runSpacing: UiTokens.s2,
                children: <Widget>[
                  _PanelItem(label: '播放源', onTap: onSources),
                  _PanelItem(label: '选集', onTap: onEpisodes),
                  _PanelItem(label: '下一集', onTap: onNext),
                  _PanelItem(label: '弹幕开关', onTap: onToggleDanmaku),
                ],
              ),
              const SizedBox(height: UiTokens.s4),
              Row(
                children: <Widget>[
                  const Text('倍速',
                      style: TextStyle(
                          fontSize: UiTokens.t12, color: Colors.white70)),
                  const SizedBox(width: UiTokens.s3),
                  PopupMenuButton<double>(
                    initialValue: rate,
                    color: const Color(0xFF22252B),
                    onSelected: onRate,
                    itemBuilder: (_) => <PopupMenuEntry<double>>[
                      const PopupMenuItem<double>(
                          value: 0.75,
                          child: Text('0.75×',
                              style: TextStyle(color: Colors.white))),
                      const PopupMenuItem<double>(
                          value: 1.0,
                          child: Text('1.0×',
                              style: TextStyle(color: Colors.white))),
                      const PopupMenuItem<double>(
                          value: 1.25,
                          child: Text('1.25×',
                              style: TextStyle(color: Colors.white))),
                      const PopupMenuItem<double>(
                          value: 1.5,
                          child: Text('1.5×',
                              style: TextStyle(color: Colors.white))),
                      const PopupMenuItem<double>(
                          value: 2.0,
                          child: Text('2.0×',
                              style: TextStyle(color: Colors.white))),
                    ],
                    child: _TopBtn(
                        label:
                            '${rate == rate.toInt() ? rate.toInt() : rate}×'),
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

class _PanelItem extends StatelessWidget {
  const _PanelItem({required this.label, required this.onTap});
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => GestureDetector(
        onTap: () {
          Navigator.of(context).pop();
          onTap();
        },
        child: Container(
          padding: const EdgeInsets.symmetric(
              horizontal: UiTokens.s4, vertical: UiTokens.s3),
          decoration: BoxDecoration(
            color: Colors.white12,
            borderRadius: BorderRadius.circular(UiTokens.rXs),
          ),
          child: Text(label,
              style: const TextStyle(
                  fontSize: UiTokens.t14, color: Colors.white)),
        ),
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
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: Colors.white12,
          borderRadius: BorderRadius.circular(UiTokens.rXs),
          border: Border.all(color: Colors.transparent),
        ),
        child: Text(_text,
            style: const TextStyle(fontSize: UiTokens.t12, color: Colors.white)),
      );
}

class _TopBtn extends StatelessWidget {
  const _TopBtn({required this.label});
  final String label;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: Colors.white12,
          borderRadius: BorderRadius.circular(UiTokens.rXs),
          border: Border.all(color: Colors.transparent),
        ),
        child: Text(label,
            style: const TextStyle(fontSize: UiTokens.t11, color: Colors.white)),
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
                            fontSize: UiTokens.t11, color: Colors.white)),
                    Expanded(child: _slider(context, value, max)),
                    Text(_fmt(dur),
                        style: const TextStyle(
                            fontSize: UiTokens.t11, color: Colors.white70)),
                  ],
                );
              }
              return Column(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  _slider(context, value, max),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: Row(
                      children: <Widget>[
                        Text(_fmt(posSnap.data ?? Duration.zero),
                            style: const TextStyle(
                                fontSize: UiTokens.t12, color: Colors.white)),
                        const Spacer(),
                        Text(_fmt(dur),
                            style: const TextStyle(
                                fontSize: UiTokens.t12, color: Colors.white70)),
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
          trackHeight: _dragging != null ? 4 : 2,
          thumbShape: RoundSliderThumbShape(
              enabledThumbRadius: _dragging != null ? 8 : 5),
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
