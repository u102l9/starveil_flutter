import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../core/config/app_prefs.dart';
import '../shared/widgets.dart';
import '../shared/ui/kit.dart';
import '../state/app_state.dart';
import '../theme.dart';

/// 首启公告。
///
/// 规则（与后端「公告」页一一对应）：
/// - force = 1：每次打开 App 都弹，忽略本机任何抑制记录；
/// - force = 0：可在弹窗里勾「不再提示」，本地按签名 id:updated_at 记住；
///   后端改了标题/正文导致 updated_at 变化，签名随之变化，会重新弹一次；
///   后端把这条公告改成强制，走 force 分支，照样每次都弹；
/// - 设置页可关掉「接收公告」总开关，或清空抑制记录重新接收。
class NoticeDialog {
  static String signature(Map<String, dynamic> a) {
    final int id = int.tryParse('${a['id'] ?? 0}') ?? 0;
    final String stamp =
        (a['updated_at'] ?? a['updated'] ?? a['version'] ?? '0').toString();
    return '$id:$stamp';
  }

  static bool isForced(Map<String, dynamic> a) {
    final dynamic v = a['force'] ?? a['forced'] ?? a['force_popup'];
    return v == 1 || v == true || v == '1' || v == 'true';
  }

  static Future<void> maybeShow(BuildContext context) async {
    final Map<String, dynamic>? a = context.read<AppState>().announcement;
    if (a == null) return;
    final int id = int.tryParse('${a['id'] ?? 0}') ?? 0;
    final String content = '${a['content'] ?? ''}'.trim();
    if (id <= 0 || content.isEmpty) return;

    final bool force = isForced(a);
    if (!force) {
      if (!await AppPrefs.noticesEnabled()) return;
      final Set<String> muted = await AppPrefs.mutedNotices();
      if (muted.contains(signature(a)) || muted.contains('$id:')) return;
    }
    if (!context.mounted) return;
    await _show(context, a, force);
  }

  /// 设置页「查看当前公告」：绕过抑制直接打开，供用户随时翻看。
  static Future<void> showNow(BuildContext context) async {
    final Map<String, dynamic>? a = context.read<AppState>().announcement;
    if (a == null || '${a['content'] ?? ''}'.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('当前没有公告')));
      return;
    }
    await _show(context, a, isForced(a));
  }

  static Future<void> _show(
      BuildContext context, Map<String, dynamic> a, bool force) async {
    final String title = '${a['title'] ?? '公告'}';
    final String content = '${a['content'] ?? ''}'.trim();
    bool mute = false;

    await showDialog<void>(
      context: context,
      barrierDismissible: force ? false : true,
      builder: (BuildContext c) => StatefulBuilder(
        builder: (BuildContext c2, StateSetter setLocal) => Dialog(
          backgroundColor: c2.qx.tintStrong,
          shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(UiTokens.rLg),
              side: BorderSide(color: c2.qx.border)),
          child: Padding(
            padding: EdgeInsets.fromLTRB(22, 22, 22, 18),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(title,
                    style: TextStyle(
                        fontSize: UiTokens.t17,
                        fontWeight: FontWeight.w600,
                        color: Brand.text)),
                SizedBox(height: 14),
                ConstrainedBox(
                  constraints: BoxConstraints(maxHeight: 260),
                  child: SingleChildScrollView(
                    child: Text(content,
                        style: TextStyle(
                            fontSize: UiTokens.t14, color: Brand.sub, height: 1.75)),
                  ),
                ),
                SizedBox(height: 18),
                if (!force)
                  GestureDetector(
                    onTap: () => setLocal(() => mute = !mute),
                    child: Row(
                      children: <Widget>[
                        SizedBox(
                          width: 20,
                          height: 20,
                          child: Checkbox(
                            value: mute,
                            activeColor: Brand.accent,
                            checkColor: Brand.onAccent,
                            side: BorderSide(color: Brand.faint),
                            onChanged: (bool? v) =>
                                setLocal(() => mute = v ?? false),
                          ),
                        ),
                        SizedBox(width: 8),
                        Text('不再提示这条公告',
                            style: TextStyle(
                                fontSize: 12.5, color: Brand.sub)),
                      ],
                    ),
                  ),
                SizedBox(height: 16),
                GoldButton(
                  label: '知道了',
                  onTap: () async {
                    if (mute && !force) {
                      await AppPrefs.muteNotice(signature(a));
                    }
                    if (c.mounted) Navigator.of(c).pop();
                  },
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
