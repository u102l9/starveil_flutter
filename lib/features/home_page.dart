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
import '../state/app_state.dart';
import '../theme.dart';
import 'generic_page.dart';
import '../shared/ui/kit.dart';
import '../shared/ui/adaptive.dart';

Future<Map<String, ApiEnvelope>> _load(QixingApi api) async {
  Future<ApiEnvelope> safe(Future<ApiEnvelope> f) async {
    try {
      return await f;
    } catch (e) {
      return ApiEnvelope(<String, dynamic>{'code': -1, 'msg': '$e'}, 200);
    }
  }

  // 七个数据源：五个首页装修运营位 + 真实榜单 + 片库全量。
  // 最后一项解决「桌面端首页只有那几个影片」——运营位没配时也有整库内容。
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

Map<String, String> _labels = <String, String>{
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
  HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  /// Tab 来回切不再自动重载，所以给一个显式刷新入口：
  /// 下拉刷新时 +1，AsyncList 的 reloadKey 变化才会重新取数。
  int _refreshKey = 0;

  @override
  Widget build(BuildContext context) {
    final AppState state = context.watch<AppState>();
    final QixingApi? api = state.api;
    context.watch<ThemeState>();
    return Scaffold(
      appBar: BrandTopBar(
        title: AppConfig.appName,
        actions: <Widget>[
          BarIcon(
              icon: Icons.search_rounded,
              onTap: () => context.push('/search')),
          BarIcon(
              icon: Icons.refresh_rounded,
              onTap: () => setState(() => _refreshKey++)),
          BarIcon(
              icon: Icons.info_outline_rounded,
              onTap: () => context.push('/settings')),
        ],
      ),
      body: AmbientBackdrop(child: api == null
          ? ApiErrorView('未连接服务器')
          : RefreshIndicator(
              color: Brand.accent,
              onRefresh: () async {
                setState(() => _refreshKey++);
                // 让刷新圈转完；真正的请求由 reloadKey 触发。
                await Future<void>.delayed(const Duration(milliseconds: 420));
              },
              child: AsyncList<Map<String, ApiEnvelope>>(
                reloadKey: _refreshKey,
                loader: () => _load(api),
                builder: (BuildContext c, Map<String, ApiEnvelope> data) =>
                    _HomeBody(data: data, origin: state.origin, state: state),
              ),
            )),
    );
  }
}

class _HomeBody extends StatelessWidget {
  _HomeBody({required this.data, required this.origin, required this.state});
  final Map<String, ApiEnvelope> data;
  final String origin;
  final AppState state;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (BuildContext c, BoxConstraints box) {
          final bool wide = box.maxWidth >= 760;
          final bool veryWide = box.maxWidth >= 1180;

          // 收集所有真实海报，缓存给登录 / 关于 / 空状态当背景图
          final List<String> pics = <String>[];
          final Map<String, List<VodItem>> sections =
              <String, List<VodItem>>{};
          for (final String key in <String>[
            'banner', 'category', 'featured', 'hot', 'guess', 'rank', 'library'
          ]) {
            final ApiEnvelope? env = data[key];
            if (env == null) continue;
            final List<VodItem> items = _itemsOf(key, env.payload);
            if (items.isEmpty) continue;
            sections[key] = items;
            for (final VodItem v in items.take(6)) {
              pics.add(resolveImage(v.pic, origin));
            }
          }
          state.cachePosters(pics);

          if (sections.isEmpty) {
            return ListView(children: <Widget>[
              SizedBox(height: 120),
              EmptyState(
                title: '首页还空着',
                subtitle: '片库正在上架，稍后回来看看',
              ),
            ]);
          }

          // 主推用第一张真实海报
          final VodItem heroVod =
              sections['banner']?.first ?? sections.values.first.first;
          final List<Widget> blocks = <Widget>[
            const SizedBox(height: UiTokens.s4),
            _Hero(
              vod: heroVod,
              origin: origin,
              height: wide ? (veryWide ? 220 : 200) : 180,
            ),
            const SizedBox(height: UiTokens.s2),
          ];

          for (final String key in sections.keys) {
            final List<VodItem> items = sections[key]!;
            // 不再 take(12)：桌面端能看到整条片单，横滑/箭头都能翻完
            blocks.add(SectionHeader(
              title: _labels[key] ?? key,
              subtitle: '${items.length} 部',
              action: '查看全部',
              onMore: () => c.push('/generic',
                  extra: GenericConfig(
                      title: _labels[key] ?? key,
                      path: ApiPaths.vodList,
                      showFilters: true)),
            ));
            blocks.add(PosterRail(
              items: items,
              origin: origin,
              cardWidth: wide ? 158 : 128,
              height: wide ? 268 : 228,
              showArrows: wide,
              onTap: (VodItem v) => _open(c, v),
            ));
          }

          // 宽屏再补一屏整库网格：上下滚动之外也有足够内容密度
          if (wide) {
            final List<VodItem> lib = sections['library'] ??
                sections.values.expand((List<VodItem> e) => e).toList();
            if (lib.isNotEmpty) {
              blocks.add(SectionHeader(
                title: '片库一览',
                subtitle: '按热度排序',
                action: '全部分类',
                onMore: () => c.push('/generic',
                    extra: GenericConfig(
                        title: '全部分类',
                        path: ApiPaths.vodList,
                        showFilters: true)),
              ));
              blocks.add(GridView.builder(
                shrinkWrap: true,
                physics: NeverScrollableScrollPhysics(),
                padding: const EdgeInsets.symmetric(
                    horizontal: UiTokens.s4),
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: gridColumnsFor(box.maxWidth),
                  childAspectRatio: 0.56,
                  crossAxisSpacing: UiTokens.s3,
                  mainAxisSpacing: UiTokens.s4,
                ),
                itemCount: lib.length.clamp(0, 24),
                itemBuilder: (_, int i) => VodCard(
                  vod: lib[i],
                  origin: origin,
                  index: i,
                  onTap: () => _open(c, lib[i]),
                ),
              ));
            }
          }

          return ContentWidth(
            child: ListView(
              key: const PageStorageKey<String>('home_feed'),
              padding: const EdgeInsets.only(bottom: UiTokens.s10),
              children: blocks,
            ),
          );
        },
      );

  void _open(BuildContext context, VodItem v) {
    if (v.id > 0) context.push('/detail/${v.id}');
  }
}

/// 顶部主推：整幅真实海报 + 压暗层 + 标题 + 播放入口。
class _Hero extends StatelessWidget {
  _Hero({required this.vod, required this.origin, this.height = 300});
  final VodItem vod;
  final String origin;
  final double height;

  @override
  Widget build(BuildContext context) => HeroBanner(
        vod: vod,
        origin: origin,
        height: height,
        onTap: () {
          if (vod.id > 0) context.push('/detail/${vod.id}');
        },
      );
}

