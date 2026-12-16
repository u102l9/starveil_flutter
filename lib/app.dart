import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import 'core/config/app_config.dart';
import 'core/share/share_navigator.dart';
import 'features/command_page.dart';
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
import 'core/platform/capabilities.dart';
import 'shared/ui/kit.dart';
import 'theme.dart';

/// 路由切换：只给真正有状态变化的地方 180ms ease-out 0.98 + opacity，
/// 不做整页淡入 / 不做 scale(0) / 不加位移。
CustomTransitionPage<void> _transition(GoRouterState st, Widget child) =>
    CustomTransitionPage<void>(
      key: st.pageKey,
      child: child,
      transitionDuration: UiTokens.normal,
      reverseTransitionDuration: UiTokens.fast,
      transitionsBuilder: (
        BuildContext c,
        Animation<double> a,
        Animation<double> secondary,
        Widget page,
      ) {
        final Animation<double> curved =
            CurvedAnimation(parent: a, curve: Curves.easeOut);
        return FadeTransition(
          opacity: Tween<double>(begin: 0.6, end: 1.0).animate(curved),
          child: ScaleTransition(
            scale: Tween<double>(begin: 0.98, end: 1.0).animate(curved),
            child: page,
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
          // 唯一的影片播放入口（桌面 / 安卓共用）：线路与剧集切换、
          // 影片播放的唯一入口：线路与剧集切换、影片信息都在页内面板里。
          path: '/player',
          pageBuilder: (_, GoRouterState s) {
            final Map<String, dynamic> m =
                (s.extra as Map?)?.cast<String, dynamic>() ??
                    <String, dynamic>{};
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
      builder: (BuildContext c, Widget? child) => ScrollConfiguration(
        // Windows 端列表常驻可拖拽滚动条；安卓保持系统默认行为。
        behavior: Capabilities.isDesktop
            ? const DesktopScrollBehavior()
            : const MaterialScrollBehavior(),
        child: CallbackShortcuts(
          bindings: <ShortcutActivator, VoidCallback>{
            const SingleActivator(LogicalKeyboardKey.escape): () {
              try {
                if (_router.canPop()) _router.pop();
              } catch (_) {}
            },
          },
          child: Focus(autofocus: true, child: child ?? const SizedBox.shrink()),
        ),
      ),
    );
  }
}

/// 桌面滚动行为：常驻、可拖拽的滚动条，不额外引入第三方包。
class DesktopScrollBehavior extends MaterialScrollBehavior {
  const DesktopScrollBehavior();

  @override
  Widget buildScrollbar(
    BuildContext context,
    Widget child,
    ScrollableDetails details,
  ) =>
      Scrollbar(
        controller: details.controller,
        thumbVisibility: true,
        interactive: true,
        thickness: 8,
        radius: const Radius.circular(UiTokens.rXs),
        child: child,
      );
}
