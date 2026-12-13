import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import 'core/config/app_config.dart';
import 'core/share/share_navigator.dart';
import 'core/platform/capabilities.dart';
import 'features/command_page.dart';
import 'features/detail_page.dart';
import 'features/feedback_page.dart';
import 'features/urge_page.dart';
import 'features/generic_page.dart';
import 'features/login_page.dart';
import 'features/legal_page.dart';
import 'features/my_library_page.dart';
import 'features/player_page.dart';
import 'features/scan_page.dart';
import 'features/search_page.dart';
import 'features/settings_page.dart';
import 'features/shell.dart';
import 'features/task_page.dart';
import 'features/watch_together/watch_hub_page.dart';
import 'features/watch_together/watch_room_page.dart';
import 'features/splash_page.dart';
import 'theme.dart';

/// 页面切换：淡入 + 极轻的位移，260ms。
/// 不用「弹跳 / 缩放 / 旋转」这类一眼模板的动效，只做空间关系的提示。
CustomTransitionPage<void> _transition(GoRouterState s, Widget child) =>
    CustomTransitionPage<void>(
      key: s.pageKey,
      child: child,
      transitionDuration: Duration(milliseconds: 260),
      reverseTransitionDuration: Duration(milliseconds: 200),
      transitionsBuilder: (
        BuildContext c,
        Animation<double> a,
        Animation<double> secondary,
        Widget page,
      ) {
        final Animation<double> curved =
            CurvedAnimation(parent: a, curve: Curves.easeOutCubic);
        return FadeTransition(
          opacity: curved,
          child: SlideTransition(
            position: Tween<Offset>(
              begin: Offset(0.035, 0.018),
              end: Offset.zero,
            ).animate(curved),
            child: FadeTransition(
              // 上一层页面轻微退淡，避免两页叠在一起时发灰
              opacity: Tween<double>(begin: 1.0, end: 0.86)
                  .animate(CurvedAnimation(
                      parent: secondary, curve: Curves.easeOutCubic)),
              child: page,
            ),
          ),
        );
      },
    );

