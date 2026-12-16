import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import '../core/network/api_client.dart';
import '../core/network/api_response.dart';
import '../core/platform/capabilities.dart';
import '../core/navigation/player_entry.dart';
import '../core/share/share_code.dart';
import '../shared/media_detail.dart';
import '../models/entities.dart';
import '../shared/player_controls.dart';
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

  @override
  State<PlayerPage> createState() => _PlayerPageState();
}

/// 解析结果：后端 v1.vod/parse 统一处理 direct / parse 两种模式，
/// 成功回 {code:200,url,ua,mode,msg}，失败回非 200 的业务码与可读 msg。
class _Resolved {
  _Resolved(this.url, this.ua, this.mode, this.msg, {this.progressSec = 0});
  final String url;
  final String ua;
  final String mode;
  final String msg;
  /// 后端起播响应里顺手带回的观看进度，省掉一次单独的进度请求。
  final int progressSec;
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
  bool _fullscreen = false;
  int _surfaceEpoch = 0;
  Duration _savedPosition = Duration.zero;
  bool _wasPlaying = false;
  bool _restored = false;
  Timer? _hideTimer;
  QixingApi? _progressApi;
  /// 线路 / 剧集列表本次会话只拉一次，分享、选集、下一集共用。
  List<PlayGroup>? _groupsCache;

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
    WidgetsBinding.instance.addObserver(this);
    _resetHideTimer();
    // 每 10 秒写一次真实播放位置（原来 30 秒且不带 position，
    // 后端只能拿累计秒数兜底，观看历史里就永远没有正确进度）。
    // 只在真的在播、且已有有效位置时才上报，避免抓包里那种
    // 「进页面连发两次 seconds=0 / position=0」的空请求。
    _viewTimer = Timer.periodic(const Duration(seconds: 10), (_) {
      if (!mounted) return;
      try {
        if (!_player.state.playing) return;
      } catch (_) {
        return;
      }
      _seconds += 10;
      _reportProgress();
    });
  }

  void _reportProgress() {
    final QixingApi? api = _progressApi;
    if (api == null || widget.vodId <= 0) return;
    int pos;
    try {
      if (!_player.state.playing) return;
      pos = _player.state.position.inSeconds;
    } catch (_) {
      return;
    }
    if (pos <= 0) return;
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

  /// 进度由 v1.vod/parse 的起播响应带回，不再单独发进度请求。
  Future<void> _restoreProgress(int sec) async {
    if (_restored) return;
    _restored = true;
    if (sec < 5 || sec > 6 * 3600) return;
    // 等首帧时长就绪再 seek，否则 open 还没完成会把跳转丢掉
    for (int i = 0; i < 12 && mounted; i++) {
      try {
        if (_player.state.duration > Duration.zero) break;
      } catch (_) {}
      await Future<void>.delayed(const Duration(milliseconds: 250));
    }
    if (mounted) _player.seek(Duration(seconds: sec));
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
    _restoreProgress(r.progressSec);
    final String ua = r.ua.isNotEmpty ? r.ua : widget.ua;
    // 解析到地址即加载起播，不等用户再点播放；UA 透传与版本兜底在 openVideo 里。
    // 起播后由 mpv 的大 demuxer cache 持续预读后面的切片。
    openVideo(_player, r.url, ua);
    // 弹幕只在这条地址真的解析成功后再拉，解析失败时不再白发一次请求。
    _loadDanmaku();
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
        progressSec: int.tryParse('${d['progress_sec'] ?? 0}') ?? 0,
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

  /// 详情区选了线路 / 剧集：就地换集重新解析起播；换片则重新进播放页。
  void _applyPick(MediaPick pick) {
    if (!mounted) return;
    if (pick.vodId != widget.vodId) {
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
  }

  void _reload() {
    setState(() {
      _future = _resolve().then((_Resolved r) {
        if (r.url.isNotEmpty) _open(r);
        return r;
      });
    });
  }

  /// 全屏：沿用原来详情页那套沉浸式横屏 + 顶部返回 / 底部完整控件。
  void _setFullscreen(bool value) {
    if (mounted) setState(() => _controlsVisible = true);
    _resetHideTimer();
    if (mounted) setState(() => _fullscreen = value);
    try {
      SystemChrome.setEnabledSystemUIMode(
          value ? SystemUiMode.immersiveSticky : SystemUiMode.edgeToEdge);
      SystemChrome.setPreferredOrientations(value
          ? <DeviceOrientation>[
              DeviceOrientation.landscapeLeft,
              DeviceOrientation.landscapeRight,
            ]
          : <DeviceOrientation>[DeviceOrientation.portraitUp]);
    } catch (_) {}
  }

  /// 线路 / 剧集列表：本次会话只请求一次 v1.vod/detail，
  /// 分享面板、播放源弹层、选集弹层、下一集共用同一份。
  Future<List<PlayGroup>> _ensureGroups() async {
    final List<PlayGroup>? cached = _groupsCache;
    if (cached != null) return cached;
    final QixingApi? api = context.read<AppState>().api;
    if (api == null || widget.vodId <= 0) return <PlayGroup>[];
    try {
      final ApiEnvelope env = await api.vodDetail(widget.vodId);
      final List<PlayGroup> g =
          PlayGroup.fromApi(asMap(env.payload)['vod_play_list']);
      _groupsCache = g;
      return g;
    } catch (_) {
      return <PlayGroup>[];
    }
  }

  void _applyGroupPick(List<PlayGroup> groups, int gi, int ei) {
    if (gi >= groups.length || ei >= groups[gi].episodes.length) return;
    final PlayGroup g = groups[gi];
    final PlayEpisode e = g.episodes[ei];
    _applyPick(MediaPick(
      vodId: widget.vodId,
      title: _title,
      sid: g.sid > 0 ? g.sid : gi + 1,
      nid: e.nid > 0 ? e.nid : ei + 1,
      sourceKey: g.sourceKey.isNotEmpty ? g.sourceKey : g.from,
      sourceName: g.label,
      epName: e.name,
      ua: g.ua,
    ));
  }

  /// 当前线路在列表里的下标。
  int _groupIndex(List<PlayGroup> groups) {
    for (int i = 0; i < groups.length; i++) {
      if (groups[i].sid == _sid) return i;
    }
    return 0;
  }

  /// 全屏底栏「播放源」：只列线路，点一条就地换线路（尽量留在同一集）。
  Future<void> _showSourceSheet() async {
    final List<PlayGroup> groups = await _ensureGroups();
    if (!mounted || groups.isEmpty) return;
    final int cur = _groupIndex(groups);
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: Brand.surface,
      builder: (BuildContext c) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text('播放源',
                  style: TextStyle(
                      fontSize: UiTokens.t16,
                      fontWeight: FontWeight.w600,
                      color: Brand.text)),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: <Widget>[
                  for (int i = 0; i < groups.length; i++)
                    ChoiceChip(
                      label: Text('${groups[i].label} · ${groups[i].episodes.length}集',
                          style: const TextStyle(fontSize: UiTokens.t12)),
                      selected: i == cur,
                      selectedColor: Brand.accent,
                      onSelected: (_) {
                        final int keep = _episodeIndex(groups[cur]);
                        final int ei = keep < groups[i].episodes.length
                            ? keep
                            : 0;
                        Navigator.of(c).pop();
                        if (i != cur) _applyGroupPick(groups, i, ei);
                      },
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  int _episodeIndex(PlayGroup g) {
    for (int j = 0; j < g.episodes.length; j++) {
      if (g.episodes[j].nid == _nid) return j;
    }
    return 0;
  }

  /// 全屏底栏「选集」：只列当前线路的剧集，点一集就地换集。
  Future<void> _showEpisodeSheet() async {
    final List<PlayGroup> groups = await _ensureGroups();
    if (!mounted || groups.isEmpty) return;
    final int gi = _groupIndex(groups);
    final PlayGroup g = groups[gi];
    final int ei = _episodeIndex(g);
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: Brand.surface,
      builder: (BuildContext c) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text('选集 · ${g.label}',
                  style: TextStyle(
                      fontSize: UiTokens.t16,
                      fontWeight: FontWeight.w600,
                      color: Brand.text)),
              const SizedBox(height: 12),
              SizedBox(
                height: 260,
                child: GridView.count(
                  crossAxisCount: 4,
                  childAspectRatio: 2.1,
                  mainAxisSpacing: 8,
                  crossAxisSpacing: 8,
                  children: <Widget>[
                    for (int k = 0; k < g.episodes.length; k++)
                      ChoiceChip(
                        label: Text(g.episodes[k].name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: UiTokens.t11)),
                        selected: k == ei,
                        selectedColor: Brand.accent,
                        onSelected: (_) {
                          Navigator.of(c).pop();
                          if (k != ei) _applyGroupPick(groups, gi, k);
                        },
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _nextEpisode() async {
    final List<PlayGroup> groups = await _ensureGroups();
    for (int i = 0; i < groups.length; i++) {
      if (groups[i].sid != _sid) continue;
      for (int j = 0; j < groups[i].episodes.length; j++) {
        if (groups[i].episodes[j].nid == _nid &&
            j + 1 < groups[i].episodes.length) {
          _applyGroupPick(groups, i, j + 1);
          return;
        }
      }
      return;
    }
  }

  void _setRate(double r) {
    try {
      _player.setRate(r);
      if (mounted) setState(() => _rate = r);
    } catch (_) {}
  }

  /// 分享面板：拉取详情拿到线路 / 剧集列表，面板里可任选线路与集数分享。
  Future<void> _openShare() async {
    // 详情区 / 选集弹层已经拉过这份数据，这里复用，不再重复请求 vod/detail。
    final List<PlayGroup> groups = await _ensureGroups();
    if (!mounted) return;
    final String pic = '';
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
    if (_fullscreen) {
      try {
        SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
        SystemChrome.setPreferredOrientations(
            <DeviceOrientation>[DeviceOrientation.portraitUp]);
      } catch (_) {}
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // 同一个 Scaffold 内切全屏：不把布局重建成另一个页面，播放器不重建。
    final Widget body = _fullscreen
        ? AmbientBackdrop(child: _hoverLayer(_playerSection()))
        : AmbientBackdrop(child: isWideDesktop(context)
            ? LayoutBuilder(
                builder: (BuildContext c, BoxConstraints cs) => Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    Expanded(child: _hoverLayer(_playerSection())),
                    Container(width: 1, color: Brand.line),
                    SizedBox(
                      // 桌面宽档：右侧详情区随窗口变宽，最大化时够切左右分栏；
                      // 缩窄时退回纵向，不重建播放器。
                      width: (cs.maxWidth * 0.4).clamp(420.0, 620.0),
                      child: _desktopSide(),
                    ),
                  ],
                ),
              )
            // 窄 / 中等：播放器在上，详情区常驻在下。
            : Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  AspectRatio(
                    aspectRatio: 16 / 9,
                    child: _hoverLayer(_playerSection()),
                  ),
                  Expanded(child: _detailArea()),
                ],
              ));

    return CallbackShortcuts(
      bindings: <ShortcutActivator, VoidCallback>{
        // 空格暂停 / 继续
        const SingleActivator(LogicalKeyboardKey.space): _togglePlay,
        // 左右方向键快进 / 后退 10 秒
        const SingleActivator(LogicalKeyboardKey.arrowLeft): () => _nudge(-10),
        const SingleActivator(LogicalKeyboardKey.arrowRight): () => _nudge(10),
        // 上下方向键音量
        const SingleActivator(LogicalKeyboardKey.arrowUp): () => _nudgeVolume(10),
        const SingleActivator(LogicalKeyboardKey.arrowDown): () => _nudgeVolume(-10),
        // F 全屏
        const SingleActivator(LogicalKeyboardKey.keyF): () =>
            _setFullscreen(!_fullscreen),
        // Esc：全屏先退出全屏，否则沿用现有返回逻辑
        const SingleActivator(LogicalKeyboardKey.escape): () {
          if (_fullscreen) {
            _setFullscreen(false);
          } else {
            try {
              GoRouter.of(context).pop();
            } catch (_) {}
          }
        },
      },
      child: Focus(
        autofocus: true,
        child: Scaffold(
          backgroundColor: Colors.black,
          appBar: _fullscreen
              ? null
              : BrandTopBar(
                  title: _title,
                  showBack: true,
                  actions: <Widget>[
                    // 分享：口令 / 海报 / 可选线路与剧集（安卓与 exe 都支持）
                    if (widget.vodId > 0)
                      BarIcon(icon: Icons.share_outlined, onTap: _openShare),
                  ],
                ),
          body: body,
        ),
      ),
    );
  }

  /// 桌面鼠标悬停即出控制条；安卓不套这套手势。
  Widget _hoverLayer(Widget child) => Capabilities.isDesktop
      ? MouseRegion(
          onHover: (_) {
            if (!_controlsVisible && mounted) {
              setState(() => _controlsVisible = true);
              _resetHideTimer();
            }
          },
          child: child,
        )
      : child;

  void _nudge(int seconds) {
    try {
      final Duration p = _player.state.position;
      _seekTo(p + Duration(seconds: seconds));
    } catch (_) {}
  }

  void _nudgeVolume(double delta) {
    try {
      final double v = (_player.state.volume + delta).clamp(0.0, 100.0);
      _player.setVolume(v);
    } catch (_) {}
  }

  /// 桌面右侧就是播放器下面的详情区（宽屏时改放右侧，内容不变）。
  Widget _desktopSide() => _detailArea();

  /// 详情区：影片信息 / 播放源 / 选集 / 猜你喜欢 / 评论，常驻在播放页里。
  Widget _detailArea() {
    final QixingApi? api = context.read<AppState>().api;
    if (api == null || widget.vodId <= 0) {
      return Center(
          child: Text('未连接服务器',
              style: TextStyle(fontSize: UiTokens.t12, color: Brand.sub)));
    }
    return MediaDetail(
      api: api,
      vodId: widget.vodId,
      origin: context.read<AppState>().origin,
      sid: _sid,
      nid: _nid,
      onPick: _applyPick,
      onOther: (VodItem v) {
        if (v.id <= 0 || v.id == widget.vodId) return;
        PlayerEntry.push(context, vodId: v.id, title: v.name);
      },
    );
  }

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
              fullscreen: _fullscreen,
              onFullscreen: () => _setFullscreen(true),
              onBack: () => _setFullscreen(false),
              onNext: _nextEpisode,
              onSources: _showSourceSheet,
              onEpisodes: _showEpisodeSheet,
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
          padding: EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Icon(Icons.error_outline_rounded,
                  size: 40, color: Brand.faint),
              SizedBox(height: 16),
              Text(message,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                      fontSize: UiTokens.t12, color: Brand.sub, height: 1.6)),
              SizedBox(height: 24),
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
    this.fullscreen = false,
    this.onFullscreen,
    this.onBack,
    this.onNext,
    this.onSources,
    this.onEpisodes,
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
  final bool fullscreen;
  final VoidCallback? onFullscreen;
  final VoidCallback? onBack;
  final VoidCallback? onNext;
  final VoidCallback? onSources;
  final VoidCallback? onEpisodes;

  /// 控件层盖在视频画面上（渐变底），不是画面下方一条不透明工具栏。
  /// Video 必须关掉 media_kit_video 的自带控件，否则点画面会弹出 SDK 默认那套。
  @override
  Widget build(BuildContext context) => Stack(
        fit: StackFit.expand,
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
                    controller: controller,
                    controls: (state) => const SizedBox.shrink()),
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
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Text(
                      danmaku[i].text,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: UiTokens.t12,
                        shadows: <Shadow>[Shadow(blurRadius: 4)],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          if (controlsVisible) ...<Widget>[
            if (fullscreen)
              FullControls(
                player: player,
                title: title,
                rate: rate,
                danmakuOn: danmakuOn,
                onBack: onBack ?? () {},
                onRate: onRate,
                onToggleDanmaku: onToggleDanmaku,
                onNext: onNext ?? () {},
                onSources: onSources ?? () {},
                onEpisodes: onEpisodes ?? () {},
              )
            else
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: InlineControls(
                  player: player,
                  onFullscreen: onFullscreen ?? () {},
                ),
              ),
          ],
        ],
      );
}
