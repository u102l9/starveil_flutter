import 'dart:async';
import 'dart:convert';
import 'dart:io' show WebSocket;
import 'package:flutter/foundation.dart';
import '../../core/config/app_config.dart';
import '../../core/config/app_prefs.dart';
import '../../core/network/api_client.dart';

/// 房间锚点。
///
/// 协议里「消息类型」和「媒体时间」都曾叫 t，导致客户端提交锚点时
/// 't' 被播放秒数覆盖、服务端又把字符串 'anchor' 当秒数读成 0 ——
/// 现在统一：消息类型 = t，媒体时间 = time。
class WatchAnchor {
  WatchAnchor(this.playing, this.t, this.ts, this.ver);
  final bool playing;
  final double t; // 媒体时间（秒）
  final int ts; // 服务端毫秒时间戳
  final int ver;

  factory WatchAnchor.fromJson(Map<String, dynamic> j) {
    double time = 0;
    final dynamic v = j['time'];
    if (v is num) {
      time = v.toDouble();
    } else {
      // 兼容老服务端把媒体时间放在 t 且为数字的情况
      final dynamic old = j['t'];
      if (old is num) time = old.toDouble();
    }
    return WatchAnchor(
      j['playing'] == true,
      time,
      (j['ts'] is num) ? (j['ts'] as num).toInt() : 0,
      (j['ver'] is num) ? (j['ver'] as num).toInt() : 0,
    );
  }
}

class WatchMember {
  WatchMember(this.id, this.name, this.owner);
  final String id;
  final String name;
  final bool owner;
}

/// 一条房间消息。存在 WatchSession 里（不是页面 State），
/// 退出房间页再进来不会丢；房主关闭房间时才清空。
class RoomNote {
  const RoomNote(this.text,
      {this.system = false,
      this.mine = false,
      this.name = '',
      this.key = ''});
  final String text;
  final bool system;
  final bool mine;
  final String name;
  /// 稳定去重键：本地缓存恢复后与实时广播不会重复显示同一条。
  final String key;

  Map<String, dynamic> toMap() => <String, dynamic>{
        'text': text,
        'system': system,
        'mine': mine,
        'name': name,
        'key': key,
      };

  static RoomNote? fromMap(dynamic v) {
    if (v is! Map) return null;
    final Map<String, dynamic> j = Map<String, dynamic>.from(v);
    final String text = (j['text'] ?? '').toString();
    if (text.isEmpty) return null;
    return RoomNote(
      text,
      system: j['system'] == true,
      mine: j['mine'] == true,
      name: (j['name'] ?? '').toString(),
      key: (j['key'] ?? '').toString(),
    );
  }
}

enum WatchStatus { idle, connecting, inRoom, error }

/// 信令通道：WebSocket 为主（用户指定的实现方式），连不上自动降级到
/// 同一 PHP 插件内的 HTTP 轮询房间（零额外部署、零端口放行）。
enum WatchMode { none, websocket, http }

/// 一起看全局会话。
///
/// 两条通道共用同一套消息契约与锚点公式；服务端只存锚点/成员/当前媒体，
/// 房间关闭即删。本类也只在内存里持有快照。
class WatchSession extends ChangeNotifier {
  WatchSession();

  WatchStatus status = WatchStatus.idle;
  WatchMode mode = WatchMode.none;
  String code = '';
  String self = '';
  bool isOwner = false;
  int maxMembers = 5;
  String error = '';
  String diagnostic = '';
  String wsUrl = AppConfig.fallbackWsUrl;
  String stun = 'stun:stun.l.google.com:19302';
  Map<String, dynamic> media = <String, dynamic>{};
  List<WatchMember> members = <WatchMember>[];
  WatchAnchor? anchor;
  /// 房主设置：成员是否可修改观看进度（拖进度条 / 滑动 seek / ±10 秒）。
  /// 默认开放（保持旧行为）；房主可在房间页随时关闭，服务端是最终权威。
  bool allowSeek = true;
  /// 房主令牌：退出页面 / 重启后重新加入房间时恢复房主身份。
  String ownerToken = '';
  /// 房间消息（聊天 + 系统提示），跨页面保留，房主 close 才清空。
  final List<RoomNote> notes = <RoomNote>[];
  final Set<String> _seenNotes = <String>{};
  int _ver = 0;
  int _anchorReceivedAt = 0;
  bool _apiReady = false;
  bool _httpRoom = false;
  bool _wsTried = false;
  bool _skipWs = false;

