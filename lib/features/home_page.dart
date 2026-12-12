import 'dart:ui' show ImageFilter;
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import '../core/config/app_config.dart';
import '../core/network/api_client.dart';
import '../core/network/api_paths.dart';
import '../core/network/api_response.dart';
import '../models/entities.dart';
import '../shared/widgets.dart';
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
      body: api == null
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
          _Hero(vod: heroVod, origin: origin),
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

/// 首页主推：海报模糊铺底 + 清晰海报 + 标题 + 播放按钮。
class _Hero extends StatelessWidget {
  const _Hero({required this.vod, required this.origin});
  final VodItem vod;
  final String origin;

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final String url = resolveImage(vod.pic, origin);
    final List<String> meta = <String>[
      if (vod.year.isNotEmpty) vod.year,
      if (vod.typeName.isNotEmpty) vod.typeName,
      if (vod.area.isNotEmpty) vod.area,
    ];
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: Spacing.lg),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(20),
        child: SizedBox(
          height: 200,
          child: Stack(
            fit: StackFit.expand,
            children: <Widget>[
              if (url.isNotEmpty)
                ImageFiltered(
                  imageFilter: ImageFilter.blur(sigmaX: 28, sigmaY: 28, tileMode: TileMode.decal),
                  child: Transform.scale(
                    scale: 1.3,
                    child: PosterImage(url: url, radius: 0),
                  ),
                )
              else
                ColoredBox(color: scheme.surfaceContainerHigh),
              DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: <Color>[
                      scheme.surface.withValues(alpha: 0.1),
                      scheme.surface.withValues(alpha: 0.7),
                      scheme.surface,
                    ],
                    stops: const <double>[0.0, 0.6, 1.0],
                    begin: Alignment.centerLeft,
                    end: Alignment.centerRight,
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.all(Spacing.lg),
                child: Row(
                  children: <Widget>[
                    ClipRRect(
                      borderRadius: BorderRadius.circular(12),
                      child: AspectRatio(
                        aspectRatio: 0.65,
                        child: PosterImage(url: url),
                      ),
                    ),
                    const SizedBox(width: Spacing.lg),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: <Widget>[
                          Text(
                            '今日推荐',
                            style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: scheme.primary),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            vod.name.isEmpty ? '未命名影片' : vod.name,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 22,
                              fontWeight: FontWeight.w700,
                              height: 1.2,
                              color: scheme.onSurface,
                            ),
                          ),
                          if (meta.isNotEmpty)
                            Padding(
                              padding: const EdgeInsets.only(top: 8),
                              child: Text(
                                meta.join('  ·  '),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(fontSize: 13, color: scheme.onSurfaceVariant),
                              ),
                            ),
                          const SizedBox(height: 16),
                          FilledButton.icon(
                            onPressed: () {
                              if (vod.id > 0) context.push('/detail/${vod.id}');
                            },
                            icon: const Icon(Icons.play_arrow_rounded, size: 20),
                            label: const Text('立即播放'),
                          ),
                        ],
                      ),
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
}
