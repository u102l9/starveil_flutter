import 'dart:async';
import 'package:flutter/material.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import '../core/network/api_client.dart';
import '../core/network/api_response.dart';
import '../core/platform/capabilities.dart';
import '../core/navigation/player_entry.dart';
import '../core/share/share_code.dart';
import '../shared/media_picker.dart';
import '../models/entities.dart';
import '../shared/player_seek_gesture.dart';
import '../shared/responsive.dart';
import '../shared/share_sheet.dart';
import '../shared/video_loading.dart';
import '../shared/video_preload.dart';
import '../shared/widgets.dart';
import '../state/app_state.dart';
import '../theme.dart';
import '../shared/ui/kit.dart';

class PlayerPage extends StatefulWidget {
  PlayerPage({
    super.key,
    required this.url,
    required this.title,
    required this.vodId,
    required this.sid,
    required this.nid,
    this.sourceKey = '',
    this.sourceName = '',
    this.mode = 'direct',
    this.ua = '',
    this.parseApi = '',
  });
  final String url;
  final String title;
  final int vodId;
  final int sid;
  final int nid;
  final String sourceKey;
  final String sourceName;
  final String mode;
  final String ua;
  final String parseApi;

  @override
  State<PlayerPage> createState() => _PlayerPageState();
}

/// 解析结果：后端 v1.vod/parse 统一处理 direct / parse 两种模式，
/// 成功回 {code:200,url,ua,mode,msg}，失败回非 200 的业务码与可读 msg。
class _Resolved {
  _Resolved(this.url, this.ua, this.mode, this.msg);
  final String url;
  final String ua;
  final String mode;
  final String msg;
}