  QixingApi? _api;
  WebSocket? _ws;
  StreamSubscription<dynamic>? _sub;
  Timer? _heartbeat;
  Timer? _pollTimer;
  Timer? _handshakeTimer;
  final List<Map<String, dynamic>> _pending = <Map<String, dynamic>>[];
  int _since = 0;
  String _cid = '';

  /// 信令转发钩子（语音已移除，保留字段兼容旧消息）。
  void Function(Map<String, dynamic> msg)? onSignal;
  void Function(String from, String name, String text)? onChat;

  bool get inRoom => status == WatchStatus.inRoom && code.isNotEmpty;
  /// 房主永远可以改进度；普通成员看 allowSeek。
  bool get canSeekProgress => isOwner || allowSeek;
  String get seekPermissionLabel => allowSeek ? '全员可调进度' : '仅房主可调进度';
  String get modeLabel => mode == WatchMode.websocket
      ? '实时 WebSocket'
      : mode == WatchMode.http
          ? '兼容轮询'
          : '未连接';

  /// 拉后端配置。接口不存在（后端没覆盖 PHP）时明确记下来，用于诊断。
  Future<void> loadConfig(QixingApi? api) async {
    if (api == null) return;
    _api = api;
    try {
      final env = await api.watchConfig();
      final Map<String, dynamic> d = env.payload is Map
          ? Map<String, dynamic>.from(env.payload as Map)
          : <String, dynamic>{};
      final String u = (d['ws_url'] ?? '').toString().trim();
      if (u.startsWith('ws://') || u.startsWith('wss://')) wsUrl = u;
      maxMembers = (d['max_members'] is num)
          ? (d['max_members'] as num).toInt()
          : 5;
      final String s = (d['stun'] ?? '').toString().trim();
      if (s.isNotEmpty) stun = s;
      _httpRoom = d['http_room'] == true || d['http_room'] == 1;
      // 后端已探测到本机没有 ws 守护进程：直接走兼容通道，零等待
      _skipWs = d.containsKey('ws_available') && d['ws_available'] == false;
      _apiReady = true;
    } catch (_) {
      _apiReady = false;
      _httpRoom = false;
      _skipWs = false;
    }
    notifyListeners();
  }

  /// 创建房间。返回是否成功；失败时 error / diagnostic 一定非空，页面可显示。
  Future<bool> createRoom({
    required Map<String, dynamic> mediaInfo,
    QixingApi? api,
    String name = '房主',
  }) async {
    media = mediaInfo;
    return _open(<String, dynamic>{
      't': 'create',
      'name': name,
      'media': mediaInfo,
    }, api: api);
  }

  Future<bool> joinRoom(String roomCode,
      {QixingApi? api, String name = '观众'}) async {
    return _open(<String, dynamic>{
      't': 'join',
      'code': roomCode.trim().toUpperCase(),
      'name': name,
    }, api: api);
  }

