import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import '../core/config/app_config.dart';
import '../core/network/api_paths.dart';
import '../core/network/api_response.dart';
import '../models/entities.dart';
import '../shared/widgets.dart';
import '../state/app_state.dart';
import '../theme.dart';
import 'generic_page.dart';
import '../shared/ui/kit.dart';

/// 「我的」只放身份与几个高频入口，不再把全站功能堆在这一页。
/// 外观、公告、关于都收进设置；本页只保留身份、片单与两个独立大入口。
class UserPage extends StatelessWidget {
  UserPage({super.key});

  @override
  Widget build(BuildContext context) {
    final AppState state = context.watch<AppState>();
    final api = state.api;
    return Scaffold(
      appBar: BrandTopBar(title: '我的'),
      body: AmbientBackdrop(child: api == null
          ? ApiErrorView('未连接服务器')
          : AsyncList<ApiEnvelope>(
              // 登录/登出才重新拉资料；切 Tab、切主题都不重载。
              reloadKey: state.authVersion,
              loader: () => _safeUser(api),
              builder: (BuildContext c, ApiEnvelope env) =>
                  _Menu(env: env, state: state),
            )),
    );
  }

  /// 未登录时 v1.user/detail 返回 401，不该把整页变成错误页。
  static Future<ApiEnvelope> _safeUser(dynamic api) async {
    try {
      return await api.userInfo();
    } catch (_) {
      return ApiEnvelope(
          <String, dynamic>{'code': 401, 'msg': '', 'data': null}, 200);
    }
  }
}

class _Menu extends StatelessWidget {
  _Menu({required this.env, required this.state});
  final ApiEnvelope env;
  final AppState state;

  @override
  Widget build(BuildContext context) {
    final UserInfo user = UserInfo.fromJson(asMap(env.payload));
    return ListView(
      padding: const EdgeInsets.only(bottom: 30),
      children: <Widget>[
        _ProfileCard(user: user, origin: state.origin),
        const SizedBox(height: 14),
        // 两个独立大入口，不再混在长列表里
        _BigEntry(
          icon: Icons.settings_outlined,
          title: '设置',
          subtitle: '外观 / 深浅模式 / 主题色 / 公告 / 关于',
          onTap: () => context.push('/settings'),
        ),
        _BigEntry(
          icon: Icons.groups_outlined,
          title: '一起看',
          subtitle: '创建房间或输入邀请码，最多 5 人同步观影',
          onTap: () => context.push('/watch'),
          accent: true,
        ),
        const SizedBox(height: 6),
        _GroupCard(title: '我的片单', items: <_Item>[
          _Item('我的收藏', Icons.favorite_border_rounded,
              route: '/my/favs'),
          _Item('观看历史', Icons.history_rounded,
              route: '/my/history'),
        ]),
        const SizedBox(height: 12),
        _GroupCard(title: '更多', items: <_Item>[
          _Item('消息中心', Icons.notifications_none_rounded,
              cfg: GenericConfig(title: '消息中心', path: ApiPaths.messages)),
          _Item('签到任务', Icons.task_alt_rounded, route: '/task'),
        ]),
        const SizedBox(height: 12),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(children: <Widget>[
            Expanded(
              child: _TextEntry(
                  label: '留言反馈',
                  icon: Icons.chat_bubble_outline_rounded,
                  onTap: () => context.push('/feedback')),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _TextEntry(
                  label: '催更',
                  icon: Icons.alarm_outlined,
                  onTap: () => context.push('/urge')),
            ),
          ]),
        ),
        if (user.isLogin)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
            child: SoftButton(
              label: '退出登录',
              icon: Icons.logout_rounded,
              expand: true,
              onTap: () async {
                await state.logout();
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(content: Text('已退出登录')));
                }
              },
            ),
          ),
        const SizedBox(height: 24),
        Center(
          child: Text(
            '${AppConfig.brandEn}  ·  v${AppConfig.version}',
            style: TextStyle(fontSize: 10.5, color: Brand.faint),
          ),
        ),
      ],
    );
  }
}

class _BigEntry extends StatelessWidget {
  _BigEntry({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.accent = false,
  });
  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;
  final bool accent;