class _PlayerPageState extends State<PlayerPage>
    with WidgetsBindingObserver {
  // 加大 mpv demuxer cache：播放时持续预读 HLS 后面的切片
  late final Player _player = Player(configuration: videoPlayerConfiguration);
  late final VideoController _controller = VideoController(_player);
  late Future<_Resolved> _future;
  late String _mode;
  // 线路 / 剧集切换在播放页内完成，这几个是当前生效值。
  late int _sid;
  late int _nid;
  late String _sourceKey;
  late String _sourceName;
  late String _title;
  List<DanmakuItem> _danmaku = <DanmakuItem>[];
  Timer? _viewTimer;
  int _seconds = 0;
  double _rate = 1.0;
  bool _danmakuOn = true;
  bool _controlsVisible = true;
  int _surfaceEpoch = 0;
  Duration _savedPosition = Duration.zero;
  bool _wasPlaying = false;
  bool _restored = false;
  Timer? _hideTimer;
  QixingApi? _progressApi;

  @override
  void initState() {
    super.initState();
    _progressApi = context.read<AppState>().api;
    _mode = widget.mode == 'parse' ? 'parse' : 'direct';
    _sid = widget.sid;
    _nid = widget.nid;
    _sourceKey = widget.sourceKey;
    _sourceName = widget.sourceName;
    _title = widget.title;
    _future = _resolve().then((_Resolved r) {
      if (r.url.isNotEmpty) _open(r);
      return r;
    });
    _loadDanmaku();
    WidgetsBinding.instance.addObserver(this);
    _resetHideTimer();
    // 每 10 秒写一次真实播放位置（原来 30 秒且不带 position，
    // 后端只能拿累计秒数兜底，观看历史里就永远没有正确进度）。
    _viewTimer = Timer.periodic(const Duration(seconds: 10), (_) {
      if (!mounted) return;
      _seconds += 10;
      _reportProgress();
    });
    Timer(const Duration(seconds: 3), () {
      if (mounted) _reportProgress();
    });
  }

  void _reportProgress() {
    final QixingApi? api = _progressApi;
    if (api == null || widget.vodId <= 0) return;
    int pos;
    try {
      pos = _player.state.position.inSeconds;
    } catch (_) {
      return;
    }
    api.viewSeconds(<String, dynamic>{
      'vod_id': widget.vodId,
      'sid': _sid,
      'nid': _nid,
      'seconds': _seconds,
      'position': pos < 0 ? 0 : pos,
    }).ignore();
  }

  /// 左右滑动松手：seek 一次并立刻上报观看进度，不必等 10 秒定时器。
  void _seekTo(Duration target) {
    try {
      _player.seek(target);
    } catch (_) {}
    _reportProgress();
  }

  Future<void> _restoreProgress() async {
    if (_restored) return;
    _restored = true;
    final QixingApi? api = _progressApi;
    if (api == null) return;
    try {
      final env = await api.getProgress(<String, dynamic>{
        'vod_id': widget.vodId,
      });
      final Map<String, dynamic> d = asMap(env.payload);
      final int sec = d['progress_sec'] is int
          ? d['progress_sec'] as int
          : int.tryParse('${d['progress_sec'] ?? 0}') ?? 0;
      if (sec >= 5 && sec <= 6 * 3600 && mounted) {
        // 等首帧时长就绪再 seek，否则 open 还没完成会把跳转丢掉
        for (int i = 0; i < 12 && mounted; i++) {
          try {
            if (_player.state.duration > Duration.zero) break;
          } catch (_) {}
          await Future<void>.delayed(const Duration(milliseconds: 250));
        }
        if (mounted) _player.seek(Duration(seconds: sec));
      }
    } catch (_) {}
  }

  void _resetHideTimer() {
    _hideTimer?.cancel();
    _hideTimer = Timer(const Duration(seconds: 4), () {
      if (mounted && _controlsVisible) {
        setState(() => _controlsVisible = false);
      }
    });
  }

  void _toggleControls() {
    if (_controlsVisible) {
      _hideTimer?.cancel();
      if (mounted) setState(() => _controlsVisible = false);
    } else {
      if (mounted) setState(() => _controlsVisible = true);
      _resetHideTimer();
    }
  }

  void _togglePlay() {
    try {
      if (_player.state.playing) {
        _player.pause();
      } else {
        _player.play();
      }
    } catch (_) {}
    if (mounted) setState(() => _controlsVisible = true);
    _resetHideTimer();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.inactive) {
      try {
        _savedPosition = _player.state.position;
        _wasPlaying = _player.state.playing;
      } catch (_) {}
      _reportProgress();
      try {
        _player.pause();
      } catch (_) {}
      return;
    }
    if (state != AppLifecycleState.resumed || !mounted) return;
    // 回到前台重建 Video 纹理（Player 不重建，所以不会从头播），
    // 再 seek 回离开时的位置并恢复播放状态。
    setState(() => _surfaceEpoch++);
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      await Future<void>.delayed(const Duration(milliseconds: 320));
      if (!mounted) return;
      try {
        if (_savedPosition > Duration.zero) _player.seek(_savedPosition);
        if (_wasPlaying) _player.play();
      } catch (_) {}
      // 回前台把控件亮出来（不是 toggle，避免刚好又关掉）
      if (mounted) setState(() => _controlsVisible = true);
      _resetHideTimer();
    });
  }

  void _open(_Resolved r) {
    _restoreProgress();
    final String ua = r.ua.isNotEmpty ? r.ua : widget.ua;
    // 解析到地址即加载起播，不等用户再点播放；UA 透传与版本兜底在 openVideo 里。
    // 起播后由 mpv 的大 demuxer cache 持续预读后面的切片。
    openVideo(_player, r.url, ua);
  }

  /// 最终播放地址只来自服务器：后端按线路配置在服务端调解析接口，
  /// 成功只把解析出的直链下发给客户端，失败回非 200 业务码（msg 以
  /// 「解析失败」开头）。客户端不回退原始地址 / playUrl，解析不出来就
  /// 直接显示解析失败，用户可点重试。
  Future<_Resolved> _resolve() async {
    final api = context.read<AppState>().api;
    if (api == null || widget.vodId <= 0 || _nid <= 0) {
      return _Resolved('', widget.ua, _mode, '解析失败：播放参数不完整');
    }
    try {
      // 由服务器按「播放线路」里配的 direct/parse 决定：客户端不下发 mode，
      // 旧缓存 / 分享拉起带进来的 direct 也不会把解析线路压成直链。
      final env = await api.parsePlay(
        vodId: widget.vodId,
        sid: _sid,
        nid: _nid,
        source: _sourceKey,
      );
      final Map<String, dynamic> d = asMap(env.payload);
      final String u = (d['url'] ?? '').toString().trim();
      if (u.isEmpty) {
        return _Resolved('', widget.ua, _mode,
            env.msg.isEmpty ? '解析失败：未获取到直链' : env.msg);
      }
      return _Resolved(
        u,
        (d['ua'] ?? widget.ua).toString(),
        (d['mode'] ?? _mode).toString(),
        env.msg,
      );
    } on ApiException catch (e) {
      // 后端解析失败（code!=200）的 msg 就是「解析失败：原因」，原样展示；
      // 未登录 / 未解锁等业务错误也照常展示自己的 msg。
      return _Resolved('', widget.ua, _mode,
          e.message.isEmpty ? '解析失败' : e.message);
    } catch (_) {
      return _Resolved('', widget.ua, _mode, '解析失败：解析服务暂时不可用');
    }
  }

  /// 播放页内的「选集 / 线路」面板：选完就地换集重新解析起播；
  /// 从「猜你喜欢」点了另一部片则重新进播放页。
  Future<void> _openPicker() async {
    final QixingApi? api = context.read<AppState>().api;
    if (api == null || widget.vodId <= 0) return;
    final MediaPick? pick = await showMediaPicker(
      context,
      api: api,
      vodId: widget.vodId,
      sid: _sid,
      nid: _nid,
    );
    if (pick == null || !mounted) return;
    if (pick.vodId != widget.vodId) {
      // 同一 location 重复 go 不会重建页面（extra 不会生效），换片用 push。
      PlayerEntry.push(
        context,
        vodId: pick.vodId,
        title: pick.title,
        sid: pick.sid,
        nid: pick.nid,
        sourceKey: pick.sourceKey,
        sourceName: pick.sourceName,
      );
      return;
    }
    setState(() {
      _sid = pick.sid;
      _nid = pick.nid;
      _sourceKey = pick.sourceKey;
      _sourceName = pick.sourceName;
      if (pick.title.isNotEmpty) _title = pick.title;
      _restored = false;
      _savedPosition = Duration.zero;
    });
    _reload();
    _loadDanmaku();
  }

  void _reload() {
    setState(() {
      _future = _resolve().then((_Resolved r) {
        if (r.url.isNotEmpty) _open(r);
        return r;
      });
    });
  }

  void _setRate(double r) {
    try {
      _player.setRate(r);
      if (mounted) setState(() => _rate = r);
    } catch (_) {}
  }

  /// 分享面板：拉取详情拿到线路 / 剧集列表，面板里可任选线路与集数分享。
  Future<void> _openShare() async {
    final QixingApi? api = context.read<AppState>().api;
    List<PlayGroup> groups = <PlayGroup>[];
    String pic = '';
    if (api != null && widget.vodId > 0) {
      try {
        final ApiEnvelope env = await api.vodDetail(widget.vodId);
        final Map<String, dynamic> d = asMap(env.payload);
        pic = (d['vod_pic'] ?? '').toString();
        groups = PlayGroup.fromApi(d['vod_play_list']);
      } catch (_) {}
    }
    if (!mounted) return;
    int gi = 0;
    int ei = 0;
    for (int i = 0; i < groups.length; i++) {
      if (groups[i].sid == _sid) {
        gi = i;
        for (int j = 0; j < groups[i].episodes.length; j++) {
          if (groups[i].episodes[j].nid == _nid) {
            ei = j;
            break;
          }
        }
        break;
      }
    }
    String sourceName = _sourceName;
    String sourceKey = _sourceKey;
    String epName = '';
    if (groups.isNotEmpty && gi < groups.length) {
      final PlayGroup g = groups[gi];
      sourceName = g.label;
      sourceKey = g.sourceKey.isNotEmpty ? g.sourceKey : g.from;
      if (ei < g.episodes.length) epName = g.episodes[ei].name;
    }
    showShareSheet(
      context,
      target: ShareTarget(
        type: ShareTarget.player,
        vodId: widget.vodId,
        sid: _sid,
        nid: _nid,
        gi: gi,
        ei: ei,
        sourceKey: sourceKey,
        sourceName: sourceName,
        epName: epName,
        name: _title,
        pic: pic,
      ),
      groups: groups.isEmpty ? null : groups,
      gi: gi,
      ei: ei,
    );
  }

  Future<void> _loadDanmaku() async {
    if (!Capabilities.danmaku) return;
    final api = context.read<AppState>().api;
    if (api == null) return;
    try {
      final env = await api.danmakuList(widget.vodId, _sid, _nid);
      if (mounted) setState(() => _danmaku = DanmakuItem.parse(env.payload));
    } catch (_) {}
  }

  @override
  void dispose() {
    _reportProgress();
    _viewTimer?.cancel();
    _hideTimer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    _player.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: Colors.black,
        appBar: BrandTopBar(
          title: _title,
          showBack: true,
          actions: <Widget>[
            // 分享：口令 / 海报 / 可选线路与剧集（安卓与 exe 都支持）
            if (widget.vodId > 0)
              BarIcon(icon: Icons.share_outlined, onTap: _openShare),
            // 选集 / 换线路 / 影片信息都在播放页内的面板。
            if (widget.vodId > 0)
              BarIcon(
                icon: Icons.list_alt_rounded,
                onTap: _openPicker,
              ),
          ],
        ),
        body: AmbientBackdrop(child: isWideDesktop(context)
            ? LayoutBuilder(
                builder: (BuildContext c, BoxConstraints cs) => Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    Expanded(child: _playerSection()),
                    Container(width: 1, color: Brand.line),
                    SizedBox(
                      width: desktopRoomSideWidth(cs.maxWidth),
                      child: _desktopSide(),
                    ),
                  ],
                ),
              )
            : _playerSection()),
      );

  /// 桌面右侧：正在播放的影片信息 + 选集 / 线路入口。
  Widget _desktopSide() => Container(
        color: Brand.surfaceContainerLow,
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text('正在播放',
                style: TextStyle(fontSize: 11, color: Brand.faint)),
            const SizedBox(height: 10),
            Text(_title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: UiTokens.t15, color: Brand.text)),
            if (_sourceName.isNotEmpty) ...<Widget>[
              const SizedBox(height: 8),
              Text('播放源：$_sourceName',
                  style: TextStyle(fontSize: 12, color: Brand.sub)),
            ],
            const SizedBox(height: 22),
            if (widget.vodId > 0)
              SoftButton(
                label: '选集 / 换线路',
                icon: Icons.list_alt_rounded,
                onTap: _openPicker,
              ),
            const Spacer(),
            Text('画面左右滑动：快进 / 后退\n双击：播放 / 暂停',
                style: TextStyle(
                    fontSize: 11.5, color: Brand.faint, height: 1.7)),
          ],
        ),
      );

  Widget _playerSection() => FutureBuilder<_Resolved>(
          future: _future,
          builder: (BuildContext c, AsyncSnapshot<_Resolved> s) {
            if (s.connectionState != ConnectionState.done) {
              return VideoLoadingOverlay(
                phase: VideoLoadPhase.resolving,
                onRetry: _reload,
                onSwitchSource: () => Navigator.of(c).maybePop(),
              );
            }
            final _Resolved r = s.data ??
                _Resolved('', '', 'direct', '播放准备失败');
            if (s.hasError || r.url.isEmpty) {
              return _ErrorView(
                message: r.msg.isEmpty ? '这一集暂时放不了' : r.msg,
                onRetry: () => _reload(),
              );
            }
            return _PlayerBody(
              controller: _controller,
              player: _player,
              danmaku: _danmaku,
              title: _title,
              sourceName: _sourceName,
              danmakuOn: _danmakuOn,
              rate: _rate,
              onRate: _setRate,
              onToggleDanmaku: () =>
                  setState(() => _danmakuOn = !_danmakuOn),
              onRetry: _reload,
              onSwitchSource: () => Navigator.of(context).maybePop(),
              controlsVisible: _controlsVisible,
              surfaceEpoch: _surfaceEpoch,
              onTap: _toggleControls,
              onDoubleTap: _togglePlay,
              onSeek: _seekTo,
            );
          },
        );
}

