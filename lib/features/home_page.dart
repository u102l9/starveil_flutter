import '../core/navigation/player_entry.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import '../core/cache/page_cache.dart';
import '../core/config/app_config.dart';
import '../core/network/api_client.dart';
import '../core/network/api_paths.dart';
import '../core/network/api_response.dart';
import '../models/entities.dart';
import '../shared/widgets.dart';
import '../shared/ui/cinema.dart';
import '../shared/ui/adaptive.dart';
import '../shared/ui/kit.dart';
import '../state/app_state.dart';
import '../theme.dart';
import 'generic_page.dart';

/// 首页缓存的 7 个区块 key，顺序与 _load 的 Future.wait 一致。
const List<String> _homeKeys = <String>[
  'banner', 'category', 'featured', 'hot', 'guess', 'rank', 'library'
];

/// 首次进入：直接读 home 页缓存（不发网络）。
/// 用户在这一页刷新：走 7 个单接口，成功后只覆盖 home 这一份缓存。
Future<Map<String, ApiEnvelope>> _load(
  QixingApi api,
  PageCache cache, {
  bool refresh = false,
}) async {
  if (!refresh) {
    final CachedPage? c = await cache.read('home');
    if (c != null) {
      return <String, ApiEnvelope>{
        for (final String k in _homeKeys)
          if (c.data[k] is Map) k: ApiEnvelope(asMap(c.data[k]), 200),
      };
    }
  }

  Future<ApiEnvelope> safe(Future<ApiEnvelope> f) async {
    try {
      return await f;
    } catch (e) {
      return ApiEnvelope(<String, dynamic>{'code': -1, 'msg': '$e'}, 200);
    }
  }

  final r = await Future.wait(<Future<ApiEnvelope>>[
    safe(api.banner()),
    safe(api.category(<String, dynamic>{'need_vod': 1})),
    safe(api.featured()),
    safe(api.hot()),
    safe(api.guess()),
    safe(api.vodRankAll()),
    safe(api.vod(<String, dynamic>{'page': 1, 'limit': 40})),
  ]);
  final Map<String, ApiEnvelope> data = <String, ApiEnvelope>{
    'banner': r[0],
    'category': r[1],
    'featured': r[2],
    'hot': r[3],
    'guess': r[4],
    'rank': r[5],
    'library': r[6],
  };
  // 缓存的是后端返回的数据 JSON（里面带海报链接），不缓存图片文件。
  await cache.write('home', <String, dynamic>{
    for (final MapEntry<String, ApiEnvelope> e in data.entries) e.key: e.value.raw,
  });
  if (refresh) cache.markUserRefreshed('home');
  return data;
}

const Map<String, String> _labels = <String, String>{
  'banner': '轮播推荐',
  'category': '首页专区',
  'featured': '编辑精选',
  'hot': '热度榜',
  'guess': '猜你喜欢',
  'rank': '分类榜单',
  'library': '全部影片',
};

