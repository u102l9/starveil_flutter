import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import '../core/config/app_config.dart';
import '../core/network/api_paths.dart';
import '../core/network/api_response.dart';
import '../models/entities.dart';
import '../shared/avatar_image.dart';
import '../shared/widgets.dart';
import '../state/app_state.dart';
import '../shared/ui/kit.dart';
import '../theme.dart';
import 'generic_page.dart';

/// 「我的」：身份卡 + 常用入口。
class UserPage extends StatelessWidget {
  const UserPage({super.key});

  @override
  Widget build(BuildContext context) {
    final AppState state = context.watch<AppState>();
    final api = state.api;
    return Scaffold(
      appBar: AppBar(title: const Text('我的')),
      body: AmbientBackdrop(
        child: api == null
            ? const ErrorState('未连接服务器')
            : AsyncList<ApiEnvelope>(
                reloadKey: state.authVersion,
                loader: () => _safeUser(api),
                builder: (BuildContext c, ApiEnvelope env) => _Menu(env: env, state: state),
              ),
      ),
    );
  }

  static Future<ApiEnvelope> _safeUser(dynamic api) async {
    try {
      return await api.userInfo();
    } catch (_) {
      return ApiEnvelope(<String, dynamic>{'code': 401, 'msg': '', 'data': null}, 200);
    }
  }
}

class _Menu extends StatelessWidget {
  const _Menu({required this.env, required this.state});
  final ApiEnvelope env;
  final AppState state;

  @override
  Widget build(BuildContext context) {
    final UserInfo user = UserInfo.fromJson(asMap(env.payload));
    return ListView(
      padding: const EdgeInsets.all(Spacing.lg),
      children: <Widget>[
        _ProfileCard(user: user, origin: state.origin),
        const SizedBox(height: Spacing.lg),
        _GroupCard(
          children: <Widget>[
            _Entry(icon: Icons.favorite_border_rounded, title: '我的收藏', onTap: () => context.push('/my/favs')),
            _Entry(icon: Icons.history_rounded, title: '观看历史', onTap: () => context.push('/my/history')),
          ],
        ),
        const SizedBox(height: Spacing.lg),
        _GroupCard(
          children: <Widget>[
            _Entry(icon: Icons.notifications_none_rounded, title: '消息中心', onTap: () => context.push('/generic', extra: GenericConfig(title: '消息中心', path: ApiPaths.messages))),
            _Entry(icon: Icons.task_alt_rounded, title: '签到任务', route: '/task'),
            _Entry(icon: Icons.groups_outlined, title: '一起看', onTap: () => context.push('/watch')),
            _Entry(icon: Icons.key_outlined, title: '口令', route: '/command'),
            _Entry(icon: Icons.chat_bubble_outline_rounded, title: '留言反馈', onTap: () => context.push('/feedback')),
            _Entry(icon: Icons.alarm_outlined, title: '催更', onTap: () => context.push('/urge')),
            _Entry(icon: Icons.settings_outlined, title: '设置', onTap: () => context.push('/settings')),
          ],
        ),
        if (user.isLogin) ...<Widget>[
          const SizedBox(height: Spacing.lg),
          OutlinedButton.icon(
            onPressed: () async {
              await state.logout();
              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('已退出登录')));
              }
            },
            icon: const Icon(Icons.logout_rounded),
            label: const Text('退出登录'),
          ),
        ],
        const SizedBox(height: Spacing.xl),
        Center(
          child: Text(
            '${AppConfig.brandEn}  ·  v${AppConfig.version}',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ),
      ],
    );
  }
}

class _ProfileCard extends StatelessWidget {
  const _ProfileCard({required this.user, required this.origin});
  final UserInfo user;
  final String origin;

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(Spacing.lg),
        child: Row(
          children: <Widget>[
            CircleAvatar(
              radius: 28,
              backgroundColor: scheme.secondaryContainer,
              child: user.portrait.isEmpty
                  ? Icon(Icons.person_rounded, size: 30, color: scheme.onSecondaryContainer)
                  : ClipOval(
                      child: AvatarImage(
                        url: resolveImage(user.portrait, origin),
                        size: 56,
                        placeholder: Icon(Icons.person_rounded, size: 30, color: scheme.onSecondaryContainer),
                      ),
                    ),
            ),
            const SizedBox(width: Spacing.lg),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    user.isLogin ? user.nick : '未登录',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600, color: scheme.onSurface),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    user.isLogin ? '${user.groupName} · ${user.points} 积分' : '登录后可收藏、签到、同步历史',
                    style: TextStyle(fontSize: 13, color: scheme.onSurfaceVariant),
                  ),
                ],
              ),
            ),
            if (!user.isLogin)
              FilledButton(
                onPressed: () => context.push('/login'),
                child: const Text('登录'),
              ),
          ],
        ),
      ),
    );
  }
}

class _GroupCard extends StatelessWidget {
  const _GroupCard({required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Column(
        children: <Widget>[
          for (var i = 0; i < children.length; i++) ...<Widget>[
            if (i > 0) const Divider(height: 1, indent: 56),
            children[i],
          ],
        ],
      ),
    );
  }
}

class _Entry extends StatelessWidget {
  const _Entry({required this.icon, required this.title, this.onTap, this.route});
  final IconData icon;
  final String title;
  final VoidCallback? onTap;
  final String? route;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      leading: Icon(icon),
      title: Text(title),
      trailing: const Icon(Icons.chevron_right_rounded),
      onTap: route != null ? () => context.push(route!) : onTap,
    );
  }
}
