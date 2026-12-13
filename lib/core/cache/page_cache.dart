import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

/// 单页缓存条目：数据 JSON + 自己的时间戳。
///
/// 只存后端返回的数据（里面带图片链接字段），**不落盘任何图片文件**。
/// 各页时间戳互相独立，单页刷新只更新自己这一份。
class CachedPage {
  CachedPage(this.data, this.cachedAt);

  final Map<String, dynamic> data;
  final DateTime cachedAt;

  bool isFresh(Duration ttl) =>
      DateTime.now().difference(cachedAt) <= ttl;
}

/// 按页面拆分的本地数据缓存。
///
/// 位置：getApplicationDocumentsDirectory()/sv_cache/<page>.json，
/// 即 App 私有内部目录（Android 上是 /data/user/0/<包名>/app_flutter），
/// 不写外部存储的 /storage/emulated/0/Android/data/。
///
/// 有效期 24h；「我的」页不在 pages 名单里，永不缓存。
/// 每页一个文件，方便以后单页刷新时只替换这一页。
class PageCache {
  static const Duration ttl = Duration(hours: 24);
  static const List<String> pages = <String>[
    'config', // startup 配置 + 筛选项；启动只按它的时间戳判过期
    'home', // 首页 7 个接口合并
    'browse', // 分类页首屏
    'rank', // 排行榜页首屏
  ];
  static const String _dirName = 'sv_cache';
  static const String _atKey = 'cachedAt';
  static const String _dataKey = 'data';

  /// 内存镜像：一启动就把四页读进来，页面取数不再重复读盘。
  final Map<String, CachedPage?> _memory = <String, CachedPage?>{};

  /// 本次启动里被用户主动刷新过的页。
  /// 后台聚合预加载完成时要跳过这些页，不能把用户刚刷新的数据覆盖回旧数据。
  final Set<String> _userRefreshed = <String>{};

  void markUserRefreshed(String page) {
    if (_assertPage(page)) _userRefreshed.add(page);
  }

  bool wasUserRefreshed(String page) => _userRefreshed.contains(page);

  bool _assertPage(String page) => pages.contains(page);

  Future<Directory> _dir() async {
    final Directory docs = await getApplicationDocumentsDirectory();
    final Directory d =
        Directory('${docs.path}${Platform.pathSeparator}$_dirName');
    if (!await d.exists()) await d.create(recursive: true);
    return d;
  }

  File _fileOf(Directory d, String page) =>
      File('${d.path}${Platform.pathSeparator}$page.json');

  /// 读一页缓存；过期也照样返回（预加载失败时用它兜底），
  /// 是否可用由调用方按 [ttl] 自己判。
  Future<CachedPage?> read(String page) async {
    if (!_assertPage(page)) return null;
    if (_memory.containsKey(page)) return _memory[page];
    try {
      final Directory d = await _dir();
      final File f = _fileOf(d, page);
      if (!await f.exists()) {
        _memory[page] = null;
        return null;
      }
      final dynamic decoded = jsonDecode(await f.readAsString());
      if (decoded is! Map) {
        _memory[page] = null;
        return null;
      }
      final Map<String, dynamic> j = _asMap(decoded);
      final int ms = int.tryParse('${j[_atKey] ?? 0}') ?? 0;
      final dynamic data = j[_dataKey];
      final CachedPage c = CachedPage(
        _asMap(data),
        DateTime.fromMillisecondsSinceEpoch(ms),
      );
      _memory[page] = c;
      return c;
    } catch (_) {
      // 缓存文件坏了就当没缓存，不能因此卡住启动
      _memory[page] = null;
      return null;
    }
  }

  /// 写一页缓存：先写临时文件再原子改名，避免中途退出留下半截 JSON。
  Future<void> write(String page, Map<String, dynamic> data) async {
    if (!_assertPage(page)) return;
    try {
      final Directory d = await _dir();
      final File f = _fileOf(d, page);
      final File tmp = File('${f.path}.tmp');
      final DateTime now = DateTime.now();
      await tmp.writeAsString(jsonEncode(<String, dynamic>{
        _atKey: now.millisecondsSinceEpoch,
        _dataKey: data,
      }));
      if (await f.exists()) await f.delete();
      await tmp.rename(f.path);
      _memory[page] = CachedPage(Map<String, dynamic>.from(data), now);
    } catch (_) {
      // 缓存写失败不影响页面用网络数据
    }
  }

  Future<void> clear(String page) async {
    if (!_assertPage(page)) return;
    _memory[page] = null;
    try {
      final Directory d = await _dir();
      final File f = _fileOf(d, page);
      if (await f.exists()) await f.delete();
    } catch (_) {}
  }

  Future<void> clearAll() async {
    for (final String p in pages) {
      await clear(p);
    }
  }
}

/// 与 api_response.dart 的 asMap 同语义；私有化避免两处 import 时同名冲突。
Map<String, dynamic> _asMap(dynamic v) {
  if (v is Map<String, dynamic>) return v;
  if (v is Map) return v.map((k, val) => MapEntry('$k', val));
  return <String, dynamic>{};
}
