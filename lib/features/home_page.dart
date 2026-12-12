import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import '../core/config/app_config.dart';
import '../core/network/api_client.dart';
import '../core/network/api_paths.dart';
import '../core/network/api_response.dart';
import '../models/entities.dart';
import '../shared/widgets.dart';
import '../shared/ui/cinema.dart';
import '../shared/ui/kit.dart';
import '../state/app_state.dart';
import '../theme.dart';
import 'generic_page.dart';

Future<Map<String, ApiEnvelope>> _load(QixingApi api) async {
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
  return <String, ApiEnvelope>{
    'banner': r[0],
    'category': r[1],
    'featured': r[2],
    'hot': r[3],
    'guess': r[4],
    'rank': r[5],
    'library': r[6],
  };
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
            onPressed: () => setState(() => _refreshKey++),
          ),
          IconButton(
            icon: const Icon(Icons.settings_outlined),
            onPressed: () => context.push('/settings'),
          ),
        ],
      ),
      body: AmbientBackdrop(
        child: api == null
            ? const ErrorState('未连接服务器')
            : RefreshIndicator(
                onRefresh: () async {
                  setState(() => _refreshKey++);
                  await Future<void>.delayed(const Duration(milliseconds: 420));
                },
                child: AsyncList<Map<String, ApiEnvelope>>(
                  reloadKey: _refreshKey,
                  loader: () => _load(api),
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
        final bool wide = box.maxWidth >= 760;

        final Map<String, List<VodItem>> sections = <String, List<VodItem>>{};
        for (final String key in const <String>[
          'banner', 'category', 'featured', 'hot', 'guess', 'rank', 'library'
        ]) {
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
          const SizedBox(height: Spacing.lg),
          HeroBanner(
            vod: heroVod,
            origin: origin,
            onTap: () {
              if (heroVod.id > 0) c.push('/detail/${heroVod.id}');
            },
          ),
          const SizedBox(height: Spacing.sm),
        ];

        for (final String key in sections.keys) {
          final List<VodItem> items = sections[key]!;
          blocks.add(SectionHeader(
            title: _labels[key] ?? key,
            subtitle: '${items.length} 部',
            onMore: () => c.push('/generic',
                extra: GenericConfig(
                    title: _labels[key] ?? key,
                    path: ApiPaths.vodList,
                    showFilters: true)),
          ));
          blocks.add(PosterRail(
            items: items,
            origin: origin,
            cardWidth: wide ? 150 : 124,
            height: wide ? 250 : 220,
            onTap: (VodItem v) {
              if (v.id > 0) c.push('/detail/${v.id}');
            },
          ));
        }

        return ListView(
          key: const PageStorageKey<String>('home_feed'),
          padding: const EdgeInsets.only(bottom: Spacing.xxl),
          children: blocks,
        );
      },
    );
  }
}
