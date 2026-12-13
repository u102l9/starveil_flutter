/// 服务器地址归一化。
///
/// 客户端地址写死在 AppConfig.baseUrl 且**必须写清 http / https**，
/// 因此这里只做解析，不再有「裸地址先试 https 再回退 http」的地址探测：
/// 那次探测打的正是 v1.main/startup，响应体会被丢掉，白白多一个 RTT。
///
/// 支持子目录部署（http://host:81/sub → 路径自动加 /sub 前缀）。
class ServerEndpoint {
  ServerEndpoint({
    required this.scheme,
    required this.host,
    this.port,
    this.basePath = '',
  });

  final String scheme;
  final String host;
  final int? port;
  final String basePath;

  bool get isSecure => scheme == 'https';

  String get origin {
    final p = port == null ? '' : ':$port';
    return '$scheme://$host$p$basePath';
  }

  Uri build(String absolutePath, [Map<String, dynamic>? query]) {
    final clean = <String, String>{};
    query?.forEach((k, v) {
      if (v != null && '$v'.isNotEmpty) clean[k] = '$v';
    });
    return Uri(
      scheme: scheme,
      host: host,
      port: port,
      path: '$basePath$absolutePath',
      queryParameters: clean.isEmpty ? null : clean,
    );
  }

  /// 插件接口：/icciu_api.php/v1.xxx/yyy
  Uri plugin(String path, [Map<String, dynamic>? q]) =>
      build('/icciu_api.php/$path', q);

  /// CMS 原生接口：/api.php/danmaku/...
  Uri cms(String path, [Map<String, dynamic>? q]) =>
      build('/api.php/$path', q);

  Uri get startup => plugin('v1.main/startup');

  /// 只接受带明确 scheme 的地址；缺 scheme 直接报错，不再猜测。
  static ServerEndpoint parse(String raw) {
    final s = raw.trim().replaceAll(RegExp(r'\s+'), '');
    if (s.isEmpty) throw const FormatException('服务器地址不能为空');
    if (!s.contains('://')) {
      throw const FormatException('服务器地址必须写清 http:// 或 https://');
    }
    final u = Uri.parse(s);
    if (u.scheme != 'http' && u.scheme != 'https') {
      throw const FormatException('只支持 http / https');
    }
    if (u.host.isEmpty) throw const FormatException('主机名不能为空');
    var bp = u.path.replaceAll(RegExp(r'/+$'), '');
    if (bp == '/' || bp.contains('.php')) bp = '';
    return ServerEndpoint(
      scheme: u.scheme,
      host: u.host,
      port: u.hasPort ? u.port : null,
      basePath: bp,
    );
  }

  @override
  String toString() => origin;
}
