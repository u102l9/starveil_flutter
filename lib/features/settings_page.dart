import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import '../core/config/app_config.dart';
import '../core/config/app_prefs.dart';
import '../core/network/api_paths.dart';
import '../core/network/update_checker.dart';
import '../core/platform/capabilities.dart';
import '../shared/widgets.dart';
import '../state/app_state.dart';
import '../shared/ui/adaptive.dart';
import '../shared/ui/kit.dart';
import '../theme.dart';
import 'generic_page.dart';
import 'notice_dialog.dart';

/// 设置页。独立版不提供、也不展示任何服务器配置。
class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key});
  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  bool _checking = false;

  Future<void> _checkUpdate() async {
    if (_checking) return;
    setState(() => _checking = true);
    final api = context.read<AppState>().api;
    final info = api == null ? null : await UpdateChecker.check(api);
    if (!mounted) return;
    setState(() => _checking = false);
    if (info == null) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('已是最新版本')));
      return;
    }
    await showDialog<void>(
      context: context,
      builder: (BuildContext c) => AlertDialog(
        title: const Text('发现新版本'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text('v${info.name.isEmpty ? info.code : info.name}'),
            if (info.changelog.trim().isNotEmpty) ...<Widget>[
              const SizedBox(height: 12),
              Text(info.changelog.trim()),
            ],
          ],
        ),
        actions: <Widget>[
          TextButton(onPressed: () => Navigator.of(c).pop(), child: const Text('稍后再说')),
          TextButton(
            onPressed: () async {
              Navigator.of(c).pop();
              final bool ok = await UpdateChecker.open(info);
              if (!ok && mounted) {
                ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('暂时打不开下载地址')));
              }
            },
            child: const Text('立即更新'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final AppState state = context.watch<AppState>();
    final ThemeState theme = context.watch<ThemeState>();
    final double pad = Adaptive.gutter(MediaQuery.of(context).size.width);

    return Scaffold(
      appBar: AppBar(
        title: const Text('设置'),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_rounded, size: 24),
          onPressed: () => Navigator.of(context).maybePop(),
        ),
      ),
      body: AmbientBackdrop(
        child: ListView(
          key: const PageStorageKey<String>('settings_list'),
          padding: EdgeInsets.fromLTRB(pad, UiTokens.s4, pad, UiTokens.s8),
          children: <Widget>[
            // 分组列表 + 右侧当前值，不套卡片。
            _GroupLabel('外观'),
            _Tile(
              icon: Icons.brightness_6_outlined,
              title: '主题',
              trailing: Text(_themeLabel(theme.mode),
                  style: TextStyle(
                      fontSize: UiTokens.t12,
                      color: Theme.of(context).colorScheme.onSurfaceVariant)),
              onTap: () => _pickTheme(context, theme),
            ),
            _GroupLabel('播放与缓存'),
            _Tile(icon: Icons.system_update_rounded, title: _checking ? '正在检查…' : '检查更新', onTap: _checking ? null : _checkUpdate),
            _Tile(
              icon: Icons.delete_outline_rounded,
              title: '清除搜索历史',
              onTap: () async {
                await AppPrefs.clearSearch();
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('搜索历史已清除')));
                }
              },
            ),
            _NoticeTile(),
            _Tile(icon: Icons.campaign_outlined, title: '查看当前公告', onTap: () => NoticeDialog.showNow(context)),
            _Tile(
              icon: Icons.notifications_active_outlined,
              title: '重新显示已隐藏的公告',
              onTap: () async {
                await AppPrefs.clearMutedNotices();
                await AppPrefs.setNoticesEnabled(true);
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('公告提醒已恢复')));
                }
              },
            ),
            _GroupLabel('关于'),
            _Tile(icon: Icons.description_outlined, title: '用户协议', onTap: () => context.push('/legal', extra: 'agreement')),
            _Tile(icon: Icons.privacy_tip_outlined, title: '隐私政策', onTap: () => context.push('/legal', extra: 'privacy')),
            _Tile(
              icon: Icons.chat_bubble_outline_rounded,
              title: '意见反馈',
              onTap: () => context.push('/generic', extra: GenericConfig(title: '留言反馈', path: ApiPaths.feedback)),
            ),
            if (state.contactEmail.isNotEmpty)
              _Tile(
                  icon: Icons.mail_outline_rounded,
                  title: '联系我们',
                  trailing: Text(state.contactEmail,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                          fontSize: UiTokens.t12,
                          color: Theme.of(context).colorScheme.onSurfaceVariant))),
            _Tile(
                icon: Icons.info_outline_rounded,
                title: '版本',
                trailing: Text('v${AppConfig.version} (${AppConfig.buildNumber})',
                    style: TextStyle(
                        fontSize: UiTokens.t12,
                        color: Theme.of(context).colorScheme.onSurfaceVariant))),
            const SizedBox(height: UiTokens.s6),
            Center(
              child: Text(
                '${AppConfig.copyright}\n${Capabilities.platformLabel} 客户端 · v${AppConfig.version} (${AppConfig.buildNumber})',
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
          ],
        ),
      ),
    );
  }

  static String _themeLabel(ThemeModePref m) => switch (m) {
        ThemeModePref.system => '跟随系统',
        ThemeModePref.light => '浅色',
        ThemeModePref.dark => '深色',
      };

  Future<void> _pickTheme(BuildContext context, ThemeState theme) async {
    final ThemeModePref? picked = await showModalBottomSheet<ThemeModePref>(
      context: context,
      builder: (BuildContext c) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            for (final ThemeModePref m in ThemeModePref.values)
              ListTile(
                title: Text(_themeLabel(m)),
                trailing: theme.mode == m
                    ? Icon(Icons.check_rounded,
                        size: 20, color: Theme.of(c).colorScheme.primary)
                    : null,
                onTap: () => Navigator.of(c).pop(m),
              ),
          ],
        ),
      ),
    );
    if (picked != null) await theme.setMode(picked);
  }
}

