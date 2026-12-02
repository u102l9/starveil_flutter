import 'package:dio/dio.dart';

/// 服务器地址归一化。
///
/// 支持：http://域名:端口、https://域名、http://IP:端口、https://域名:端口
/// 裸地址（不带 scheme）先试 https，失败自动回退 http；
/// 支持子目录部署（http://host:81/sub → 路径自动加 /sub 前缀）。
class ServerEndpoint {
  ServerEndpoint({
    required this.scheme,
    required this.host,
    this.port,
    this.basePath = '',
    this.schemeInferred = false,
  });

  final String scheme;
  final String host;
  final int? port;
  final String basePath;
  final bool schemeInferred;

  bool get isSecure => scheme == 'https';
  bool get isIp => RegExp(r'^\d{1,3}(\.\d{1,3}){3}$').hasMatch(host);

  String get origin {
    final p = port == null ? '' : ':$port';
    return '$scheme://$host$p$basePath';
  }

  ServerEndpoint withScheme(String s) => ServerEndpoint(
        scheme: s,
        host: host,
        port: s == 'http' && port == 443 ? 80 : port,
        basePath: basePath,
        schemeInferred: false,
      );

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

  static ServerEndpoint parse(String raw) {
    var s = raw.trim().replaceAll(RegExp(r'\s+'), '');
    if (s.isEmpty) throw const FormatException('服务器地址不能为空');
    var inferred = false;
    if (!s.contains('://')) {
      s = 'https://$s';
      inferred = true;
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
      schemeInferred: inferred,
    );
  }

  /// 任何 HTTP 响应都算「主机可达」：插件未装时返回 404/HTML
  /// 也能说明 scheme + host + port 组合是对的。
  Future<bool> probe(Dio dio) async {
    try {
      final r = await dio.getUri(
        startup,
        options: Options(
          validateStatus: (_) => true,
          receiveTimeout: const Duration(seconds: 6),
          sendTimeout: const Duration(seconds: 6),
          responseType: ResponseType.plain,
        ),
      );
      return r.statusCode != null && r.statusCode! < 500;
    } catch (_) {
      return false;
    }
  }

  /// 自动适配：显式 scheme 直接用；IP + https 失败自动降级 http；
  /// 裸地址按 https → http 依次探测；都失败保留首选交给上层提示。
  static Future<ServerEndpoint> resolve(String raw, Dio dio) async {
    final e = parse(raw);
    if (!e.schemeInferred) {
      if (await e.probe(dio)) return e;
      if (e.isSecure && e.isIp) {
        final fb = e.withScheme('http');
        if (await fb.probe(dio)) return fb;
      }
      return e;
    }
    for (final s in <String>['https', 'http']) {
      final c = e.withScheme(s);
      if (await c.probe(dio)) return c;
    }
    return e.withScheme('http');
  }

  @override
  String toString() => origin;
}
