import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import '../../shared/widgets.dart';
import '../../theme.dart';
import 'room_client.dart';
import 'room_player.dart';

/// 房间页（v7.3）：**视频在上、房间消息在下**。
///
/// 进房间直接播放并同步，不再显示一大堆卡片、也不再「进入播放」跳回
/// 原来的详情播放页。邀请码、人数、同步位置都压成一条状态栏，
/// 下半屏整块留给房间消息（v7.4 起不再有语音采集）。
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

  @override
  Widget build(BuildContext context) {
    final WatchSession s = _session;
    if (!s.inRoom) {
      return Scaffold(
        appBar: BrandTopBar(title: '一起看', showBack: true),
        body: Center(
          child: Text(s.error.isEmpty ? '房间已关闭' : s.error,
              style: TextStyle(fontSize: 13, color: Brand.sub)),
        ),
      );
    }
    return Scaffold(
      appBar: BrandTopBar(
        title: '一起看 · ${s.code}',
        showBack: true,
        actions: <Widget>[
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
      body: Column(
        children: <Widget>[
          // ① 视频（自带加载动画、同步、精简控制条、全屏）
          RoomVideoPane(session: s),
          // ② 紧凑状态栏
          _statusBar(s),
          // ③ 视频下面就是房间消息
          Expanded(child: _messageList()),
          // ④ 输入行
          _composer(s),
        ],
      ),
    );
  }

  Widget _statusBar(WatchSession s) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: Brand.surfaceHigh,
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
            const SizedBox(width: 7),
            _Chip(Icons.group_outlined,
                '${s.members.length}/${s.maxMembers} 人'),
            const SizedBox(width: 7),
            _Chip(Icons.sync_rounded, _syncText),
            const SizedBox(width: 7),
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
            style: TextStyle(fontSize: 12, color: Brand.faint)),
      );
    }
    return Container(
      color: Brand.bg,
      child: ListView.builder(
        controller: _scrollCtrl,
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
        itemCount: lines.length,
        itemBuilder: (BuildContext _, int i) {
          final RoomNote l = lines[i];
          if (l.system) {
            return Padding(
              padding: const EdgeInsets.symmetric(vertical: 5),
              child: Center(
                child: Text(l.text,
                    style: TextStyle(fontSize: 10.5, color: Brand.faint)),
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
                        horizontal: 11, vertical: 8),
                    decoration: BoxDecoration(
                      color: l.mine ? Brand.accentSoft : Brand.surface,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                          color: l.mine ? Brand.accent : Brand.line),
                    ),
                    child: Text(l.text,
                        style: TextStyle(
                            fontSize: 12.5,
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
      padding: const EdgeInsets.fromLTRB(10, 8, 10, 10),
      decoration: BoxDecoration(
        color: Brand.surface,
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
                    horizontal: 14, vertical: 11),
                decoration: BoxDecoration(
                    color: Brand.accent,
                    borderRadius: BorderRadius.circular(9)),
                child: Text('发送',
                    style: TextStyle(fontSize: 12, color: Brand.onAccent)),
              ),
            ),
            const SizedBox(width: 6),
            GestureDetector(
              onTap: () => _more(s),
              child: Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                    color: Brand.surfaceHigh,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: Brand.line)),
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
                    style: TextStyle(fontSize: 14, color: Brand.text)),
                const Spacer(),
                Text(s.modeLabel,
                    style: TextStyle(fontSize: 11, color: Brand.faint)),
              ]),
            ),
            const Divider(height: 1),
            Padding(
              padding: const EdgeInsets.all(14),
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                children: <Widget>[
                  for (final WatchMember m in s.members)
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 6),
                      decoration: BoxDecoration(
                        color: m.owner ? Brand.accentSoft : Brand.surfaceHigh,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                            color: m.owner ? Brand.accent : Brand.line),
                      ),
                      child: Text(m.owner ? '${m.name} · 房主' : m.name,
                          style: TextStyle(
                              fontSize: 11.5,
                              color: m.owner ? Brand.accent : Brand.text)),
                    ),
                ],
              ),
            ),
            ListTile(
              leading: Icon(Icons.playlist_play_rounded, color: Brand.sub),
              title: Text('换集 / 换线路（在详情页选择）',
                  style: TextStyle(fontSize: 12.5, color: Brand.text)),
              onTap: () {
                Navigator.of(c).pop();
                if (_vodId > 0) context.push('/detail/$_vodId');
              },
            ),
            ListTile(
              leading: Icon(Icons.sync_rounded, color: Brand.sub),
              title: Text('立即重新同步',
                  style: TextStyle(fontSize: 12.5, color: Brand.text)),
              onTap: () {
                Navigator.of(c).pop();
                s.requestSync();
              },
            ),
            ListTile(
              leading: Icon(
                  s.isOwner ? Icons.close_rounded : Icons.exit_to_app_rounded,
                  color: Brand.danger),
              title: Text(
                  s.isOwner ? '关闭房间（立即清除全部数据）' : '离开房间',
                  style: TextStyle(fontSize: 12.5, color: Brand.danger)),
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
    await s.leaveRoom();
  }

  Future<void> _confirmClose(WatchSession s) async {
    final bool? ok = await showDialog<bool>(
      context: context,
      builder: (BuildContext c) => AlertDialog(
        backgroundColor: Brand.surface,
        shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12)),
        title: Text('关闭房间？',
            style: TextStyle(fontSize: 16, color: Brand.text)),
        content: Text('所有成员会退出，同步锚点、成员和消息会立即删除，'
            '服务器上不保留任何记录。',
            style: TextStyle(fontSize: 13, color: Brand.sub, height: 1.6)),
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
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
          decoration: BoxDecoration(
            color: Brand.surface,
            borderRadius: BorderRadius.circular(7),
            border: Border.all(color: Brand.line),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Icon(icon, size: 12, color: Brand.accent),
              const SizedBox(width: 5),
              Text(label,
                  style: TextStyle(fontSize: 10.5, color: Brand.sub)),
            ],
          ),
        ),
      );
}