  Future<bool> _open(Map<String, dynamic> first, {QixingApi? api}) async {
    await loadConfig(api);
    // 恢复本地房间身份：退出页面 / 重启 App 后用同一个 cid 回到原房间，
    // 不占用 5 人名额；房主带 owner_token 恢复身份（服务端只有 close 才删）。
    final Map<String, String> ident = await AppPrefs.roomIdentity();
    _reset(keepError: false);
    _cid = ident['cid'] ?? '';
    final String savedToken = ident['ownerToken'] ?? '';
    if (savedToken.isNotEmpty) ownerToken = savedToken;
    if (ownerToken.isNotEmpty) first['owner_token'] = ownerToken;
    // 重新加入前先把上次的房间消息从本地缓存读回来：服务端 history 是权威，
    // 但断网 / 旧版后端没有 history 字段时，至少不会一进房间就是空的。
    final String targetCode = (first['code'] ?? '').toString().trim().toUpperCase();
    await _restoreLocalNotes(
        targetCode.isNotEmpty ? targetCode : (ident['code'] ?? ''));
    status = WatchStatus.connecting;
    error = '';
    diagnostic = '';
    notifyListeners();

    // 先试 WebSocket（需求指定的主通道）；3 秒连不上立刻降级，不再让用户干等。
    // 后端明确回报「本机没有 ws 守护进程」时跳过探测，直接走兼容通道。
    bool wsOk = false;
    if (!_skipWs) {
      wsOk = await _tryWs(first);
    } else {
      _wsTried = true;
    }
    if (wsOk) return true;
    if (_httpRoom && _apiReady) {
      return _startHttp(first);
    }

    _fail(_wsTried
        ? '连不上一起看服务，且后端未提供兼容通道'
        : '无法连接一起看服务',
        'WebSocket: $wsUrl\n'
            '后端接口: ${_apiReady ? "已连通，但未提供兼容通道" : "v1.watch/config 不可用（后端 PHP 未覆盖？）"}\n'
            '请确认：1) 已覆盖 WatchController.php / RoomStore.php；'
            '2) 浏览器打开 /icciu_api.php/v1.watch/ping 能返回 ok:true；'
            '3) 若要实时模式，启动 ws/room_server.php 并放行 9501 端口。');
    return false;
  }

  Future<bool> _tryWs(Map<String, dynamic> first) async {
    _wsTried = true;
    WebSocket? ws;
    try {
      ws = await WebSocket.connect(wsUrl)
          .timeout(const Duration(seconds: 3));
    } catch (_) {
      return false;
    }
    _ws = ws;
    mode = WatchMode.websocket;
    _sub = ws.listen(_onWsData, onError: (Object e) {
      if (status != WatchStatus.inRoom) {
        _fail('WebSocket 连接中断', '地址 $wsUrl');
      }
    }, onDone: () {
      if (status == WatchStatus.inRoom) {
        _fail('房间连接已断开', '服务端关闭了连接');
      }
    });
    _heartbeat?.cancel();
    _heartbeat = Timer.periodic(const Duration(seconds: 15), (_) {
      _send(<String, dynamic>{'t': 'ping'});
    });
    _sendWs(first);

    // 握手超时：发了 create/join 却一直收不到 created/joined，不能永远转圈。
    _handshakeTimer?.cancel();
    final Completer<bool> done = Completer<bool>();
    _handshakeTimer = Timer(const Duration(seconds: 6), () {
      if (!done.isCompleted && status != WatchStatus.inRoom) {
        _closeWsOnly();
        done.complete(false);
      }
    });
    void once() {
      if (status == WatchStatus.inRoom && !done.isCompleted) {
        _handshakeTimer?.cancel();
        done.complete(true);
      } else if (status == WatchStatus.error && !done.isCompleted) {
        done.complete(false);
      }
    }
    addListener(once);
    final bool ok = await done.future;
    removeListener(once);
    return ok;
  }

  void _closeWsOnly() {
    _heartbeat?.cancel();
    _heartbeat = null;
    _sub?.cancel();
    _sub = null;
    try {
      _ws?.close();
    } catch (_) {}
    _ws = null;
    if (mode == WatchMode.websocket) mode = WatchMode.none;
  }

  Future<bool> _startHttp(Map<String, dynamic> first) async {
    mode = WatchMode.http;
    _since = 0;
    // 不要清空 _cid：本地恢复的 cid 要继续用，避免重复占名额
    _pending
      ..clear()
      ..add(first);
    final bool ok = await _pollOnce();
    if (!ok) return false;
    _pollTimer?.cancel();
    _pollTimer = Timer.periodic(const Duration(milliseconds: 800), (_) {
      _pollOnce();
    });
    return true;
  }