  @override
  Widget build(BuildContext context) => Container(
        margin: const EdgeInsets.fromLTRB(16, 0, 16, 10),
        decoration: BoxDecoration(
          color: Brand.surfaceContainerLow,
          borderRadius: BorderRadius.circular(UiTokens.rMd),
          border: Border.all(color: accent ? Brand.accent : Brand.line),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(UiTokens.rMd),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 15),
            child: Row(children: <Widget>[
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: accent ? Brand.accentSoft : Brand.surfaceHigh,
                  borderRadius: BorderRadius.circular(9),
                ),
                child: Icon(icon,
                    size: 19, color: accent ? Brand.accent : Brand.sub),
              ),
              const SizedBox(width: 13),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(title,
                        style: TextStyle(fontSize: 14, color: Brand.text)),
                    const SizedBox(height: 4),
                    Text(subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            fontSize: 11.5, color: Brand.faint)),
                  ],
                ),
              ),
              Icon(Icons.chevron_right_rounded,
                  size: 18, color: Brand.faint),
            ]),
          ),
        ),
      );
}

class _TextEntry extends StatelessWidget {
  _TextEntry({required this.label, required this.icon, required this.onTap});
  final String label;
  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => GestureDetector(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
          decoration: BoxDecoration(
            color: Brand.surfaceContainerLow,
            borderRadius: BorderRadius.circular(UiTokens.rMd),
            border: Border.all(color: Brand.line),
          ),
          child: Row(children: <Widget>[
            Icon(icon, size: 17, color: Brand.sub),
            const SizedBox(width: 8),
            Text(label, style: TextStyle(fontSize: 12.5, color: Brand.text)),
          ]),
        ),
      );
}

class _ProfileCard extends StatelessWidget {
  _ProfileCard({required this.user, required this.origin});
  final UserInfo user;
  final String origin;

  @override
  Widget build(BuildContext context) {
    final AppState state = context.watch<AppState>();
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 16, 16, 0),
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: Brand.surfaceContainerLow,
        borderRadius: BorderRadius.circular(UiTokens.rMd),
        border: Border.all(color: Brand.line),
      ),
      child: PosterBackdrop(
        url: state.backdropPoster,
        height: 158,
        darken: 0.82,
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Row(
            children: <Widget>[
              Container(
                width: 54,
                height: 54,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: Brand.surfaceContainerHigh,
                  border: Border.all(color: Brand.line),
                ),
                clipBehavior: Clip.antiAlias,
                child: user.portrait.isEmpty
                    ? Center(child: BrandMark(size: 44, glow: false))
                    : Image.network(
                        resolveImage(user.portrait, origin),
                        fit: BoxFit.cover,
                        errorBuilder: (_, __, ___) =>
                            Center(child: BrandMark(size: 44, glow: false))),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Text(
                      user.isLogin
                          ? (user.nick.isNotEmpty ? user.nick : user.name)
                          : '欢迎来到 ${AppConfig.appName}',
                      style: TextStyle(
                          fontSize: UiTokens.t15,
                          fontWeight: FontWeight.w500,
                          color: Brand.onImage),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      user.isLogin
                          ? '${user.groupName.isEmpty ? '会员' : user.groupName} · ${user.points} 积分'
                          : '登录后同步收藏与播放进度',
                      style: TextStyle(
                          fontSize: 12,
                          color: Brand.onImage.withOpacity(0.78)),
                    ),
                  ],
                ),
              ),
              if (!user.isLogin)
                GestureDetector(
                  onTap: () => context.push('/login'),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 16, vertical: 10),
                    decoration: BoxDecoration(
                      color: Brand.accent,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text('登录',
                        style: TextStyle(
                            fontSize: 12.5, color: Brand.onAccent)),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _GroupCard extends StatelessWidget {
  _GroupCard({required this.title, required this.items});
  final String title;
  final List<_Item> items;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Container(
          decoration: BoxDecoration(
            color: Brand.surfaceContainerLow,
            borderRadius: BorderRadius.circular(UiTokens.rMd),
            border: Border.all(color: Brand.line),
          ),
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 6),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Padding(
                padding: const EdgeInsets.only(left: 2, bottom: 4),
                child: Text(title,
                    style: TextStyle(fontSize: 12, color: Brand.faint)),
              ),
              for (final _Item it in items)
                InkWell(
                  borderRadius: BorderRadius.circular(8),
                  onTap: () {
                    if (it.route != null) {
                      context.push(it.route!);
                    } else if (it.cfg != null) {
                      context.push('/generic', extra: it.cfg);
                    }
                  },
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 2, vertical: 11),
                    child: Row(
                      children: <Widget>[
                        Icon(it.icon, size: 18, color: Brand.sub),
                        const SizedBox(width: 13),
                        Expanded(
                          child: Text(it.title,
                              style: TextStyle(
                                  fontSize: 13.5, color: Brand.text)),
                        ),
                        Icon(Icons.chevron_right_rounded,
                            size: 18, color: Brand.faint),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
      );
}

class _Item {
  _Item(this.title, this.icon, {this.cfg, this.route});
  final String title;
  final IconData icon;
  final GenericConfig? cfg;
  final String? route;
}
