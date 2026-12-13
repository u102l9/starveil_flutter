import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import '../core/platform/capabilities.dart';
import '../core/share/share_code.dart';
import '../core/share/share_navigator.dart';
import '../state/app_state.dart';

/// 开屏：只展示品牌开屏图，按数据就绪情况进首页。
///
/// - 后台预加载已拿到数据：最短展示 1.5s 后直接进首页；
/// - 没拿到数据：最长等 6s，到点直接进首页（有旧缓存用旧缓存，
///   无缓存由首页首次加载动画继续等，加载任务始终在后台跑）。
///
/// 开屏本身没有加载圈 / 失败重试样式，也不阻塞后台预加载。
class SplashPage extends StatefulWidget {
  const SplashPage({super.key});
  @override
  State<SplashPage> createState() => _SplashPageState();
}

class _SplashPageState extends State<SplashPage> {
  /// 数据就绪时的品牌图展示时长。
  static const Duration _minDisplay = Duration(milliseconds: 1500);
  /// 数据没就绪时的最长开屏时间，从首帧算起。
  static const Duration _maxWait = Duration(seconds: 6);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _enter());
  }

  Future<void> _enter() async {
    final DateTime start = DateTime.now();
    await Future<void>.delayed(_minDisplay);
    while (mounted && DateTime.now().difference(start) < _maxWait) {
      if (context.read<AppState>().preloadDone) break;
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
    if (!mounted) return;
    // 口令 / 二维码 / 外部拉起带来的目标页：开屏结束后直接进指定页面
    final dynamic target = context.read<AppState>().takePendingShare();
    if (target != null) {
      ShareNavigator.openTarget(context, target as ShareTarget);
    } else {
      context.go('/shell');
    }
  }

  @override
  Widget build(BuildContext context) {
    // 双端各用自己比例的开屏图：安卓是 1440x3200 竖版 QHD，
    // Windows exe 用按同一套品牌视觉重排的 1920x1080 横版，
    // 避免宽窗口下把安卓竖图拉爆 / 裁掉主体。
    final String asset = Capabilities.isWindows
        ? 'assets/splash/splash_windows.png'
        : 'assets/splash/splash.png';
    // Image.asset 不是 const 构造函数，外层不能用 const（dart analyze:
    // const_with_non_const），只把颜色常量单独 const 化。
    return Scaffold(
      backgroundColor: const Color(0xFFEFE7D8), // 图标底色，避免首帧闪白
      body: SizedBox.expand(
        child: Image.asset(
          asset,
          fit: BoxFit.cover,
          filterQuality: FilterQuality.low, // 大图优先解码速度
        ),
      ),
    );
  }
}
