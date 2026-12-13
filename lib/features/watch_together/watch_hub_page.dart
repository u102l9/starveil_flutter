import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import '../../core/config/app_prefs.dart';
import '../../core/platform/capabilities.dart';
import '../../core/config/play_source.dart';
import '../../core/network/api_paths.dart';
import '../../core/network/api_response.dart';
import '../../models/entities.dart';
import '../../shared/widgets.dart';
import '../../state/app_state.dart';
import '../../theme.dart';
import 'room_client.dart';
import '../../shared/ui/kit.dart';

/// 一起看入口：创建房间（搜索影片 → 选线路 / 集数）或输入房间码加入。
class WatchHubPage extends StatefulWidget {
  WatchHubPage({super.key});
  @override
  State<WatchHubPage> createState() => _WatchHubPageState();
}

class _WatchHubPageState extends State<WatchHubPage> {
  int _tab = 0;
  final TextEditingController _nameCtrl = TextEditingController(text: '我');
  final TextEditingController _searchCtrl = TextEditingController();
  final TextEditingController _codeCtrl = TextEditingController();
  List<VodItem> _results = <VodItem>[];
  VodItem? _picked;
  List<PlayGroup> _groups = <PlayGroup>[];
  int _gi = 0;
  int _ei = 0;
  bool _searching = false;
  bool _loadingDetail = false;
  bool _busy = false;
  bool _navigated = false;
  String? _error;
  String _pingResult = '';
  late final WatchSession _session = context.read<WatchSession>();

  @override
  void initState() {
    super.initState();
    _session.addListener(_onSession);
    _session.loadConfig(context.read<AppState>().api);
    // 退出房间页 / 重启后重新进「一起看」：把上次房间码填回输入框，
    // 不用手输也能回到房主关闭前的那个房间（消息与媒体都还在）。
    AppPrefs.roomIdentity().then((Map<String, String> ident) {
      final String last = (ident['code'] ?? '').trim().toUpperCase();
      if (last.isNotEmpty && mounted && _codeCtrl.text.trim().isEmpty) {
        _codeCtrl.text = last;
        setState(() {});
      }
    }).ignore();
  }

  @override
  void dispose() {
    _session.removeListener(_onSession);
    _nameCtrl.dispose();
    _searchCtrl.dispose();
    _codeCtrl.dispose();
    super.dispose();
  }

