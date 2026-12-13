import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:provider/provider.dart';
import '../core/config/play_source.dart';
import '../core/network/api_client.dart';
import '../core/network/api_response.dart';
import '../core/platform/capabilities.dart';
import '../models/entities.dart';
import '../shared/player_seek_gesture.dart';
import '../core/share/share_code.dart';
import '../shared/share_sheet.dart';
import '../shared/video_preload.dart';
import '../shared/responsive.dart';
import '../shared/video_loading.dart';
import '../shared/widgets.dart';
import '../state/app_state.dart';
import 'watch_together/room_client.dart';
import '../theme.dart';
import '../shared/ui/kit.dart';

/// 影片页 = 播放器 + 详情/评论两个标签页。
///
/// 参考真实影视 App 的播放页：顶部内嵌播放器，下面「详情 / 评论」独立标签，
/// 播放源与选集都是横向可滑动、可展开的卡片，底部是常用操作条。
/// 全屏时换成完整控制条（比例 / 快进 / 弹幕 / 倍速 / 线路 / 选集），
/// 画面支持左右滑动快进/后退（三处播放器共用 PlayerSeekGesture）。
class DetailPage extends StatelessWidget {
  DetailPage({super.key, required this.id});
  final int id;

  @override
  Widget build(BuildContext context) {
    final AppState state = context.read<AppState>();
    final api = state.api;
    return Scaffold(
      backgroundColor: Brand.bg,
      body: AmbientBackdrop(child: api == null
          ? ApiErrorView('未连接服务器')
          : AsyncList<ApiEnvelope>(
              loader: () => api.vodDetail(id),
              builder: (BuildContext c, ApiEnvelope env) => _MovieBody(
                env: env,
                origin: state.origin,
                vodId: id,
              ),
            )),
    );
  }
}

class _MovieBody extends StatefulWidget {
  _MovieBody({required this.env, required this.origin, required this.vodId});
  final ApiEnvelope env;
  final String origin;
  final int vodId;

  @override
  State<_MovieBody> createState() => _MovieBodyState();
}

