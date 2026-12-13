import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../core/config/app_config.dart';
import '../core/network/api_paths.dart';
import '../shared/ui/kit.dart';
import '../state/app_state.dart';
import 'browse_page.dart';
import 'generic_page.dart';
import 'home_page.dart';
import 'notice_dialog.dart';
import 'user_page.dart';

/// 应用外壳：四个主 Tab，移动端底部导航栏，桌面端侧栏。
class AppShell extends StatefulWidget {
  const AppShell({super.key});
  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  int _index = 0;

  /// 已访问过的 Tab：首次切到才挂载，避免一进 App 就拉全部数据；挂载后常驻。
  final Set<int> _visited = <int>{0};

  late final List<Widget> _pages = <Widget>[
    const HomePage(),
    BrowsePage(
      BrowseConfig(
        title: '分类',
        path: ApiPaths.vodList,
        showFilters: true,
        mode: BrowseMode.vod,
        cacheKey: 'browse',
      ),
    ),
    GenericPage(GenericConfig(
        title: '排行榜', path: ApiPaths.vodRankAll, cacheKey: 'rank')),
    const UserPage(),
  ];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) NoticeDialog.maybeShow(context);
    });
  }

  void _go(int i) {
    if (i == _index) return;
    setState(() {
      _visited.add(i);
      _index = i;
    });
  }

  @override
  Widget build(BuildContext context) {
    context.watch<AppState>();
    final bool wide = MediaQuery.of(context).size.width >= 1000;
    final List<Widget> stack = <Widget>[
      for (var i = 0; i < _pages.length; i++)
        _visited.contains(i) ? _pages[i] : const SizedBox.shrink(),
    ];

    if (wide) {
      final QxGlass g = context.qx;
      return Scaffold(
        body: Row(
          children: <Widget>[
            Container(
              decoration: BoxDecoration(
                color: g.tintStrong,
                border: Border(right: BorderSide(color: g.border, width: 0.8)),
                boxShadow: g.panelShadow,
              ),
              child: NavigationRail(
                selectedIndex: _index,
                onDestinationSelected: _go,
                labelType: NavigationRailLabelType.all,
                leading: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  child: Text(
                    AppConfig.appName,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                destinations: const <NavigationRailDestination>[
                NavigationRailDestination(
                  icon: Icon(Icons.home_outlined),
                  selectedIcon: Icon(Icons.home_rounded),
                  label: Text('首页'),
                ),
                NavigationRailDestination(
                  icon: Icon(Icons.grid_view_outlined),
                  selectedIcon: Icon(Icons.grid_view_rounded),
                  label: Text('分类'),
                ),
                NavigationRailDestination(
                  icon: Icon(Icons.leaderboard_outlined),
                  selectedIcon: Icon(Icons.leaderboard_rounded),
                  label: Text('排行'),
                ),
                NavigationRailDestination(
                  icon: Icon(Icons.person_outline),
                  selectedIcon: Icon(Icons.person_rounded),
                  label: Text('我的'),
                ),
              ],
              ),
            ),
            const VerticalDivider(width: 1),
            Expanded(child: IndexedStack(index: _index, children: stack)),
          ],
        ),
      );
    }
    return Scaffold(
      body: AmbientBackdrop(child: IndexedStack(index: _index, children: stack)),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _index,
        onDestinationSelected: _go,
        destinations: const <NavigationDestination>[
          NavigationDestination(
            icon: Icon(Icons.home_outlined),
            selectedIcon: Icon(Icons.home_rounded),
            label: '首页',
          ),
          NavigationDestination(
            icon: Icon(Icons.grid_view_outlined),
            selectedIcon: Icon(Icons.grid_view_rounded),
            label: '分类',
          ),
          NavigationDestination(
            icon: Icon(Icons.leaderboard_outlined),
            selectedIcon: Icon(Icons.leaderboard_rounded),
            label: '排行',
          ),
          NavigationDestination(
            icon: Icon(Icons.person_outline),
            selectedIcon: Icon(Icons.person_rounded),
            label: '我的',
          ),
        ],
      ),
    );
  }
}