/// 播放失败：只说结果，不暴露线路采用的播放方式，也不提供方式切换。
class _ErrorView extends StatelessWidget {
  _ErrorView({required this.message, required this.onRetry});
  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Center(
        child: Padding(
          padding: EdgeInsets.all(28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Icon(Icons.error_outline_rounded,
                  size: 40, color: Brand.faint),
              SizedBox(height: 16),
              Text(message,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                      fontSize: 13.5, color: Brand.sub, height: 1.6)),
              SizedBox(height: 20),
              SoftButton(
                  label: '重新加载',
                  icon: Icons.refresh_rounded,
                  onTap: onRetry),
            ],
          ),
        ),
      );
}

class _PlayerBody extends StatelessWidget {
  _PlayerBody({
    required this.controller,
    required this.player,
    required this.danmaku,
    required this.title,
    required this.sourceName,
    required this.danmakuOn,
    required this.rate,
    required this.onRate,
    required this.onToggleDanmaku,
    this.onRetry,
    this.onSwitchSource,
    this.controlsVisible = true,
    this.surfaceEpoch = 0,
    this.onTap,
    this.onDoubleTap,
    this.onSeek,
  });
  final VideoController controller;
  final Player player;
  final List<DanmakuItem> danmaku;
  final String title;
  final String sourceName;
  final bool danmakuOn;
  final double rate;
  final void Function(double) onRate;
  final VoidCallback onToggleDanmaku;
  final VoidCallback? onRetry;
  final VoidCallback? onSwitchSource;
  final bool controlsVisible;
  final int surfaceEpoch;
  final VoidCallback? onTap;
  final VoidCallback? onDoubleTap;
  final ValueChanged<Duration>? onSeek;

