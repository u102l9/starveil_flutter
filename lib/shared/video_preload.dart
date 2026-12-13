import 'package:media_kit/media_kit.dart';
import '../core/network/api_client.dart';
import '../core/network/api_response.dart';

/// 视频预加载配置。
///
/// media_kit 底层是 libmpv：默认 demuxer cache 只有 32MB，对 HLS/m3u8
/// 来说只够预读开头几十秒的切片，拖动或网络抖动就会卡。把 bufferSize
/// 提到 96MB 后，libmpv 在播放当前位置时会持续把**后面的切片**读进
/// demuxer cache，这就是「播放时预加载后面的切片」的实际落点。
///
/// PlayerConfiguration.bufferSize 是 media_kit 1.1.x 的公开稳定字段，
/// 不依赖任何版本不定的私有属性 API。
const PlayerConfiguration videoPlayerConfiguration = PlayerConfiguration(
  bufferSize: 96 * 1024 * 1024,
  title: '旗星影视',
);

/// 拿到地址后立刻加载并起播（进播放页即加载，不等用户再点一次播放）。
///
/// `play: true` 是 media_kit open 的默认值，这里显式写出，避免不同小版本
/// 默认行为差异导致「进页只 open 不播」。
/// Media 的 httpHeaders 在不同小版本签名不完全一致，用 Function.apply
/// 传命名参数，版本不支持时回退成无 UA 起播，绝不让整个 App 编译不过。
Future<void> openVideo(Player player, String url, String ua) async {
  if (url.isEmpty) return;
  final Map<String, String> headers = <String, String>{};
  if (ua.trim().isNotEmpty) headers['User-Agent'] = ua.trim();
  Media media;
  if (headers.isNotEmpty) {
    try {
      media = Function.apply(
        Media.new,
        <dynamic>[url],
        <Symbol, dynamic>{#httpHeaders: headers},
      ) as Media;
    } catch (_) {
      media = Media(url);
    }
  } else {
    media = Media(url);
  }
  try {
    await player.open(media, play: true);
  } catch (_) {
    // open 抛运行时异常时再兜一次无参数调用
    try {
      await player.open(media);
    } catch (_) {}
  }
}

/// 播放当前集时，后台提前把**下一集**的播放地址解析好。
///
/// 只解析、不播放、不写入播放列表（避免自动连播改变集号与进度上报口径）；
/// 解析结果由页面按 nid 缓存，用户点下一集时直接用它起播，省掉一次
/// 解析接口的往返。后端老站点没有 parse 接口时自动回落到 playUrl。
Future<String> resolveNextEpisodeUrl(
  QixingApi api, {
  required int vodId,
  required int sid,
  required int nextNid,
  required String sourceKey,
  required String mode,
}) async {
  if (vodId <= 0 || nextNid <= 0) return '';
  final int next = nextNid;
  try {
    final ApiEnvelope env = await api.parsePlay(
      vodId: vodId,
      sid: sid,
      nid: next,
      source: sourceKey,
      mode: mode == 'parse' ? 'parse' : '',
    );
    final String u = (asMap(env.payload)['url'] ?? '').toString().trim();
    if (u.isNotEmpty) return u;
  } on ApiException catch (_) {
    // 老后端没有 v1.vod/parse：走下面的回落
  } catch (_) {}
  try {
    final ApiEnvelope env = await api.playUrl(vodId, sid, next);
    return (asMap(env.payload)['url'] ?? '').toString().trim();
  } catch (_) {
    return '';
  }
}
