/// 独立版配置：接口地址与应用身份写死在这里。
///
/// 界面上不提供、也不展示任何服务器地址；用户装完打开就是自己的 App。
/// 以后要换站，只改 baseUrl 这一行，重新打包即可。
class AppConfig {
  /// 内置服务地址，scheme 必须写清（http / https）。
  /// 冷启动直接使用，不做地址探测；任何页面都不会把它当文字显示出来。
  static const String baseUrl = 'http://ys.qist.top:81';

  static const String appName = '旗星影视';
  static const String slogan = '好片，随时开场';
  static const String brandEn = 'QIXING PICTURES';
  static const String version = '1.0.0';
  /// 与后端 v1.main/version 的 code 比较；发新版时 +1，后台填更大的 code 才会提示。
  static const int buildNumber = 1;
  static const String copyright = '© 2026 旗星影视';

  /// 一起看房间服务的端口（守护进程 room_server.php）。
  /// 真实地址优先由 v1.watch/config 下发，这里只是后端没升级时的兜底。
  static const int wsPort = 9501;

  static String get fallbackWsUrl {
    final Uri u = Uri.parse(baseUrl);
    final String scheme = u.scheme == 'https' ? 'wss' : 'ws';
    return scheme + '://' + u.host + ':' + wsPort.toString();
  }
}
