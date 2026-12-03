import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import '../core/config/app_config.dart';
import '../shared/widgets.dart';
import '../state/app_state.dart';
import '../theme.dart';
import '../shared/ui/kit.dart';

class SplashPage extends StatefulWidget {
  SplashPage({super.key});
  @override
  State<SplashPage> createState() => _SplashPageState();
}

class _SplashPageState extends State<SplashPage> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _route());
  }

  void _route() {
    final s = context.read<AppState>();
    if (s.status == BootStatus.ready) {
      context.go('/shell');
      return;
    }
    if (s.status == BootStatus.loading) {
      Future.delayed(Duration(milliseconds: 260), () {
        if (mounted) _route();
      });
    }
    // failed 时留在启动页显示品牌重试态，不跳任何配置页。
  }

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final failed = s.status == BootStatus.failed;
    return Scaffold(
      body: AmbientBackdrop(child: FadeSlideIn(
        offset: 16,
        child: Container(
        decoration: BoxDecoration(color: Brand.surfaceContainerLow),
        child: Center(
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: 32),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                BrandMark(size: 86),
                SizedBox(height: 26),
                Text(AppConfig.appName,
                    style: TextStyle(
                        fontSize: 24,
                        fontWeight: FontWeight.w500,
                        color: Brand.text)),
                SizedBox(height: 8),
                Text(AppConfig.brandEn,
                    style: TextStyle(
                        fontSize: 10.5, color: Brand.faint)),
                SizedBox(height: 10),
                Text(AppConfig.slogan,
                    style: TextStyle(fontSize: 13, color: Brand.sub)),
                SizedBox(height: 44),
                if (!failed)
                  SizedBox(
                    width: 26,
                    height: 26,
                    child: CircularProgressIndicator(
                        strokeWidth: 2.4, color: Brand.gold),
                  )
                else ...<Widget>[
                  Text('内容暂时加载不出来',
                      style: TextStyle(fontSize: 14, color: Brand.text)),
                  SizedBox(height: 6),
                  Text('检查一下网络，稍后再试',
                      style: TextStyle(fontSize: 12, color: Brand.faint)),
                  SizedBox(height: 22),
                  SoftButton(
                    label: '重新加载',
                    icon: Icons.refresh_rounded,
                    onTap: () async {
                      await context.read<AppState>().retry();
                      if (mounted) _route();
                    },
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
      )),
    );
  }
}