  Future<bool> _pollOnce() async {
    final QixingApi? api = _api;
    if (api == null || mode != WatchMode.http) return false;
    final List<Map<String, dynamic>> batch =
        List<Map<String, dynamic>>.from(_pending);
    _pending.clear();
    try {
      final env = await api.watchRoom(<String, dynamic>{
        'cid': _cid,
        'code': code,
        'since': _since,
        'msgs': jsonEncode(batch),
      });
      final Map<String, dynamic> d = env.payload is Map
          ? Map<String, dynamic>.from(env.payload as Map)
          : <String, dynamic>{};
      final String cid = (d['cid'] ?? '').toString();
      if (cid.isNotEmpty) _cid = cid;
      final dynamic ev = d['events'];
      if (ev is List) {
        for (final dynamic e in ev) {
          if (e is Map) {
            final Map<String, dynamic> m =
                Map<String, dynamic>.from(e);
            final int seq = m['seq'] is int
                ? m['seq'] as int
                : int.tryParse('${m['seq'] ?? 0}') ?? 0;
            if (seq > _since) _since = seq;
            final dynamic msg = m['msg'];
            if (msg is Map) {
              _handle(Map<String, dynamic>.from(msg));
            }
          }
        }
      }
      _pollFailCount = 0;
      return true;
    } catch (e) {
      // 轮询偶发失败不立刻判死，累积 3 次才报错
      _pollFailCount++;
      if (batch.isNotEmpty && _pollFailCount < 3) {
        _pending.insertAll(0, batch);
      }
      if (_pollFailCount >= 3) {
        _fail('兼容通道连接失败', '接口 v1.watch/room 不可用：$e');
      }
      return false;
    }
  }

  int _pollFailCount = 0;

  void _onWsData(dynamic raw) {
    if (raw is! String) return;
    try {
      final dynamic decoded = jsonDecode(raw);
      if (decoded is Map) {
        _handle(Map<String, dynamic>.from(decoded));
      }
    } catch (_) {}
  }

  /// 两条通道共用的消息处理。
  void _handle(Map<String, dynamic> m) {
    final String t = (m['t'] ?? '').toString();
    if (t == 'hello') {
      self = (m['self'] ?? '').toString();
      return;
    }
    if (t == 'created' || t == 'joined') {
      status = WatchStatus.inRoom;
      error = '';
      code = (m['code'] ?? '').toString();
      self = (m['self'] ?? m['cid'] ?? self).toString();
      isOwner = m['owner'] == true;
      maxMembers = (m['max'] is num) ? (m['max'] as num).toInt() : 5;
      media = m['media'] is Map
          ? Map<String, dynamic>.from(m['media'] as Map)
          : <String, dynamic>{};
      // 老后端没有该字段时保持开放，不让旧版本用户突然失去进度控制。
      allowSeek = m.containsKey('allow_seek') ? m['allow_seek'] == true : true;
      final String tok = (m['owner_token'] ?? '').toString();
      if (tok.isNotEmpty) ownerToken = tok;
      AppPrefs.saveRoomIdentity(
              cid: self, code: code, ownerToken: ownerToken)
          .ignore();
      // 服务端在 created / joined 里下发完整房间历史，重新加入也能看到全部消息
      _applyHistory(m['history']);
      _applyAnchor(m['anchor']);
      _applyMembers(m['members']);
      notifyListeners();
      // 再主动拉一次独立历史接口：即使 joined 的 history 被网关裁掉、
      // 或后端是只带部分字段的旧版，也能补齐完整房间信息。
      _loadRemoteHistory();
      return;
    }
    if (t == 'members') {
      _applyMembers(m['members']);
      notifyListeners();
      return;
    }
    if (t == 'permission_changed') {
      allowSeek = m['allow_seek'] == true;
      error = '';
      notifyListeners();
      return;
    }
    if (t == 'anchor') {
      _applyAnchor(m);
      notifyListeners();
      return;
    }
    if (t == 'media_changed') {
      media = m['media'] is Map
          ? Map<String, dynamic>.from(m['media'] as Map)
          : <String, dynamic>{};
      _applyAnchor(m['anchor']);
      notifyListeners();
      return;
    }
    if (t == 'closed' || t == 'left') {
      // left 是 leaveRoom() 的回执：本地已退出，忽略即可，绝不清消息缓存。
      if (t == 'left' && status != WatchStatus.inRoom) return;
      final bool closed = t == 'closed';
      final String reason = (m['reason'] ?? '房间已关闭').toString();
      final String c = code;
      if (closed) {
        // 只有房主明确关闭房间才删除全部遗留缓存（本地 + 服务端）。
        AppPrefs.clearRoomIdentity().ignore();
        AppPrefs.clearRoomNotes(c).ignore();
        _clearNotes();
        ownerToken = '';
      }
      _reset(keepError: false);
      error = reason;
      diagnostic = closed
          ? '房主已关闭房间，所有数据已清除'
          : '已退出页面，房间与消息仍保留，可用邀请码重新加入';
      notifyListeners();
      return;
    }
    if (t == 'error') {
      final String msg = (m['msg'] ?? '操作失败').toString();
      if (status != WatchStatus.inRoom) {
        _fail(msg, '服务端返回错误：$msg');
      } else {
        error = msg;
        notifyListeners();
      }
      return;
    }
    if (t == 'signal' || t == 'chat') {
      if (t == 'chat') {
        final String from = (m['from'] ?? '').toString();
        final String name = (m['fromName'] ?? '观众').toString();
        final String text = (m['text'] ?? '').toString();
        // history 与实时广播可能同时到达，用 from|text|ts 去重
        final String key = 'chat|$from|$text|${m['ts'] ?? ''}';
        if (_seenNotes.add(key)) {
          notes.add(RoomNote('$name：$text',
              mine: from.isNotEmpty && from == self,
              name: name,
              key: key));
          if (notes.length > 200) notes.removeAt(0);
          _persistNotes();
          notifyListeners();
        }
      } else {
        final cb = onSignal;
        if (cb != null) cb(m);
      }
      return;
    }
  }