  @override
  Widget build(BuildContext context) => Column(
        children: <Widget>[
          Expanded(
            child: Stack(
              children: <Widget>[
                Positioned.fill(
                  child: PlayerSeekGesture(
                    player: player,
                    onTap: onTap,
                    onDoubleTap: onDoubleTap,
                    onSeek: onSeek,
                    child: VideoLoadWatcher(
                      player: player,
                      onRetry: onRetry,
                      onSwitchSource: onSwitchSource,
                      child: Video(
                          key: ValueKey<int>(surfaceEpoch),
                          controller: controller),
                    ),
                  ),
                ),
                if (danmaku.isNotEmpty && danmakuOn)
                  Positioned(
                    top: 14,
                    left: 16,
                    right: 16,
                    height: 96,
                    child: IgnorePointer(
                      child: ListView.builder(
                        itemCount: danmaku.length.clamp(0, 8),
                        itemBuilder: (_, int i) => Padding(
                          padding: EdgeInsets.symmetric(vertical: 2),
                          child: Text(
                            danmaku[i].text,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 13,
                              shadows: <Shadow>[Shadow(blurRadius: 4)],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          if (controlsVisible)
            SafeArea(
              top: false,
              child: Container(
              padding: EdgeInsets.fromLTRB(16, 12, 16, 14),
              decoration: BoxDecoration(
                color: Brand.surfaceContainerLow,
                border: Border(top: BorderSide(color: Brand.line)),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      Expanded(
                        child: Text(title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                                fontSize: 13, color: Brand.text)),
                      ),
                      if (sourceName.isNotEmpty)
                        Text(sourceName,
                            style: TextStyle(
                                fontSize: 11, color: Brand.faint)),
                    ],
                  ),
                  SizedBox(height: 10),
                  Row(
                    children: <Widget>[
                      _Ctrl(
                          icon: Icons.closed_caption_off_rounded,
                          active: danmakuOn,
                          onTap: onToggleDanmaku),
                      SizedBox(width: 6),
                      PopupMenuButton<double>(
                        initialValue: rate,
                        color: Brand.surfaceContainerHigh,
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(UiTokens.rMd)),
                        onSelected: onRate,
                        itemBuilder: (_) => <PopupMenuEntry<double>>[
                          PopupMenuItem<double>(
                              value: 0.75, child: Text('0.75×')),
                          PopupMenuItem<double>(
                              value: 1.0, child: Text('1.0×')),
                          PopupMenuItem<double>(
                              value: 1.25, child: Text('1.25×')),
                          PopupMenuItem<double>(
                              value: 1.5, child: Text('1.5×')),
                          PopupMenuItem<double>(
                              value: 2.0, child: Text('2.0×')),
                        ],
                        child: Container(
                          padding: EdgeInsets.symmetric(
                              horizontal: 10, vertical: 9),
                          decoration: BoxDecoration(
                            color: Brand.surfaceContainerHigh,
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(color: Brand.line),
                          ),
                          child: Text(
                              '${rate == rate.toInt() ? rate.toInt() : rate}×',
                              style: TextStyle(
                                  fontSize: 12, color: Brand.text)),
                        ),
                      ),
                      SizedBox(width: 6),
                      _Ctrl(
                          icon: Icons.play_arrow_rounded,
                          onTap: () => player.play()),
                      SizedBox(width: 6),
                      _Ctrl(
                          icon: Icons.pause_rounded,
                          onTap: () => player.pause()),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ],
      );
}

class _Ctrl extends StatelessWidget {
  _Ctrl({required this.icon, required this.onTap, this.active = true});
  final IconData icon;
  final VoidCallback onTap;
  final bool active;

  @override
  Widget build(BuildContext context) => GestureDetector(
        onTap: onTap,
        child: Container(
          width: 38,
          height: 38,
          decoration: BoxDecoration(
            color: Brand.surfaceContainerHigh,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: Brand.line),
          ),
          child: Icon(icon, size: 20,
              color: active ? Brand.text : Brand.faint),
        ),
      );
}
