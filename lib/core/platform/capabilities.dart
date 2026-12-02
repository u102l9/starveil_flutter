import 'dart:io' show Platform;

/// 端能力矩阵：全量版，手机端保留全部能力；
/// 桌面端砍掉没有对应物的（投屏 / 广告 SDK / 短信 / 推送 / 应用内安装 / 系统分享）。
class Capabilities {
  static bool get isWindows => Platform.isWindows;
  static bool get isAndroid => Platform.isAndroid;
  static bool get isDesktop =>
      Platform.isWindows || Platform.isLinux || Platform.isMacOS;
  static bool get isMobile => Platform.isAndroid || Platform.isIOS;

  // 桌面砍掉
  static bool get castDlna => isMobile;
  static bool get rewardedAd => isMobile;
  static bool get smsAuth => isMobile;
  static bool get pushNotify => isMobile;
  static bool get inAppInstall => isAndroid;
  static bool get systemShare => isMobile;

  // 两端都有
  static bool get player => true;
  static bool get danmaku => true;
  static bool get shortPlay => true;
  static bool get live => true;
  static bool get topic => true;
  static bool get member => true;
  static bool get payment => true;
  static bool get tasks => true;
  static bool get comment => true;
  static bool get feedback => true;
  static bool get message => true;
  static bool get history => true;
  static bool get favorites => true;
  static bool get search => true;
  static bool get versionCheck => true;

  static String get platformLabel => isWindows ? 'Windows' : 'Android';
}
