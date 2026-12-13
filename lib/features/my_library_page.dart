import '../core/navigation/player_entry.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import '../core/network/api_response.dart';
import '../shared/widgets.dart';
import '../state/app_state.dart';
import '../theme.dart';
import '../shared/ui/kit.dart';

enum LibraryKind { favs, history }

/// 我的收藏：能单条删除、能清空。
class MyFavsPage extends StatelessWidget {
  MyFavsPage({super.key});
  @override
  Widget build(BuildContext context) =>
      const MyLibraryPage(kind: LibraryKind.favs);
}

/// 观看历史（继续观看）：同样能单条删除、能清空。
class MyHistoryPage extends StatelessWidget {
  MyHistoryPage({super.key});
  @override
  Widget build(BuildContext context) =>
      const MyLibraryPage(kind: LibraryKind.history);
}

class MyLibraryPage extends StatefulWidget {
  const MyLibraryPage({super.key, required this.kind});
  final LibraryKind kind;

  @override
  State<MyLibraryPage> createState() => _MyLibraryPageState();
}

class _MyLibraryPageState extends State<MyLibraryPage> {
  List<Map<String, dynamic>> _rows = <Map<String, dynamic>>[];
  bool _loading = true;
  String? _error;

  bool get _isFav => widget.kind == LibraryKind.favs;
  String get _title => _isFav ? '我的收藏' : '观看历史';

  @override
  void initState() {
    super.initState();
    _load();
  }

  dynamic get _api => context.read<AppState>().api;

