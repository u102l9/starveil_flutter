import 'package:flutter/material.dart';
import 'kit.dart';

/// 自适应布局工具。
///
/// 遵循 Flutter 官方「Adaptive / Responsive」最佳实践：
///  - 布局只看当前窗口实际宽度（LayoutBuilder / MediaQuery.size），
///    绝不判断「手机 / 平板 / 桌面」设备类型；
///  - 大屏不把文本、输入框、卡片整行拉满，统一收进 ContentWidth；
///  - 列表用 PageStorageKey 保留滚动位置，窗口尺寸变化不丢位置；
///  - 复杂页面拆成小 widget，双端共用同一套内容组件，只换外层排布。
class Adaptive {
  const Adaptive._();

  /// 三档断点：紧凑 <600、中等 600~1000、宽 >1000。
  /// 只描述"有多少空间"，不描述"是什么设备"。
  static const double compact = 600;
  static const double expanded = 1000;

  static bool isCompact(double w) => w < compact;
  static bool isMedium(double w) => w >= compact && w <= expanded;
  static bool isWide(double w) => w > expanded;
  static bool isExpanded(double w) => isWide(w);

  /// 海报列数：紧凑 2~3、中等 4、宽 6，与页面左右边距同一套基线。
  static int posterColumns(double w) {
    if (w > expanded) return 6;
    if (w >= compact) return 4;
    return w >= 420 ? 3 : 2;
  }

  /// 兼容旧调用点：统一收到 posterColumns。
  static int columns(double w, {double itemMin = 132}) => posterColumns(w);

  /// 页面左右边距：紧凑 / 中等 16，宽 24，超宽 32。
  static double gutter(double w) {
    if (w >= 1600) return UiTokens.s8;
    if (w > expanded) return UiTokens.s5;
    return UiTokens.s4;
  }

  /// 大屏内容最大宽度：正文阅读区比卡片区更窄。
  static double maxWidth(double w, {bool reading = false}) =>
      reading ? UiTokens.readingMax : UiTokens.contentMax;
}

/// 内容宽度约束：超宽窗口里居中留白，避免一整行卡片/文本被拉到 2000px。
class ContentWidth extends StatelessWidget {
  const ContentWidth({
    super.key,
    required this.child,
    this.max = UiTokens.contentMax,
    this.reading = false,
  });
  final Widget child;
  final double max;
  final bool reading;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (BuildContext c, BoxConstraints cs) {
          final double cap =
              reading ? UiTokens.readingMax : (max == UiTokens.contentMax
                  ? Adaptive.maxWidth(cs.maxWidth, reading: reading)
                  : max);
          return Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: cap),
              child: child,
            ),
          );
        },
      );
}

/// 自适应留白：窄窗口 12，宽窗口 32，页面不用自己写 if。
class AdaptiveGutter extends StatelessWidget {
  const AdaptiveGutter({super.key, required this.child, this.vertical = 0});
  final Widget child;
  final double vertical;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (BuildContext c, BoxConstraints cs) => Padding(
          padding: EdgeInsets.symmetric(
            horizontal: Adaptive.gutter(cs.maxWidth),
            vertical: vertical,
          ),
          child: child,
        ),
      );
}

/// 页面外壳：氛围底 + 内容宽度约束。所有内容页统一从这里进，
/// 双端视觉基线一致，桌面端不会把内容拉成一条长带。
class CinemaPageBody extends StatelessWidget {
  const CinemaPageBody({
    super.key,
    required this.child,
    this.reading = false,
    this.backdrop = true,
    this.keyed = false,
    this.pageKey,
  });
  final Widget child;
  final bool reading;
  final bool backdrop;
  final bool keyed;
  final String? pageKey;

  @override
  Widget build(BuildContext context) {
    Widget body = ContentWidth(reading: reading, child: child);
    if (keyed) {
      // 官方建议：布局变化 / 窗口尺寸变化时用 PageStorageKey 保留滚动位置。
      body = KeyedSubtree(
        key: PageStorageKey<String>(pageKey ?? 'cinema_page'),
        child: body,
      );
    }
    if (!backdrop) return body;
    return AmbientBackdrop(intensity: reading ? 0.5 : 1.0, child: body);
  }
}

/// 双端分栏：宽窗口左右，窄窗口上下。抽出来给播放页 / 房间页复用，
/// 避免每个页面各写一遍 LayoutBuilder + isWideDesktop 分支。
class AdaptiveSplit extends StatelessWidget {
  const AdaptiveSplit({
    super.key,
    required this.primary,
    required this.secondary,
    required this.breakpoint,
    this.secondaryWidth = 360,
    this.spacing = UiTokens.s4,
    this.primaryFlex = 1,
  });
  final Widget primary;
  final Widget secondary;
  final double breakpoint;
  final double secondaryWidth;
  final double spacing;
  final int primaryFlex;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (BuildContext c, BoxConstraints cs) {
          if (cs.maxWidth >= breakpoint) {
            return Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Expanded(flex: primaryFlex, child: primary),
                SizedBox(width: spacing),
                SizedBox(width: secondaryWidth, child: secondary),
              ],
            );
          }
          return Column(
            children: <Widget>[
              primary,
              SizedBox(height: spacing),
              secondary,
            ],
          );
        },
      );
}
