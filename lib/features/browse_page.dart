import '../core/navigation/player_entry.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import '../core/network/api_paths.dart';
import '../core/network/api_response.dart';
import '../models/entities.dart';
import '../shared/widgets.dart';
import '../state/app_state.dart';
import '../theme.dart';
import '../shared/ui/adaptive.dart';
import '../shared/ui/kit.dart';

/// 一个列表页的完整配置。
///
/// 之前所有页面都走 GenericPage 的「一次请求、渲染 20 条就结束」，
/// 所以分类页既没有年份/地区/语言筛选，也翻不到第 2 页。
/// 现在分类、排行、搜索结果、收藏、历史、专题、直播、消息统一走 BrowsePage：
///   - 滚动到底自动加载下一页，直到 total 用完或本页不足一屏；
///   - 片库类页面额外渲染筛选栏（分类 / 年份 / 地区 / 语言 / 剧情 / 排序）；
///   - 不支持分页的老接口按「本页返回不足 limit」自动停止，不会无限请求。
class BrowseConfig {
  BrowseConfig({
    required this.title,
    required this.path,
    this.query,
    this.method = 'GET',
    this.subtitle,
    this.showFilters = false,
    this.mode = BrowseMode.vod,
    this.pageSize = 20,
    this.cacheKey,
  });

  final String title;
  final String path;
  final Map<String, dynamic>? query;
  final String method;
  final String? subtitle;
  final bool showFilters;
  final BrowseMode mode;
  final int pageSize;
  /// 该页数据缓存 key；为空表示不缓存（「我的」相关的列表页都不传）。
  final String? cacheKey;
}

enum BrowseMode { vod, types, rows, grouped }

/// 筛选项元数据。后端 v1.vod/filters 会把 type_extend 与片库 DISTINCT 合并后下发，
/// 保证年份、地区、语言永远有值，不再依赖站长有没有填扩展分类。
class FilterMeta {
  FilterMeta.fromJson(Map<String, dynamic> j)
      : years = _strs(j['year'] ?? j['years']),
        areas = _strs(j['area'] ?? j['areas']),
        langs = _strs(j['lang'] ?? j['langs']),
        classes = _strs(j['class'] ?? j['classes']),
        sorts = _sorts(j['sort'] ?? j['sorts'],
            (j['sort'] ?? j['sorts']) == null);

  final List<String> years;
  final List<String> areas;
  final List<String> langs;
  final List<String> classes;
  final List<SortOption> sorts;

  static List<String> _strs(dynamic v) {
    if (v is List) {
      return v
          .map((dynamic e) => '$e'.trim())
          .where((String e) => e.isNotEmpty)
          .toSet()
          .toList();
    }
    return <String>[];
  }

  static List<SortOption> _sorts(dynamic v, bool missing) {
    final out = <SortOption>[];
    for (final Map<String, dynamic> m in asMapList(v)) {
      final String key = (m['key'] ?? m['by'] ?? '').toString();
      if (key.isEmpty) continue;
      out.add(SortOption(
        key: key,
        label: (m['label'] ?? m['name'] ?? key).toString(),
        order: (m['order'] ?? 'desc').toString(),
      ));
    }
    // 后端把 sort 配成空数组就是「不要排序这一行」，这里不能私自补默认值。
    // 只有整个字段缺失（老后端没升级）才回落，保证「留空不显示」生效。
    if (out.isEmpty && missing) {
      out.addAll(<SortOption>[
        SortOption(key: 'time', label: '最新', order: 'desc'),
        SortOption(key: 'hits', label: '最热', order: 'desc'),
      ]);
    }
    return out;
  }
}

class SortOption {
  SortOption({required this.key, required this.label, required this.order});
  final String key;
  final String label;
  final String order;
}

class BrowsePage extends StatefulWidget {
  const BrowsePage(this.cfg, {super.key});
  final BrowseConfig cfg;

  @override
  State<BrowsePage> createState() => _BrowsePageState();
}

