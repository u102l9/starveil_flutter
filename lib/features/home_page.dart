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
      body: api == null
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
            ),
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
            _Hero(
              vod: heroVod,
              origin: origin,
              height: wide ? (veryWide ? 400 : 340) : 250,
            ),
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
                padding: EdgeInsets.symmetric(horizontal: 18),
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: gridColumnsFor(box.maxWidth),
                  childAspectRatio: 0.62,
                  crossAxisSpacing: 12,
                  mainAxisSpacing: 16,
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

          return ListView(
            padding: EdgeInsets.only(bottom: 32),
            children: blocks,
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
  Widget build(BuildContext context) {
    final String pic = resolveImage(vod.pic, origin);
    return Padding(
      padding: EdgeInsets.fromLTRB(18, 14, 18, 6),
      child: PressScale(
        onTap: () {
          if (vod.id > 0) context.push('/detail/${vod.id}');
        },
        child: ClipRRect(
          borderRadius: BorderRadius.circular(12),
          child: SizedBox(
            height: height,
            width: double.infinity,
            child: Stack(
              fit: StackFit.expand,
              children: <Widget>[
                // 真实海报铺满，不用渐变色块或矢量插画
                if (pic.isNotEmpty)
                  Image.network(pic,
                      fit: BoxFit.cover,
                      errorBuilder: (_, __, ___) =>
                          Container(color: Brand.surfaceHigh))
                else
                  Container(color: Brand.surfaceHigh),
                DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: <Color>[
                        Color(0x00000000),
                        Color(0x33000000),
                        Color(0xDD000000),
                      ],
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                    ),
                  ),
                ),
                Positioned(
                  left: 24,
                  right: 24,
                  bottom: 24,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      Text('今日主推',
                          style: TextStyle(
                              fontSize: 11,
                              color: Brand.onImage.withOpacity(0.82))),
                      SizedBox(height: 10),
                      Text(
                        vod.name.isEmpty ? AppConfig.appName : vod.name,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            fontSize: height > 320 ? 30 : 23,
                            fontWeight: FontWeight.w500,
                            color: Brand.onImage,
                            height: 1.25),
                      ),
                      SizedBox(height: 8),
                      Text(
                        [vod.typeName, vod.year, vod.area, vod.remarks]
                            .where((String e) => e.isNotEmpty)
                            .join('  ·  '),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            fontSize: 12,
                            color: Brand.onImage.withOpacity(0.78)),
                      ),
                      SizedBox(height: 16),
                      Container(
                        padding: EdgeInsets.symmetric(
                            horizontal: 16, vertical: 10),
                        decoration: BoxDecoration(
                          color: Brand.accent,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: <Widget>[
                            Icon(Icons.play_arrow_rounded,
                                size: 18, color: Brand.onAccent),
                            SizedBox(width: 6),
                            Text('查看详情',
                                style: TextStyle(
                                    fontSize: 12.5, color: Brand.onAccent)),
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
      ),
    );
  }
}
