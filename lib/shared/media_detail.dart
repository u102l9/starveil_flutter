import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import '../core/config/play_source.dart';
import '../core/network/api_client.dart';
import '../core/cache/page_cache.dart';
import '../core/network/api_response.dart';
import '../models/entities.dart';
import '../state/app_state.dart';
import '../theme.dart';
import 'widgets.dart';
import 'ui/adaptive.dart';
import 'ui/kit.dart';

/// 播放页里选中的影片 / 线路 / 剧集。
class MediaPick {
  MediaPick({
    required this.vodId,
    required this.title,
    required this.sid,
    required this.nid,
    this.sourceKey = '',
    this.sourceName = '',
    this.epName = '',
    this.ua = '',
    this.pic = '',
  });
  final int vodId;
  final String title;
  final int sid;
  final int nid;
  final String sourceKey;
  final String sourceName;
  final String epName;
  final String ua;
  final String pic;
}

/// 播放器下面的详情区（常驻，不是弹窗）：
/// 影片信息卡 / 播放源 / 选集 / 猜你喜欢 / 评论两个标签。
///
/// 独立详情页已移除，这块内容整体收进播放页，窄屏在播放器下方、
/// 宽屏在播放器右侧。点线路或剧集只回调给播放页换集，这里不持有播放器。
class MediaDetail extends StatefulWidget {
  const MediaDetail({
    super.key,
    required this.api,
    required this.vodId,
    required this.origin,
    required this.sid,
    required this.nid,
    required this.onPick,
    required this.onOther,
  });
  final QixingApi api;
  final int vodId;
  final String origin;
  final int sid;
  final int nid;
  final ValueChanged<MediaPick> onPick;
  final ValueChanged<VodItem> onOther;

  @override
  State<MediaDetail> createState() => _MediaDetailState();
}

