import '../../core/navigation/player_entry.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import '../../core/share/share_code.dart';
import '../../shared/responsive.dart';
import '../../shared/share_sheet.dart';
import '../../shared/widgets.dart';
import '../../theme.dart';
import 'room_client.dart';
import 'room_player.dart';
import 'room_player_host.dart';
import '../../shared/ui/kit.dart';

/// 房间页：**手机视频在上/消息在下，桌面宽屏视频占左侧大区/消息在右侧**。
///
/// 进房间直接播放并同步，不再显示一大堆卡片、也不再「进入播放」跳回
/// 原来的详情播放页。邀请码、人数、同步位置都压成一条状态栏。
/// 桌面端左右布局解决「视频只显示一部分、下面东西全看不到」的问题；
/// 播放器由 RoomPlayerHost 跨页面保活，pop 再进来不会从头播。
/// 房主可在「更多」里开关成员修改观看进度的权限（v7.6）。
class WatchRoomPage extends StatefulWidget {
  WatchRoomPage({super.key});
  @override
  State<WatchRoomPage> createState() => _WatchRoomPageState();
}

class _WatchRoomPageState extends State<WatchRoomPage> {
  final TextEditingController _chatCtrl = TextEditingController();
  final ScrollController _scrollCtrl = ScrollController();
  late final WatchSession _session = context.read<WatchSession>();
  Set<String> _knownMembers = <String>{};
  String _mediaKey = '';
  /// 全屏时整页只放播放器（由页面持有，避免嵌在 Row 里的 Scaffold 只占一角）。
  bool _videoFullscreen = false;

  @override
  void initState() {
    super.initState();
    _session.addListener(_onSession);
    // v7.4：消息存在 WatchSession.notes 里（服务端房主 close 前一直保留），
    // 退出页面再进来直接渲染完整历史，不再由页面 State 重新攒一份。
    _session.requestSync();
    _knownMembers = _session.members
        .map((WatchMember m) => m.id)
        .toSet();
    _mediaKey = _mediaKeyNow();
    if (_session.notes.isEmpty) {
      _session.addSystemNote('已进入房间，视频开始加载…');
    }
    WidgetsBinding.instance.addPostFrameCallback((_) => _scrollToEnd());
  }

  @override
  void dispose() {
    _session.removeListener(_onSession);
    _chatCtrl.dispose();
    _scrollCtrl.dispose();
    super.dispose();
  }

  String _mediaKeyNow() {
    final Map<String, dynamic> m = _session.media;
    return <String>[
      '${m['vod_id'] ?? ''}',
      '${m['gi'] ?? ''}',
      '${m['ei'] ?? ''}',
      '${m['sid'] ?? ''}',
      '${m['nid'] ?? ''}',
      '${m['ep_name'] ?? ''}',
    ].join('|');
  }

  void _addSystem(String text) {
    if (!mounted) return;
    _session.addSystemNote(text);
    setState(() {});
    WidgetsBinding.instance.addPostFrameCallback((_) => _scrollToEnd());
  }

  void _scrollToEnd() {
    if (_scrollCtrl.hasClients) {
      _scrollCtrl.jumpTo(_scrollCtrl.position.maxScrollExtent);
    }
  }

