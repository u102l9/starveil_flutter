import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import '../core/config/app_config.dart';
import '../core/network/api_paths.dart';
import '../core/platform/capabilities.dart';
import '../shared/widgets.dart';
import '../state/app_state.dart';
import '../theme.dart';
import 'browse_page.dart';
import 'generic_page.dart';
import 'home_page.dart';
import 'notice_dialog.dart';
import 'user_page.dart';
import '../shared/ui/kit.dart';

class AppShell extends StatefulWidget {
  AppShell({super.key});
  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell>
    with SingleTickerProviderStateMixin {
  int _index = 0;

  /// 已访问过的 Tab。未访问的先用空占位，首次切到才挂载，避免一进 App
  /// 就把四个页的数据全部拉一遍；一旦挂载就常驻，不再销毁。
  final Set<int> _visited = <int>{0};

  /// 切换动画只作用在 IndexedStack 外层，不参与子页的挂载/卸载。
  late final AnimationController _fade;

  @override
  void initState() {
    super.initState();
    _fade = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 240),
    )..value = 1.0;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) NoticeDialog.maybeShow(context);
    });
  }

  @override
  void dispose() {
    _fade.dispose();
    super.dispose();
  }

  late final List<Widget> _pages = <Widget>[
    HomePage(),
    BrowsePage(BrowseConfig(
      title: '分类',
      path: ApiPaths.vodList,
      showFilters: true,
      mode: BrowseMode.vod,
    )),
    GenericPage(GenericConfig(title: '排行榜', path: ApiPaths.vodRankAll)),
    UserPage(),
  ];

  static final List<BrandTabItem> _tabs = <BrandTabItem>[
    BrandTabItem(icon: Icons.home_outlined, activeIcon: Icons.home_rounded, label: '首页'),
    BrandTabItem(icon: Icons.grid_view_outlined, activeIcon: Icons.grid_view_rounded, label: '分类'),
    BrandTabItem(icon: Icons.leaderboard_outlined, activeIcon: Icons.leaderboard_rounded, label: '排行'),
    BrandTabItem(icon: Icons.person_outline, activeIcon: Icons.person_rounded, label: '我的'),
  ];

  void _go(int i) {
    if (i == _index) return;
    setState(() {
      _visited.add(i);
      _index = i;
    });
    // 只播一次淡入轻位移；子页面 State 由 IndexedStack 全程保留。
    _fade.forward(from: 0);
  }

  @override
  Widget build(BuildContext context) {
    context.watch<AppState>();
    context.watch<ThemeState>();
    final bool wide = MediaQuery.of(context).size.width >= 1000;

    // 四个 Tab 用 IndexedStack 常驻：切走再切回不会销毁 State，
    // 首页 / 分类 / 排行 / 我的 各自的数据、滚动位置、筛选条件全部保留。
    // 动画只包在外层，不换 Key、不重建子页。
    final List<Widget> stack = <Widget>[
      for (var i = 0; i < _pages.length; i++)
        _visited.contains(i) ? _pages[i] : const SizedBox.shrink(),
    ];
    final Animation<double> curved =
        CurvedAnimation(parent: _fade, curve: Curves.easeOutCubic);
    final Widget body = FadeTransition(
      opacity: curved,
      child: SlideTransition(
        position: Tween<Offset>(
          begin: const Offset(0, 0.012),
          end: Offset.zero,
        ).animate(curved),
        child: IndexedStack(index: _index, children: stack),
      ),
    );

    if (wide) {
      return Scaffold(
        body: AmbientBackdrop(child: Row(
          children: <Widget>[
            _SideRail(index: _index, items: _tabs, onTap: _go),
            Expanded(child: body),
          ],
        )),
      );
    }
    return Scaffold(
      body: AmbientBackdrop(child: body),
      bottomNavigationBar: GlassBottomNav(
        index: _index,
        items: _tabs,
        onTap: _go,
      ),
      drawer: _BrandDrawer(),
    );
  }
}

/// 桌面端侧栏：不是把底栏竖过来，而是有品牌区、分组标签和选中态指示。
class _SideRail extends StatelessWidget {
  _SideRail({required this.index, required this.items, required this.onTap});
  final int index;
  final List<BrandTabItem> items;
  final ValueChanged<int> onTap;

