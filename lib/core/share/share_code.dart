import 'dart:convert';
import 'package:crypto/crypto.dart';
import '../config/app_config.dart';

/// 一次分享的目标：详情页 / 播放页 / 一起看房间。
///
/// 口令、二维码链接、外部拉起三种入口解出来都是它，导航只认这一份数据。
class ShareTarget {
  ShareTarget({
    required this.type,
    this.vodId = 0,
    this.sid = 1,
    this.nid = 1,
    this.gi = 0,
    this.ei = 0,
    this.sourceKey = '',
    this.sourceName = '',
    this.epName = '',
    this.name = '',
    this.pic = '',
    this.roomCode = '',
  });

  /// detail / player / watch
  final String type;
  final int vodId;
  final int sid;
  final int nid;
  final int gi;
  final int ei;
  final String sourceKey;
  final String sourceName;
  final String epName;
  final String name;
  final String pic;
  final String roomCode;

  static const String detail = 'detail';
  static const String player = 'player';
  static const String watch = 'watch';

  bool get isWatch => type == watch;
  bool get valid => isWatch ? roomCode.trim().length == 6 : vodId > 0;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'm': 'QX', // 魔数，解密后校验
        't': type == watch ? 'w' : (type == player ? 'p' : 'd'),
        'v': vodId,
        's': sid,
        'n': nid,
        'g': gi,
        'e': ei,
        'k': sourceKey,
        'sn': sourceName,
        'en': epName,
        'nm': name,
        'pc': pic,
        'r': roomCode,
      };

  static ShareTarget fromJson(Map<String, dynamic> j) {
    int i(dynamic v, [int d = 0]) =>
        v is int ? v : int.tryParse('${v ?? ''}') ?? d;
    final String t = (j['t'] ?? 'd').toString();
    return ShareTarget(
      type: t == 'w' ? watch : (t == 'p' ? player : detail),
      vodId: i(j['v']),
      sid: i(j['s'], 1),
      nid: i(j['n'], 1),
      gi: i(j['g']),
      ei: i(j['e']),
      sourceKey: (j['k'] ?? '').toString(),
      sourceName: (j['sn'] ?? '').toString(),
      epName: (j['en'] ?? '').toString(),
      name: (j['nm'] ?? '').toString(),
      pic: (j['pc'] ?? '').toString(),
      roomCode: (j['r'] ?? '').toString().trim().toUpperCase(),
    );
  }
}

/// 分享码加密 / 解密与三种入口的链接格式。
///
/// 口令里**不出现任何明文参数**（影片 id、房间码、线路、集数都加密）：
/// payload JSON → UTF8 → 与 SHA256 派生密钥流异或 → base64url → `QXYS1.` 前缀。
/// 对称密钥内置在客户端，纯 Dart 实现，不加平台依赖。
class ShareCode {
  ShareCode._();

  static const String prefix = 'QXYS1.';
  static const String _secret = 'qixingshare-v1-8f3c2a19';
  static const String _magic = 'QX';

  /// 站点根介绍页：浏览器扫码打开它，页内按钮再拉起 App。
  static String get webBase => '${AppConfig.baseUrl}/share.html';

  static List<int> _keystream(int len) {
    final List<int> out = <int>[];
    int block = 0;
    while (out.length < len) {
      out.addAll(sha256.convert(utf8.encode('$_secret|$block')).bytes);
      block++;
    }
    return out.sublist(0, len);
  }

  static String _xor(String json) {
    final List<int> src = utf8.encode(json);
    final List<int> key = _keystream(src.length);
    return base64UrlEncode(List<int>.generate(
        src.length, (int i) => src[i] ^ key[i]))
        .replaceAll('=', '');
  }

  static String? _unxor(String code) {
    try {
      String padded = code;
      while (padded.length % 4 != 0) padded += '=';
      final List<int> src = base64Url.decode(padded);
      final List<int> key = _keystream(src.length);
      return utf8.decode(List<int>.generate(
          src.length, (int i) => src[i] ^ key[i]));
    } catch (_) {
      return null;
    }
  }

  /// 目标 → 加密码（口令与链接里的 c 参数都是它）。
  static String encode(ShareTarget t) =>
      prefix + _xor(jsonEncode(t.toJson()));

  /// 加密码 → 目标；格式不对 / 校验不过一律返回 null。
  static ShareTarget? decode(String code) {
    final String c = code.trim();
    if (!c.startsWith(prefix)) return null;
    final String? raw = _unxor(c.substring(prefix.length));
    if (raw == null) return null;
    try {
      final dynamic d = jsonDecode(raw);
      if (d is! Map) return null;
      final Map<String, dynamic> j = d.map((k, v) => MapEntry('$k', v));
      if (j['m'] != _magic) return null;
      final ShareTarget t = ShareTarget.fromJson(j);
      return t.valid ? t : null;
    } catch (_) {
      return null;
    }
  }

  /// 口令 / 外部拉起用的深链。
  static String qxysLink(ShareTarget t) => 'qxys://open?c=${encode(t)}';

  /// 二维码内容：浏览器可打开的介绍页链接。
  static String webLink(ShareTarget t) => '$webBase?c=${encode(t)}';

  /// 从任意文本（粘贴的口令 / 扫码结果 / intent data）里认出旗星影视分享码。
  /// 兼容三种形态：完整深链、介绍页链接、裸口令。
  static ShareCodeHit? fromText(String text) {
    if (text.trim().isEmpty) return null;
    final String s = text.trim();
    // ① 链接里的 c= 参数
    final RegExp link = RegExp(r'[?&]c=(QXYS1\.[A-Za-z0-9_\-]+)');
    final RegExpMatch? m = link.firstMatch(s);
    if (m != null) return _hit(m.group(1), s);
    // ② 裸口令（文案里用 ⟪⟫ 包起来，也接受直接复制的裸码）
    final RegExp code = RegExp(r'QXYS1\.[A-Za-z0-9_\-]+');
    final RegExpMatch? cm = code.firstMatch(s);
    if (cm != null) return _hit(cm.group(0), s);
    return null;
  }

  static ShareCodeHit? _hit(String? code, String raw) {
    if (code == null) return null;
    final ShareTarget? t = decode(code);
    if (t == null) return null;
    return ShareCodeHit(target: t, code: code, raw: raw);
  }

  /// 分享文案：只含品牌、片名/集数与加密口令，不含任何明文参数。
  static String commandText(ShareTarget t) {
    if (t.isWatch) {
      final String title = t.name.trim().isEmpty ? '一部好片' : '《${t.name.trim()}》';
      return '【旗星影视·一起看】好友邀请你一起看$title\n'
          '复制这段口令，打开旗星影视即可自动进入房间\n'
          '⟪${encode(t)}⟫\n'
          '好片，随时开场';
    }
    final String title = t.name.trim().isEmpty ? '一部好片' : '《${t.name.trim()}》';
    final String src = t.sourceName.trim().isNotEmpty
        ? ' · 线路「${t.sourceName.trim()}」'
        : '';
    final String ep = t.epName.trim().isNotEmpty
        ? ' · ${t.epName.trim()}'
        : '';
    return '【旗星影视】好友给你分享$title$src$ep\n'
        '复制这段口令，打开旗星影视即可直达\n'
        '⟪${encode(t)}⟫\n'
        '好片，随时开场';
  }
}

/// 一次识别结果。
class ShareCodeHit {
  ShareCodeHit({required this.target, required this.code, required this.raw});
  final ShareTarget target;
  final String code;
  final String raw;
}