  void _onSession() {
    if (!mounted) return;
    final WatchSession s = _session;
    if (s.status == WatchStatus.error && s.error.isNotEmpty) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(s.error)));
    }
    if (!s.inRoom && s.code.isEmpty) {
      // 房间关闭 / 成员离开：彻底释放保活 Player。
      // 「只是 pop 页面」不会走到这里，所以进度仍然连续。
      RoomPlayerHost.instance.release();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && Navigator.of(context).canPop()) {
          Navigator.of(context).pop();
        }
      });
      if (mounted) setState(() {});
      return;
    }
    // 成员进出由服务端写进房间历史，这里不再重复插入
    _knownMembers = s.members.map((WatchMember m) => m.id).toSet();
    // 房主换片 / 换线路 / 换集（服务端不写历史，本地补一条）
    final String k = _mediaKeyNow();
    if (_mediaKey.isNotEmpty && k != _mediaKey) {
      final String ep = (s.media['ep_name'] ?? '新一集').toString();
      _addSystem('房主切换到 $ep');
    }
    _mediaKey = k;
    if (mounted) {
      setState(() {});
      WidgetsBinding.instance.addPostFrameCallback((_) => _scrollToEnd());
    }
  }

  int get _vodId {
    final dynamic v = _session.media['vod_id'];
    return v is int ? v : int.tryParse('$v') ?? 0;
  }

  String get _syncText {
    final double t = _session.expectedMediaTime();
    final String mm = (t ~/ 60).toString().padLeft(2, '0');
    final String ss = (t.toInt() % 60).toString().padLeft(2, '0');
    return '$mm:$ss v${_session.anchor?.ver ?? 0}';
  }

  /// 一起看邀请：二维码（浏览器扫码→介绍页→拉起 App 进房间）、口令、海报分享。
  void _openInvite(WatchSession s) {
    final Map<String, dynamic> m = s.media;
    showShareSheet(
      context,
      target: ShareTarget(
        type: ShareTarget.watch,
        roomCode: s.code,
        vodId: m['vod_id'] is int
            ? m['vod_id'] as int
            : int.tryParse('${m['vod_id'] ?? 0}') ?? 0,
        name: (m['vod_name'] ?? '').toString(),
        pic: (m['vod_pic'] ?? '').toString(),
        sourceName: (m['source_name'] ?? '').toString(),
        epName: (m['ep_name'] ?? '').toString(),
        sid: m['sid'] is int
            ? m['sid'] as int
            : int.tryParse('${m['sid'] ?? 1}') ?? 1,
        nid: m['nid'] is int
            ? m['nid'] as int
            : int.tryParse('${m['nid'] ?? 1}') ?? 1,
      ),
      showQr: true,
    );
  }

  @override
  Widget build(BuildContext context) {
    final WatchSession s = _session;
    if (!s.inRoom) {
      return Scaffold(
        appBar: BrandTopBar(title: '一起看', showBack: true),
        body: AmbientBackdrop(child: Center(
          child: Text(s.error.isEmpty ? '房间已关闭' : s.error,
              style: TextStyle(fontSize: UiTokens.t12, color: Brand.sub)),
        )),
      );
    }
    // 真全屏：整页 body 只有播放器，不嵌在 Row/Column 里。
    // 桌面端按 Esc 也能退出（app 级的 Esc=pop 会把整个房间页关掉）。
    if (_videoFullscreen) {
      return CallbackShortcuts(
        bindings: <ShortcutActivator, VoidCallback>{
          const SingleActivator(LogicalKeyboardKey.escape): () {
            if (mounted) setState(() => _videoFullscreen = false);
          },
        },
        child: Focus(
          autofocus: true,
          child: Scaffold(
            backgroundColor: Colors.black,
            body: AmbientBackdrop(child: RoomVideoPane(
              session: s,
              layout: RoomPaneLayout.fill,
              fullscreen: true,
              onFullscreenChanged: (bool v) =>
                  setState(() => _videoFullscreen = v),
            )),
          ),
        ),
      );
    }
    return Scaffold(
      appBar: BrandTopBar(
        title: '一起看 · ${s.code}',
        showBack: true,
        actions: <Widget>[
          // 二维码邀请 / 口令 / 海报分享：两端都支持，软件内扫码仅安卓
          BarIcon(
              icon: Icons.qr_code_rounded,
              onTap: () => _openInvite(s)),
          BarIcon(
              icon: Icons.copy_all_rounded,
              onTap: () async {
                await Clipboard.setData(ClipboardData(text: s.code));
                if (mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('邀请码已复制')));
                }
              }),
          BarIcon(
              icon: Icons.refresh_rounded,
              onTap: () => s.requestSync()),
        ],
      ),
      body: AmbientBackdrop(child: isWideDesktop(context)
          ? _desktopBody(s)
          : Column(
              children: <Widget>[
                // ① 视频（自带加载动画、同步、精简控制条、全屏）
                RoomVideoPane(
                  session: s,
                  onFullscreenChanged: (bool v) =>
                      setState(() => _videoFullscreen = v),
                ),
                // ② 紧凑状态栏
                _statusBar(s),
                // ③ 视频下面就是房间消息
                Expanded(child: _messageList()),
                // ④ 输入行
                _composer(s),
              ],
            )),
    );
  }

  /// 桌面宽屏：左侧大区整块给视频（fill 布局，不再有 16:9 把内容顶掉），
  /// 右侧固定宽度放状态 / 权限 / 房间消息 / 输入。视频自带全屏入口。
  Widget _desktopBody(WatchSession s) => LayoutBuilder(
        builder: (BuildContext c, BoxConstraints cs) => Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Expanded(
              child: RoomVideoPane(
                session: s,
                layout: RoomPaneLayout.fill,
                onFullscreenChanged: (bool v) =>
                    setState(() => _videoFullscreen = v),
              ),
            ),
            const Hairline(vertical: true),
            SizedBox(
              width: desktopRoomSideWidth(cs.maxWidth),
              child: DecoratedBox(
                decoration: BoxDecoration(color: c.qx.tintStrong),
                child: Column(
                  children: <Widget>[
                    _statusBar(s),
                    _permissionBar(s),
                    Expanded(child: _messageList()),
                    _composer(s),
                  ],
                ),
              ),
            ),
          ],
        ),
      );

  /// 房主权限开关：只有房主能改，成员侧只显示当前状态。
  Widget _permissionBar(WatchSession s) {
    final bool allow = s.allowSeek;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: Brand.surfaceContainerHigh,
        border: Border(bottom: BorderSide(color: Brand.line)),
      ),
      child: Row(
        children: <Widget>[
          Icon(allow ? Icons.tune_rounded : Icons.lock_outline_rounded,
              size: 14, color: allow ? Brand.sub : Brand.accent),
          const SizedBox(width: 8),
          Expanded(
            child: Text(s.seekPermissionLabel,
                style: TextStyle(fontSize: UiTokens.t11, color: Brand.text)),
          ),
          if (s.isOwner)
            GestureDetector(
              onTap: () => s.setSeekPermission(!allow),
              child: Container(
                padding: const EdgeInsets.symmetric(
                    horizontal: 12, vertical: 8),
                decoration: BoxDecoration(
                  color: allow ? Brand.surface : Brand.accentSoft,
                  borderRadius: BorderRadius.circular(UiTokens.rXs),
                  border: Border.all(color: Colors.transparent),
                ),
                child: Text(allow ? '锁定进度' : '开放进度',
                    style: TextStyle(
                        fontSize: UiTokens.t11,
                        color: allow ? Brand.sub : Brand.accent)),
              ),
            ),
        ],
      ),
    );
  }

  Widget _statusBar(WatchSession s) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: Brand.surfaceContainerHigh,
        border: Border(bottom: BorderSide(color: Brand.line)),
      ),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: <Widget>[
            _Chip(Icons.key_rounded, s.code, onTap: () async {
              await Clipboard.setData(ClipboardData(text: s.code));
              if (mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('邀请码已复制')));
              }
            }),
            const SizedBox(width: 8),
            _Chip(Icons.group_outlined,
                '${s.members.length}/${s.maxMembers} 人'),
            const SizedBox(width: 8),
            _Chip(Icons.sync_rounded, _syncText),
            const SizedBox(width: 8),
            _Chip(Icons.bolt_rounded, s.modeLabel),
          ],
        ),
      ),
    );
  }

  Widget _messageList() {
    final List<RoomNote> lines = _session.notes;
    if (lines.isEmpty) {
      return Center(
        child: Text('还没有消息，说句话吧',
            style: TextStyle(fontSize: UiTokens.t12, color: Brand.faint)),
      );
    }
    return Container(
      color: Brand.bg,
      child: ListView.builder(
        controller: _scrollCtrl,
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
        itemCount: lines.length,
        itemBuilder: (BuildContext _, int i) {
          final RoomNote l = lines[i];
          if (l.system) {
            return Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Center(
                child: Text(l.text,
                    style: TextStyle(fontSize: UiTokens.t11, color: Brand.faint)),
              ),
            );
          }
          return Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(
              mainAxisAlignment:
                  l.mine ? MainAxisAlignment.end : MainAxisAlignment.start,
              children: <Widget>[
                Flexible(
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 12, vertical: 8),
                    decoration: BoxDecoration(
                      color: l.mine ? Brand.accentSoft : Brand.surface,
                      borderRadius: BorderRadius.circular(UiTokens.rMd),
                      border: Border.all(color: Colors.transparent),
                    ),
                    child: Text(l.text,
                        style: TextStyle(
                            fontSize: UiTokens.t12,
                            color: l.mine ? Brand.accent : Brand.text)),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _composer(WatchSession s) {
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
      decoration: BoxDecoration(
        color: Brand.surfaceContainerLow,
        border: Border(top: BorderSide(color: Brand.line)),
      ),
      child: SafeArea(
        top: false,
        child: Row(
          children: <Widget>[
            Expanded(
              child: TextField(
                controller: _chatCtrl,
                maxLength: 100,
                textInputAction: TextInputAction.send,
                onSubmitted: (String v) => _send(s),
                decoration: const InputDecoration(
                  hintText: '发条消息…',
                  counterText: '',
                  isDense: true,
                ),
              ),
            ),
            const SizedBox(width: 8),
            GestureDetector(
              onTap: () => _send(s),
              child: Container(
                padding: const EdgeInsets.symmetric(
                    horizontal: 16, vertical: 12),
                decoration: BoxDecoration(
                    color: Brand.accent,
                    borderRadius: BorderRadius.circular(UiTokens.rXs)),
                child: Text('发送',
                    style: TextStyle(fontSize: UiTokens.t12, color: Brand.onAccent)),
              ),
            ),
            const SizedBox(width: 8),
            GestureDetector(
              onTap: () => _more(s),
              child: Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                    color: Brand.surfaceContainerHigh,
                    borderRadius: BorderRadius.circular(UiTokens.rMd),
                    border: Border.all(color: Colors.transparent)),
                child: Icon(Icons.more_horiz_rounded,
                    size: 19, color: Brand.sub),
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _send(WatchSession s) {
    final String text = _chatCtrl.text.trim();
    if (text.isEmpty) return;
    s.sendChat(text);
    // 自己的消息通过服务端广播回来（带 from / fromName），
    // 这里不本地插入，避免重复。
    _chatCtrl.clear();
  }

  Future<void> _more(WatchSession s) async {
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: Brand.surface,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(14))),
      builder: (BuildContext c) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
              child: Row(children: <Widget>[
                Text('房间 · ${s.code}',
                    style: TextStyle(fontSize: UiTokens.t14, color: Brand.text)),
                const Spacer(),
                Text(s.modeLabel,
                    style: TextStyle(fontSize: UiTokens.t11, color: Brand.faint)),
              ]),
            ),
            const Divider(height: 1),
            Padding(
              padding: const EdgeInsets.all(16),
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                children: <Widget>[
                  for (final WatchMember m in s.members)
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 8),
                      decoration: BoxDecoration(
                        color: m.owner ? Brand.accentSoft : Brand.surfaceHigh,
                        borderRadius: BorderRadius.circular(UiTokens.rXs),
                        border: Border.all(color: Colors.transparent),
                      ),
                      child: Text(m.owner ? '${m.name} · 房主' : m.name,
                          style: TextStyle(
                              fontSize: UiTokens.t11,
                              color: m.owner ? Brand.accent : Brand.text)),
                    ),
                ],
              ),
            ),
            ListTile(
              leading: Icon(Icons.playlist_play_rounded, color: Brand.sub),
              title: Text('换集 / 换线路（在播放页选择）',
                  style: TextStyle(fontSize: UiTokens.t12, color: Brand.text)),
              onTap: () {
                Navigator.of(c).pop();
                if (_vodId > 0) {
                  PlayerEntry.push(context, vodId: _vodId);
                }
              },
            ),
            ListTile(
              leading: Icon(Icons.sync_rounded, color: Brand.sub),
              title: Text('立即重新同步',
                  style: TextStyle(fontSize: UiTokens.t12, color: Brand.text)),
              onTap: () {
                Navigator.of(c).pop();
                s.requestSync();
              },
            ),
            // 房主权限：成员能否修改观看进度（拖进度条 / 滑动 seek / ±10 秒）。
            // 成员侧不显示开关，只在顶部状态栏看当前状态。
            if (s.isOwner)
              SwitchListTile(
                secondary: Icon(
                    s.allowSeek
                        ? Icons.tune_rounded
                        : Icons.lock_outline_rounded,
                    color: s.allowSeek ? Brand.sub : Brand.accent),
                title: Text('成员可调整观看进度',
                    style: TextStyle(fontSize: UiTokens.t12, color: Brand.text)),
                subtitle: Text(
                    s.allowSeek
                        ? '关闭后仅房主能拖进度条 / 快进后退'
                        : '当前仅房主可调整，成员进度会被锁定',
                    style: TextStyle(fontSize: UiTokens.t11, color: Brand.faint)),
                value: s.allowSeek,
                activeColor: Brand.accent,
                onChanged: (bool v) {
                  s.setSeekPermission(v);
                  if (mounted) setState(() {});
                },
              ),
            ListTile(
              leading: Icon(
                  s.isOwner ? Icons.close_rounded : Icons.exit_to_app_rounded,
                  color: Brand.danger),
              title: Text(
                  s.isOwner ? '关闭房间（立即清除全部数据）' : '离开房间',
                  style: TextStyle(fontSize: UiTokens.t12, color: Brand.danger)),
              onTap: () {
                Navigator.of(c).pop();
                if (s.isOwner) {
                  _confirmClose(s);
                } else {
                  _leave(s);
                }
              },
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }

  Future<void> _leave(WatchSession s) async {
    RoomPlayerHost.instance.release();
    await s.leaveRoom();
  }

  Future<void> _confirmClose(WatchSession s) async {
    final bool? ok = await showDialog<bool>(
      context: context,
      builder: (BuildContext c) => AlertDialog(
        backgroundColor: Brand.surface,
        shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(UiTokens.rMd)),
        title: Text('关闭房间？',
            style: TextStyle(fontSize: UiTokens.t15, color: Brand.text)),
        content: Text('所有成员会退出，同步锚点、成员和消息会立即删除，'
            '服务器上不保留任何记录。',
            style: TextStyle(fontSize: UiTokens.t12, color: Brand.sub, height: 1.6)),
        actions: <Widget>[
          TextButton(
              onPressed: () => Navigator.of(c).pop(false),
              child: Text('取消', style: TextStyle(color: Brand.sub))),
          TextButton(
              onPressed: () => Navigator.of(c).pop(true),
              child: Text('关闭', style: TextStyle(color: Brand.danger))),
        ],
      ),
    );
    if (ok == true) {
      RoomPlayerHost.instance.release();
      await s.closeRoom();
    }
  }
}

class _Chip extends StatelessWidget {
  const _Chip(this.icon, this.label, {this.onTap});
  final IconData icon;
  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => GestureDetector(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            color: Brand.surfaceContainerLow,
            borderRadius: BorderRadius.circular(UiTokens.rXs),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Icon(icon, size: 12, color: Brand.accent),
              const SizedBox(width: 8),
              Text(label,
                  style: TextStyle(fontSize: UiTokens.t11, color: Brand.sub)),
            ],
          ),
        ),
      );
}