  void _onSession() {
    if (!mounted || _navigated || _busy) return;
    // 兜底：别处（例如播放页）创建了房间时也跳过去。
    // 日志14：notifyListeners 的同步回调里直接 context.push 可能在 build 阶段
    // 触发路由变更；挪到下一帧，且创建中的 _create/_join 自己处理，避免重复 push。
    if (_session.inRoom) {
      _navigated = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) context.push('/watch/room');
      });
    }
  }

  Future<void> _checkBackend() async {
    if (_api == null) return;
    setState(() => _pingResult = '检测中…');
    try {
      final env = await _api.watchPing();
      final Map<String, dynamic> d = env.payload is Map
          ? Map<String, dynamic>.from(env.payload as Map)
          : <String, dynamic>{};
      if (!mounted) return;
      setState(() => _pingResult = d['ok'] == true
          ? '后端已就绪（兼容房间可用）'
          : '后端返回异常，请重新覆盖 PHP 文件');
    } catch (e) {
      if (!mounted) return;
      setState(() => _pingResult =
          '后端未就绪：v1.watch/ping 不可用，请覆盖 WatchController.php / RoomStore.php');
    }
  }

  void _showFailure() {
    final String msg = _session.error.isEmpty ? '创建失败' : _session.error;
    final String detail = _session.diagnostic;
    showDialog<void>(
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

  dynamic get _api => context.read<AppState>().api;

  Future<void> _search() async {
    final String q = _searchCtrl.text.trim();
    if (q.isEmpty || _api == null) return;
    setState(() {
      _searching = true;
      _error = null;
    });
    try {
      final ApiEnvelope env = await _api.call(ApiPaths.vodList,
          query: <String, dynamic>{'wd': q, 'page': 1, 'limit': 12});
      if (mounted) {
        setState(() {
          _results = VodItem.parseList(env.payload);
          _picked = null;
          _groups = <PlayGroup>[];
        });
      }
    } catch (e) {
      if (mounted) setState(() => _error = friendlyError(e));
    }
    if (mounted) setState(() => _searching = false);
  }

  Future<void> _pick(VodItem v) async {
    if (_api == null || v.id <= 0) return;
    setState(() {
      _loadingDetail = true;
      _picked = v;
      _groups = <PlayGroup>[];
      _gi = 0;
      _ei = 0;
    });
    try {
      final ApiEnvelope env = await _api.vodDetail(v.id);
      final Map<String, dynamic> m = asMap(env.payload);
      List<PlayGroup> g = PlayGroup.fromApi(m['vod_play_list']);
      if (g.isEmpty) g = PlayGroup.parse(v.playFrom, v.playUrl);
      final AppState state = context.read<AppState>();
      g = g.map((PlayGroup e) {
        final String key = e.sourceKey.isNotEmpty ? e.sourceKey : e.from;
        final PlaySource cfg = state.sourceOf(key);
        return PlayGroup(e.from, e.episodes,
            sid: e.sid,
            sourceKey: key,
            displayName: e.displayName.trim().isNotEmpty
                ? e.displayName
                : cfg.label,
            mode: e.mode == 'parse' ? 'parse' : cfg.mode,
            ua: e.ua.isNotEmpty ? e.ua : cfg.ua,
            parseApi: e.parseApi.isNotEmpty ? e.parseApi : cfg.parseApi);
      }).toList();
      if (mounted) setState(() => _groups = g);
    } catch (e) {
      if (mounted) setState(() => _error = friendlyError(e));
    }
    if (mounted) setState(() => _loadingDetail = false);
  }

  Map<String, dynamic> _mediaInfo() {
    final VodItem? v = _picked;
    if (v == null || _groups.isEmpty || _groups[_gi].episodes.isEmpty) {
      return <String, dynamic>{};
    }
    final PlayGroup g = _groups[_gi];
    final PlayEpisode e = g.episodes[_ei];
    return <String, dynamic>{
      'vod_id': v.id,
      'vod_name': v.name,
      'vod_pic': v.pic,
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
  }

  Future<void> _create() async {
    final Map<String, dynamic> media = _mediaInfo();
    if (media.isEmpty) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('请先选好影片、线路和集数')));
      return;
    }
    setState(() => _busy = true);
    final String name = _nameCtrl.text.trim().isEmpty
        ? '房主'
        : _nameCtrl.text.trim();
    final bool ok = await _session.createRoom(
        mediaInfo: media, api: _api, name: name);
    if (!mounted) return;
    setState(() => _busy = false);
    if (ok && _session.inRoom) {
      if (!_navigated) {
        _navigated = true;
        if (mounted) context.push('/watch/room');
      }
    } else {
      _showFailure();
    }
  }

  Future<void> _join() async {
    final String code = _codeCtrl.text.trim().toUpperCase();
    if (code.length != 6) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('请输入 6 位房间码')));
      return;
    }
    setState(() => _busy = true);
    final String name = _nameCtrl.text.trim().isEmpty
        ? '观众'
        : _nameCtrl.text.trim();
    final bool ok = await _session.joinRoom(code, api: _api, name: name);
    if (!mounted) return;
    setState(() => _busy = false);
    if (ok && _session.inRoom) {
      if (!_navigated) {
        _navigated = true;
        if (mounted) context.push('/watch/room');
      }
    } else {
      _showFailure();
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: BrandTopBar(
          title: '一起看',
          showBack: true,
          actions: <Widget>[
            if (Capabilities.isAndroid)
              BarIcon(
                  icon: Icons.qr_code_scanner_rounded,
                  onTap: () => context.push('/scan')),
          ],
        ),
        body: AmbientBackdrop(child: ListView(
          padding: const EdgeInsets.only(bottom: 30),
          children: <Widget>[
            _intro(),
            _tabSwitch(),
            if (_tab == 0) ..._createBody() else ..._joinBody(),
          ],
        )),
      );

  Widget _intro() => Container(
        margin: const EdgeInsets.fromLTRB(16, 16, 16, 0),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
            color: Brand.surfaceContainerLow,
            borderRadius: BorderRadius.circular(UiTokens.rMd),
            border: Border.all(color: Brand.line)),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text('和好友同步看同一集',
                style: TextStyle(fontSize: 14, color: Brand.text)),
            const SizedBox(height: 7),
            Text('房主选片与线路，最多 5 人同房间；播放进度由房间锚点自动对齐。'
                '房主关闭房间后，房间里的所有数据立即清除，不做任何留存。',
                style: TextStyle(
                    fontSize: 12, color: Brand.sub, height: 1.6)),
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text('房间支持文字交流与播放进度同步，最多 5 人同时在线。',
                  style: TextStyle(fontSize: 11, color: Brand.sub)),
            ),
            const SizedBox(height: 10),
            GestureDetector(
              onTap: _checkBackend,
              child: Row(children: <Widget>[
                Icon(Icons.network_check_rounded,
                    size: 15, color: Brand.accent),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    _pingResult.isEmpty
                        ? '点这里检测后端是否已部署一起看接口'
                        : _pingResult,
                    style: TextStyle(fontSize: 11.5, color: Brand.sub),
                  ),
                ),
              ]),
            ),
          ],
        ),
      );

  Widget _tabSwitch() => Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 4),
        child: Row(children: <Widget>[
          _tabBtn('创建房间', 0),
          const SizedBox(width: 8),
          _tabBtn('加入房间', 1),
        ]),
      );

  Widget _tabBtn(String label, int i) => Expanded(
        child: GestureDetector(
          onTap: () => setState(() => _tab = i),
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 11),
            alignment: Alignment.center,
            decoration: BoxDecoration(
                color: _tab == i ? Brand.accentSoft : Brand.surface,
                borderRadius: BorderRadius.circular(9),
                border: Border.all(
                    color: _tab == i ? Brand.accent : Brand.line)),
            child: Text(label,
                style: TextStyle(
                    fontSize: 13,
                    color: _tab == i ? Brand.accent : Brand.sub)),
          ),
        ),
      );

  List<Widget> _createBody() => <Widget>[
        _field('你的昵称', _nameCtrl, '房主'),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
          child: Row(children: <Widget>[
            Expanded(
              child: TextField(
                controller: _searchCtrl,
                textInputAction: TextInputAction.search,
                onSubmitted: (_) => _search(),
                decoration: const InputDecoration(
                    hintText: '搜索要看的影片', isDense: true),
              ),
            ),
            const SizedBox(width: 8),
            GestureDetector(
              onTap: _searching ? null : _search,
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                decoration: BoxDecoration(
                    color: Brand.accent,
                    borderRadius: BorderRadius.circular(9)),
                child: Text(_searching ? '搜索中' : '搜索',
                    style: TextStyle(fontSize: 12.5, color: Brand.onAccent)),
              ),
            ),
          ]),
        ),
        if (_error != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
            child: Text(_error!,
                style: TextStyle(fontSize: 12, color: Brand.danger)),
          ),
        if (_results.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
            child: Column(
              children: <Widget>[
                for (final VodItem v in _results)
                  GestureDetector(
                    onTap: () => _pick(v),
                    child: Container(
                      margin: const EdgeInsets.only(bottom: 7),
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                          color: _picked?.id == v.id
                              ? Brand.accentSoft
                              : Brand.surface,
                          borderRadius: BorderRadius.circular(9),
                          border: Border.all(
                              color: _picked?.id == v.id
                                  ? Brand.accent
                                  : Brand.line)),
                      child: Row(children: <Widget>[
                        SizedBox(
                            width: 34,
                            height: 48,
                            child: PosterImage(
                                url: resolveImage(
                                    v.pic, context.read<AppState>().origin),
                                radius: 5)),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(v.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                  fontSize: 13, color: Brand.text)),
                        ),
                      ]),
                    ),
                  ),
              ],
            ),
          ),
        if (_loadingDetail)
          const Padding(
            padding: EdgeInsets.all(20),
            child: Center(
                child: CircularProgressIndicator(strokeWidth: 2)),
          ),
        if (_groups.isNotEmpty) ..._selectors(),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 18, 16, 0),
          child: GoldButton(
              label: _busy ? '正在创建…' : '创建房间并生成邀请码',
              icon: Icons.group_add_rounded,
              onTap: _busy ? null : _create),
        ),
      ];

  List<Widget> _selectors() => <Widget>[
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 0),
          child: Text('播放线路',
              style: TextStyle(fontSize: 12.5, color: Brand.sub)),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
          child: DropdownButton<int>(
            value: _gi,
            isExpanded: true,
            items: <DropdownMenuItem<int>>[
              for (var i = 0; i < _groups.length; i++)
                DropdownMenuItem<int>(
                    value: i,
                    child: Text('${_groups[i].label} · ${_groups[i].episodes.length} 集',
                        style: TextStyle(fontSize: 13, color: Brand.text))),
            ],
            onChanged: (int? v) => setState(() {
              _gi = v ?? 0;
              _ei = 0;
            }),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          child: Text('集数', style: TextStyle(fontSize: 12.5, color: Brand.sub)),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
          child: DropdownButton<int>(
            value: _ei,
            isExpanded: true,
            items: <DropdownMenuItem<int>>[
              for (var i = 0; i < _groups[_gi].episodes.length; i++)
                DropdownMenuItem<int>(
                    value: i,
                    child: Text(_groups[_gi].episodes[i].name,
                        style: TextStyle(fontSize: 13, color: Brand.text))),
            ],
            onChanged: (int? v) => setState(() => _ei = v ?? 0),
          ),
        ),
      ];

  List<Widget> _joinBody() => <Widget>[
        _field('你的昵称', _nameCtrl, '观众'),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
          child: TextField(
            controller: _codeCtrl,
            maxLength: 6,
            textCapitalization: TextCapitalization.characters,
            style: TextStyle(
                fontSize: 22, letterSpacing: 6, color: Brand.text),
            textAlign: TextAlign.center,
            decoration: const InputDecoration(
                hintText: '输入 6 位邀请码', counterText: '', isDense: true),
          ),
        ),
        const SizedBox(height: 14),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: GoldButton(
              label: _busy ? '正在加入…' : '加入房间',
              icon: Icons.login_rounded,
              onTap: _busy ? null : _join),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 0),
          child: Text('加入后会自动同步房间正在播放的影片、线路和集数。',
              style: TextStyle(fontSize: 11.5, color: Brand.faint)),
        ),
      ];

  Widget _field(String label, TextEditingController c, String hint) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(label, style: TextStyle(fontSize: 12.5, color: Brand.sub)),
              const SizedBox(height: 6),
              TextField(
                controller: c,
                maxLength: 20,
                decoration: InputDecoration(
                    hintText: hint, counterText: '', isDense: true),
              ),
            ]),
      );
}
