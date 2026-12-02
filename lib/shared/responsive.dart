import 'package:flutter/widgets.dart';
import '../core/platform/capabilities.dart';

/// 桌面宽屏判定：只有「桌面端 + 宽度够」才切左右布局。
///
/// 手机 / 窄窗口保持原来的上下结构。阈值 900 是经验值：小于这个宽度
/// 再切左右会把播放器压得太小；桌面窗口最大化时通常 1200+。
bool isWideDesktop(BuildContext context) =>
    Capabilities.isDesktop && MediaQuery.of(context).size.width >= 900;

/// 左右布局里左侧播放器区域的宽度占比（右侧是信息 / 播放源 / 猜你喜欢）。
/// 66% 在 1280 窗口下约 845px，16:9 视频高约 475px，留得下控制条与操作条。
double desktopLeftWidth(double total, {double ratio = 0.66}) =>
    (total * ratio).clamp(420.0, 1100.0).toDouble();

/// 一起看房间右侧信息栏宽度：太窄消息气泡挤，太宽视频区被压。
double desktopRoomSideWidth(double total) =>
    (total * 0.32).clamp(320.0, 460.0).toDouble();