class _BrowsePageState extends State<BrowsePage> {
  final ScrollController _scroll = ScrollController();
  final Map<String, String> _filters = <String, String>{};

  /// 一级大类（电视 / 动漫 / 其他 / 体育 …）。每个大类单独拉一份筛选配置。
  List<TypeItem> _topTypes = <TypeItem>[];
  int _topId = 0;
  String _topName = '';

  List<Map<String, dynamic>> _rows = <Map<String, dynamic>>[];
  List<TypeItem> _types = <TypeItem>[];
  FilterMeta _meta = FilterMeta.fromJson(<String, dynamic>{});
  int _page = 1;
  bool _loading = false;
  bool _first = true;
  bool _hasMore = true;
  String? _error;

  /// 首屏元数据原始 JSON（只缓存数据，不缓存图片文件）。
  dynamic _typesRaw = <dynamic>[];
  Map<String, dynamic> _metaRaw = <String, dynamic>{};

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScroll);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _bootstrap();
    });
  }

  @override
  void dispose() {
    _scroll.removeListener(_onScroll);
    _scroll.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (!_scroll.hasClients) return;
    if (_scroll.position.extentAfter < 720) _autoLoad();
  }

  /// footer 进入视口时由 _Footer 回调。
  /// 这是手机端「滑到底不加载」的根治：以前只靠像素阈值，
  /// 一旦第一页不够高 / 触发时正处于 loading，这次滚动事件就被吞掉且再也不会来。
  /// GridView.builder 只构建可见项，footer 被构建 = 用户确实到了列表末尾。
  void _autoLoad() {
    if (_loading || !_hasMore || _first || _error != null) return;
    _load(reset: false);
  }

  /// 底部 footer 被构建时调用。GridView.builder 只画可见项，
  /// footer 出现即代表用户接近末尾；但「刚加载完一页、用户还在顶部」时
  /// footer 也会因为 key 变化重建，所以再用 extentAfter 卡一道，避免连锁加载。
  void _footerVisible() {
    if (!_scroll.hasClients) return;
    if (_scroll.position.extentAfter > 260) return;
    _autoLoad();
  }

  Future<void> _bootstrap() async {
    final AppState state = context.read<AppState>();
    // 无缓存首次安装：等后台聚合预加载写完缓存再读，避免与单接口重复拉数据。
    // 最多等 4s；后台失败就退回下面的单接口兜底。
    if (widget.cfg.cacheKey != null && state.firstLoadPending) {
      for (int i = 0; i < 40 && mounted; i++) {
        if (context.read<AppState>().preloadDone) break;
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
      if (mounted) setState(() {});
    }
    // 首次进入：本页缓存存在就直接展示，不发任何网络请求。
    // 用户在这一页刷新时才走单接口并更新本页缓存。
    final String? key = widget.cfg.cacheKey;
    if (key != null) {
      final Map<String, dynamic>? snap = await state.pageData(key);
      if (snap != null && _restore(snap)) {
        if (mounted) setState(() {});
        return;
      }
    }
    if (widget.cfg.showFilters) {
      try {
        final env = await state.api!.vodTypes();
        _typesRaw = env.payload;
        final List<Map<String, dynamic>> rows = asMapList(env.payload);
        _types = TypeItem.parse(env.payload);
        // 一级分类（type_pid == 0）才是顶部那一排大类；站点全部平铺时退化为全量。
        final List<TypeItem> top = <TypeItem>[];
        for (final Map<String, dynamic> r in rows) {
          final int pid = int.tryParse('${r['type_pid'] ?? 0}') ?? 0;
          if (pid == 0) {
            final int id = int.tryParse('${r['type_id'] ?? r['id'] ?? 0}') ?? 0;
            final String name = (r['type_name'] ?? r['name'] ?? '').toString();
            if (id > 0 && name.isNotEmpty) top.add(TypeItem(id, name));
          }
        }
        _topTypes = top.isNotEmpty ? top : _types;
      } catch (_) {
        _types = <TypeItem>[];
        _topTypes = <TypeItem>[];
      }
      await _loadFilterMeta();
    }
    if (mounted) setState(() {});
    await _load(reset: true);
  }

  /// 从本页缓存快照恢复首屏；数据不合法就返回 false，退回网络加载。
  bool _restore(Map<String, dynamic> j) {
    final dynamic rows = j['rows'];
    if (rows is! List || rows.isEmpty) return false;
    _rows = rows.map((dynamic e) => asMap(e)).toList();
    final int total = int.tryParse('${j['total'] ?? 0}') ?? 0;
    final Map<String, dynamic> f = asMap(j['filters']);
    _filters.clear();
    f.forEach((String k, dynamic v) => _filters[k] = '$v');
    _topId = int.tryParse('${j['topId'] ?? 0}') ?? 0;
    _topName = '${j['topName'] ?? ''}';
    _typesRaw = j['types'];
    _types = TypeItem.parse(_typesRaw);
    final List<TypeItem> top = <TypeItem>[];
    for (final Map<String, dynamic> r in asMapList(_typesRaw)) {
      final int pid = int.tryParse('${r['type_pid'] ?? 0}') ?? 0;
      if (pid == 0) {
        final int id = int.tryParse('${r['type_id'] ?? r['id'] ?? 0}') ?? 0;
        final String name = (r['type_name'] ?? r['name'] ?? '').toString();
        if (id > 0 && name.isNotEmpty) top.add(TypeItem(id, name));
      }
    }
    _topTypes = top.isNotEmpty ? top : _types;
    _metaRaw = asMap(j['meta']);
    _meta = FilterMeta.fromJson(_metaRaw);
    final bool groupedOnce = widget.cfg.mode == BrowseMode.grouped;
    final bool more = total > 0
        ? widget.cfg.pageSize < total
        : _rows.length >= widget.cfg.pageSize;
    _hasMore = groupedOnce ? false : more;
    _page = 2;
    _first = false;
    _loading = false;
    return true;
  }

  /// 首屏快照：全是后端返回的数据 JSON（里面的海报 / 头像链接只是字符串）。
  Map<String, dynamic> _snapshot(int total) => <String, dynamic>{
        'rows': _rows,
        'total': total,
        'filters': Map<String, String>.from(_filters),
        'topId': _topId,
        'topName': _topName,
        'types': _typesRaw,
        'meta': _metaRaw,
      };

  Map<String, dynamic> _query(int page) {
    final q = <String, dynamic>{
      'page': page,
      'limit': widget.cfg.pageSize,
    };
    if (widget.cfg.query != null) q.addAll(widget.cfg.query!);
    q.addAll(_filters);
    return q;
  }

  Future<void> _load({bool reset = false}) async {
    if (_loading) return;
    if (!reset && !_hasMore) return;
    final AppState state = context.read<AppState>();
    if (state.api == null) return;
    setState(() {
      _loading = true;
      _error = null;
      if (reset) {
        _page = 1;
        _rows = <Map<String, dynamic>>[];
        _hasMore = true;
      }
    });
    try {
      final env = await state.api!.call(
        widget.cfg.path,
        method: widget.cfg.method,
        query: _query(_page),
      );
      final List<Map<String, dynamic>> chunk = asMapList(env.payload);
      final int total = env.total;
      final bool more;
      if (total > 0) {
        more = _page * widget.cfg.pageSize < total;
      } else {
        // 老接口不回 total：本页拿满才继续试下一页，否则停。
        more = chunk.length >= widget.cfg.pageSize;
      }
      final bool groupedOnce = widget.cfg.mode == BrowseMode.grouped;
      if (!mounted) return;
      setState(() {
        _rows.addAll(chunk);
        _hasMore = groupedOnce ? false : (more && chunk.isNotEmpty);
        _page += 1;
        _loading = false;
        _first = false;
      });
      // 只在 reset 的首屏请求成功后写缓存：翻页不覆盖缓存，
      // 用户在筛选 / 下拉刷新时才是"刷新这一页的数据"。
      final String? key = widget.cfg.cacheKey;
      if (key != null && reset) {
        await state.cache.write(key, _snapshot(total));
        state.cache.markUserRefreshed(key);
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _first = false;
        _error = friendlyError(e);
        _hasMore = false;
      });
    }
  }

  Future<void> _refresh() => _load(reset: true);

  /// 按当前大类重新拉筛选配置。后端某一行留空就返回空数组，
  /// _FilterRows 会自动跳过，不会再画一行空筛选。
  Future<void> _loadFilterMeta() async {
    final AppState state = context.read<AppState>();
    if (state.api == null) return;
    try {
      final env = await state.api!.vodFilters(
          type: _topId, typeName: _topName);
      final Map<String, dynamic> j = asMap(env.payload);
      _metaRaw = j;
      _meta = FilterMeta.fromJson(j);
      state.filtersMeta = j;
      if (mounted) setState(() {});
    } catch (_) {
      // 老后端没升级：沿用启动时的默认配置，不让分类页白屏
      _meta = FilterMeta.fromJson(state.filtersMeta);
    }
  }

  void _setTopType(int id, String name) {
    if (id == _topId && name == _topName) return;
    setState(() {
      _topId = id;
      _topName = name;
      _filters.clear();
      if (id > 0) _filters['type'] = '$id';
    });
    _loadFilterMeta();
    _load(reset: true);
  }

  void _setFilter(String key, String value) {
    setState(() {
      if (value.isEmpty) {
        _filters.remove(key);
      } else {
        _filters[key] = value;
      }
    });
    _load(reset: true);
  }


  @override
  Widget build(BuildContext context) {
    final AppState state = context.watch<AppState>();
    return Scaffold(
      appBar: BrandTopBar(
        title: widget.cfg.title,
        showBack: true,
        actions: <Widget>[
          BarIcon(icon: Icons.refresh_rounded, onTap: _refresh),
        ],
      ),
      body: AmbientBackdrop(child: Column(
        children: <Widget>[
          if (widget.cfg.showFilters) _FilterRows(
            topTypes: _topTypes,
            topId: _topId,
            meta: _meta,
            filters: _filters,
            onTop: _setTopType,
            onPick: _setFilter,
          ),
          Expanded(child: _buildBody(state.origin)),
        ],
      )),
    );
  }

  Widget _buildBody(String origin) {
    if (_first && _loading) return LoadingView();
    if (_error != null && _rows.isEmpty) {
      return ApiErrorView(_error!, onRetry: _refresh);
    }
    if (_rows.isEmpty) {
      return RefreshIndicator(
        onRefresh: _refresh,
        child: ListView(
          physics: AlwaysScrollableScrollPhysics(),
          children: <Widget>[
            SizedBox(height: 32),
            EmptyState(title: '这里还空着', subtitle: '换个筛选条件，或稍后再来看看'),
          ],
        ),
      );
    }
    return NotificationListener<ScrollNotification>(
      onNotification: (ScrollNotification n) {
        if (n.metrics.extentAfter < 720) _autoLoad();
        return false;
      },
      child: RefreshIndicator(
      onRefresh: _refresh,
      color: Brand.accent,
      child: widget.cfg.mode == BrowseMode.vod
          ? _vodBody(origin)
          : widget.cfg.mode == BrowseMode.types
              ? _typeBody()
              : widget.cfg.mode == BrowseMode.grouped
                  ? _groupedBody(origin)
                  : _rowBody(),
      ),
    );
  }

  Widget _vodBody(String origin) {
    final List<VodItem> items = VodItem.parseList(_rows);
    final double w = MediaQuery.of(context).size.width;
    final double pad = Adaptive.gutter(w);
    final bool isSearch = (widget.cfg.query?['wd'] ?? '').toString().trim().isNotEmpty;
    if (isSearch) {
      // 搜索结果：横向小海报 + 片名 + 年份/类型一行，不与首页大卡片重复。
      return ListView.builder(
        key: const PageStorageKey<String>('search_result'),
        controller: _scroll,
        physics: const AlwaysScrollableScrollPhysics(),
        padding: EdgeInsets.fromLTRB(pad, UiTokens.s3, pad, UiTokens.s6),
        itemCount: items.length + 1,
        itemBuilder: (BuildContext c, int i) {
          if (i == items.length) {
            return _Footer(
              key: ValueKey<int>(_rows.length),
              loading: _loading,
              hasMore: _hasMore,
              error: _error,
              onRetry: () => _load(reset: false),
              onVisible: _footerVisible,
            );
          }
          final VodItem v = items[i];
          final String meta = <String>[v.year, v.typeName, v.area]
              .where((String e) => e.trim().isNotEmpty)
              .join('  ·  ');
          return InkWell(
            onTap: v.id > 0
                ? () => PlayerEntry.push(c, vodId: v.id, title: v.name)
                : null,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: UiTokens.s2),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: <Widget>[
                  SizedBox(
                    width: 56,
                    height: 84,
                    child: PosterImage(
                        url: resolveImage(v.pic, origin),
                        radius: UiTokens.rXs),
                  ),
                  const SizedBox(width: UiTokens.s3),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        Text(v.name.isEmpty ? '未命名影片' : v.name,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                                fontSize: UiTokens.t14,
                                color: Brand.text)),
                        if (meta.isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(top: UiTokens.s1),
                            child: Text(meta,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                    fontSize: UiTokens.t12,
                                    color: Brand.sub)),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      );
    }
    return GridView.builder(
      key: const PageStorageKey<String>('browse_grid'),
      controller: _scroll,
      physics: const AlwaysScrollableScrollPhysics(),
      padding: EdgeInsets.fromLTRB(pad, UiTokens.s3, pad, UiTokens.s8),
      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: Adaptive.posterColumns(w),
        childAspectRatio: 0.56,
        crossAxisSpacing: UiTokens.s3,
        mainAxisSpacing: UiTokens.s4,
      ),
      itemCount: items.length + 1,
      itemBuilder: (BuildContext c, int i) {
        if (i == items.length) {
          return _Footer(
            key: ValueKey<int>(_rows.length),
            loading: _loading,
            hasMore: _hasMore,
            error: _error,
            onRetry: () => _load(reset: false),
            onVisible: _footerVisible,
          );
        }
        return VodCard(
          vod: items[i],
          origin: origin,
          onTap: () {
            if (items[i].id > 0) {
              PlayerEntry.push(c, vodId: items[i].id, title: items[i].name);
            }
          },
        );
      },
    );
  }

  Widget _typeBody() {
    return GridView.builder(
      controller: _scroll,
      physics: AlwaysScrollableScrollPhysics(),
      padding: EdgeInsets.fromLTRB(UiTokens.s4, UiTokens.s3, UiTokens.s4, UiTokens.s8),
      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: gridColumnsFor(MediaQuery.of(context).size.width) - 1 < 2
            ? 2
            : gridColumnsFor(MediaQuery.of(context).size.width) - 1,
        childAspectRatio: 2.4,
        crossAxisSpacing: 12,
        mainAxisSpacing: 12,
      ),
      itemCount: _rows.length + 1,
      itemBuilder: (BuildContext c, int i) {
        if (i == _rows.length) {
          return _Footer(
            key: ValueKey<int>(_rows.length),
            loading: _loading,
            hasMore: _hasMore,
            error: _error,
            onRetry: () => _load(reset: false),
            onVisible: _footerVisible,
          );
        }
        final Map<String, dynamic> m = _rows[i];
        final String name = (m['type_name'] ?? m['name'] ?? '分类').toString();
        final int id = int.tryParse('${m['type_id'] ?? m['id'] ?? 0}') ?? 0;
        return _TypeTile(
          name: name,
          onTap: id > 0
              ? () => c.push('/generic', extra: BrowseConfig(
                  title: name,
                  path: ApiPaths.vodList,
                  query: <String, dynamic>{'type': id},
                  showFilters: true,
                  mode: BrowseMode.vod,
                ))
              : null,
        );
      },
    );
  }

  Widget _groupedBody(String origin) {
    return ListView.builder(
      controller: _scroll,
      physics: AlwaysScrollableScrollPhysics(),
      padding: EdgeInsets.fromLTRB(UiTokens.s4, UiTokens.s2, UiTokens.s4, UiTokens.s8),
      itemCount: _rows.length + 1,
      itemBuilder: (BuildContext c, int i) {
        if (i == _rows.length) {
          return _Footer(
            key: ValueKey<int>(_rows.length),
            loading: _loading,
            hasMore: _hasMore,
            error: _error,
            onRetry: () => _load(reset: false),
            onVisible: _footerVisible,
          );
        }
        final Map<String, dynamic> g = _rows[i];
        final List<VodItem> list =
            VodItem.parseList(g['vod_list'] ?? g['vods'] ?? g['list']);
        if (list.isEmpty) return SizedBox.shrink();
        final String title =
            (g['vod_type_name'] ?? g['type_name'] ?? widget.cfg.title).toString();
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Padding(
              padding: EdgeInsets.fromLTRB(4, 16, 4, 12),
              child: Row(
                children: <Widget>[
                  Expanded(
                    child: Text(title,
                        style: TextStyle(
                            fontSize: UiTokens.t15, color: Brand.text)),
                  ),
                  Text('${list.length} 部',
                      style: TextStyle(fontSize: UiTokens.t11, color: Brand.faint)),
                ],
              ),
            ),
            SizedBox(
              height: 218,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: list.length,
                separatorBuilder: (_, __) => SizedBox(width: 12),
                itemBuilder: (_, int j) => SizedBox(
                  width: 116,
                  child: VodCard(
                    vod: list[j],
                    origin: origin,
                    onTap: () {
                      if (list[j].id > 0) {
                        PlayerEntry.push(c,
                            vodId: list[j].id, title: list[j].name);
                      }
                    },
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _rowBody() {
    final double pad = Adaptive.gutter(MediaQuery.of(context).size.width);
    return ListView.separated(
      key: const PageStorageKey<String>('browse_rows'),
      controller: _scroll,
      physics: const AlwaysScrollableScrollPhysics(),
      padding: EdgeInsets.fromLTRB(pad, UiTokens.s3, pad, UiTokens.s8),
      itemCount: _rows.length + 1,
      separatorBuilder: (_, __) => const Hairline(),
      itemBuilder: (BuildContext c, int i) {
        if (i == _rows.length) {
          return _Footer(
            key: ValueKey<int>(_rows.length),
            loading: _loading,
            hasMore: _hasMore,
            error: _error,
            onRetry: () => _load(reset: false),
            onVisible: _footerVisible,
          );
        }
        final Map<String, dynamic> m = _rows[i];
        final String title = (m['name'] ?? m['title'] ?? m['type_name'] ??
                m['vod_name'] ?? m['content'] ?? m['text'] ?? m['msg'] ?? '')
            .toString();
        final String sub = (m['subtitle'] ?? m['remarks'] ?? m['note'] ??
                m['desc'] ?? m['time'] ?? '')
            .toString();
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: UiTokens.s3),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(title.isEmpty ? '第 ${i + 1} 项' : title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: UiTokens.t14, color: Brand.text)),
              if (sub.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: UiTokens.s1),
                  child: Text(sub,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                          fontSize: UiTokens.t12, color: Brand.sub)),
                ),
            ],
          ),
        );
      },
    );
  }

}

