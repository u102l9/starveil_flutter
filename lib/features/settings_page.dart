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
import '../theme.dart';
import 'generic_page.dart';
import 'notice_dialog.dart';
import '../shared/ui/kit.dart';

/// 关于 / 设置页。独立版不提供、也不展示任何服务器配置。
class SettingsPage extends StatefulWidget {
  SettingsPage({super.key});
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
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('已是最新版本')));
      return;
    }
    await showDialog<void>(
      context: context,
      builder: (BuildContext c) => AlertDialog(
        backgroundColor: Brand.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(UiTokens.rMd)),
        title: Text('发现新版本',
            style: TextStyle(color: Brand.text, fontSize: 17)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text('v${info.name.isEmpty ? info.code : info.name}',
                style: TextStyle(fontSize: UiTokens.t15, color: Brand.accent)),
            if (info.changelog.trim().isNotEmpty) ...<Widget>[
              SizedBox(height: 12),
              Text(info.changelog.trim(),
                  style: TextStyle(
                      fontSize: 12.5, color: Brand.sub, height: 1.7)),
            ],
          ],
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(c).pop(),
            child: Text('稍后再说', style: TextStyle(color: Brand.faint)),
          ),
          TextButton(
            onPressed: () async {
              Navigator.of(c).pop();
              final bool ok = await UpdateChecker.open(info);
              if (!ok && mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text('暂时打不开下载地址')));
              }
            },
            child: Text('立即更新', style: TextStyle(color: Brand.accent)),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final AppState state = context.watch<AppState>();
    final ThemeState theme = context.watch<ThemeState>();
    final List<_Row> features = <_Row>[
      _Row(Icons.play_circle_outline_rounded, '高清播放 · 多线路选集'),
      _Row(Icons.speed_rounded, '倍速播放 · 弹幕开关'),
      _Row(Icons.grid_view_rounded, '分类 · 榜单 · 专题 · 直播'),
      _Row(Icons.search_rounded, '热词推荐 · 本地搜索历史'),
      _Row(Icons.favorite_border_rounded, '收藏与观看历史'),
      _Row(Icons.notifications_none_rounded, '公告与消息中心'),
      _Row(Icons.system_update_rounded, '在线版本更新'),
    ];
    if (Capabilities.castDlna) {
      features.add(_Row(Icons.cast_rounded, '投屏到大屏'));
    }

    return Scaffold(
      body: AmbientBackdrop(child: ListView(
        padding: EdgeInsets.only(bottom: 30),
        children: <Widget>[
          // 用首页缓存的真实海报做头图，不再是纯色块 + 大矢量图标
          PosterBackdrop(
            url: state.backdropPoster,
            height: 220,
            child: SafeArea(
              bottom: false,
              child: Stack(
                children: <Widget>[
                  Padding(
                    padding: EdgeInsets.fromLTRB(20, 12, 20, 22),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: <Widget>[
                        BrandMark(size: 42, glow: false),
                        SizedBox(height: 14),
                        Text(AppConfig.appName,
                            style: TextStyle(
                                fontSize: 23,
                                fontWeight: FontWeight.w500,
                                color: Brand.onImage)),
                        SizedBox(height: 5),
                        Text(AppConfig.slogan,
                            style: TextStyle(
                                fontSize: 12,
                                color: Brand.onImage.withOpacity(0.78))),
                        SizedBox(height: 8),
                        Text(
                            'v${AppConfig.version} · ${Capabilities.platformLabel}',
                            style: TextStyle(
                                fontSize: 10.5,
                                color: Brand.onImage.withOpacity(0.6))),
                      ],
                    ),
                  ),
                  // 桌面端 / 独立二级页必须有可见返回入口，
                  // 否则从「我的」进设置后没有物理返回键就退不出去。
                  Positioned(
                    left: 10,
                    top: 6,
                    child: GestureDetector(
                      onTap: () => Navigator.of(context).maybePop(),
                      child: Container(
                        width: 34,
                        height: 34,
                        decoration: BoxDecoration(
                          color: Colors.black38,
                          borderRadius: BorderRadius.circular(UiTokens.rMd),
                          border: Border.all(color: Colors.white24),
                        ),
                        child: const Icon(Icons.arrow_back_ios_new_rounded,
                            size: 17, color: Colors.white),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          SizedBox(height: 20),
          _AppearanceCard(theme: theme),
          SizedBox(height: 8),
          SectionHeader(title: '这里有什么'),
          Padding(
            padding: EdgeInsets.symmetric(horizontal: 18),
            child: _Panel(
              children: <Widget>[
                for (final _Row f in features)
                  Padding(
                    padding: EdgeInsets.symmetric(vertical: 11),
                    child: Row(
                      children: <Widget>[
                        Icon(f.icon, size: 17, color: Brand.faint),
                        SizedBox(width: 13),
                        Text(f.label,
                            style: TextStyle(
                                fontSize: 13, color: Brand.text)),
                      ],
                    ),
                  ),
              ],
            ),
          ),
          SizedBox(height: 8),
          SectionHeader(title: '设置与服务'),
          Padding(
            padding: EdgeInsets.symmetric(horizontal: 18),
            child: _Panel(
              children: <Widget>[
                _Tile(
                  icon: Icons.system_update_rounded,
                  title: _checking ? '正在检查…' : '检查更新',
                  onTap: _checking ? null : _checkUpdate,
                ),
                _Tile(
                  icon: Icons.delete_outline_rounded,
                  title: '清除搜索历史',
                  onTap: () async {
                    final messenger = ScaffoldMessenger.of(context);
                    await AppPrefs.clearSearch();
                    messenger.showSnackBar(
                        SnackBar(content: Text('搜索历史已清除')));
                  },
                ),
                _NoticeTile(),
                _Tile(
                  icon: Icons.campaign_outlined,
                  title: '查看当前公告',
                  onTap: () => NoticeDialog.showNow(context),
                ),
                _Tile(
                  icon: Icons.notifications_active_outlined,
                  title: '重新显示已隐藏的公告',
                  onTap: () async {
                    await AppPrefs.clearMutedNotices();
                    await AppPrefs.setNoticesEnabled(true);
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(content: Text('公告提醒已恢复')));
                    }
                  },
                ),
                _Tile(
                  icon: Icons.description_outlined,
                  title: '用户协议',
                  onTap: () => context.push('/legal', extra: 'agreement'),
                ),
                _Tile(
                  icon: Icons.privacy_tip_outlined,
                  title: '隐私政策',
                  onTap: () => context.push('/legal', extra: 'privacy'),
                ),
                _Tile(
                  icon: Icons.chat_bubble_outline_rounded,
                  title: '意见反馈',
                  onTap: () => context.push('/generic',
                      extra: GenericConfig(
                          title: '留言反馈', path: ApiPaths.feedback)),
                ),
                if (state.contactEmail.isNotEmpty)
                  _Tile(
                    icon: Icons.mail_outline_rounded,
                    title: '联系我们 · ${state.contactEmail}',
                    onTap: null,
                  ),
              ],
            ),
          ),
          SizedBox(height: 24),
          Center(
            child: Text(
              '${AppConfig.copyright}\n${Capabilities.platformLabel} 客户端 · v${AppConfig.version} (${AppConfig.buildNumber})',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 10.5, color: Brand.faint, height: 1.9),
            ),
          ),
        ],
      )),
    );
  }
}

/// 外观：深浅模式 + 强调色，切换即时生效并持久化。
class _AppearanceCard extends StatelessWidget {
  _AppearanceCard({required this.theme});
  final ThemeState theme;

  @override
  Widget build(BuildContext context) => Padding(
        padding: EdgeInsets.symmetric(horizontal: 18),
        child: _Panel(
          children: <Widget>[
            Padding(
              padding: EdgeInsets.fromLTRB(2, 8, 2, 6),
              child: Text('外观',
                  style: TextStyle(fontSize: 14, color: Brand.text)),
            ),
            Text('深浅模式',
                style: TextStyle(fontSize: 11.5, color: Brand.faint)),
            SizedBox(height: 10),
            Row(
              children: <Widget>[
                for (final ThemeModePref m in ThemeModePref.values)
                  Expanded(
                    child: Padding(
                      padding: EdgeInsets.only(right: 8),
                      child: _ModeButton(
                        label: <ThemeModePref, String>{
                          ThemeModePref.system: '跟随系统',
                          ThemeModePref.light: '浅色',
                          ThemeModePref.dark: '深色',
                        }[m]!,
                        selected: theme.mode == m,
                        onTap: () { theme.setMode(m); },
                      ),
                    ),
                  ),
              ],
            ),
            SizedBox(height: 18),
            Text('主题色',
                style: TextStyle(fontSize: 11.5, color: Brand.faint)),
            SizedBox(height: 12),
            Row(
              children: <Widget>[
                for (final AccentPreset a in AccentPreset.values)
                  Padding(
                    padding: EdgeInsets.only(right: 14),
                    child: _AccentDot(
                      color: a.color,
                      label: a.label,
                      selected: theme.accent == a,
                      onTap: () { theme.setAccent(a); },
                    ),
                  ),
              ],
            ),
            SizedBox(height: 8),
          ],
        ),
      );
}

class _ModeButton extends StatelessWidget {
  _ModeButton({required this.label, required this.selected, required this.onTap});
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => GestureDetector(
        onTap: onTap,
        child: AnimatedContainer(
          duration: Duration(milliseconds: 200),
          padding: EdgeInsets.symmetric(vertical: 11),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: selected ? Brand.accentSoft : Brand.surfaceHigh,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
                color: selected ? Brand.accent : Brand.line),
          ),
          child: Text(label,
              style: TextStyle(
                  fontSize: 12.5,
                  color: selected ? Brand.accent : Brand.sub)),
        ),
      );
}

