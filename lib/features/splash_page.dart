import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import '../core/config/app_config.dart';
import '../state/app_state.dart';
import '../shared/ui/kit.dart';
import '../theme.dart';

class SplashPage extends StatefulWidget {
  const SplashPage({super.key});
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
      Future.delayed(const Duration(milliseconds: 260), () {
        if (mounted) _route();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final bool failed = s.status == BootStatus.failed;
    final ColorScheme scheme = Theme.of(context).colorScheme;
    return Scaffold(
      body: AmbientBackdrop(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: Spacing.xl),
            child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Container(
                width: 84,
                height: 84,
                decoration: BoxDecoration(
                  color: scheme.primary,
                  borderRadius: BorderRadius.circular(22),
                ),
                child: Icon(Icons.play_arrow_rounded, size: 48, color: scheme.onPrimary),
              ),
              const SizedBox(height: Spacing.xl),
              Text(
                AppConfig.appName,
                style: TextStyle(fontSize: 24, fontWeight: FontWeight.w600, color: scheme.onSurface),
              ),
              const SizedBox(height: 8),
              Text(
                AppConfig.slogan,
                style: TextStyle(fontSize: 13, color: scheme.onSurfaceVariant),
              ),
              const SizedBox(height: Spacing.xxl),
              if (!failed)
                const SizedBox(width: 26, height: 26, child: CircularProgressIndicator(strokeWidth: 2.4))
              else ...<Widget>[
                Text('内容暂时加载不出来', style: TextStyle(fontSize: 14, color: scheme.onSurface)),
                const SizedBox(height: 6),
                Text('检查一下网络，稍后再试', style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant)),
                const SizedBox(height: Spacing.lg),
                OutlinedButton.icon(
                  onPressed: () async {
                    await context.read<AppState>().retry();
                    if (mounted) _route();
                  },
                  icon: const Icon(Icons.refresh_rounded),
                  label: const Text('重新加载'),
                ),
              ],
            ],
          ),
        ),
      ),
      ),
    );
  }
}