GoRouter _buildRouter() => GoRouter(
      initialLocation: '/splash',
      routes: <RouteBase>[
        GoRoute(
          path: '/splash',
          pageBuilder: (_, GoRouterState s) =>
              _transition(s, SplashPage()),
        ),
        GoRoute(
          path: '/shell',
          pageBuilder: (_, GoRouterState s) =>
              _transition(s, AppShell()),
        ),
        GoRoute(
          path: '/settings',
          pageBuilder: (_, GoRouterState s) =>
              _transition(s, SettingsPage()),
        ),
        GoRoute(
          path: '/search',
          pageBuilder: (_, GoRouterState s) =>
              _transition(s, SearchPage()),
        ),
        GoRoute(
          path: '/login',
          pageBuilder: (_, GoRouterState s) =>
              _transition(s, LoginPage()),
        ),
        GoRoute(
          path: '/legal',
          pageBuilder: (_, GoRouterState s) => _transition(
              s, LegalPage(type: (s.extra ?? 'agreement').toString())),
        ),
        GoRoute(
          path: '/detail/:id',
          pageBuilder: (_, GoRouterState s) => _transition(
              s,
              DetailPage(
                  id: int.tryParse(s.pathParameters['id'] ?? '0') ?? 0)),
        ),
        GoRoute(
          path: '/generic',
          pageBuilder: (_, GoRouterState s) =>
              _transition(s, GenericPage(s.extra as GenericConfig)),
        ),
        GoRoute(
          path: '/my/favs',
          pageBuilder: (_, GoRouterState s) => _transition(s, MyFavsPage()),
        ),
        GoRoute(
          path: '/my/history',
          pageBuilder: (_, GoRouterState s) => _transition(s, MyHistoryPage()),
        ),
        GoRoute(
          path: '/feedback',
          pageBuilder: (_, GoRouterState s) => _transition(s, FeedbackPage()),
        ),
        GoRoute(
          path: '/urge',
          pageBuilder: (_, GoRouterState s) {
            final Map<String, dynamic> m =
                (s.extra as Map?)?.cast<String, dynamic>() ??
                    <String, dynamic>{};
            return _transition(
              s,
              UrgePage(
                vodId: m['vodId'] is int ? m['vodId'] as int : 0,
                vodName: (m['vodName'] ?? '').toString(),
              ),
            );
          },
        ),
        GoRoute(
          path: '/watch',
          pageBuilder: (_, GoRouterState s) =>
              _transition(s, WatchHubPage()),
        ),
        GoRoute(
          path: '/task',
          pageBuilder: (_, GoRouterState s) => _transition(s, TaskPage()),
        ),
        GoRoute(
          // 口令页：安卓 / Windows 都能粘贴分享口令进入指定页面
          path: '/command',
          pageBuilder: (_, GoRouterState s) => _transition(s, CommandPage()),
        ),
        GoRoute(
          // 软件内扫码：仅安卓入口，Windows 不显示
          path: '/scan',
          pageBuilder: (_, GoRouterState s) => _transition(s, ScanPage()),
        ),
        GoRoute(
          path: '/watch/room',
          pageBuilder: (_, GoRouterState s) =>
              _transition(s, WatchRoomPage()),
        ),
        GoRoute(
          // 遗留的「直接播放」入口：仓库里已经没有任何地方 push 到这里，
          // 但桌面端从旧版本 / 外部链接误入时会只看到一块光秃秃的播放器。
          // 桌面端一律落到详情页（自带播放器 + 影片信息 + 播放源 + 猜你喜欢）。
          path: '/player',
          pageBuilder: (_, GoRouterState s) {
            final Map<String, dynamic> m =
                (s.extra as Map?)?.cast<String, dynamic>() ??
                    <String, dynamic>{};
            final int legacyVodId = m['vodId'] is int ? m['vodId'] as int : 0;
            if (Capabilities.isDesktop && legacyVodId > 0) {
              return _transition(s, DetailPage(id: legacyVodId));
            }
            return _transition(
              s,
              PlayerPage(
                url: (m['url'] ?? '').toString(),
                title: (m['title'] ?? '播放').toString(),
                vodId: m['vodId'] is int ? m['vodId'] as int : 0,
                sid: m['sid'] is int ? m['sid'] as int : 1,
                nid: m['nid'] is int ? m['nid'] as int : 1,
                sourceKey: (m['sourceKey'] ?? '').toString(),
                sourceName: (m['sourceName'] ?? '').toString(),
                mode: (m['mode'] ?? 'direct').toString(),
                ua: (m['ua'] ?? '').toString(),
                parseApi: (m['parseApi'] ?? '').toString(),
              ),
            );
          },
        ),
      ],
    );

class QixingApp extends StatefulWidget {
  const QixingApp({super.key});

  @override
  State<QixingApp> createState() => _QixingAppState();
}

class _QixingAppState extends State<QixingApp> with WidgetsBindingObserver {
  final GoRouter _router = _buildRouter();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // 冷启动：只查外部拉起的链接，不读取剪贴板；
    // 口令统一由「我的 → 口令」页手动粘贴使用。结果挂到 AppState，
    // 由开屏结束后消费，避免被 splash 的 go('/shell') 覆盖。
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) ShareNavigator.captureExternal(context);
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && mounted) {
      // 回前台 / 被新 intent 拉起：再查一次 intent
      ShareNavigator.captureExternal(context);
    }
  }

  @override
  void didChangePlatformBrightness() {
    // 跟随系统时立刻换色板；回调在 build 之外，notify 安全。
    if (!mounted) return;
    context.read<ThemeState>().syncPlatform(
        WidgetsBinding.instance.platformDispatcher.platformBrightness);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // 外观变化重建整个 MaterialApp。
    final ThemeState theme = context.watch<ThemeState>();
    final Brightness b = effectiveBrightness(theme.mode, theme.platform);
    return MaterialApp.router(
      title: AppConfig.appName,
      debugShowCheckedModeBanner: false,
      theme: buildAppTheme(b),
      routerConfig: _router,
      // 桌面端没有物理返回键：Escape 一律回上一页。
      // 用 GoRouter 自己的 pop，根路由时静默忽略，不会误退出 App。
      builder: (BuildContext c, Widget? child) => CallbackShortcuts(
        bindings: <ShortcutActivator, VoidCallback>{
          const SingleActivator(LogicalKeyboardKey.escape): () {
            try {
              if (_router.canPop()) _router.pop();
            } catch (_) {}
          },
        },
        child: Focus(autofocus: true, child: child ?? const SizedBox.shrink()),
      ),
    );
  }
}
