import '../network/api_response.dart';

/// 一条播放线路的配置，全部由后端「播放线路」页维护，客户端只读。
///
/// mode 仅作展示标记：是否解析由服务器按后台配置决定，客户端不参与。
/// ua:  该线路自定义 User-Agent，由后端在起播响应里回传。
/// **解析接口绝不进客户端**：startup / sources / 详情都不下发，
/// 需要解析的线路由服务器解析成直链后再回给播放器。
class PlaySource {
  const PlaySource({
    required this.key,
    required this.name,
    this.mode = 'direct',
    this.ua = '',
  });

  final String key;
  final String name;
  final String mode;
  final String ua;
  bool get isParse => mode == 'parse';

  String get label => name.trim().isNotEmpty ? name.trim() : key;

  static PlaySource fallback(String key) => PlaySource(key: key, name: key);

  /// startup.play_sources 下发的是 {key: {name,mode,ua,sort}}，
  /// 也兼容 [{key,name,mode,ua,sort}] 数组写法；不含解析接口。
  static Map<String, PlaySource> parseAll(dynamic raw) {
    final out = <String, PlaySource>{};
    final Map<String, dynamic> m = asMap(raw);
    if (m.isNotEmpty) {
      m.forEach((String k, dynamic v) {
        final Map<String, dynamic> e = asMap(v);
        if (e.isEmpty) return;
        final String declared = (e['key'] ?? '').toString().trim();
        final String key = declared.isNotEmpty ? declared : k;
        out[key] = PlaySource(
          key: key,
          name: (e['name'] ?? k).toString(),
          mode: (e['mode'] ?? 'direct').toString(),
          ua: (e['ua'] ?? '').toString(),
        );
      });
      return out;
    }
    for (final Map<String, dynamic> e in asMapList(raw)) {
      final String k = (e['key'] ?? e['from'] ?? '').toString();
      if (k.isEmpty) continue;
      out[k] = PlaySource(
        key: k,
        name: (e['name'] ?? k).toString(),
        mode: (e['mode'] ?? 'direct').toString(),
        ua: (e['ua'] ?? '').toString(),
      );
    }
    return out;
  }
}