class _AccentDot extends StatelessWidget {
  _AccentDot({
    required this.color,
    required this.label,
    required this.selected,
    required this.onTap,
  });
  final Color color;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => GestureDetector(
        onTap: onTap,
        child: Column(
          children: <Widget>[
            AnimatedContainer(
              duration: Duration(milliseconds: 200),
              width: selected ? 30 : 26,
              height: selected ? 30 : 26,
              decoration: BoxDecoration(
                color: color,
                shape: BoxShape.circle,
                border: selected
                    ? Border.all(color: Brand.text, width: 2)
                    : Border.all(color: Brand.line, width: 1),
              ),
            ),
            SizedBox(height: 6),
            Text(label,
                style: TextStyle(
                    fontSize: 10.5,
                    color: selected ? Brand.text : Brand.faint)),
          ],
        ),
      );
}

class _Panel extends StatelessWidget {
  _Panel({required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Container(
        decoration: BoxDecoration(
          color: Brand.surfaceContainerLow,
          borderRadius: BorderRadius.circular(UiTokens.rMd),
          border: Border.all(color: Brand.line),
        ),
        padding: EdgeInsets.fromLTRB(16, 6, 16, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: children,
        ),
      );
}

class _Row {
  _Row(this.icon, this.label);
  final IconData icon;
  final String label;
}

class _Tile extends StatelessWidget {
  _Tile({required this.icon, required this.title, this.onTap, this.trailing});
  final IconData icon;
  final String title;
  final VoidCallback? onTap;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: onTap,
        child: Padding(
          padding: EdgeInsets.symmetric(vertical: 13, horizontal: 2),
          child: Row(
            children: <Widget>[
              Icon(icon, size: 18, color: Brand.sub),
              SizedBox(width: 13),
              Expanded(
                child: Text(title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 13.5, color: Brand.text)),
              ),
              if (trailing != null)
                trailing!
              else if (onTap != null)
                Icon(Icons.chevron_right_rounded,
                    size: 17, color: Brand.faint),
            ],
          ),
        ),
      );
}

/// 兼容旧入口：独立版没有服务器设置页。
class ServerSettingsPage extends StatelessWidget {
  ServerSettingsPage({super.key});
  @override
  Widget build(BuildContext context) => SettingsPage();
}

/// 公告总开关。强制公告由 NoticeDialog 的强制分支处理，不受它影响。
class _NoticeTile extends StatefulWidget {
  _NoticeTile();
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
  Widget build(BuildContext context) => _Tile(
        icon: Icons.notifications_none_rounded,
        title: '接收公告',
        trailing: Switch(
          value: _on,
          activeColor: Brand.accent,
          onChanged: (bool v) async {
            setState(() => _on = v);
            await AppPrefs.setNoticesEnabled(v);
          },
        ),
        onTap: null,
      );
}
