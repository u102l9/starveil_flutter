import 'dart:io';

import 'package:dio/dio.dart';
import 'package:path_provider/path_provider.dart';

/// 用户头像图片缓存：按 URL 把图片文件落到 App 私有内部目录。
///
/// 位置：getApplicationDocumentsDirectory()/sv_cache/avatar/<hash>，
/// 与数据 JSON 缓存同一个内部目录树，不写外部存储。
/// 只有用户头像走这里；其它海报仍由页面自身的图片组件处理。
///
/// 有效期 24h（按文件修改时间），过期重新下载；下载用临时文件 + 改名，
/// 不留半截文件。文件无扩展名，Flutter 按文件头识别 PNG/JPG。
class AvatarCache {
  AvatarCache._();
  static final AvatarCache instance = AvatarCache._();

  static const Duration ttl = Duration(hours: 24);
  // 不能用 const：Platform.pathSeparator 不是编译期常量（dart analyze 会报 error）
  static String get _dirName => 'sv_cache${Platform.pathSeparator}avatar';

  /// 稳定哈希（FNV-1a 32 位）做文件名，避免 URL 里的特殊字符进路径。
  static String _name(String url) {
    int h = 0x811c9dc5;
    for (final int c in url.codeUnits) {
      h = (h ^ c) & 0xffffffff;
      h = (h * 0x01000193) & 0xffffffff;
    }
    return h.toRadixString(16).padLeft(8, '0');
  }

  Future<Directory> _dir() async {
    final Directory docs = await getApplicationDocumentsDirectory();
    final Directory d =
        Directory('${docs.path}${Platform.pathSeparator}$_dirName');
    if (!await d.exists()) await d.create(recursive: true);
    return d;
  }

  Future<File> _fileOf(String url) async =>
      File('${(await _dir()).path}${Platform.pathSeparator}${_name(url)}');

  /// 本地可用的头像文件；没有或已过期返回 null（调用方先显示网络图）。
  Future<File?> local(String url) async {
    if (url.isEmpty) return null;
    try {
      final File f = await _fileOf(url);
      if (!await f.exists()) return null;
      final DateTime m = await f.lastModified();
      if (DateTime.now().difference(m) > ttl) return null;
      return f;
    } catch (_) {
      return null;
    }
  }

  /// 下载并缓存头像；成功返回本地文件，失败返回 null（不影响页面展示）。
  Future<File?> fetch(String url) async {
    if (url.isEmpty) return null;
    final File? hit = await local(url);
    if (hit != null) return hit;
    try {
      final Response<dynamic> res = await Dio(BaseOptions(
        connectTimeout: const Duration(seconds: 8),
        receiveTimeout: const Duration(seconds: 8),
        responseType: ResponseType.bytes,
        validateStatus: (_) => true,
      )).getUri(Uri.parse(url));
      if (res.statusCode != 200) return null;
      final dynamic body = res.data;
      if (body is! List<int> || body.isEmpty) return null;
      final File f = await _fileOf(url);
      final File tmp = File('${f.path}.tmp');
      await tmp.writeAsBytes(body);
      if (await f.exists()) await f.delete();
      await tmp.rename(f.path);
      return f;
    } catch (_) {
      return null;
    }
  }

  /// 登录态变化 / 换账号时清掉头像文件缓存。
  Future<void> clear() async {
    try {
      final Directory d = await _dir();
      if (await d.exists()) await d.delete(recursive: true);
    } catch (_) {}
  }
}