class _MovieBodyState extends State<_MovieBody>
    with WidgetsBindingObserver {
  // 加大 mpv demuxer cache：播放时持续预读 HLS 后面的切片
  late final Player _player = Player(configuration: videoPlayerConfiguration);
  late final VideoController _controller = VideoController(_player);
  final TextEditingController _commentInput = TextEditingController();
  Timer? _viewTimer;
  int _seconds = 0;

  late final Map<String, dynamic> _m;
  late final VodItem _vod;
  late final List<PlayGroup> _groups;

  int _gi = 0;
  int _ei = 0;
  int _tab = 0;
  bool _fullscreen = false;
  bool _loading = true;
  /// 控件显隐：点画面切换，双击播放/暂停，静止 4 秒自动收起。
  bool _controlsVisible = true;
  Timer? _hideTimer;
  /// 切后台再回来时强制重建 Video surface（media_kit 在 Android 后台会
  /// 释放纹理，不重建就是全黑），Player 实例保持不变所以不会从头播。
  int _surfaceEpoch = 0;
  Duration _savedPosition = Duration.zero;
  bool _wasPlaying = false;
  bool _restoredProgress = false;
  /// dispose / 切后台时还要上报最后一次进度，先缓存 API，别在 dispose
  /// 里再回头查 widget tree（此时 context 已经不稳定）。
  QixingApi? _progressApi;
  bool _expandedSources = false;
  bool _expandedEpisodes = false;
  bool _danmakuOn = true;
  bool _wideFit = false;
  WatchSession? _watch;
  Timer? _syncTimer;
  bool _syncRateActive = false;
  bool _draggingSeek = false;
  double _rate = 1.0;
  String _error = '';
  String _playUrl = '';
  /// 播放当前集时后台预解析好的下一集地址：nid -> url（只缓存数据，不缓存视频文件）。
  final Map<int, String> _nextUrls = <int, String>{};
  List<DanmakuItem> _danmaku = <DanmakuItem>[];
  List<VodItem> _guess = <VodItem>[];
  List<Map<String, dynamic>> _comments = <Map<String, dynamic>>[];

  @override
  void initState() {
    super.initState();
    _progressApi = context.read<AppState>().api;
    _m = asMap(widget.env.payload);
    _vod = VodItem.fromJson(_m);
    List<PlayGroup> groups = PlayGroup.fromApi(_m['vod_play_list']);
    if (groups.isEmpty) groups = PlayGroup.parse(_vod.playFrom, _vod.playUrl);
    _groups = _enrichSources(groups, context.read<AppState>());
    _watch = context.read<WatchSession>();
    _watch?.addListener(_onWatchChanged);
    _startWatchSync();
    // 从一起看房间进播放页：直接跳到房间约定的线路 / 集数
    int startGi = 0;
    int startEi = 0;
    final WatchSession? ws = _watch;
    if (ws != null && ws.inRoom) {
      final int roomVod = ws.media['vod_id'] is int
          ? ws.media['vod_id'] as int
          : int.tryParse('${ws.media['vod_id'] ?? 0}') ?? 0;
      if (roomVod == widget.vodId) {
        startGi = ws.media['gi'] is int
            ? ws.media['gi'] as int
            : int.tryParse('${ws.media['gi'] ?? 0}') ?? 0;
        startEi = ws.media['ei'] is int
            ? ws.media['ei'] as int
            : int.tryParse('${ws.media['ei'] ?? 0}') ?? 0;
      }
    }
    if (startGi < 0 || startGi >= _groups.length) startGi = 0;
    if (_groups.isNotEmpty && startGi < _groups.length) {
      if (startEi < 0 || startEi >= _groups[startGi].episodes.length) {
        startEi = 0;
      }
    }
    _openEpisode(startGi, startEi, restore: true);
    _loadGuess();
    _loadComments();
    _loadFavStatus();
    WidgetsBinding.instance.addObserver(this);
    _resetHideTimer();
    // 观看进度：10 秒一次，且开播 3 秒就先写一次——原来 30 秒才首次
    // 上报，短看一眼退出时观看历史里永远没有进度。
    _viewTimer = Timer.periodic(const Duration(seconds: 10), (_) {
      if (!mounted) return;
      _seconds += 10;
      _reportProgress();
    });
    Timer(const Duration(seconds: 3), () {
      if (mounted) _reportProgress();
    });
  }

  /// 立即把当前播放位置写进观看历史（切集 / 切后台 / 退出时都会调）。
  void _reportProgress() {
    final QixingApi? api = _progressApi;
    if (api == null || widget.vodId <= 0) return;
    int pos;
    try {
      pos = _player.state.position.inSeconds;
    } catch (_) {
      return;
    }
    if (pos < 0) pos = 0;
    api.viewSeconds(<String, dynamic>{
      'vod_id': widget.vodId,
      'sid': _sid,
      'nid': _nid,
      'seconds': _seconds,
      // position 是影片内真实播放位置；seconds 只用于积分，两者不能混。
      'position': pos,
    }).ignore();
  }

  /// 开播后读一次上次进度并跳回去（"继续观看"）。房间里以锚点为准，不抢。
  Future<void> _restoreProgress() async {
    if (_restoredProgress || _watch?.inRoom == true) return;
    _restoredProgress = true;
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
      // 只在同一集、且进度有意义时跳；太靠前（<5s）或接近片尾就不打扰。
      if (sec < 5 || sec > 6 * 3600 || !mounted) return;
      for (int i = 0; i < 12 && mounted; i++) {
        try {
          if (_player.state.duration > Duration.zero) break;
        } catch (_) {}
        await Future<void>.delayed(const Duration(milliseconds: 250));
      }
      if (mounted) _player.seek(Duration(seconds: sec));
    } catch (_) {}
  }

  // ---- 一起看：房主可锁定「成员修改观看进度」 ----------------------------
  /// 不在房间里、或房主开放了进度权限、或自己就是房主 → 可以 seek / 暂停。
  bool get _canSeek {
    final WatchSession? ws = _watch;
    return ws == null || !ws.inRoom || ws.canSeekProgress;
  }

  int _lastLockTip = 0;

  void _lockTip() {
    if (!mounted) return;
    final int now = DateTime.now().millisecondsSinceEpoch;
    if (now - _lastLockTip < 1500) return;
    _lastLockTip = now;
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(const SnackBar(
      content: Text('房主已锁定观看进度，仅房主可调整'),
      duration: Duration(milliseconds: 1200),
    ));
  }

  // ---- 控件显隐 ----------------------------------------------------------
  void _resetHideTimer() {
    _hideTimer?.cancel();
    _hideTimer = Timer(const Duration(seconds: 4), () {
      if (mounted && _controlsVisible) {
        setState(() => _controlsVisible = false);
      }
    });
  }

  void _showControls() {
    _hideTimer?.cancel();
    if (!_controlsVisible && mounted) {
      setState(() => _controlsVisible = true);
    }
    _resetHideTimer();
  }

  void _toggleControls() {
    if (_controlsVisible) {
      _hideTimer?.cancel();
      if (mounted) setState(() => _controlsVisible = false);
    } else {
      _showControls();
    }
  }

  /// 双击画面 = 播放 / 暂停；同时提交房间锚点并顺手把控件亮出来。
  /// 房主锁定进度后，普通成员在房间里不能改变播放状态。
  void _togglePlay() {
    if (!_canSeek) {
      _lockTip();
      _showControls();
      return;
    }
    bool next;
    try {
      next = !_player.state.playing;
      if (next) {
        _player.play();
      } else {
        _player.pause();
      }
    } catch (_) {
      return;
    }
    _submitWatchAnchor(playing: next);
    _showControls();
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
    // 回前台：重建 Video widget 让纹理重新 attach，再 seek 回离开时的位置。
    // Player 不重建，所以音轨/缓冲都还在，不会从头开始播。
    setState(() => _surfaceEpoch++);
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      await Future<void>.delayed(const Duration(milliseconds: 320));
      if (!mounted) return;
      try {
        if (_savedPosition > Duration.zero) {
          _player.seek(_savedPosition);
        }
        if (_wasPlaying) _player.play();
      } catch (_) {}
      _showControls();
    });
  }

  int get _sid {
    if (_groups.isEmpty) return 1;
    final int s = _groups[_gi].sid;
    return s > 0 ? s : _gi + 1;
  }

  int get _nid {
    if (_groups.isEmpty || _groups[_gi].episodes.isEmpty) return 1;
    final int n = _groups[_gi].episodes[_ei].nid;
    return n > 0 ? n : _ei + 1;
  }

  String _s(dynamic v) => v == null ? '' : v.toString().trim();

  String _classOf() {
    final String c = _s(_m['vod_class']);
    return c.isNotEmpty ? c : _vod.typeName;
  }

  String get _title {
    final String ep = _groups.isEmpty || _groups[_gi].episodes.isEmpty
        ? ''
        : _groups[_gi].episodes[_ei].name;
    return '${_vod.name} ${ep}'.trim();
  }

  Future<void> _openEpisode(int gi, int ei, {bool restore = false}) async {
    // 换集前先把上一集的真实位置写进观看历史，别把进度记到新集上
    if (_playUrl.isNotEmpty) _reportProgress();
    if (_groups.isEmpty || _groups[gi].episodes.isEmpty) {
      if (mounted) setState(() {
        _loading = false;
        _error = '这部片子还没有上架播放地址';
      });
      return;
    }
    _gi = gi;
    _ei = ei;
    if (mounted) setState(() {
      _loading = true;
      _error = '';
    });
    final g = _groups[gi];
    final e = g.episodes[ei];
    final int sid = g.sid > 0 ? g.sid : gi + 1;
    final int nid = e.nid > 0 ? e.nid : ei + 1;
    // 后台已经预解析好的下一集地址：直接用它起播，省掉一次解析往返。
    String url = _nextUrls[nid] ?? '';
    String ua = g.ua;
    final api = context.read<AppState>().api;
    if (url.isEmpty && api != null && widget.vodId > 0) {
      try {
        final env = await api.parsePlay(
          vodId: widget.vodId,
          sid: sid,
          nid: nid,
          source: g.sourceKey.isNotEmpty ? g.sourceKey : g.from,
          mode: g.mode,
        );
        final Map<String, dynamic> d = asMap(env.payload);
        url = (d['url'] ?? '').toString().trim();
        final String u = (d['ua'] ?? '').toString();
        if (u.isNotEmpty) ua = u;
      } on ApiException catch (err) {
        _error = err.message.isEmpty ? '暂时无法播放这一集' : _neutral(err.message);
      } catch (_) {
        // 老站点没有该接口：继续走下面的回退
      }
    }
    if (url.isEmpty && api != null && widget.vodId > 0) {
      try {
        final env = await api.playUrl(widget.vodId, sid, nid);
        url = (asMap(env.payload)['url'] ?? '').toString().trim();
      } catch (_) {}
    }
    if (url.isEmpty) url = e.url.trim();
    _playUrl = url;
    if (url.isEmpty) {
      if (mounted) setState(() {
        _loading = false;
        _error = _error.isEmpty ? '暂时无法播放这一集' : _error;
      });
      return;
    }
    _openMedia(url, ua);
    // 当前集起播后，后台把后面一集的地址预解析好，切集时零等待。
    _preloadNextEpisode(gi, ei);
    _loadDanmaku();
    _showControls();
    if (restore) _restoreProgress();
    if (mounted) setState(() {
      _loading = false;
      _error = '';
    });
    // 在房间里换集：只有房主广播新媒体并提交新锚点；
    // 观众（包括刚进房间的人）只请求同步，绝不把房间进度重置成 0。
    final WatchSession? ws = _watch;
    if (ws != null && ws.inRoom && ws.isOwner) {
      ws.setMedia(<String, dynamic>{
        'vod_id': widget.vodId,
        'vod_name': _vod.name,
        'vod_pic': _vod.pic,
        'source_key': g.sourceKey.isNotEmpty ? g.sourceKey : g.from,
        'source_name': g.label,
        'sid': g.sid > 0 ? g.sid : gi + 1,
        'nid': e.nid > 0 ? e.nid : ei + 1,
        'ep_name': e.name,
        'gi': gi,
        'ei': ei,
        'mode': g.mode,
        'ua': g.ua,
        'parse_api': g.parseApi,
        'url': e.url,
      });
      _submitWatchAnchor(playing: false, t: 0);
    } else if (ws != null && ws.inRoom) {
      ws.requestSync();
    }
  }

  /// 分享面板：口令 / 海报 / 可选线路与剧集 / 直达详情页或播放页。
  void _openShare() async {
    // Windows exe 端只保留「复制片名」；分享面板 / 海报 / 二维码仅安卓。
    if (!Capabilities.isAndroid) {
      await Clipboard.setData(ClipboardData(text: _vod.name));
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('片名已复制')));
      }
      return;
    }
    if (_groups.isEmpty) return;
    final PlayGroup g = _groups[_gi.clamp(0, _groups.length - 1)];
    final int ei = _ei.clamp(0, g.episodes.length - 1);
    final PlayEpisode e = g.episodes.isEmpty
        ? PlayEpisode('', '')
        : g.episodes[ei];
    showShareSheet(
      context,
      target: ShareTarget(
        type: ShareTarget.detail,
        vodId: widget.vodId,
        sid: _sid,
        nid: _nid,
        gi: _gi,
        ei: _ei,
        sourceKey: g.sourceKey.isNotEmpty ? g.sourceKey : g.from,
        sourceName: g.label,
        epName: e.name,
        name: _vod.name,
        pic: _vod.pic,
      ),
      groups: _groups,
      gi: _gi,
      ei: _ei,
      subtitle: _classOf(),
    );
  }

  /// 错误文案不暴露播放方式，只说结果。
  String _neutral(String msg) {
    if (msg.contains('没有返回') || msg.contains('解析')) {
      return '暂时无法获取播放地址';
    }
    return msg;
  }

  Future<void> _openMedia(String url, String ua) async {
    // 拿到地址即加载起播，不等用户再点播放；UA 透传与版本兜底在 openVideo 里。
    await openVideo(_player, url, ua);
    try {
      await _player.setRate(_rate);
    } catch (_) {}
  }

  /// 播放时预解析下一集的地址（只解析不播放，不改变当前播放状态）。
  void _preloadNextEpisode(int gi, int ei) {
    final QixingApi? api = context.read<AppState>().api;
    if (api == null || widget.vodId <= 0) return;
    final PlayGroup g = _groups[gi];
    if (ei + 1 >= g.episodes.length) return;
    final PlayEpisode next = g.episodes[ei + 1];
    final int sid = g.sid > 0 ? g.sid : gi + 1;
    final int nid = next.nid > 0 ? next.nid : ei + 2;
    if (_nextUrls.containsKey(nid)) return;
    resolveNextEpisodeUrl(
      api,
      vodId: widget.vodId,
      sid: sid,
      nextNid: nid,
      sourceKey: g.sourceKey.isNotEmpty ? g.sourceKey : g.from,
      mode: g.mode,
    ).then((String u) {
      if (mounted && u.isNotEmpty) _nextUrls[nid] = u;
    });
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

  Future<void> _loadGuess() async {
    final api = context.read<AppState>().api;
    if (api == null) return;
    try {
      final env = await api.guess();
      final List<VodItem> list = VodItem.parseList(env.payload);
      if (mounted) setState(() => _guess = list.take(12).toList());
    } catch (_) {}
  }

  Future<void> _loadComments() async {
    final api = context.read<AppState>().api;
    if (api == null) return;
    try {
      final env = await api.comment(<String, dynamic>{
        'vod_id': widget.vodId,
        'page': 1,
        'limit': 30,
      });
      if (mounted) setState(() => _comments = asMapList(env.payload));
    } catch (_) {}
  }

  Future<void> _sendComment() async {
    final String text = _commentInput.text.trim();
    if (text.isEmpty) return;
    final AppState state = context.read<AppState>();
    if (state.user == null) {
      if (mounted) context.push('/login');
      return;
    }
    try {
      await state.api!.postComment(<String, dynamic>{
        'vod_id': widget.vodId,
        'content': text,
      });
      _commentInput.clear();
      await _loadComments();
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('评论已发布')));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(friendlyError(e))));
      }
    }
  }

  void _setFullscreen(bool value) {
    _showControls();
    setState(() => _fullscreen = value);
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

  void _onWatchChanged() {
    if (mounted) setState(() {});
  }

  void _startWatchSync() {
    _syncTimer?.cancel();
    _syncTimer = Timer.periodic(
        const Duration(milliseconds: 500), (_) => _applyWatchSync());
  }

  /// 房间锚点同步：按公式本地插值，分级微调 / seek，缓冲与拖动时本地过滤。
  void _applyWatchSync() {
    final WatchSession? ws = _watch;
    if (ws == null || !ws.inRoom || _loading || _error.isNotEmpty) return;
    if (_draggingSeek || _player.state.buffering) return;
    final WatchAnchor? a = ws.anchor;
    if (a == null) return;
    final double expected = ws.expectedMediaTime();
    final double actual = _player.state.position.inMilliseconds / 1000.0;
    final double diff = expected - actual;
    if (diff.abs() < 0.3) {
      if (_syncRateActive) {
        _player.setRate(_rate);
        _syncRateActive = false;
      }
    } else if (diff.abs() <= 1.5) {
      // 小偏差：临时调倍速追上，不做硬 seek（观感更顺）
      _syncRateActive = true;
      _player.setRate(diff > 0 ? 1.08 : 0.92);
    } else {
      // 大偏差：一次 seek 对齐
      final int ms = (expected * 1000).clamp(0, 2147483000).toInt();
      _player.seek(Duration(milliseconds: ms));
      if (_syncRateActive) {
        _player.setRate(_rate);
        _syncRateActive = false;
      }
    }
    if (a.playing != _player.state.playing) {
      if (a.playing) {
        _player.play();
      } else {
        _player.pause();
      }
    }
  }

  /// 播放 / 暂停 / seek / 切集统一提交锚点；拖动中不提交，松手才发。
  void _submitWatchAnchor({bool? playing, double? t}) {
    final WatchSession? ws = _watch;
    if (ws == null || !ws.inRoom) return;
    final double cur = t ?? _player.state.position.inMilliseconds / 1000.0;
    ws.submitAnchor(
        playing: playing ?? _player.state.playing, t: cur);
  }

  /// 左右滑动松手：只 seek 一次，同时同步房间锚点与观看进度。
  /// 拖动过程由 PlayerSeekGesture 本地预览，不逐帧提交。
  /// 房主锁定进度时普通成员直接被拦（含 90 秒快进 / 片头片尾）。
  void _seekTo(Duration target) {
    if (!_canSeek) {
      _lockTip();
      return;
    }
    try {
      _player.seek(target);
    } catch (_) {}
    _submitWatchAnchor(t: target.inMilliseconds / 1000.0);
    _reportProgress();
  }

  Future<void> _createWatchRoom() async {
    final WatchSession ws = context.read<WatchSession>();
    if (ws.inRoom) {
      if (mounted) context.push('/watch/room');
      return;
    }
    if (_groups.isEmpty || _groups[_gi].episodes.isEmpty) {
      _tip('当前影片暂无播放源');
      return;
    }
    final PlayGroup g = _groups[_gi];
    final PlayEpisode e = g.episodes[_ei];
    final Map<String, dynamic> media = <String, dynamic>{
      'vod_id': widget.vodId,
      'vod_name': _vod.name,
      'vod_pic': _vod.pic,
      'source_key': g.sourceKey.isNotEmpty ? g.sourceKey : g.from,
      'source_name': g.label,
      'sid': g.sid > 0 ? g.sid : _gi + 1,
      'nid': e.nid > 0 ? e.nid : _ei + 1,
      'ep_name': e.name,
      'gi': _gi,
      'ei': _ei,
      'mode': g.mode,
      'ua': g.ua,
      'parse_api': g.parseApi,
      'url': e.url,
    };
    // 之前靠 listener 猜结果：连不上时既不跳页也不报错 =「点了没反应」。
    // 现在直接拿返回值，成功进房间、失败把诊断弹出来。
    final bool ok = await ws.createRoom(
        mediaInfo: media, api: context.read<AppState>().api, name: '房主');
    if (!mounted) return;
    if (ok && ws.inRoom) {
      // 房间页自己接管播放并同步锚点；详情播放器彻底停掉再进房间，
      // 避免两个 mpv 实例同时解码/占音频焦点（日志14 播放页入口闪退的诱因之一）。
      try {
        _player.pause();
        final dynamic p = _player;
        p.stop();
      } catch (_) {}
      await context.push('/watch/room');
      return;
    }
    final String msg = ws.error.isEmpty ? '创建失败' : ws.error;
    final String detail = ws.diagnostic;
    await showDialog<void>(
      context: context,
      builder: (BuildContext c) => AlertDialog(
        backgroundColor: Brand.surface,
        shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(UiTokens.rMd)),
        title: Text('一起看连接失败',
            style: TextStyle(fontSize: UiTokens.t15, color: Brand.text)),
        content: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Text(msg,
                  style: TextStyle(fontSize: 13.5, color: Brand.text)),
              if (detail.isNotEmpty) ...<Widget>[
                const SizedBox(height: 12),
                Text(detail,
                    style: TextStyle(
                        fontSize: 11.5, color: Brand.sub, height: 1.6)),
              ],
            ],
          ),
        ),
        actions: <Widget>[
          TextButton(
              onPressed: () => Navigator.of(c).pop(),
              child: Text('知道了',
                  style: TextStyle(color: Brand.accent))),
        ],
      ),
    );
  }

  @override
  void dispose() {
    _reportProgress();
    _viewTimer?.cancel();
    _hideTimer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    _syncTimer?.cancel();
    _watch?.removeListener(_onWatchChanged);
    _commentInput.dispose();
    _player.dispose();
    try {
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
      SystemChrome.setPreferredOrientations(
          <DeviceOrientation>[DeviceOrientation.portraitUp]);
    } catch (_) {}
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    context.watch<WatchSession>();
    if (_fullscreen) return _fullScreen();
    return Scaffold(
      backgroundColor: Brand.bg,
      body: AmbientBackdrop(child: SafeArea(
        child: isWideDesktop(context) ? _desktopBody() : _mobileBody(),
      )),
    );
  }

  /// 手机 / 窄窗口：顶部播放器 + 详情/评论 + 底部操作条（原结构）。
  Widget _mobileBody() => Column(
        children: <Widget>[
          _topBar(),
          AspectRatio(
            aspectRatio: _wideFit ? 1.4 : 16 / 9,
            child: _playerArea(),
          ),
          _tabs(),
          Expanded(
            child: IndexedStack(
              index: _tab,
              children: <Widget>[_detailTab(), _commentTab()],
            ),
          ),
          _bottomActions(),
        ],
      );

  /// 桌面宽屏：**左上播放器，右侧影片信息 / 播放源 / 选集 / 猜你喜欢**。
  ///
  /// 原来整页 Column 里塞 AspectRatio(16/9)：窗口一宽，播放器高度就超过
  /// 可用高度，下面的详情/评论全被挤没、视频本身也被裁掉一截。
  /// 这里改成左右 Row，左侧播放器用 Expanded + Center + AspectRatio
  /// 按可用高度自适应缩放，右侧独立滚动。
  Widget _desktopBody() => LayoutBuilder(
        builder: (BuildContext c, BoxConstraints cs) {
          final double leftW = desktopLeftWidth(cs.maxWidth);
          return Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              SizedBox(
                width: leftW,
                child: Column(
                  children: <Widget>[
                    _topBar(),
                    Expanded(
                      child: Container(
                        color: Colors.black,
                        alignment: Alignment.center,
                        child: AspectRatio(
                          aspectRatio: _wideFit ? 1.4 : 16 / 9,
                          child: _playerArea(),
                        ),
                      ),
                    ),
                    _bottomActions(),
                  ],
                ),
              ),
              const Hairline(vertical: true),
              Expanded(
                child: DecoratedBox(
                  decoration: BoxDecoration(color: c.qx.tintStrong),
                  child: Column(
                    children: <Widget>[
                      _tabs(),
                      Expanded(
                        child: IndexedStack(
                          index: _tab,
                          children: <Widget>[_detailTab(), _commentTab()],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          );
        },
      );

  Widget _topBar() => SizedBox(
        height: 48,
        child: Row(
          children: <Widget>[
            GestureDetector(
              onTap: () => Navigator.of(context).maybePop(),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14),
                child: Icon(Icons.arrow_back_ios_new_rounded,
                    size: 19, color: Brand.text),
              ),
            ),
            Expanded(
              child: Text(_title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 14, color: Brand.text)),
            ),
            if (_watch?.inRoom == true)
              GestureDetector(
                onTap: () => context.push('/watch/room'),
                child: Container(
                  margin: const EdgeInsets.only(right: 6),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                  decoration: BoxDecoration(
                      color: Brand.accentSoft,
                      borderRadius: BorderRadius.circular(UiTokens.rMd),
                      border: Border.all(color: Brand.accent)),
                  child: Text('一起看 ${_watch!.code} · ${_watch!.members.length}',
                      style: TextStyle(
                          fontSize: 10.5, color: Brand.accent)),
                ),
              ),
          ],
        ),
      );

  Widget _playerArea() => Container(
        color: Colors.black,
        child: Stack(
          fit: StackFit.expand,
          children: <Widget>[
            // 单击显/隐控件、双击播放/暂停、左右滑动快进/后退；
            // 控件层盖在手势层之上，所以进度条、全屏按钮、错误重试都照常可点。
            Positioned.fill(
              child: PlayerSeekGesture(
                player: _player,
                onTap: _toggleControls,
                onDoubleTap: _togglePlay,
                onSeek: _seekTo,
                onDragStart: () => _draggingSeek = true,
                onDragEnd: () => _draggingSeek = false,
                child: VideoLoadWatcher(
                  player: _player,
                  poster: _vod.pic,
                  origin: context.read<AppState>().origin,
                  resolving: _loading,
                  enabled: _error.isEmpty,
                  compact: true,
                  onRetry: () => _openEpisode(_gi, _ei),
                  onSwitchSource: () {
                    setState(() => _expandedSources = true);
                  },
                  child: Video(
                      key: ValueKey<int>(_surfaceEpoch),
                      controller: _controller,
                      controls: (state) => const SizedBox.shrink()),
                ),
              ),
            ),
            if (_error.isNotEmpty)
              Center(
                child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      Text(_error,
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                              fontSize: 12.5, color: Colors.white70)),
                      const SizedBox(height: 12),
                      GestureDetector(
                        onTap: () => _openEpisode(_gi, _ei),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 16, vertical: 9),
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
              )
            else if (!_loading) ...<Widget>[
              if (_danmaku.isNotEmpty && _danmakuOn)
                Positioned(
                  top: 12,
                  left: 14,
                  right: 14,
                  height: 76,
                  child: IgnorePointer(
                    child: ListView.builder(
                      itemCount: _danmaku.length.clamp(0, 6),
                      itemBuilder: (_, int i) => Padding(
                        padding: const EdgeInsets.symmetric(vertical: 2),
                        child: Text(_danmaku[i].text,
                            maxLines: 1,
                            style: const TextStyle(
                                color: Colors.white,
                                fontSize: 12,
                                shadows: <Shadow>[
                                  Shadow(blurRadius: 4)
                                ])),
                      ),
                    ),
                  ),
                ),
              if (_controlsVisible)
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  child: _InlineControls(
                    player: _player,
                    onFullscreen: () => _setFullscreen(true),
                    onToggle: (bool next) =>
                        _submitWatchAnchor(playing: next),
                    onSeek: (double t) => _submitWatchAnchor(t: t),
                    onDragging: (bool v) => _draggingSeek = v,
                    canSeek: _canSeek,
                    onLocked: _lockTip,
                  ),
                ),
            ],
          ],
        ),
      );

  Widget _tabs() => Container(
        height: 46,
        decoration: BoxDecoration(
            border: Border(bottom: BorderSide(color: Brand.line))),
        child: Row(
          children: <Widget>[
            _TabCell('详情', 0),
            _TabCell('评论', 1),
            const Spacer(),
          ],
        ),
      );

  Widget _TabCell(String label, int index) => GestureDetector(
        onTap: () => setState(() => _tab = index),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 22),
          alignment: Alignment.center,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Text(label,
                  style: TextStyle(
                      fontSize: UiTokens.t15,
                      color: _tab == index ? Brand.accent : Brand.sub)),
              const SizedBox(height: 5),
              AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                width: _tab == index ? 18 : 0,
                height: 3,
                decoration: BoxDecoration(
                    color: Brand.accent,
                    borderRadius: BorderRadius.circular(2)),
              ),
            ],
          ),
        ),
      );

  Widget _detailTab() => ListView(
        padding: const EdgeInsets.only(bottom: 16),
        children: <Widget>[
          _infoCard(),
          if (_groups.isNotEmpty) ...<Widget>[
            _sectionTitle('播放源', onExpand: () => setState(
                () => _expandedSources = !_expandedSources),
                expanded: _expandedSources),
            _sourceList(),
            _sectionTitle('选集', onExpand: () => setState(
                () => _expandedEpisodes = !_expandedEpisodes),
                expanded: _expandedEpisodes),
            _episodeList(),
          ] else
            Padding(
              padding: const EdgeInsets.all(24),
              child: EmptyState(
                  title: '暂无播放源', subtitle: '这部片子还没有上架播放地址'),
            ),
          if (_guess.isNotEmpty) ...<Widget>[
            _sectionTitle('猜你喜欢'),
            PosterRail(
              items: _guess,
              origin: widget.origin,
              height: 218,
              onTap: (VodItem v) {
                if (v.id > 0) context.push('/detail/${v.id}');
              },
            ),
          ],
        ],
      );

  Widget _infoCard() => Container(
        margin: const EdgeInsets.fromLTRB(14, 14, 14, 4),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: Brand.surfaceContainerLow,
          borderRadius: BorderRadius.circular(UiTokens.rMd),
          border: Border.all(color: Brand.line),
        ),
        child: Row(
          children: <Widget>[
            SizedBox(
              width: 58,
              height: 78,
              child: PosterImage(
                  url: resolveImage(_vod.pic, widget.origin), radius: 8),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(_vod.name.isEmpty ? '未命名影片' : _vod.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: UiTokens.t15, color: Brand.text)),
                  const SizedBox(height: 7),
                  Text(
                    <String>[
                      _classOf(),
                      _vod.area,
                      _s(_m['vod_lang']),
                      _vod.year,
                      _vod.remarks,
                    ].where((String e) => e.isNotEmpty).join(' / '),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 11.5, color: Brand.sub),
                  ),
                ],
              ),
            ),
            GestureDetector(
              onTap: () => _showIntro(),
              child: Row(children: <Widget>[
                Text('简介', style: TextStyle(fontSize: 12, color: Brand.sub)),
                Icon(Icons.chevron_right_rounded,
                    size: 16, color: Brand.faint),
              ]),
            ),
          ],
        ),
      );

  void _showIntro() {
    final String intro = (_m['vod_content'] ?? _m['vod_blurb'] ?? _vod.content)
        .toString()
        .trim();
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Brand.surface,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(14))),
      builder: (BuildContext c) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(_vod.name,
                  style: TextStyle(fontSize: UiTokens.t15, color: Brand.text)),
              const SizedBox(height: 14),
              Text(intro.isEmpty ? '暂无剧情简介' : intro,
                  style: TextStyle(
                      fontSize: 13, color: Brand.sub, height: 1.75)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _sectionTitle(String title,
          {VoidCallback? onExpand, bool expanded = false}) =>
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 18, 16, 10),
        child: Row(
          children: <Widget>[
            Container(
              width: 3,
              height: 15,
              decoration: BoxDecoration(
                  color: Brand.accent,
                  borderRadius: BorderRadius.circular(2)),
            ),
            const SizedBox(width: 8),
            Text(title,
                style: TextStyle(fontSize: UiTokens.t15, color: Brand.text)),
            const Spacer(),
            if (onExpand != null)
              GestureDetector(
                onTap: onExpand,
                child: Row(children: <Widget>[
                  Text(expanded ? '收起' : '展开',
                      style: TextStyle(fontSize: 12, color: Brand.sub)),
                  Icon(expanded
                      ? Icons.keyboard_arrow_up_rounded
                      : Icons.chevron_right_rounded,
                      size: 16, color: Brand.faint),
                ]),
              ),
          ],
        ),
      );

  Widget _sourceList() {
    final List<Widget> cards = <Widget>[
      for (var i = 0; i < _groups.length; i++)
        _SourceCard(
          label: _groups[i].label,
          count: _groups[i].episodes.length,
          selected: i == _gi,
          onTap: () => _openEpisode(i, 0),
        ),
    ];
    if (_expandedSources) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14),
        child: Wrap(spacing: 9, runSpacing: 9, children: cards),
      );
    }
    return SizedBox(
      height: 52,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 14),
        itemCount: cards.length,
        separatorBuilder: (_, __) => const SizedBox(width: 9),
        itemBuilder: (_, int i) => cards[i],
      ),
    );
  }

  Widget _episodeList() {
    final List<PlayEpisode> eps = _groups.isEmpty
        ? <PlayEpisode>[]
        : _groups[_gi].episodes;
    final List<Widget> cards = <Widget>[
      for (var i = 0; i < eps.length; i++)
        _EpisodeCard(
          label: eps[i].name,
          selected: i == _ei,
          onTap: () => _openEpisode(_gi, i),
        ),
    ];
    if (_expandedEpisodes) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14),
        child: Wrap(spacing: 9, runSpacing: 9, children: cards),
      );
    }
    return SizedBox(
      height: 56,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 14),
        itemCount: cards.length,
        separatorBuilder: (_, __) => const SizedBox(width: 9),
        itemBuilder: (_, int i) => cards[i],
      ),
    );
  }

  Widget _commentTab() => Column(
        children: <Widget>[
          Expanded(
            child: _comments.isEmpty
                ? Center(
                    child: Text('还没有评论，来说两句',
                        style: TextStyle(fontSize: 12.5, color: Brand.faint)))
                : ListView.separated(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                    itemCount: _comments.length,
                    separatorBuilder: (_, __) => Divider(color: Brand.line),
                    itemBuilder: (_, int i) {
                      final Map<String, dynamic> r = _comments[i];
                      final String name =
                          (r['user_nick_name'] ?? r['comment_name'] ?? '用户')
                              .toString();
                      return Padding(
                        padding: const EdgeInsets.symmetric(vertical: 10),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            CircleAvatar(
                              radius: 16,
                              backgroundColor: Brand.surfaceHigh,
                              child: Text(
                                  name.isEmpty ? '用' : name.substring(0, 1),
                                  style: TextStyle(
                                      fontSize: 12, color: Brand.sub)),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: <Widget>[
                                  Text(name,
                                      style: TextStyle(
                                          fontSize: 12, color: Brand.sub)),
                                  const SizedBox(height: 5),
                                  Text((r['content'] ?? '').toString(),
                                      style: TextStyle(
                                          fontSize: 13,
                                          color: Brand.text,
                                          height: 1.6)),
                                ],
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
          ),
          Container(
            padding: const EdgeInsets.fromLTRB(14, 8, 14, 12),
            decoration: BoxDecoration(
                border: Border(top: BorderSide(color: Brand.line))),
            child: Row(
              children: <Widget>[
                Expanded(
                  child: TextField(
                    controller: _commentInput,
                    maxLength: 200,
                    decoration: const InputDecoration(
                      hintText: '说点什么…',
                      counterText: '',
                      isDense: true,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                GestureDetector(
                  onTap: _sendComment,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 16, vertical: 11),
                    decoration: BoxDecoration(
                        color: Brand.accent,
                        borderRadius: BorderRadius.circular(8)),
                    child: Text('发送',
                        style: TextStyle(
                            fontSize: 12.5, color: Brand.onAccent)),
                  ),
                ),
              ],
            ),
          ),
        ],
      );

  Widget _bottomActions() {
    final bool faved = context.watch<AppState>().isFav(widget.vodId);
    return Container(
        height: 58,
        decoration: BoxDecoration(
            color: Brand.surfaceContainerLow,
            border: Border(top: BorderSide(color: Brand.line))),
        child: Row(
          children: <Widget>[
            _Action(
              faved ? Icons.favorite_rounded : Icons.favorite_border_rounded,
              faved ? '已收藏' : '收藏',
              () => _toggleFav(faved),
              active: faved,
            ),
            _Action(Icons.share_outlined, '分享', () => _openShare()),
            _Action(Icons.group_outlined, '一起看', _createWatchRoom),
            _Action(
                Icons.alarm_outlined,
                '催更',
                () => context.push('/urge', extra: <String, dynamic>{
                      'vodId': widget.vodId,
                      'vodName': _vod.name,
                    })),
            _Action(Icons.chat_bubble_outline_rounded, '反馈',
                () => context.push('/feedback')),
          ],
        ),
      );
  }

  void _tip(String text) => ScaffoldMessenger.of(context)
      .showSnackBar(SnackBar(content: Text(text)));

  /// 进详情页就问一次后端「这部是否已收藏」，写进全局集合。
  /// 集合是共享的：在收藏列表里删掉，返回这里按钮立刻变回「收藏」。
  Future<void> _loadFavStatus() async {
    final AppState state = context.read<AppState>();
    final api = state.api;
    if (api == null || !state.isLoggedIn) return;
    try {
      final ApiEnvelope env = await api.favCheck(widget.vodId);
      final Map<String, dynamic> d = asMap(env.payload);
      final dynamic v = d['is_fav'];
      final bool faved = v == true || v == 1 || v == '1';
      state.setFav(widget.vodId, faved);
    } catch (_) {
      // 老后端没这个接口：不误判成已收藏，按钮仍可点
    }
  }

  /// 收藏 / 取消收藏。乐观更新，失败回滚。
  Future<void> _toggleFav(bool current) async {
    final AppState state = context.read<AppState>();
    if (!state.isLoggedIn) {
      if (mounted) context.push('/login');
      return;
    }
    final api = state.api;
    if (api == null) return;
    final bool next = !current;
    state.setFav(widget.vodId, next);
    try {
      if (next) {
        await api.addUlog(<String, dynamic>{
          'vod_id': widget.vodId,
          'type': 2,
        });
      } else {
        await api.delUlog(<String, dynamic>{
          'ids': '${widget.vodId}',
        });
      }
      if (mounted) _tip(next ? '已收藏' : '已取消收藏');
    } catch (e) {
      state.setFav(widget.vodId, current);
      if (mounted) _tip('操作失败，请重试');
    }
  }

  Widget _Action(IconData icon, String label, VoidCallback onTap,
          {bool active = false}) =>
      Expanded(
        child: GestureDetector(
          onTap: onTap,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: <Widget>[
              Icon(icon, size: 19, color: active ? Brand.accent : Brand.sub),
              const SizedBox(height: 3),
              Text(label,
                  style: TextStyle(
                      fontSize: 10.5,
                      color: active ? Brand.accent : Brand.faint)),
            ],
          ),
        ),
      );

  /// 全屏：同一 Player，换一套完整控制条。
  Widget _fullScreen() => Scaffold(
        backgroundColor: Colors.black,
        body: AmbientBackdrop(child: Stack(
          fit: StackFit.expand,
          children: <Widget>[
            Positioned.fill(
              child: PlayerSeekGesture(
                player: _player,
                onTap: _toggleControls,
                onDoubleTap: _togglePlay,
                onSeek: _seekTo,
                onDragStart: () => _draggingSeek = true,
                onDragEnd: () => _draggingSeek = false,
                child: VideoLoadWatcher(
                  player: _player,
                  poster: _vod.pic,
                  origin: context.read<AppState>().origin,
                  onRetry: () => _openEpisode(_gi, _ei),
                  child: Video(
                      key: ValueKey<int>(_surfaceEpoch),
                      controller: _controller,
                      controls: (state) => const SizedBox.shrink()),
                ),
              ),
            ),
            if (_danmaku.isNotEmpty && _danmakuOn)
              Positioned(
                top: 70,
                left: 30,
                right: 30,
                height: 110,
                child: IgnorePointer(
                  child: ListView.builder(
                    itemCount: _danmaku.length.clamp(0, 8),
                    itemBuilder: (_, int i) => Padding(
                      padding: const EdgeInsets.symmetric(vertical: 3),
                      child: Text(_danmaku[i].text,
                          maxLines: 1,
                          style: const TextStyle(
                              color: Colors.white,
                              fontSize: 14,
                              shadows: <Shadow>[Shadow(blurRadius: 5)])),
                    ),
                  ),
                ),
              ),
            if (_controlsVisible) ...<Widget>[
              Positioned(
                left: 0,
                right: 0,
                top: 0,
                child: _FullTop(
                  title: _title,
                  wide: _wideFit,
                  onBack: () => _setFullscreen(false),
                  onFit: () => setState(() => _wideFit = !_wideFit),
                  onForward90: () =>
                      _seekTo(_player.state.position + const Duration(seconds: 90)),
                ),
              ),
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: _FullBottom(
                player: _player,
                rate: _rate,
                danmakuOn: _danmakuOn,
                onRate: (double r) {
                  _player.setRate(r);
                  setState(() => _rate = r);
                },
                onToggleDanmaku: () =>
                    setState(() => _danmakuOn = !_danmakuOn),
                onNext: () {
                  if (_groups.isNotEmpty &&
                      _ei + 1 < _groups[_gi].episodes.length) {
                    _openEpisode(_gi, _ei + 1);
                  }
                },
                onSources: _openSourceSheet,
                onEpisodes: _openEpisodeSheet,
                onSkipHead: () => _seekTo(const Duration(seconds: 90)),
                onSkipTail: () {
                  final Duration d = _player.state.duration;
                  if (d.inSeconds > 100) {
                    _seekTo(d - const Duration(seconds: 90));
                  }
                },
                  onToggle: (bool next) => _submitWatchAnchor(playing: next),
                  onSeek: (double t) => _submitWatchAnchor(t: t),
                  onDragging: (bool v) => _draggingSeek = v,
                  canSeek: _canSeek,
                  onLocked: _lockTip,
                ),
              ),
            ],
          ],
        )),
      );

  void _openSourceSheet() {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Brand.surface,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(14))),
      builder: (BuildContext c) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text('播放源',
                  style: TextStyle(fontSize: UiTokens.t15, color: Brand.text)),
              const SizedBox(height: 14),
              Wrap(
                spacing: 9,
                runSpacing: 9,
                children: <Widget>[
                  for (var i = 0; i < _groups.length; i++)
                    _SourceCard(
                      label: _groups[i].label,
                      count: _groups[i].episodes.length,
                      selected: i == _gi,
                      onTap: () {
                        Navigator.of(c).pop();
                        _openEpisode(i, 0);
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

  void _openEpisodeSheet() {
    final List<PlayEpisode> eps = _groups.isEmpty
        ? <PlayEpisode>[]
        : _groups[_gi].episodes;
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Brand.surface,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(14))),
      builder: (BuildContext c) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text('选集',
                  style: TextStyle(fontSize: UiTokens.t15, color: Brand.text)),
              const SizedBox(height: 14),
              Flexible(
                child: SingleChildScrollView(
                  child: Wrap(
                    spacing: 9,
                    runSpacing: 9,
                    children: <Widget>[
                      for (var i = 0; i < eps.length; i++)
                        _EpisodeCard(
                          label: eps[i].name,
                          selected: i == _ei,
                          onTap: () {
                            Navigator.of(c).pop();
                            _openEpisode(_gi, i);
                          },
                        ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 播放器内嵌时底部精简控制条。
class _InlineControls extends StatelessWidget {
  _InlineControls({
    required this.player,
    required this.onFullscreen,
    this.onToggle,
    this.onSeek,
    this.onDragging,
    this.canSeek = true,
    this.onLocked,
  });
  final Player player;
  final VoidCallback onFullscreen;
  final void Function(bool)? onToggle;
  final void Function(double)? onSeek;
  final ValueChanged<bool>? onDragging;
  final bool canSeek;
  final VoidCallback? onLocked;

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
                onTap: () {
                  if (!canSeek) {
                    if (onLocked != null) onLocked!();
                    return;
                  }
                  final bool next = !(s.data == true);
                  if (next) {
                    player.play();
                  } else {
                    player.pause();
                  }
                  if (onToggle != null) onToggle!(next);
                },
                child: Icon(
                    s.data == true
                        ? Icons.pause_rounded
                        : Icons.play_arrow_rounded,
                    size: 24,
                    color: canSeek ? Colors.white : Colors.white38),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: _SeekRow(
                player: player,
                compact: true,
                onSeek: onSeek,
                onDragging: onDragging,
                enabled: canSeek,
              ),
            ),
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

/// 进度条：position / duration 两条流各自订阅，拖动时先本地暂存。
class _SeekRow extends StatefulWidget {
  _SeekRow({
    required this.player,
    this.compact = false,
    this.onSeek,
    this.onDragging,
    this.enabled = true,
  });
  final Player player;
  final bool compact;
  final void Function(double)? onSeek;
  final ValueChanged<bool>? onDragging;
  /// 房主锁定进度时置 false：Slider 直接禁用，拖动不会触发 seek。
  final bool enabled;

  @override
  State<_SeekRow> createState() => _SeekRowState();
}

class _SeekRowState extends State<_SeekRow> {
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
                    Expanded(
                      child: SliderTheme(
                        data: SliderTheme.of(context).copyWith(
                          trackHeight: 2,
                          thumbShape: const RoundSliderThumbShape(
                              enabledThumbRadius: 6),
                          overlayShape: SliderComponentShape.noOverlay,
                        ),
                        child: Slider(
                          value: value,
                          max: max > 0 ? max : 1.0,
                          activeColor: Colors.white,
                          inactiveColor: Colors.white38,
                          onChanged: widget.enabled
                              ? (double v) {
                                  setState(() => _dragging = v);
                                  if (widget.onDragging != null) {
                                    widget.onDragging!(true);
                                  }
                                }
                              : null,
                          onChangeEnd: widget.enabled
                              ? (double v) {
                                  _dragging = null;
                                  if (widget.onDragging != null) {
                                    widget.onDragging!(false);
                                  }
                                  widget.player
                                      .seek(Duration(milliseconds: v.toInt()));
                                  if (widget.onSeek != null) {
                                    widget.onSeek!(v / 1000.0);
                                  }
                                }
                              : null,
                        ),
                      ),
                    ),
                    Text(_fmt(dur),
                        style: const TextStyle(
                            fontSize: 11, color: Colors.white70)),
                  ],
                );
              }
              return Column(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  SliderTheme(
                    data: SliderTheme.of(context).copyWith(
                      trackHeight: 2.5,
                      thumbShape: const RoundSliderThumbShape(
                          enabledThumbRadius: 7),
                      overlayShape: SliderComponentShape.noOverlay,
                    ),
                    child: Slider(
                      value: value,
                      max: max > 0 ? max : 1.0,
                      activeColor: Colors.white,
                      inactiveColor: Colors.white38,
                      onChanged: widget.enabled
                          ? (double v) {
                              setState(() => _dragging = v);
                              if (widget.onDragging != null) {
                                widget.onDragging!(true);
                              }
                            }
                          : null,
                      onChangeEnd: widget.enabled
                          ? (double v) {
                              _dragging = null;
                              if (widget.onDragging != null) {
                                widget.onDragging!(false);
                              }
                              widget.player
                                  .seek(Duration(milliseconds: v.toInt()));
                              if (widget.onSeek != null) {
                                widget.onSeek!(v / 1000.0);
                              }
                            }
                          : null,
                    ),
                  ),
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
}

/// 全屏顶部：返回 / 标题 / 画面比例 / 快进 90 秒。
/// 投屏、电量、系统时间都是装饰或死链，已移除。
class _FullTop extends StatelessWidget {
  _FullTop({
    required this.title,
    required this.wide,
    required this.onBack,
    required this.onFit,
    required this.onForward90,
  });
  final String title;
  final bool wide;
  final VoidCallback onBack;
  final VoidCallback onFit;
  final VoidCallback onForward90;

  @override
  Widget build(BuildContext context) => Container(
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
              _TopBtn(label: wide ? '适应' : '1:1', onTap: onFit),
              _TopBtn(label: '90', onTap: onForward90),
            ],
          ),
        ),
      );
}

class _TopBtn extends StatelessWidget {
  _TopBtn({required this.label, required this.onTap});
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => GestureDetector(
        onTap: onTap,
        child: Container(
          margin: const EdgeInsets.symmetric(horizontal: 5),
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
          decoration: BoxDecoration(
            color: Colors.white12,
            borderRadius: BorderRadius.circular(6),
          ),
          child: Text(label,
              style: const TextStyle(fontSize: 11.5, color: Colors.white)),
        ),
      );
}

/// 全屏底部：进度 + 播放/下一集 + 弹幕开关 + 片头片尾 / 倍速 / 播放源 / 选集。
/// 「发弹幕」占位框和重复的弹幕图标已移除（点了没有任何反应）。
class _FullBottom extends StatelessWidget {
  _FullBottom({
    required this.player,
    required this.rate,
    required this.danmakuOn,
    required this.onRate,
    required this.onToggleDanmaku,
    required this.onNext,
    required this.onSources,
    required this.onEpisodes,
    required this.onSkipHead,
    required this.onSkipTail,
    this.onToggle,
    this.onSeek,
    this.onDragging,
    this.canSeek = true,
    this.onLocked,
  });
  final Player player;
  final double rate;
  final bool danmakuOn;
  final void Function(double) onRate;
  final VoidCallback onToggleDanmaku;
  final VoidCallback onNext;
  final VoidCallback onSources;
  final VoidCallback onEpisodes;
  final VoidCallback onSkipHead;
  final VoidCallback onSkipTail;
  final void Function(bool)? onToggle;
  final void Function(double)? onSeek;
  final ValueChanged<bool>? onDragging;
  final bool canSeek;
  final VoidCallback? onLocked;

  @override
  Widget build(BuildContext context) => Container(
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
              _SeekRow(
                player: player,
                onSeek: onSeek,
                onDragging: onDragging,
                enabled: canSeek,
              ),
              const SizedBox(height: 4),
              Row(
                children: <Widget>[
                  StreamBuilder<bool>(
                    stream: player.stream.playing,
                    initialData: player.state.playing,
                    builder: (BuildContext c, AsyncSnapshot<bool> s) =>
                        GestureDetector(
                      onTap: () {
                        if (!canSeek) {
                          if (onLocked != null) onLocked!();
                          return;
                        }
                        final bool next = !(s.data == true);
                        if (next) {
                          player.play();
                        } else {
                          player.pause();
                        }
                        if (onToggle != null) onToggle!(next);
                      },
                      child: Icon(
                          s.data == true
                              ? Icons.pause_rounded
                              : Icons.play_arrow_rounded,
                          size: 28,
                          color: canSeek ? Colors.white : Colors.white38),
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
                  _TextBtn('片头/片尾', () => _pickSkip(context)),
                  _TextBtn('倍速', () => _pickRate(context)),
                  _TextBtn('播放源', onSources),
                  _TextBtn('选集', onEpisodes),
                  if (!canSeek)
                    const Padding(
                      padding: EdgeInsets.only(left: 6),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          Icon(Icons.lock_outline_rounded,
                              size: 13, color: Colors.white54),
                          SizedBox(width: 3),
                          Text('进度锁定',
                              style: TextStyle(
                                  fontSize: 10.5, color: Colors.white54)),
                        ],
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
      );

  void _pickSkip(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Brand.surface,
      builder: (BuildContext c) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            ListTile(
              title: Text('跳过片头（前进 90 秒）',
                  style: TextStyle(color: Brand.text)),
              onTap: () {
                Navigator.of(c).pop();
                onSkipHead();
              },
            ),
            ListTile(
              title: Text('跳到片尾（结束前 90 秒）',
                  style: TextStyle(color: Brand.text)),
              onTap: () {
                Navigator.of(c).pop();
                onSkipTail();
              },
            ),
          ],
        ),
      ),
    );
  }

  void _pickRate(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Brand.surface,
      builder: (BuildContext c) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            for (final double r in <double>[0.75, 1.0, 1.25, 1.5, 2.0])
              ListTile(
                title: Text('$r×',
                    style: TextStyle(
                        color: r == rate ? Brand.accent : Brand.text)),
                onTap: () {
                  onRate(r);
                  Navigator.of(c).pop();
                },
              ),
          ],
        ),
      ),
    );
  }
}

class _TextBtn extends StatelessWidget {
  _TextBtn(this.label, this.onTap);
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => GestureDetector(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6),
          child: Text(label,
              style: const TextStyle(fontSize: 12, color: Colors.white)),
        ),
      );
}

