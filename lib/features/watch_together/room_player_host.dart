import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

/// 一起看播放器在页面里的排布方式。
/// - aspect：手机 / 窄窗口，16:9 在上、控制条在下（原行为）；
/// - fill：桌面宽屏，填满左侧整块区域，控件浮在右侧 / 视频底部。
enum RoomPaneLayout { aspect, fill }

/// 一起看播放器宿主（App 级单例）。
///
/// 日志2 反馈：退出一起看页面再进来，影片会从头重新播放。原因是
/// RoomVideoPane 每次 push 都新建 Player、dispose 时销毁，再进来重新 open。
/// 这里把 Player / VideoController 提到页面之外保活：
///   - 只是 pop 页面 → Player 继续播，再进来画面与进度都连续；
///   - 房主换片 / 换集（mediaKey 变化）→ 才重新 open；
///   - 离开或关闭房间 → release()，彻底释放。
///
/// 只有房间页使用这个 Player，详情页 / 独立播放页各自持有自己的 Player，
/// 互不干扰。
class RoomPlayerHost {
  RoomPlayerHost._();
  static final RoomPlayerHost instance = RoomPlayerHost._();

  Player? _player;
  VideoController? _controller;

  /// 当前已打开的媒体指纹（vod_id|sid|nid|gi|ei|url）。
  String mediaKey = '';
  bool opened = false;
  /// 回前台重建纹理用；跨页面保留，避免第二次进房间黑屏。
  int surfaceEpoch = 0;

  Player get player => _player ??= Player();
  VideoController get controller => _controller ??= VideoController(player);

  bool isCurrent(String key) =>
      opened && key.isNotEmpty && key == mediaKey;

  void markOpened(String key) {
    mediaKey = key;
    opened = true;
  }

  void bumpSurface() => surfaceEpoch += 1;

  /// 离开房间页时暂停（不释放）：已 release 的情况下是空操作，
  /// 绝不能走 player getter，否则会白建一个没人管的 Player。
  void pause() {
    final Player? p = _player;
    if (p == null) return;
    try {
      p.pause();
    } catch (_) {}
  }

  /// 房间关闭 / 成员离开时调用；之后再次进房间会重新 open。
  void release() {
    try {
      _player?.dispose();
    } catch (_) {}
    _player = null;
    _controller = null;
    mediaKey = '';
    opened = false;
    surfaceEpoch = 0;
  }
}
