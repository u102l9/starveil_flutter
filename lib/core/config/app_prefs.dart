import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';

/// 本地偏好：搜索历史、公告抑制、公告总开关、协议同意。
///
/// 公告抑制存的是「签名」而不是公告 id：签名 = id:updated_at:force。
/// 后端改了标题/正文/强制开关之后 updated_at 会变，签名随之变化，
/// 于是同一条公告的新版本会重新弹一次——这正是「以后又改成强制，还是会弹」的要求。
/// 强制公告直接忽略抑制表，由 notice_dialog 判定。
class AppPrefs {
  static const String _history = 'qxys_search_history';
  static const String _muted = 'qxys_notice_muted';
  static const String _noticeEnabled = 'qxys_notice_enabled';
  static const String _agreed = 'qxys_agreed_terms';
  static const String _roomCid = 'qxys_room_cid';
  static const String _roomCode = 'qxys_room_code';
  static const String _roomToken = 'qxys_room_owner_token';
  static const String _roomNotesPrefix = 'qxys_room_notes_';
  static const int _historyMax = 12;

  static Future<List<String>> searchHistory() async {
    try {
      final p = await SharedPreferences.getInstance();
      return p.getStringList(_history) ?? <String>[];
    } catch (_) {
      return <String>[];
    }
  }

  static Future<void> addSearch(String word) async {
    final w = word.trim();
    if (w.isEmpty) return;
    try {
      final p = await SharedPreferences.getInstance();
      final list = p.getStringList(_history) ?? <String>[];
      list.remove(w);
      list.insert(0, w);
      await p.setStringList(_history, list.take(_historyMax).toList());
    } catch (_) {}
  }

  static Future<void> clearSearch() async {
    try {
      final p = await SharedPreferences.getInstance();
      await p.remove(_history);
    } catch (_) {}
  }

  static Future<Set<String>> mutedNotices() async {
    try {
      final p = await SharedPreferences.getInstance();
      return (p.getStringList(_muted) ?? <String>[]).toSet();
    } catch (_) {
      return <String>{};
    }
  }

  static Future<void> muteNotice(String signature) async {
    if (signature.isEmpty) return;
    try {
      final p = await SharedPreferences.getInstance();
      final set = (p.getStringList(_muted) ?? <String>[]).toSet();
      set.add(signature);
      await p.setStringList(_muted, set.toList());
    } catch (_) {}
  }

  static Future<void> clearMutedNotices() async {
    try {
      final p = await SharedPreferences.getInstance();
      await p.remove(_muted);
    } catch (_) {}
  }

  /// 设置页的「接收公告」总开关。默认开；关掉后所有非强制公告都不弹。
  static Future<bool> noticesEnabled() async {
    try {
      final p = await SharedPreferences.getInstance();
      return p.getBool(_noticeEnabled) ?? true;
    } catch (_) {
      return true;
    }
  }

  static Future<void> setNoticesEnabled(bool value) async {
    try {
      final p = await SharedPreferences.getInstance();
      await p.setBool(_noticeEnabled, value);
    } catch (_) {}
  }

  static Future<bool> agreedTerms() async {
    try {
      final p = await SharedPreferences.getInstance();
      return p.getBool(_agreed) ?? false;
    } catch (_) {
      return false;
    }
  }

  static Future<int> themeModeRaw() => themeModeIndex();
  static Future<void> setThemeModeRaw(int v) => setThemeModeIndex(v);
  static Future<int> accentRaw() => accentIndex();
  static Future<void> setAccentRaw(int v) => setAccentIndex(v);

  static Future<void> setAgreedTerms(bool value) async {
    try {
      final p = await SharedPreferences.getInstance();
      await p.setBool(_agreed, value);
    } catch (_) {}
  }