class _MediaDetailState extends State<MediaDetail> {
  Map<String, dynamic> _m = <String, dynamic>{};
  VodItem? _vod;
  List<PlayGroup> _groups = <PlayGroup>[];
  List<VodItem> _guess = <VodItem>[];
  List<Map<String, dynamic>> _comments = <Map<String, dynamic>>[];
  final TextEditingController _commentInput = TextEditingController();
  int _gi = 0;
  int _ei = 0;
  int _tab = 0;
  bool _expandedSources = false;
  bool _expandedEpisodes = false;
  bool _introExpanded = false;
  bool _loading = true;
  bool _commentsLoaded = false;
  String _error = '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(MediaDetail old) {
    super.didUpdateWidget(old);
    if (old.vodId != widget.vodId) {
      _groups = <PlayGroup>[];
      _gi = 0;
      _ei = 0;
      _m = <String, dynamic>{};
      _vod = null;
      _comments = <Map<String, dynamic>>[];
      _commentsLoaded = false;
      _guess = <VodItem>[];
      _load();
      return;
    }
    if (old.sid != widget.sid || old.nid != widget.nid) _syncSelection();
  }

  @override
  void dispose() {
    _commentInput.dispose();
    super.dispose();
  }

  void _syncSelection() {
    for (int i = 0; i < _groups.length; i++) {
      if (_groups[i].sid != widget.sid) continue;
      _gi = i;
      for (int j = 0; j < _groups[i].episodes.length; j++) {
        if (_groups[i].episodes[j].nid == widget.nid) {
          _ei = j;
          break;
        }
      }
      break;
    }
  }

  Future<void> _load() async {
    if (!mounted) return;
    setState(() {
      _loading = true;
      _error = '';
    });
    try {
      final ApiEnvelope env = await widget.api.vodDetail(widget.vodId);
      if (!mounted) return;
      _m = asMap(env.payload);
      _vod = VodItem.fromJson(_m);
      List<PlayGroup> groups = PlayGroup.fromApi(_m['vod_play_list']);
      if (groups.isEmpty) groups = PlayGroup.parse(_vod!.playFrom, _vod!.playUrl);
      final AppState state = context.read<AppState>();
      _groups = groups.map((PlayGroup e) {
        final String key = e.sourceKey.isNotEmpty ? e.sourceKey : e.from;
        final PlaySource cfg = state.sourceOf(key);
        return PlayGroup(e.from, e.episodes,
            sid: e.sid,
            sourceKey: key,
            displayName: e.displayName.trim().isNotEmpty
                ? e.displayName
                : cfg.label,
            mode: e.mode == 'parse' ? 'parse' : cfg.mode,
            ua: e.ua.isNotEmpty ? e.ua : cfg.ua);
      }).toList();
      _syncSelection();
    } catch (_) {
      _error = '影片信息加载失败';
    }
    _loadGuessFromCache();
    if (mounted) setState(() => _loading = false);
  }

  /// 猜你喜欢直接读 home 页缓存，不再单独请求 v1.main/guess。
  /// 抓包里这个接口单独要 2.9s，而聚合预加载早就把同一份数据写进 home 缓存。
  Future<void> _loadGuessFromCache() async {
    try {
      final CachedPage? c = await context.read<AppState>().cache.read('home');
      final Map<String, dynamic> env = asMap(c?.data['guess']);
      final dynamic payload = env['data'] ?? env;
      final List<VodItem> list = VodItem.parseList(payload);
      if (mounted) {
        setState(() => _guess = list.where((VodItem v) => v.id > 0).take(12).toList());
      }
    } catch (_) {}
  }

  Future<void> _loadComments() async {
    if (_commentsLoaded) return;
    _commentsLoaded = true;
    try {
      final ApiEnvelope env = await widget.api.comment(<String, dynamic>{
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
      await widget.api.postComment(<String, dynamic>{
        'vod_id': widget.vodId,
        'content': text,
      });
      _commentInput.clear();
      await _loadComments();
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('评论已发布')));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(friendlyError(e))));
      }
    }
  }

  String _classOf() => (_m['type_parent_name'] ?? _m['type_name'] ?? '')
      .toString()
      .trim();

  void _pickEpisode(int gi, int ei) {
    if (_groups.isEmpty || gi >= _groups.length) return;
    final PlayGroup g = _groups[gi];
    if (ei >= g.episodes.length) return;
    final PlayEpisode e = g.episodes[ei];
    setState(() {
      _gi = gi;
      _ei = ei;
    });
    widget.onPick(MediaPick(
      vodId: widget.vodId,
      title: _vod?.name ?? '',
      sid: g.sid > 0 ? g.sid : gi + 1,
      nid: e.nid > 0 ? e.nid : ei + 1,
      sourceKey: g.sourceKey.isNotEmpty ? g.sourceKey : g.from,
      sourceName: g.label,
      epName: e.name,
      ua: g.ua,
      pic: _vod?.pic ?? '',
    ));
  }

  void _showIntro() {
    final String intro =
        (_m['vod_content'] ?? _m['vod_blurb'] ?? _vod?.content ?? '')
            .toString()
            .trim();
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Brand.surface,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(14))),
      builder: (BuildContext c) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 24, 24, 32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(_vod?.name ?? '',
                  style: TextStyle(fontSize: UiTokens.t15, color: Brand.text)),
              const SizedBox(height: 16),
              Text(intro.isEmpty ? '暂无剧情简介' : intro,
                  style: const TextStyle(fontSize: UiTokens.t12, height: 1.75)
                      .copyWith(color: Brand.sub)),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (BuildContext c, BoxConstraints box) {
          // 中等 / 宽档：左侧海报固定，右侧信息与选集；紧凑档：纵向。
          if (!Adaptive.isCompact(box.maxWidth)) {
            return Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                SizedBox(
                  width: (box.maxWidth * 0.3).clamp(160.0, 220.0),
                  child: Padding(
                    padding: const EdgeInsets.all(UiTokens.s4),
                    child: AspectRatio(
                      aspectRatio: UiTokens.posterRatio,
                      child: PosterImage(
                        url: resolveImage(_vod?.pic ?? '', widget.origin),
                        radius: UiTokens.rXs,
                      ),
                    ),
                  ),
                ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      _tabs(),
                      Expanded(child: _tab == 0 ? _detailTab(wide: true) : _commentTab()),
                    ],
                  ),
                ),
              ],
            );
          }
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              _tabs(),
              Expanded(child: _tab == 0 ? _detailTab() : _commentTab()),
            ],
          );
        },
      );

  Widget _tabs() => Container(
        height: 44,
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
        onTap: () {
          setState(() => _tab = index);
          // 评论接口只在真的切到评论标签时拉一次，进播放页不发这个请求。
          if (index == 1) _loadComments();
        },
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: UiTokens.s5),
          alignment: Alignment.center,
          child: Text(label,
              style: TextStyle(
                  fontSize: UiTokens.t14,
                  fontWeight: _tab == index ? FontWeight.w600 : FontWeight.w400,
                  color: _tab == index ? Brand.text : Brand.sub)),
        ),
      );

  Widget _detailTab({bool wide = false}) {
    if (_loading) {
      return const LoadingState(label: '正在加载影片信息…');
    }
    if (_error.isNotEmpty) {
      return ErrorState(_error, onRetry: _load);
    }
    return ListView(
      key: const PageStorageKey<String>('media_detail'),
      padding: EdgeInsets.only(bottom: UiTokens.s6),
      children: <Widget>[
        // 背景图在上（宽档已有左侧海报，不再重复铺底）
        if (!wide) _backdrop(),
        _infoCard(),
        if (_groups.isNotEmpty) ...<Widget>[
          _sectionTitle('播放源',
              onExpand: () => setState(
                  () => _expandedSources = !_expandedSources),
              expanded: _expandedSources),
          _sourceList(),
          _sectionTitle('选集',
              onExpand: () => setState(
                  () => _expandedEpisodes = !_expandedEpisodes),
              expanded: _expandedEpisodes),
          _episodeList(),
        ] else
          const Padding(
            padding: EdgeInsets.all(UiTokens.s6),
            child: EmptyState(
                title: '暂无播放源', subtitle: '这部片子还没有上架播放地址'),
          ),
        if (_guess.isNotEmpty) ...<Widget>[
          _sectionTitle('猜你喜欢'),
          PosterRail(
            items: _guess,
            origin: widget.origin,
            height: 216,
            cardWidth: 116,
            onTap: widget.onOther,
          ),
        ],
      ],
    );
  }

  /// 窄屏顶部背景图：固定高度，占位尺寸先定好，不会逐块出图跳动。
  Widget _backdrop() => PosterBackdrop(
        url: resolveImage(_vod?.pic ?? '', widget.origin),
        height: 200,
        darken: 0.7,
        child: const SizedBox.shrink(),
      );

  /// 片名 + 评分/年份/类型一行元信息 + 简介两行可展开。
  Widget _infoCard() {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final List<String> meta = <String>[
      if ((_vod?.score ?? '').trim().isNotEmpty) (_vod!.score).trim(),
      _vod?.year ?? '',
      _classOf(),
      _vod?.area ?? '',
      ( _m['vod_lang'] ?? '').toString(),
      _vod?.remarks ?? '',
    ].where((String e) => e.trim().isNotEmpty).toList();
    final String intro =
        (_m['vod_content'] ?? _m['vod_blurb'] ?? _vod?.content ?? '')
            .toString()
            .trim();
    return Padding(
      padding: const EdgeInsets.fromLTRB(
          UiTokens.s4, UiTokens.s4, UiTokens.s4, UiTokens.s2),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            (_vod?.name ?? '').isEmpty ? '未命名影片' : _vod!.name,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
                fontSize: UiTokens.t24,
                fontWeight: FontWeight.w600,
                color: scheme.onSurface),
          ),
          if (meta.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: UiTokens.s2),
              child: Text(
                meta.join('  ·  '),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                    fontSize: UiTokens.t12, color: scheme.onSurfaceVariant),
              ),
            ),
          if (intro.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: UiTokens.s3),
              child: GestureDetector(
                onTap: () => setState(() => _introExpanded = !_introExpanded),
                child: Text(
                  intro,
                  maxLines: _introExpanded ? 8 : 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                      fontSize: UiTokens.t12,
                      height: 1.6,
                      color: scheme.onSurfaceVariant),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _sectionTitle(String title,
          {VoidCallback? onExpand, bool expanded = false}) =>
      Padding(
        padding: const EdgeInsets.fromLTRB(
            UiTokens.s4, UiTokens.s5, UiTokens.s4, UiTokens.s2),
        child: Row(
          children: <Widget>[
            Expanded(
              child: Text(title,
                  style: TextStyle(
                      fontSize: UiTokens.t16,
                      fontWeight: FontWeight.w600,
                      color: Brand.text)),
            ),
            if (onExpand != null)
              TextButton(
                onPressed: onExpand,
                child: Text(expanded ? '收起' : '展开',
                    style: TextStyle(
                        fontSize: UiTokens.t12, color: Brand.sub)),
              ),
          ],
        ),
      );

  Widget _sourceList() {
    final List<Widget> cards = <Widget>[
      for (int i = 0; i < _groups.length; i++)
        _SourceCard(
          label: _groups[i].label,
          count: _groups[i].episodes.length,
          selected: i == _gi,
          onTap: () => _pickEpisode(i, 0),
        ),
    ];
    if (_expandedSources) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Wrap(spacing: 9, runSpacing: 9, children: cards),
      );
    }
    return SizedBox(
      height: 52,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        itemCount: cards.length,
        separatorBuilder: (_, __) => const SizedBox(width: 12),
        itemBuilder: (_, int i) => cards[i],
      ),
    );
  }

  /// 选集：紧凑方块网格，不做一行一个长条卡片；列数跟着可用宽度走。
  Widget _episodeList() {
    final List<PlayEpisode> eps =
        _groups.isEmpty ? <PlayEpisode>[] : _groups[_gi].episodes;
    return LayoutBuilder(
      builder: (BuildContext c, BoxConstraints box) {
        final int cols = box.maxWidth >= 720
            ? 8
            : (box.maxWidth >= 480 ? 6 : 4);
        final List<Widget> cards = <Widget>[
          for (int i = 0; i < eps.length; i++)
            _EpisodeCard(
              label: eps[i].name,
              selected: i == _ei,
              onTap: () => _pickEpisode(_gi, i),
            ),
        ];
        if (!_expandedEpisodes && cards.length > cols * 2) {
          // 收起态先给两行，展开后全部铺开，避免长剧集撑爆页面。
          return Padding(
            padding: const EdgeInsets.symmetric(horizontal: UiTokens.s4),
            child: Wrap(
              spacing: UiTokens.s2,
              runSpacing: UiTokens.s2,
              children: cards.take(cols * 2).toList(),
            ),
          );
        }
        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: UiTokens.s4),
          child: Wrap(
            spacing: UiTokens.s2,
            runSpacing: UiTokens.s2,
            children: cards,
          ),
        );
      },
    );
  }

  Widget _commentTab() => Column(
        children: <Widget>[
          Expanded(
            child: _comments.isEmpty
                ? Center(
                    child: Text('还没有评论，来说两句',
                        style:
                            TextStyle(fontSize: UiTokens.t12, color: Brand.faint)))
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
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            CircleAvatar(
                              radius: 16,
                              backgroundColor: Brand.surfaceHigh,
                              child: Text(
                                  name.isEmpty ? '用' : name.substring(0, 1),
                                  style: TextStyle(
                                      fontSize: UiTokens.t12, color: Brand.sub)),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: <Widget>[
                                  Text(name,
                                      style: TextStyle(
                                          fontSize: UiTokens.t12, color: Brand.sub)),
                                  const SizedBox(height: 8),
                                  Text((r['content'] ?? '').toString(),
                                      style: const TextStyle(
                                              fontSize: UiTokens.t12, height: 1.6)
                                          .copyWith(color: Brand.text)),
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
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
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
                        horizontal: 16, vertical: 12),
                    decoration: BoxDecoration(
                        color: Brand.accent,
                        borderRadius: BorderRadius.circular(UiTokens.rXs)),
                    child: Text('发送',
                        style:
                            TextStyle(fontSize: UiTokens.t12, color: Brand.onAccent)),
                  ),
                ),
              ],
            ),
          ),
        ],
      );
}

