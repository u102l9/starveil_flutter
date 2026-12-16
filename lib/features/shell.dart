import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../core/config/app_config.dart';
import '../core/network/api_paths.dart';
import '../shared/ui/adaptive.dart';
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
  /// 宽档侧栏折叠状态（纯 UI 状态，不影响数据）。
  bool _collapsed = false;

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
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints box) {
        final double w = box.maxWidth;
        final List<Widget> stack = <Widget>[
          for (var i = 0; i < _pages.length; i++)
            _visited.contains(i) ? _pages[i] : const SizedBox.shrink(),
        ];
        final Widget content = IndexedStack(index: _index, children: stack);
        // 三档：紧凑底栏 / 中等 NavigationRail / 宽档可折叠侧栏。
        if (Adaptive.isCompact(w)) return _compactShell(content);
        if (Adaptive.isMedium(w)) return _railShell(content);
        return _wideShell(content);
      },
    );
  }

  /// 紧凑档：底部导航 4 项，SafeArea 交给 NavigationBar 自身处理。
  Widget _compactShell(Widget content) => Scaffold(
        body: AmbientBackdrop(child: content),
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

  /// 中等档：NavigationRail，图标 24、无 tonal 指示块。
  Widget _railShell(Widget content) => Scaffold(
        body: Row(
          children: <Widget>[
            SafeArea(
              right: false,
              child: NavigationRail(
                selectedIndex: _index,
                onDestinationSelected: _go,
                labelType: NavigationRailLabelType.all,
                minWidth: 72,
                groupAlignment: 0,
                destinations: const <NavigationRailDestination>[
                  NavigationRailDestination(
                    icon: Icon(Icons.home_outlined, size: 24),
                    selectedIcon: Icon(Icons.home_rounded, size: 24),
                    label: Text('首页'),
                  ),
                  NavigationRailDestination(
                    icon: Icon(Icons.grid_view_outlined, size: 24),
                    selectedIcon: Icon(Icons.grid_view_rounded, size: 24),
                    label: Text('分类'),
                  ),
                  NavigationRailDestination(
                    icon: Icon(Icons.leaderboard_outlined, size: 24),
                    selectedIcon: Icon(Icons.leaderboard_rounded, size: 24),
                    label: Text('排行'),
                  ),
                  NavigationRailDestination(
                    icon: Icon(Icons.person_outline, size: 24),
                    selectedIcon: Icon(Icons.person_rounded, size: 24),
                    label: Text('我的'),
                  ),
                ],
              ),
            ),
            const VerticalDivider(width: 1),
            Expanded(child: AmbientBackdrop(child: content)),
          ],
        ),
      );

  /// 宽档：可折叠侧边栏，纯色明度差，不发光不描边。
  Widget _wideShell(Widget content) {
    final QxGlass g = context.qx;
    final ColorScheme scheme = Theme.of(context).colorScheme;
    const List<IconData> icons = <IconData>[
      Icons.home_outlined,
      Icons.grid_view_outlined,
      Icons.leaderboard_outlined,
      Icons.person_outline,
    ];
    const List<IconData> activeIcons = <IconData>[
      Icons.home_rounded,
      Icons.grid_view_rounded,
      Icons.leaderboard_rounded,
      Icons.person_rounded,
    ];
    const List<String> labels = <String>['首页', '分类', '排行', '我的'];
    return Scaffold(
      body: Row(
        children: <Widget>[
          SafeArea(
            right: false,
            child: AnimatedContainer(
              duration: UiTokens.normal,
              curve: UiTokens.ease,
              width: _collapsed ? 72 : 208,
              color: g.tintStrong,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  SizedBox(
                    height: 64,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: UiTokens.s4),
                      child: Row(
                        children: <Widget>[
                          if (!_collapsed)
                            Expanded(
                              child: Text(AppConfig.appName,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                      fontSize: UiTokens.t16,
                                      fontWeight: FontWeight.w600,
                                      color: scheme.onSurface)),
                            ),
                          IconButton(
                            icon: Icon(
                                _collapsed
                                    ? Icons.menu_rounded
                                    : Icons.menu_open_rounded,
                                size: 24),
                            constraints: const BoxConstraints(
                                minWidth: 44, minHeight: 44),
                            onPressed: () =>
                                setState(() => _collapsed = !_collapsed),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: UiTokens.s2),
                  for (int i = 0; i < labels.length; i++)
                    Padding(
                      padding: const EdgeInsets.symmetric(
                          horizontal: UiTokens.s2, vertical: UiTokens.s1),
                      child: Material(
                        color: i == _index
                            ? scheme.surfaceContainerHigh
                            : Colors.transparent,
                        borderRadius:
                            BorderRadius.circular(UiTokens.rXs),
                        child: InkWell(
                          borderRadius:
                              BorderRadius.circular(UiTokens.rXs),
                          onTap: () => _go(i),
                          child: SizedBox(
                            height: 44,
                            child: Row(
                              children: <Widget>[
                                const SizedBox(width: UiTokens.s3),
                                Icon(
                                  i == _index ? activeIcons[i] : icons[i],
                                  size: 24,
                                  color: i == _index
                                      ? scheme.primary
                                      : scheme.onSurfaceVariant,
                                ),
                                if (!_collapsed) ...<Widget>[
                                  const SizedBox(width: UiTokens.s4),
                                  Expanded(
                                    child: Text(labels[i],
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                            fontSize: UiTokens.t14,
                                            color: i == _index
                                                ? scheme.onSurface
                                                : scheme.onSurfaceVariant)),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
          // 细分隔线只做明度差，没有阴影与发光边框（g.panelShadow 恒为空）。
          Container(width: 1, color: g.border),
          Expanded(child: AmbientBackdrop(child: content)),
        ],
      ),
    );
  }
}