class TypeItem {
  TypeItem(this.id, this.name);
  final int id;
  final String name;
  static List<TypeItem> parse(dynamic v) {
    final out = <TypeItem>[];
    for (final Map<String, dynamic> m in asMapList(v)) {
      final int id = int.tryParse('${m['type_id'] ?? m['id'] ?? 0}') ?? 0;
      final String name = (m['type_name'] ?? m['name'] ?? '').toString();
      if (id > 0 && name.isNotEmpty) out.add(TypeItem(id, name));
    }
    return out;
  }
}

/// 筛选收敛到一个筛选行 + 底部 sheet：选中态实心小胶囊，不做彩色 chip 墙。
class _FilterRows extends StatelessWidget {
  _FilterRows({
    required this.topTypes,
    required this.topId,
    required this.meta,
    required this.filters,
    required this.onTop,
    required this.onPick,
  });
  final List<TypeItem> topTypes;
  final int topId;
  final FilterMeta meta;
  final Map<String, String> filters;
  final void Function(int, String) onTop;
  final void Function(String, String) onPick;

  @override
  Widget build(BuildContext context) {
    final double pad = Adaptive.gutter(MediaQuery.of(context).size.width);
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: pad, vertical: UiTokens.s2),
      child: SizedBox(
        height: 40,
        child: Row(
          children: <Widget>[
            Expanded(
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: topTypes.length + 1,
                separatorBuilder: (_, __) => const SizedBox(width: UiTokens.s2),
                itemBuilder: (_, int i) => _TopTab(
                  label: i == 0 ? '全部' : topTypes[i - 1].name,
                  selected: i == 0 ? topId == 0 : topId == topTypes[i - 1].id,
                  onTap: () => i == 0
                      ? onTop(0, '')
                      : onTop(topTypes[i - 1].id, topTypes[i - 1].name),
                ),
              ),
            ),
            const SizedBox(width: UiTokens.s2),
            TextButton(
              onPressed: () => _openSheet(context),
              child: const Text('筛选'),
            ),
          ],
        ),
      ),
    );
  }

  void _openSheet(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (BuildContext c) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
              UiTokens.s4, UiTokens.s4, UiTokens.s4, UiTokens.s6),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text('筛选',
                  style: TextStyle(
                      fontSize: UiTokens.t18,
                      fontWeight: FontWeight.w600,
                      color: Brand.text)),
              const SizedBox(height: UiTokens.s4),
              if (meta.classes.isNotEmpty) _sheetRow('类型', 'class', meta.classes),
              if (meta.areas.isNotEmpty) _sheetRow('地区', 'area', meta.areas),
              if (meta.langs.isNotEmpty) _sheetRow('语言', 'lang', meta.langs),
              if (meta.years.isNotEmpty) _sheetRow('年份', 'year', meta.years),
              if (meta.sorts.isNotEmpty)
                _sheetRow('排序', 'by', meta.sorts.map((SortOption e) => e.label).toList(),
                    values: meta.sorts.map((SortOption e) => e.key).toList()),
            ],
          ),
        ),
      ),
    );
  }

  Widget _sheetRow(String title, String key, List<String> labels,
          {List<String>? values}) =>
      Padding(
        padding: const EdgeInsets.only(bottom: UiTokens.s4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Text(title,
                style: TextStyle(
                    fontSize: UiTokens.t12, color: Brand.sub)),
            const SizedBox(height: UiTokens.s2),
            Wrap(
              spacing: UiTokens.s2,
              runSpacing: UiTokens.s2,
              children: <Widget>[
                _Cell(
                    label: '全部',
                    selected: (filters[key] ?? '').isEmpty,
                    onTap: () => onPick(key, '')),
                for (int i = 0; i < labels.length; i++)
                  _Cell(
                    label: labels[i],
                    selected: filters[key] ==
                        (values != null ? values[i] : labels[i]),
                    onTap: () =>
                        onPick(key, values != null ? values[i] : labels[i])),
              ],
            ),
          ],
        ),
      );

  Widget _row(String key, List<String> labels, {List<String>? values}) =>
      SizedBox(
        height: 40,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: UiTokens.s4),
          itemCount: labels.length + 1,
          separatorBuilder: (_, __) => const SizedBox(width: UiTokens.s2),
          itemBuilder: (_, int i) {
            if (i == 0) {
              return _Cell(
                label: '全部',
                selected: (filters[key] ?? '').isEmpty,
                onTap: () => onPick(key, ''),
              );
            }
            final String label = labels[i - 1];
            final String value = values != null ? values[i - 1] : label;
            return _Cell(
              label: label,
              selected: filters[key] == value,
              onTap: () => onPick(key, value),
            );
          },
        ),
      );
}