class _SourceCard extends StatelessWidget {
  const _SourceCard({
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
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(
            horizontal: UiTokens.s4, vertical: UiTokens.s2),
        decoration: BoxDecoration(
          color: selected ? scheme.primary : scheme.surfaceContainer,
          borderRadius: BorderRadius.circular(UiTokens.rPill),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Text(label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                    fontSize: UiTokens.t12,
                    fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                    color: selected
                        ? scheme.onPrimary
                        : scheme.onSurfaceVariant)),
            const SizedBox(width: UiTokens.s2),
            Text('$count',
                style: TextStyle(
                    fontSize: UiTokens.t11,
                    color: selected
                        ? scheme.onPrimary
                        : scheme.onSurfaceVariant)),
          ],
        ),
      ),
    );
  }
}

class _EpisodeCard extends StatelessWidget {
  const _EpisodeCard({
    required this.label,
    required this.selected,
    required this.onTap,
  });
  final String label;
  final bool selected;
  final VoidCallback onTap;

  /// 紧凑方块：集数可到三位数也不溢出，选中态用唯一强调色。
  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: 64,
        height: 44,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: selected ? scheme.primary : scheme.surfaceContainer,
          borderRadius: BorderRadius.circular(UiTokens.rXs),
        ),
        child: Text(label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: TextStyle(
                fontSize: UiTokens.t12,
                fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                color: selected ? scheme.onPrimary : scheme.onSurfaceVariant)),
      ),
    );
  }
}