  /// 用服务端下发的完整历史重建本地消息列表（房主 close 之前一直保留）。
  ///
  /// v7.5：服务端 history 是权威完整列表；但**空数组不清本地**——旧版后端
  /// 可能下发 history:[]，一旦清空就把刚恢复的本地缓存冲掉了。
  void _applyHistory(dynamic v) {
    if (v is! List || v.isEmpty) return;
    _clearNotes();
    for (final dynamic e in v) {
      if (e is! Map) continue;
      final Map<String, dynamic> j = Map<String, dynamic>.from(e);
      final String kind = (j['kind'] ?? 'chat').toString();
      final String key =
          '$kind|${j['from'] ?? ''}|${j['text'] ?? ''}|${j['ts'] ?? ''}';
      if (!_seenNotes.add(key)) continue;
      if (kind == 'system') {
        notes.add(RoomNote((j['text'] ?? '').toString(),
            system: true, key: key));
      } else {
        final String from = (j['from'] ?? '').toString();
        final String name = (j['fromName'] ?? '观众').toString();
        notes.add(RoomNote('$name：${(j['text'] ?? '').toString()}',
            mine: from.isNotEmpty && from == self,
            name: name,
            key: key));
      }
    }
    if (notes.length > 200) {
      notes.removeRange(0, notes.length - 200);
    }
    _persistNotes();
  }

  /// 退出页面 / 重启 App 后从本地缓存恢复消息（按邀请码分房）。
  Future<void> _restoreLocalNotes(String code) async {
    final String c = code.trim().toUpperCase();
    if (c.isEmpty) return;
    final List<Map<String, dynamic>> cached = await AppPrefs.roomNotes(c);
    if (cached.isEmpty) return;
    _clearNotes();
    for (final Map<String, dynamic> m in cached) {
      final RoomNote? n = RoomNote.fromMap(m);
      if (n == null) continue;
      final String key = n.key.isNotEmpty
          ? n.key
          : 'local|${n.text}|${notes.length}';
      if (!_seenNotes.add(key)) continue;
      notes.add(RoomNote(n.text,
          system: n.system, mine: n.mine, name: n.name, key: key));
    }
    notifyListeners();
  }

  /// 每次消息变化都写回本地缓存；只有房主 closeRoom 会清掉它。
  void _persistNotes() {
    if (code.isEmpty) return;
    AppPrefs.saveRoomNotes(
            code, notes.map((RoomNote n) => n.toMap()).toList())
        .ignore();
  }