class _SourceCard extends StatelessWidget {
  _SourceCard({
    required this.label,
    required this.count,
    required this.selected,
    required this.onTap,
  });
  final String label;
  final int count;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => GestureDetector(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 12),
          decoration: BoxDecoration(
            color: selected ? Brand.accentSoft : Brand.surface,
            borderRadius: BorderRadius.circular(9),
            border: Border.all(
                color: selected ? Brand.accent : Brand.line),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Text(label,
                  style: TextStyle(
                      fontSize: 12.5,
                      color: selected ? Brand.accent : Brand.text)),
              const SizedBox(width: 7),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                decoration: BoxDecoration(
                    color: Brand.surfaceContainerHigh,
                    borderRadius: BorderRadius.circular(4)),
                child: Text('$count',
                    style: TextStyle(fontSize: 10, color: Brand.faint)),
              ),
            ],
          ),
        ),
      );
}

class _EpisodeCard extends StatelessWidget {
  _EpisodeCard({
    required this.label,
    required this.selected,
    required this.onTap,
  });
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => GestureDetector(
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minWidth: 74),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: selected ? Brand.accentSoft : Brand.surface,
            borderRadius: BorderRadius.circular(9),
            border: Border.all(
                color: selected ? Brand.accent : Brand.line),
          ),
          child: Text(label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                  fontSize: 12.5,
                  color: selected ? Brand.accent : Brand.text)),
        ),
      );
}

/// 线路中文名 / UA / 模式都来自后端配置；前端只按配置自动起播，不展示模式。
List<PlayGroup> _enrichSources(List<PlayGroup> groups, AppState state) {
  if (groups.isEmpty) return groups;
  return groups.map((PlayGroup g) {
    final String key = g.sourceKey.isNotEmpty ? g.sourceKey : g.from;
    final PlaySource cfg = state.sourceOf(key);
    return PlayGroup(
      g.from,
      g.episodes,
      sid: g.sid,
      sourceKey: key,
      displayName: g.displayName.trim().isNotEmpty ? g.displayName : cfg.label,
      mode: g.mode == 'parse' ? 'parse' : cfg.mode,
      ua: g.ua.isNotEmpty ? g.ua : cfg.ua,
      parseApi: g.parseApi.isNotEmpty ? g.parseApi : cfg.parseApi,
    );
  }).toList();
}