  /// 一起看房间身份：退出页面 / 重启 App 后仍能用同一个 cid 回到原房间，
  /// 房主凭 owner_token 恢复身份（服务端只有房主 close 才删房间）。
  static Future<Map<String, String>> roomIdentity() async {
    try {
      final p = await SharedPreferences.getInstance();
      return <String, String>{
        'cid': p.getString(_roomCid) ?? '',
        'code': p.getString(_roomCode) ?? '',
        'ownerToken': p.getString(_roomToken) ?? '',
      };
    } catch (_) {
      return <String, String>{'cid': '', 'code': '', 'ownerToken': ''};
    }
  }

  static Future<void> saveRoomIdentity({
    required String cid,
    required String code,
    required String ownerToken,
  }) async {
    try {
      final p = await SharedPreferences.getInstance();
      await p.setString(_roomCid, cid);
      await p.setString(_roomCode, code);
      if (ownerToken.isNotEmpty) await p.setString(_roomToken, ownerToken);
    } catch (_) {}
  }

  static Future<void> clearRoomIdentity() async {
    try {
      final p = await SharedPreferences.getInstance();
      await p.remove(_roomCid);
      await p.remove(_roomCode);
      await p.remove(_roomToken);
    } catch (_) {}
  }

  /// 房间消息本地缓存（按邀请码分房）。
  ///
  /// 服务端 RoomStore 在房主 close 之前一直保留 history，但用户可能
  /// 「退出页面 → 断网 → 重新加入」，或者后端还是旧版没有 history 字段。
  /// 本地这份作为兜底：只有房主明确关闭房间时才清，其余情况一直保留。
  static String _notesKey(String code) =>
      _roomNotesPrefix + code.trim().toUpperCase();

  static Future<List<Map<String, dynamic>>> roomNotes(String code) async {
    if (code.trim().isEmpty) return <Map<String, dynamic>>[];
    try {
      final p = await SharedPreferences.getInstance();
      final String raw = p.getString(_notesKey(code)) ?? '';
      if (raw.isEmpty) return <Map<String, dynamic>>[];
      final dynamic d = jsonDecode(raw);
      if (d is! List) return <Map<String, dynamic>>[];
      return d
          .whereType<Map>()
          .map((Map e) => Map<String, dynamic>.from(e))
          .toList();
    } catch (_) {
      return <Map<String, dynamic>>[];
    }
  }

  static Future<void> saveRoomNotes(
      String code, List<Map<String, dynamic>> notes) async {
    if (code.trim().isEmpty) return;
    try {
      final p = await SharedPreferences.getInstance();
      // 只留最后 200 条，与服务端 MAX_HISTORY 一致
      final List<Map<String, dynamic>> tail = notes.length > 200
          ? notes.sublist(notes.length - 200)
          : notes;
      await p.setString(_notesKey(code), jsonEncode(tail));
    } catch (_) {}
  }

  static Future<void> clearRoomNotes(String code) async {
    if (code.trim().isEmpty) return;
    try {
      final p = await SharedPreferences.getInstance();
      await p.remove(_notesKey(code));
    } catch (_) {}
  }
}


/// 外观：ThemeModePref.index / AccentPreset.index，用 int 存避免枚举变更导致解析失败。
///
/// 注意：这两个函数不能 import theme.dart（theme.dart 反过来 import 了本文件），
/// 所以只返回 int，由 ThemeState 转成枚举。
Future<int> themeModeIndex() async {
  try {
    final p = await SharedPreferences.getInstance();
    return p.getInt('qxys_theme_mode') ?? 0;
  } catch (_) {
    return 0;
  }
}

Future<void> setThemeModeIndex(int v) async {
  try {
    final p = await SharedPreferences.getInstance();
    await p.setInt('qxys_theme_mode', v);
  } catch (_) {}
}

Future<int> accentIndex() async {
  try {
    final p = await SharedPreferences.getInstance();
    return p.getInt('qxys_accent_preset') ?? 0;
  } catch (_) {
    return 0;
  }
}

Future<void> setAccentIndex(int v) async {
  try {
    final p = await SharedPreferences.getInstance();
    await p.setInt('qxys_accent_preset', v);
  } catch (_) {}
}