  /// 加入后主动拉一次完整房间信息：聊天历史 + 成员 + 媒体 + 锚点。
  /// 房主 close 之前服务端一直保留；接口不可用（旧后端）时静默用本地缓存。
  Future<void> _loadRemoteHistory() async {
    // WebSocket 主通道的房间数据在 ws 守护进程内存里，joined 已带完整
    // history，不必再去 PHP 文件房间查一次（那边根本没有这间房）。
    if (mode == WatchMode.websocket) return;
    final QixingApi? api = _api;
    final String c = code;
    if (api == null || c.isEmpty) return;
    try {
      final env = await api.watchHistory(c);
      if (!inRoom || code != c) return;
      final Map<String, dynamic> d = env.payload is Map
          ? Map<String, dynamic>.from(env.payload as Map)
          : <String, dynamic>{};
      if (d['closed'] == true) {
        AppPrefs.clearRoomIdentity().ignore();
        AppPrefs.clearRoomNotes(c).ignore();
        _clearNotes();
        ownerToken = '';
        _reset(keepError: false);
        error = (d['reason'] ?? '房间已关闭').toString();
        notifyListeners();
        return;
      }
      if (d['ok'] != true) return;
      _applyHistory(d['history']);
      if (d['members'] is List && (d['members'] as List).isNotEmpty) {
        _applyMembers(d['members']);
      }
      if (d['media'] is Map && (d['media'] as Map).isNotEmpty) {
        media = Map<String, dynamic>.from(d['media'] as Map);
      }
      if (d.containsKey('allow_seek')) {
        allowSeek = d['allow_seek'] == true;
      }
      _applyAnchor(d['anchor']);
      notifyListeners();
    } catch (_) {
      // 旧后端没有 v1.watch/history：本地缓存 + joined 里的历史已经够用
    }
  }

  void _clearNotes() {
    notes.clear();
    _seenNotes.clear();
  }

  /// 页面里插入一条本地系统提示（例如「已进入房间」）。
  void addSystemNote(String text) {
    final String key = 'local|$text|${DateTime.now().millisecondsSinceEpoch}';
    if (_seenNotes.add(key)) {
      notes.add(RoomNote(text, system: true, key: key));
      if (notes.length > 200) notes.removeAt(0);
      _persistNotes();
    }
  }

  void _applyAnchor(dynamic v) {
    if (v is! Map) return;
    final WatchAnchor a =
        WatchAnchor.fromJson(Map<String, dynamic>.from(v));
    if (a.ver < _ver) return; // 乱序保护
    _ver = a.ver;
    anchor = a;
    // 用本地接收时刻插值，避开设备时钟与服务器时钟偏差。
    _anchorReceivedAt = DateTime.now().millisecondsSinceEpoch;
  }

  void _applyMembers(dynamic v) {
    if (v is! List) return;
    members = v.map((dynamic e) {
      final Map<String, dynamic> j = Map<String, dynamic>.from(e as Map);
      return WatchMember(
        (j['id'] ?? '').toString(),
        (j['name'] ?? '观众').toString(),
        j['owner'] == true,
      );
    }).toList();
  }

  /// 锚点公式：播放中按经过的墙钟时间线性插值，暂停时固定。
  double expectedMediaTime() {
    final WatchAnchor? a = anchor;
    if (a == null) return 0;
    final double elapsed =
        (DateTime.now().millisecondsSinceEpoch - _anchorReceivedAt) / 1000.0;
    if (!a.playing || elapsed < 0) return a.t;
    return a.t + elapsed;
  }

  /// 提交新的播放锚点。注意：这里用 time 字段，绝不能再占用消息类型 t。
  /// 房主锁定进度后，普通成员本地就不发（服务端也会拒，双保险）。
  void submitAnchor({required bool playing, required double t}) {
    if (!inRoom || !canSeekProgress) return;
    _ver += 1;
    _applyAnchor(<String, dynamic>{
      'playing': playing,
      'time': t,
      'ts': DateTime.now().millisecondsSinceEpoch,
      'ver': _ver,
    });
    _send(<String, dynamic>{
      't': 'anchor',
      'ver': _ver,
      'playing': playing,
      'time': t,
    });
    notifyListeners();
  }