class _GroupLabel extends StatelessWidget {
  const _GroupLabel(this.label);
  final String label;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(
            UiTokens.s1, UiTokens.s6, UiTokens.s1, UiTokens.s2),
        child: Text(label,
            style: TextStyle(
                fontSize: UiTokens.t12,
                fontWeight: FontWeight.w500,
                color: Theme.of(context).colorScheme.onSurfaceVariant)),
      );
}

class _Tile extends StatelessWidget {
  const _Tile({required this.icon, required this.title, this.onTap, this.trailing});
  final IconData icon;
  final String title;
  final VoidCallback? onTap;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      leading: Icon(icon, size: 24),
      title: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
      minVerticalPadding: UiTokens.s3,
      contentPadding: const EdgeInsets.symmetric(
          horizontal: UiTokens.s2, vertical: UiTokens.s1),
      trailing: trailing ?? (onTap != null ? const Icon(Icons.chevron_right_rounded, size: 20) : null),
      onTap: onTap,
    );
  }
}

/// 兼容旧入口：独立版没有服务器设置页。
class ServerSettingsPage extends StatelessWidget {
  const ServerSettingsPage({super.key});
  @override
  Widget build(BuildContext context) => const SettingsPage();
}

class _NoticeTile extends StatefulWidget {
  @override
  State<_NoticeTile> createState() => _NoticeTileState();
}

class _NoticeTileState extends State<_NoticeTile> {
  bool _on = true;

  @override
  void initState() {
    super.initState();
    AppPrefs.noticesEnabled().then((bool v) {
      if (mounted) setState(() => _on = v);
    });
  }

  @override
  Widget build(BuildContext context) {
    return SwitchListTile(
      secondary: const Icon(Icons.notifications_none_rounded, size: 24),
      title: const Text('接收公告'),
      value: _on,
      onChanged: (bool v) async {
        setState(() => _on = v);
        await AppPrefs.setNoticesEnabled(v);
      },
    );
  }
}