class _TopTab extends StatelessWidget {
  _TopTab({required this.label, required this.selected, required this.onTap});
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: UiTokens.s4),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: selected ? scheme.primary : scheme.surfaceContainer,
          borderRadius: BorderRadius.circular(UiTokens.rPill),
        ),
        child: Text(label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
                fontSize: UiTokens.t12,
                fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                color: selected ? scheme.onPrimary : scheme.onSurfaceVariant)),
      ),
    );
  }
}

class _Cell extends StatelessWidget {
  _Cell({required this.label, required this.selected, required this.onTap});
  final String label;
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
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: selected ? scheme.primary : scheme.surfaceContainer,
          borderRadius: BorderRadius.circular(UiTokens.rPill),
        ),
        child: Text(label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
                fontSize: UiTokens.t12,
                fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                color: selected ? scheme.onPrimary : scheme.onSurfaceVariant)),
      ),
    );
  }
}

class _TypeTile extends StatelessWidget {
  _TypeTile({required this.name, required this.onTap});
  final String name;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => GestureDetector(
        onTap: onTap,
        child: Container(
          padding: EdgeInsets.symmetric(horizontal: 16),
          alignment: Alignment.centerLeft,
          decoration: BoxDecoration(
            color: Brand.surfaceContainerLow,
            borderRadius: BorderRadius.circular(UiTokens.rXs),
          ),
          child: Text(name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: UiTokens.t14, color: Brand.text)),
        ),
      );
}

