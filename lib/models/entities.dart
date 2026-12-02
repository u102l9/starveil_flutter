import '../core/network/api_response.dart';

int _i(dynamic v) => v is int ? v : int.tryParse('$v') ?? 0;
String _s(dynamic v) => v == null ? '' : '$v';

class VodItem {
  VodItem.fromJson(Map<String, dynamic> j)
      : id = _i(j['vod_id'] ?? j['id']),
        name = _s(j['vod_name'] ?? j['name'] ?? j['title']),
        pic = _s(j['vod_pic'] ?? j['pic'] ?? j['cover'] ?? j['img']),
        remarks = _s(j['vod_remarks'] ?? j['remarks'] ?? j['note']),
        year = _s(j['vod_year'] ?? j['year']),
        area = _s(j['vod_area'] ?? j['area']),
        score = _s(j['vod_score'] ?? j['score']),
        typeId = _i(j['type_id'] ?? j['tid']),
        typeName = _s(j['type_name'] ?? j['type']),
        playFrom = _s(j['vod_play_from'] ?? j['play_from']),
        playUrl = _s(j['vod_play_url'] ?? j['play_url']),
        downUrl = _s(j['vod_down_url'] ?? j['down_url']),
        content = _s(j['vod_content'] ?? j['content'] ?? j['blurb']),
        raw = j;

  final int id;
  final String name;
  final String pic;
  final String remarks;
  final String year;
  final String area;
  final String score;
  final int typeId;
  final String typeName;
  final String playFrom;
  final String playUrl;
  final String downUrl;
  final String content;
  final Map<String, dynamic> raw;

  static List<VodItem> parseList(dynamic v) =>
      asMapList(v).map(VodItem.fromJson).toList();
}

/// 播放源：macCMS 用 $$$ 分隔不同来源，# 分隔集数，集内用 $ 分开「名称|地址」。
class PlayGroup {
  PlayGroup(
    this.from,
    this.episodes, {
    this.sid = 0,
    this.sourceKey = '',
    this.displayName = '',
    this.mode = 'direct',
    this.ua = '',
    this.parseApi = '',
  });
  final String from;
  final List<PlayEpisode> episodes;
  /// 后端线路号（从 1 开始），v1.vod/playUrl 要用它定位。
  final int sid;
  /// 线路标识（对应后台「播放线路」里配的 key，缺省用 from）。
  final String sourceKey;
  /// 后台映射出来的线路中文名。
  final String displayName;
  /// direct / parse。
  final String mode;
  /// 该线路自定义 User-Agent。
  final String ua;
  /// 该线路自己的解析接口（空则用后端全局解析接口）。
  final String parseApi;

  String get label => displayName.trim().isNotEmpty ? displayName.trim() : from;

  /// macCMS 原始字段（vod_play_from / vod_play_url，$$$ 分隔）。
  /// 保留给老数据源；插件详情接口用的是结构化 vod_play_list。
  static List<PlayGroup> parse(String playFrom, String playUrl) {
    final groups = <PlayGroup>[];
    if (playUrl.trim().isEmpty) return groups;
    final froms = playFrom.split(r'$$$');
    final urls = playUrl.split(r'$$$');
    for (var i = 0; i < urls.length; i++) {
      final name = i < froms.length ? froms[i].trim() : '线路${i + 1}';
      final eps = <PlayEpisode>[];
      for (final seg in urls[i].split('#')) {
        final parts = seg.split(r'$');
        final label = parts.isNotEmpty ? parts[0].trim() : '第${eps.length + 1}集';
        final url = parts.length > 1 ? parts.sublist(1).join(r'$').trim() : '';
        if (url.isNotEmpty) eps.add(PlayEpisode(label, url));
      }
      if (eps.isNotEmpty) groups.add(PlayGroup(name, eps, sid: i + 1));
    }
    return groups;
  }

  /// 插件 v1.vod/detail 返回的 vod_play_list[]：
  /// [{sid, from, url_count, urls:[{nid, name, url}], player_info}]
  ///
  /// 注意 urls[].url 可能是空串（付费墙开启 / 未登录），此时仍要保留这一集，
  /// 由播放器在开播前调 v1.vod/playUrl 取真实地址，不能把空地址的集丢掉。
  static List<PlayGroup> fromApi(dynamic raw) {
    final out = <PlayGroup>[];
    final list = asMapList(raw);
    for (final g in list) {
      final eps = <PlayEpisode>[];
      for (final e in asMapList(g['urls'])) {
        final name = (e['name'] ?? '').toString().trim();
        eps.add(PlayEpisode(
          name.isEmpty ? '第${eps.length + 1}集' : name,
          (e['url'] ?? '').toString(),
          nid: _i(e['nid'] ?? eps.length + 1),
        ));
      }
      if (eps.isEmpty) continue;
      final from = (g['from'] ?? '').toString().trim();
      final src = asMap(g['source']);
      out.add(PlayGroup(
        from.isEmpty ? '线路${out.length + 1}' : from,
        eps,
        sid: _i(g['sid'] ?? out.length + 1),
        sourceKey: (g['source_key'] ?? src['key'] ?? from).toString(),
        displayName: (g['source_name'] ?? src['name'] ?? '').toString(),
        mode: (g['source_mode'] ?? src['mode'] ?? 'direct').toString(),
        ua: (g['source_ua'] ?? src['ua'] ?? '').toString(),
        parseApi: (g['source_parse_api'] ?? src['parse_api'] ?? '').toString(),
      ));
    }
    return out;
  }
}

class PlayEpisode {
  PlayEpisode(this.name, this.url, {this.nid = 0});
  final String name;
  final String url;
  /// 后端集号。fromApi 时从 urls[].nid 读取；老格式按数组下标 +1。
  final int nid;
}

class UserInfo {
  UserInfo.fromJson(Map<String, dynamic> j)
      : id = _i(j['user_id'] ?? j['id']),
        name = _s(j['user_name'] ?? j['name']),
        nick = _s(j['user_nick_name'] ?? j['nick_name'] ?? j['nick']),
        portrait = _s(j['user_portrait'] ?? j['portrait'] ?? j['head']),
        points = _i(j['user_points'] ?? j['points']),
        groupId = _i(j['group_id']),
        groupName = _s(j['group_name']),
        vipEnd = _s(j['vip_end_time'] ?? j['user_end_time']),
        raw = j;
  final int id;
  final String name;
  final String nick;
  final String portrait;
  final int points;
  final int groupId;
  final String groupName;
  final String vipEnd;
  final Map<String, dynamic> raw;
  bool get isLogin => id > 0;
}

class DanmakuItem {
  DanmakuItem.fromJson(Map<String, dynamic> j)
      : text = _s(j['text'] ?? j['content'] ?? j['danmaku_text']),
        time = (j['time'] is num)
            ? (j['time'] as num).toDouble()
            : double.tryParse('${j['time'] ?? 0}') ?? 0,
        color = _s(j['color']);
  final String text;
  final double time;
  final String color;
  static List<DanmakuItem> parse(dynamic v) =>
      asMapList(v).map(DanmakuItem.fromJson).toList();
}