  @override
  Widget build(BuildContext context) {
    final QxGlass g = context.qx;
    return Container(
        width: 216,
        decoration: BoxDecoration(
          color: g.tintStrong,
          border: Border(right: BorderSide(color: g.border, width: 0.8)),
          boxShadow: g.panelShadow,
        ),
        child: SafeArea(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              SizedBox(height: 26),
              Padding(
                padding: EdgeInsets.symmetric(horizontal: 20),
                child: Row(
                  children: <Widget>[
                    BrandMark(size: 30, glow: false),
                    SizedBox(width: 10),
                    Expanded(
                      child: Text(AppConfig.appName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                              fontSize: UiTokens.t15,
                              fontWeight: FontWeight.w700,
                              letterSpacing: 0.2,
                              color: Brand.text)),
                    ),
                  ],
                ),
              ),
              SizedBox(height: 6),
              Padding(
                padding: EdgeInsets.symmetric(horizontal: 20),
                child: Text(AppConfig.slogan,
                    style: TextStyle(fontSize: 11, color: Brand.faint)),
              ),
              SizedBox(height: 24),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: GestureDetector(
                  onTap: () => context.push('/search'),
                  child: Container(
                    height: 44,
                    decoration: BoxDecoration(
                      color: Brand.secondaryContainer,
                      borderRadius: BorderRadius.circular(UiTokens.rMd),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: <Widget>[
                        Icon(Icons.search_rounded,
                            size: 19, color: Brand.onSecondaryContainer),
                        const SizedBox(width: 8),
                        Text('搜索影片',
                            style: TextStyle(
                                fontSize: UiTokens.t13,
                                fontWeight: FontWeight.w600,
                                color: Brand.onSecondaryContainer)),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 24),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: Text('浏览',
                    style: TextStyle(
                        fontSize: UiTokens.t11,
                        fontWeight: FontWeight.w700,
                        color: Brand.accent)),
              ),
              SizedBox(height: 8),
              for (var i = 0; i < items.length; i++)
                Padding(
                  padding: EdgeInsets.symmetric(horizontal: 10, vertical: 2),
                  child: _RailItem(
                    item: items[i],
                    active: i == index,
                    onTap: () => onTap(i),
                  ),
                ),
              Spacer(),
              Padding(
                padding: EdgeInsets.fromLTRB(20, 0, 20, 18),
                child: Row(
                  children: <Widget>[
                    GestureDetector(
                      onTap: () => context.push('/settings'),
                      child: Icon(Icons.settings_outlined,
                          size: 18, color: Brand.faint),
                    ),
                    SizedBox(width: 14),
                    GestureDetector(
                      onTap: () => context.push('/search'),
                      child: Icon(Icons.search_rounded,
                          size: 18, color: Brand.faint),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: EdgeInsets.fromLTRB(20, 0, 20, 20),
                child: Text(
                  '${Capabilities.platformLabel} · v${AppConfig.version}',
                  style: TextStyle(fontSize: 10, color: Brand.faint),
                ),
              ),
            ],
          ),
        ),
      );
  }
}

class _RailItem extends StatelessWidget {
  _RailItem({required this.item, required this.active, required this.onTap});
  final BrandTabItem item;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: UiTokens.fast,
        curve: UiTokens.ease,
        padding: const EdgeInsets.symmetric(
            horizontal: UiTokens.s3, vertical: 11),
        decoration: BoxDecoration(
          color: active ? Brand.secondaryContainer : Colors.transparent,
          borderRadius: BorderRadius.circular(UiTokens.rPill),
        ),
        child: Row(
          children: <Widget>[
            const SizedBox(width: UiTokens.s3),
            Icon(active ? item.activeIcon : item.icon,
                size: 20,
                color: active
                    ? Brand.onSecondaryContainer
                    : Brand.onSurfaceVariant),
            const SizedBox(width: UiTokens.s3),
            Text(item.label,
                style: TextStyle(
                    fontSize: UiTokens.t13,
                    fontWeight: active ? FontWeight.w600 : FontWeight.w400,
                    color: active
                        ? Brand.onSecondaryContainer
                        : Brand.onSurfaceVariant)),
          ],
        ),
      ),
    );
  }
}

class _BrandDrawer extends StatelessWidget {
  @override
  Widget build(BuildContext context) => Drawer(
        backgroundColor: Brand.surface,
        child: SafeArea(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Container(
                padding: EdgeInsets.fromLTRB(22, 30, 22, 26),
                color: Brand.surfaceContainerLow,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    BrandMark(size: 48, glow: false),
                    SizedBox(height: 16),
                    Text(AppConfig.appName,
                        style: TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.w500,
                            color: Brand.text)),
                    SizedBox(height: 5),
                    Text(AppConfig.slogan,
                        style: TextStyle(fontSize: 12, color: Brand.sub)),
                  ],
                ),
              ),
              SizedBox(height: 10),
              _DrawerTile(
                  icon: Icons.info_outline_rounded,
                  title: '关于 ${AppConfig.appName}',
                  onTap: () {
                    Navigator.of(context).pop();
                    context.push('/settings');
                  }),
              _DrawerTile(
                  icon: Icons.search_rounded,
                  title: '找片子',
                  onTap: () {
                    Navigator.of(context).pop();
                    context.push('/search');
                  }),
              Spacer(),
              Padding(
                padding: EdgeInsets.all(22),
                child: Text(
                  '${AppConfig.brandEn}  ·  v${AppConfig.version}\n${Capabilities.platformLabel} 版',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                      fontSize: 10.5, color: Brand.faint, height: 1.8),
                ),
              ),
            ],
          ),
        ),
      );
}

class _DrawerTile extends StatelessWidget {
  _DrawerTile({required this.icon, required this.title, this.onTap});
  final IconData icon;
  final String title;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => ListTile(
        leading: Icon(icon, size: 19, color: Brand.sub),
        title: Text(title,
            style: TextStyle(fontSize: 14, color: Brand.text)),
        onTap: onTap,
      );
}