  void requestSync() {
    if (inRoom) _send(<String, dynamic>{'t': 'sync_request'});
  }

  /// 房主开关「成员可调整观看进度」。乐观更新，服务端广播 permission_changed
  /// 后全员同步（包括刚加入、还没收到这条消息的成员）。
  void setSeekPermission(bool allow) {
    if (!inRoom || !isOwner) return;
    allowSeek = allow;
    notifyListeners();
    _send(<String, dynamic>{
      't': 'set_permission',
      'allow_seek': allow,
    });
  }

  void setMedia(Map<String, dynamic> mediaInfo) {
    if (!inRoom || !isOwner) return;
    media = mediaInfo;
    _send(<String, dynamic>{'t': 'media', 'media': mediaInfo});
    notifyListeners();
  }

  void sendSignal(String to, Map<String, dynamic> data) {
    if (!inRoom) return;
    final Map<String, dynamic> m = <String, dynamic>{
      't': 'signal',
      'to': to,
    };
    // 外部数据不能覆盖消息类型与路由字段
    data.forEach((String k, dynamic v) {
      if (k != 't' && k != 'from' && k != 'fromName') m[k] = v;
    });
    _send(m);
  }

  void sendChat(String text) {
    if (!inRoom || text.trim().isEmpty) return;
    _send(<String, dynamic>{'t': 'chat', 'text': text.trim()});
  }

  Future<void> closeRoom() async {
    if (!inRoom || !isOwner) return;
    final String c = code;
    _send(<String, dynamic>{'t': 'close'});
    await _flush(200);
    // 房主关闭 = 唯一删除缓存的时机（服务端墓碑 + 本地消息 + 房间身份）
    AppPrefs.clearRoomIdentity().ignore();
    AppPrefs.clearRoomNotes(c).ignore();
    _clearNotes();
    ownerToken = '';
    _reset(keepError: false);
    notifyListeners();
  }

  Future<void> leaveRoom() async {
    if (!inRoom) return;
    _persistNotes();
    _send(<String, dynamic>{'t': 'leave'});
    await _flush(200);
    // 只退出页面：服务端房间与聊天历史继续保留，本地消息也留着，
    // 重新输入邀请码加入即可看到完整信息。绝不在这里清缓存。
    _reset(keepError: false);
    notifyListeners();
  }

  /// 让待发消息在关闭连接前真正发出去（原来直接 close 会丢帧）。
  Future<void> _flush(int ms) async {
    if (mode == WatchMode.http && _pending.isNotEmpty) {
      await _pollOnce();
    }
    await Future<void>.delayed(Duration(milliseconds: ms));
  }

  void _send(Map<String, dynamic> m) {
    if (mode == WatchMode.websocket) {
      _sendWs(m);
    } else if (mode == WatchMode.http) {
      _pending.add(m);
    }
  }

  void _sendWs(Map<String, dynamic> m) {
    try {
      _ws?.add(jsonEncode(m));
    } catch (_) {}
  }

  void _fail(String msg, String detail) {
    error = msg;
    diagnostic = detail;
    status = WatchStatus.error;
    _closeWsOnly();
    _pollTimer?.cancel();
    _pollTimer = null;
    _handshakeTimer?.cancel();
    notifyListeners();
  }

  void _reset({bool keepError = false}) {
    _heartbeat?.cancel();
    _heartbeat = null;
    _sub?.cancel();
    _sub = null;
    try {
      _ws?.close();
    } catch (_) {}
    _ws = null;
    _pollTimer?.cancel();
    _pollTimer = null;
    _handshakeTimer?.cancel();
    _handshakeTimer = null;
    _pending.clear();
    status = WatchStatus.idle;
    mode = WatchMode.none;
    code = '';
    self = '';
    _cid = '';
    _since = 0;
    _ver = 0;
    _pollFailCount = 0;
    isOwner = false;
    allowSeek = true;
    members = <WatchMember>[];
    anchor = null;
    media = <String, dynamic>{};
    if (!keepError) {
      error = '';
      diagnostic = '';
    }
  }

  @override
  void dispose() {
    _reset();
    super.dispose();
  }
}