class _Footer extends StatefulWidget {
  _Footer({
    super.key,
    required this.loading,
    required this.hasMore,
    required this.error,
    required this.onRetry,
    required this.onVisible,
  });
  final bool loading;
  final bool hasMore;
  final String? error;
  final VoidCallback onRetry;
  final VoidCallback onVisible;

  @override
  State<_Footer> createState() => _FooterState();
}

class _FooterState extends State<_Footer> {
  @override
  void initState() {
    super.initState();
    // 不在 build 里 setState：等这一帧画完再触发下一页请求。
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && !widget.loading && widget.hasMore && widget.error == null) {
        widget.onVisible();
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    if (widget.loading) {
      return Padding(
        padding: EdgeInsets.all(24),
        child: Center(
            child: SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(strokeWidth: 2))),
      );
    }
    if (widget.error != null) {
      return Padding(
        padding: EdgeInsets.all(24),
        child: Center(
          child: GestureDetector(
            onTap: widget.onRetry,
            child: Text('加载失败，点这里重试',
                style: TextStyle(fontSize: UiTokens.t12, color: Brand.accent)),
          ),
        ),
      );
    }
    if (!widget.hasMore) {
      return Padding(
        padding: EdgeInsets.all(24),
        child: Center(
          child: Text('已经到底了',
              style: TextStyle(fontSize: UiTokens.t11, color: Brand.faint)),
        ),
      );
    }
    // 显式按钮兜底：任何滚动异常下用户点一下也能继续加载
    return Padding(
      padding: EdgeInsets.all(24),
      child: Center(
        child: GestureDetector(
          onTap: widget.onRetry,
          child: Container(
            padding: EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            decoration: BoxDecoration(
              color: Brand.surfaceContainerHigh,
              borderRadius: BorderRadius.circular(UiTokens.rXs),
            ),
            child: Text('加载更多',
                style: TextStyle(fontSize: UiTokens.t12, color: Brand.accent)),
          ),
        ),
      ),
    );
  }
}
