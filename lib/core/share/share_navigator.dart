import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import '../../features/watch_together/room_client.dart';
import '../network/api_client.dart';
import '../../state/app_state.dart';
import 'share_code.dart';

/// 安卓原生桥：读外部拉起的 intent data、把海报 PNG 交给系统分享。
/// Windows 端没有这个通道，调用一律返回 null / false，不抛异常。
class NativeShareBridge {
  NativeShareBridge._();
  static const MethodChannel _channel =
      MethodChannel('com.qxys.fs/native');

  /// 取出并消费一次外部拉起的链接（冷启动 intent 或 onNewIntent）。
  static Future<String?> consumeIntentLink() async {
    try {
      final String? s = await _channel.invokeMethod<String>('consumeIntentLink');
      return s;
    } on MissingPluginException catch (_) {
      return null;
    } on PlatformException catch (_) {
      return null;
    }
  }

  /// 从系统相册选一张图片，复制到 App 缓存后返回本地路径，
  /// 供 mobile_scanner 的 analyzeImage 解析二维码（仅安卓实现）。
  static Future<String?> pickImagePath() async {
    try {
      return await _channel.invokeMethod<String>('pickImagePath');
    } on MissingPluginException catch (_) {
      return null;
    } on PlatformException catch (_) {
      return null;
    }
  }

  /// 系统分享图片（安卓把 PNG 写进相册再发 ACTION_SEND）。
  static Future<bool> sharePng(List<int> bytes, String name) async {
    try {
      final bool? ok = await _channel.invokeMethod<bool>(
        'sharePng',
        <String, dynamic>{'bytes': bytes, 'name': name},
      );
      return ok ?? false;
    } catch (_) {
      return false;
    }
  }
}

/// 分享码 → 指定页面。三种入口（口令、二维码、外部拉起）共用。
class ShareNavigator {
  ShareNavigator._();

  /// 已处理过的加密码，避免同一条剪贴板/intent 反复弹页面。
  static String _lastHandled = '';

  static void reset() => _lastHandled = '';

  /// 从一段文本（剪贴板 / 扫码 / intent data）识别并进入指定页面。
  /// 返回是否识别成功。
  static bool openText(BuildContext context, String text) {
    final ShareCodeHit? hit = ShareCode.fromText(text);
    if (hit == null) return false;
    if (hit.code == _lastHandled) return true; // 已处理，静默
    _lastHandled = hit.code;
    openTarget(context, hit.target);
    return true;
  }

  /// 冷启动 / 回前台时把识别结果挂到 AppState，由开屏结束后消费。
  static Future<void> captureExternal(BuildContext context) async {
    final AppState state = context.read<AppState>();
    if (state.pendingShare != null) return;
    String? raw = await NativeShareBridge.consumeIntentLink();
    ShareCodeHit? hit = raw == null ? null : ShareCode.fromText(raw);
    if (hit == null) {
      // 读取第一个剪贴板（口令分享）
      try {
        final ClipboardData? data =
            await Clipboard.getData(Clipboard.kTextPlain);
        final String t = data?.text?.trim() ?? '';
        if (t.isNotEmpty) hit = ShareCode.fromText(t);
      } catch (_) {}
    }
    if (hit == null || hit.code == _lastHandled) return;
    _lastHandled = hit.code;
    state.pendingShare = hit.target;
    // 已经过了开屏（App 在前台被再次拉起 / 回前台）：立刻导航。
    // go_router 各小版本的 RouteMatchList 字段不同，用动态读取 + 兜底。
    String loc = '';
    try {
      final dynamic conf =
          GoRouter.of(context).routerDelegate.currentConfiguration;
      loc = (conf.uri as Uri).toString();
    } catch (_) {
      loc = '';
    }
    if (loc.isNotEmpty && !loc.startsWith('/splash')) {
      state.takePendingShare();
      openTarget(context, hit.target);
    }
  }

  static void openTarget(BuildContext context, ShareTarget t) {
    Future<void>.microtask(() async {
      if (!context.mounted) return;
      final AppState state = context.read<AppState>();
      // 等 api 就绪（冷启动时 restore cookie 很快，通常不用等）
      for (int i = 0; i < 40 && context.mounted; i++) {
        if (state.api != null) break;
        await Future<void>.delayed(const Duration(milliseconds: 200));
      }
      if (!context.mounted) return;
      if (t.isWatch) {
        await _joinWatch(context, t);
        return;
      }
      if (t.vodId <= 0) return;
      if (t.type == ShareTarget.player) {
        context.go('/player', extra: <String, dynamic>{
          'url': '',
          'title': t.name,
          'vodId': t.vodId,
          'sid': t.sid,
          'nid': t.nid,
          'sourceKey': t.sourceKey,
          'sourceName': t.sourceName,
          'mode': 'direct',
          'ua': '',
          'parseApi': '',
        });
      } else {
        context.go('/detail/${t.vodId}');
      }
    });
  }

  static Future<void> _joinWatch(BuildContext context, ShareTarget t) async {
    final AppState state = context.read<AppState>();
    final WatchSession session = context.read<WatchSession>();
    final QixingApi? api = state.api;
    if (api == null) return;
    bool ok = false;
    try {
      ok = await session.joinRoom(t.roomCode, api: api, name: '观众');
    } catch (_) {}
    if (!context.mounted) return;
    if (ok && session.inRoom) {
      context.go('/watch/room');
    } else {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
          const SnackBar(content: Text('房间已失效或网络异常，可到「一起看」输入邀请码')));
      context.go('/watch');
    }
  }

  /// 把口令文案复制到剪贴板并提示。
  static Future<void> copyCommand(BuildContext context, ShareTarget t) async {
    await Clipboard.setData(ClipboardData(text: ShareCode.commandText(t)));
    // 分享出去的口令下次自己复制回来不应重复导航
    _lastHandled = ShareCode.encode(t);
    if (context.mounted) {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
          const SnackBar(content: Text('分享口令已复制，发给好友即可直达')));
    }
  }
}
