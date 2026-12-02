import 'package:flutter/services.dart';
import 'capabilities.dart';

/// 手机端保留的原生能力桥（投屏 / 激励视频）。
/// Android 侧 MainActivity 已注册同名 channel，接回原项目的 Cast / TradPlus 模块即可；
/// 桌面端不注册，直接返回 false，UI 入口也不显示。
class NativeBridge {
  static const _channel = MethodChannel('com.qxys.fs/native');

  static Future<bool> cast(String url, String title) async {
    if (!Capabilities.castDlna) return false;
    try {
      final r = await _channel.invokeMethod<bool>(
          'cast', <String, dynamic>{'url': url, 'title': title});
      return r ?? false;
    } catch (_) {
      return false;
    }
  }

  static Future<bool> showRewardedAd(String slot) async {
    if (!Capabilities.rewardedAd) return false;
    try {
      final r = await _channel.invokeMethod<bool>(
          'rewardedAd', <String, dynamic>{'slot': slot});
      return r ?? false;
    } catch (_) {
      return false;
    }
  }
}