List<VodItem> _itemsOf(String key, dynamic payload) {
  if (key != 'category' && key != 'rank') return VodItem.parseList(payload);
  final List<VodItem> out = <VodItem>[];
  for (final Map<String, dynamic> row in asMapList(payload)) {
    if (row['vods'] is List || row['vod_list'] is List || row['list'] is List) {
      out.addAll(VodItem.parseList(row['vod_list'] ?? row['vods'] ?? row['list']));
    } else if (row['vod_id'] != null || row['id'] != null) {
      out.add(VodItem.fromJson(row));
    }
  }
  return out;
}

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  int _refreshKey = 0;
  bool _refresh = false;

  /// 用户在这一页主动刷新：走单接口，并只更新 home 这一页缓存。
  void _triggerRefresh() {
    // 首次加载动画期间不要触发单页刷新：后台聚合任务正在跑，
    // 避免它写好的新缓存被当作「用户刷新」再走一遍单接口。
    if (context.read<AppState>().firstLoadPending) return;
    _refresh = true;
    setState(() => _refreshKey++);
  }

  @override
  Widget build(BuildContext context) {
    final AppState state = context.watch<AppState>();
    final QixingApi? api = state.api;
    return Scaffold(
      appBar: AppBar(
        title: const Text(AppConfig.appName),
        actions: <Widget>[
          IconButton(
            icon: const Icon(Icons.search_rounded),
            onPressed: () => context.push('/search'),
          ),
          IconButton(
            icon: const Icon(Icons.refresh_rounded),
            onPressed: _triggerRefresh,
          ),
          IconButton(
            icon: const Icon(Icons.settings_outlined),
            onPressed: () => context.push('/settings'),
          ),
        ],
      ),
      body: AmbientBackdrop(
        child: api == null
            ? (state.status == BootStatus.failed
                ? ErrorState(state.error ?? '未连接服务器',
                    onRetry: () {
                      context.read<AppState>().retry();
                    })
                : const LoadingState())
            // 无缓存首次加载：加载动画，等后台聚合预加载完成
            : state.firstLoadPending
                ? const LoadingView(label: '首次加载数据…')
                // 无缓存且后台失败：给重试入口，不静默空白
                : (!state.hasCache && !state.firstLoadPending &&
                    state.preloadError != null)
                    ? ErrorState(state.preloadError ?? '首次加载失败',
                        onRetry: () {
                          context.read<AppState>().retry();
                        })
                    : RefreshIndicator(
                onRefresh: () async {
                  _triggerRefresh();
                  await Future<void>.delayed(const Duration(milliseconds: 420));
                },
                child: AsyncList<Map<String, ApiEnvelope>>(
                  // dataVersion 变化 = 无缓存首次加载完成，重新读一次刚写好的缓存
                  reloadKey: '${_refreshKey}_${state.dataVersion}',
                  loader: () {
                    final bool r = _refresh;
                    _refresh = false;
                    return _load(api, state.cache, refresh: r);
                  },
                  builder: (BuildContext c, Map<String, ApiEnvelope> data) =>
                      _HomeBody(data: data, origin: state.origin, state: state),
                ),
              ),
      ),
    );
  }
}

class _HomeBody extends StatelessWidget {
  const _HomeBody({required this.data, required this.origin, required this.state});
  final Map<String, ApiEnvelope> data;
  final String origin;
  final AppState state;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (BuildContext c, BoxConstraints box) {
        final double w = box.maxWidth;
        final bool compact = Adaptive.isCompact(w);
        final double pad = Adaptive.gutter(w);

        final Map<String, List<VodItem>> sections = <String, List<VodItem>>{};
        for (final String key in _homeKeys) {
          final ApiEnvelope? env = data[key];
          if (env == null) continue;
          final List<VodItem> items = _itemsOf(key, env.payload);
          if (items.isNotEmpty) sections[key] = items;
        }

        if (sections.isEmpty) {
          return const EmptyState(title: '首页还空着', subtitle: '片库正在上架，稍后回来看看');
        }

        final VodItem heroVod = sections['banner']?.first ?? sections.values.first.first;
        final List<Widget> blocks = <Widget>[
          // 主推位铺满宽度，沉浸式；干净的主推图之后直接接片单。
          HeroBanner(
            vod: heroVod,
            origin: origin,
            height: compact ? 340 : (Adaptive.isWide(w) ? 440 : 380),
            onTap: () {
              if (heroVod.id > 0) {
                PlayerEntry.push(c, vodId: heroVod.id, title: heroVod.name);
              }
            },
            onSecondary: () => c.push('/generic',
                extra: GenericConfig(
                    title: '全部影片',
                    path: ApiPaths.vodList,
                    showFilters: true)),
          ),
          const SizedBox(height: UiTokens.s4),
        ];

        for (final String key in sections.keys) {
          final List<VodItem> items = sections[key]!;
          blocks.add(SectionHeader(
            title: _labels[key] ?? key,
            padding: EdgeInsets.fromLTRB(pad, UiTokens.s5, pad, UiTokens.s2),
            onMore: () => c.push('/generic',
                extra: GenericConfig(
                    title: _labels[key] ?? key,
                    path: ApiPaths.vodList,
                    showFilters: true)),
          ));
          blocks.add(PosterRail(
            items: items,
            origin: origin,
            cardWidth: compact ? 116 : (Adaptive.isWide(w) ? 152 : 136),
            height: compact ? 216 : (Adaptive.isWide(w) ? 268 : 240),
            padding: EdgeInsets.symmetric(horizontal: pad),
            onTap: (VodItem v) {
              if (v.id > 0) {
                PlayerEntry.push(c, vodId: v.id, title: v.name);
              }
            },
          ));
        }
        return ListView(
          key: const PageStorageKey<String>('home_feed'),
          padding: EdgeInsets.only(bottom: UiTokens.s8),
          children: blocks,
        );
      },
    );
  }
}