  Future<void> _load() async {
    if (_api == null) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final ApiEnvelope env = _isFav
          ? await _api.favs(<String, dynamic>{'page': 1, 'limit': 60})
          : await _api.progressList();
      if (mounted) setState(() => _rows = asMapList(env.payload));
    } catch (e) {
      if (mounted) setState(() => _error = _msg(e));
    }
    if (mounted) setState(() => _loading = false);
  }

  String _msg(Object e) {
    final String s = e.toString();
    if (s.contains('401')) return '登录后才能查看$_title';
    return s.replaceFirst('Exception: ', '').replaceFirst('[', '').split(']').last;
  }

  int _id(Map<String, dynamic> r) {
    final dynamic v = r['vod_id'];
    return v is int ? v : int.tryParse('$v') ?? 0;
  }

  String _name(Map<String, dynamic> r) =>
      (r['vod_name'] ?? r['title'] ?? '未命名影片').toString();

  String _pic(Map<String, dynamic> r) =>
      (r['vod_pic'] ?? r['poster'] ?? '').toString();

  String _sub(Map<String, dynamic> r) {
    if (_isFav) {
      return '收藏于 ${_date(r['created_at'])}';
    }
    final int ep = r['episode_index'] is int
        ? r['episode_index'] as int
        : int.tryParse('${r['episode_index'] ?? 0}') ?? 0;
    final int src = r['source_index'] is int
        ? r['source_index'] as int
        : int.tryParse('${r['source_index'] ?? 0}') ?? 0;
    final int sec = r['progress_sec'] is int
        ? r['progress_sec'] as int
        : int.tryParse('${r['progress_sec'] ?? 0}') ?? 0;
    final String mm = (sec ~/ 60).toString().padLeft(2, '0');
    final String ss = (sec % 60).toString().padLeft(2, '0');
    return '线路 $src · 第 $ep 集 · 看到 $mm:$ss · ${_date(r['updated_at'])}';
  }

  String _date(dynamic v) {
    final int t = v is int ? v : int.tryParse('$v') ?? 0;
    if (t <= 0) return '';
    final DateTime d = DateTime.fromMillisecondsSinceEpoch(t * 1000);
    return '${d.month.toString().padLeft(2, '0')}-'
        '${d.day.toString().padLeft(2, '0')}';
  }

  Future<void> _deleteOne(Map<String, dynamic> r) async {
    final int id = _id(r);
    if (id <= 0) return;
    final bool? ok = await _confirm('删除这条记录？',
        '《${_name(r)}》将从$_title里移除，不影响影片本身。');
    if (ok != true) return;
    try {
      await (_isFav
          ? _api.delUlog(<String, dynamic>{'ids': '$id'})
          : _api.delVlog(<String, dynamic>{'ids': '$id'}));
      if (_isFav) context.read<AppState>().removeFav(id);
      if (mounted) {
        setState(() => _rows.removeWhere(
            (Map<String, dynamic> e) => _id(e) == id));
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('已删除')));
      }
    } catch (e) {
      if (mounted) _toast(_msg(e));
    }
  }

  Future<void> _clearAll() async {
    if (_rows.isEmpty) return;
    final bool? ok = await _confirm('清空$_title？',
        '全部 ${_rows.length} 条记录会被删除，此操作不可撤销。');
    if (ok != true) return;
    try {
      await (_isFav
          ? _api.delUlog(<String, dynamic>{'all': 1})
          : _api.delVlog(<String, dynamic>{'all': 1}));
      if (_isFav) context.read<AppState>().clearFavs();
      if (mounted) {
        setState(() => _rows = <Map<String, dynamic>>[]);
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('已清空')));
      }
    } catch (e) {
      if (mounted) _toast(_msg(e));
    }
  }

  Future<bool?> _confirm(String title, String body) => showDialog<bool>(
        context: context,
        builder: (BuildContext c) => AlertDialog(
          backgroundColor: Brand.surface,
          shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(UiTokens.rMd)),
          title: Text(title,
              style: TextStyle(fontSize: UiTokens.t15, color: Brand.text)),
          content: Text(body,
              style: TextStyle(
                  fontSize: 13, color: Brand.sub, height: 1.6)),
          actions: <Widget>[
            TextButton(
                onPressed: () => Navigator.of(c).pop(false),
                child: Text('取消',
                    style: TextStyle(color: Brand.sub))),
            TextButton(
                onPressed: () => Navigator.of(c).pop(true),
                child: Text('删除',
                    style: TextStyle(color: Brand.danger))),
          ],
        ),
      );

  void _toast(String s) => ScaffoldMessenger.of(context)
      .showSnackBar(SnackBar(content: Text(s)));

  @override
  Widget build(BuildContext context) {
    final String origin = context.read<AppState>().origin;
    return Scaffold(
      appBar: BrandTopBar(
        title: _title,
        showBack: true,
        actions: <Widget>[
          if (_rows.isNotEmpty)
            BarIcon(
                icon: Icons.delete_sweep_outlined,
                onTap: _clearAll),
        ],
      ),
      body: AmbientBackdrop(child: RefreshIndicator(
        color: Brand.accent,
        onRefresh: _load,
        child: _body(origin),
      )),
    );
  }

  Widget _body(String origin) {
    if (_loading) return LoadingView();
    if (_error != null) return ApiErrorView(_error!, onRetry: _load);
    if (_rows.isEmpty) {
      return SingleChildScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        child: SizedBox(
          height: 360,
          child: EmptyState(
            title: _isFav ? '还没有收藏' : '还没有观看记录',
            subtitle: _isFav
                ? '在播放页点「收藏」就会出现在这里'
                : '看过影片后会自动记录进度，可随时删除',
            icon: _isFav
                ? Icons.favorite_border_rounded
                : Icons.history_rounded,
          ),
        ),
      );
    }
    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
      itemCount: _rows.length,
      separatorBuilder: (_, __) => const SizedBox(height: 9),
      itemBuilder: (_, int i) => _card(_rows[i], origin),
    );
  }

  Widget _card(Map<String, dynamic> r, String origin) {
    final int id = _id(r);
    final String sub = _sub(r).trim();
    return Container(
      decoration: BoxDecoration(
        color: Brand.surfaceContainerLow,
        borderRadius: BorderRadius.circular(UiTokens.rMd),
        border: Border.all(color: Brand.line),
      ),
      padding: const EdgeInsets.all(10),
      child: Row(
        children: <Widget>[
          GestureDetector(
            onTap: id > 0 ? () => PlayerEntry.push(context, vodId: id) : null,
            child: SizedBox(
              width: 58,
              height: 80,
              child: PosterImage(
                  url: resolveImage(_pic(r), origin), radius: 7),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: GestureDetector(
              onTap: id > 0 ? () => PlayerEntry.push(context, vodId: id) : null,
              behavior: HitTestBehavior.opaque,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(_name(r),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style:
                          TextStyle(fontSize: 13.5, color: Brand.text)),
                  if (sub.isNotEmpty) ...<Widget>[
                    const SizedBox(height: 7),
                    Text(sub,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            fontSize: 11.5, color: Brand.sub, height: 1.5)),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(width: 6),
          GestureDetector(
            onTap: () => _deleteOne(r),
            child: Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(
                color: Brand.surfaceContainerHigh,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: Brand.line),
              ),
              child: Icon(Icons.delete_outline_rounded,
                  size: 17, color: Brand.sub),
            ),
          ),
        ],
      ),
    );
  }
}
