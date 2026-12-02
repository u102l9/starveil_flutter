import '../network/api_response.dart';

/// 一条播放线路的配置，全部由后端「播放线路」页维护，客户端只读。
///
/// mode: direct = 拿到的地址直接喂播放器；parse = 先送解析接口换真实 m3u8。
/// ua:   该线路自定义 User-Agent，空串表示用客户端默认 UA。
/// parseApi: 该线路自己的解析接口，{url} 会被替换成原始地址；
///           留空则用后端全局解析接口。
class PlaySource {
  const PlaySource({
    required this.key,
    required this.name,
    this.mode = 'direct',
    this.ua = '',
    this.parseApi = '',
    this.globalParseApi = '',
  });

  final String key;
  final String name;
  final String mode;
  final String ua;
  final String parseApi;
  final String globalParseApi;

  bool get isParse => mode == 'parse';
  String get effectiveParseApi =>
      parseApi.trim().isNotEmpty ? parseApi.trim() : globalParseApi.trim();

  String get label => name.trim().isNotEmpty ? name.trim() : key;

  static PlaySource fallback(String key, {String globalParseApi = ''}) =>
      PlaySource(
        key: key,
        name: key,
        globalParseApi: globalParseApi,
      );

  /// startup.play_sources 下发的是 {key: {name,mode,ua,parse_api}}，
  /// 也兼容 [{key,name,mode,ua,parse_api}] 数组写法。
  static Map<String, PlaySource> parseAll(dynamic raw, {String globalParseApi = ''}) {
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
          parseApi: (e['parse_api'] ?? '').toString(),
          globalParseApi: globalParseApi,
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
        parseApi: (e['parse_api'] ?? '').toString(),
        globalParseApi: globalParseApi,
      );
    }
    return out;
  }
}
