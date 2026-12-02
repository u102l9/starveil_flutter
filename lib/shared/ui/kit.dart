import 'package:flutter/material.dart';
import '../../theme.dart';

/// 设计令牌：间距 / 圆角 / 字阶 / 动效集中一处。
///
/// 视觉原则（v7.8）：实色优先、细线分层、不发光、不叠装饰渐变。
/// 层级靠「背景色差 + 1px 细线 + 字阶字重对比」建立，而不是靠半透明玻璃、
/// 光晕或投影。颜色统一从 Brand 取，深浅与强调色切换时全站同步。
class UiTokens {
  const UiTokens._();

  // 8pt 栅格
  static const double s1 = 4;
  static const double s2 = 8;
  static const double s3 = 12;
  static const double s4 = 16;
  static const double s5 = 20;
  static const double s6 = 24;
  static const double s8 = 32;
  static const double s10 = 40;
  static const double s12 = 48;

  // 圆角：克制的小圆角，不用大胶囊，避免模板化的「生成感」
  static const double rXs = 6;
  static const double rSm = 8;
  static const double rMd = 10;
  static const double rLg = 14;
  static const double rXl = 18;
  static const double rPill = 999;

  // 动效：只保留必要的状态反馈，不堆入场动画
  static const Duration fast = Duration(milliseconds: 150);
  static const Duration normal = Duration(milliseconds: 240);
  static const Duration slow = Duration(milliseconds: 380);
  static const Curve ease = Curves.easeOutCubic;

  // 大屏内容最大宽度：官方自适应建议明确点名「不要把文本 / 输入框全宽拉伸」
  static const double contentMax = 1240;
  static const double readingMax = 720;

  // 字阶：靠字号与字重拉开层级，不靠颜色堆叠
  static const double t11 = 11;
  static const double t12 = 12;
  static const double t13 = 13;
  static const double t14 = 14;
  static const double t15 = 15;
  static const double t17 = 17;
  static const double t20 = 20;
  static const double t26 = 26;
  static const double t32 = 32;

  // 固定面积的顶栏 / 底栏允许一层很轻的中性模糊（功能性，不是装饰）
  static const double glassBlur = 12;
  static const double glassBlurHeavy = 16;
}

/// 主题扩展：把 ThemeData 没覆盖的「卡片实色 / 细线 / 固定栏模糊」集中定义。
///
/// 字段名沿用旧版，页面调用点零改动；值全部换成中性实色。
/// copyWith / lerp 都实现，切深浅模式与强调色时平滑过渡。
@immutable
class QxGlass extends ThemeExtension<QxGlass> {
  const QxGlass({
    required this.tint,
    required this.tintStrong,
    required this.border,
    required this.hairline,
    required this.glow,
    required this.glowGradient,
    required this.panelShadow,
    required this.raisedShadow,
    required this.blurSigma,
    required this.isDark,
  });

  final Color tint;
  final Color tintStrong;
  final Color border;
  final Color hairline;
  final Color glow;
  final LinearGradient glowGradient;
  final List<BoxShadow> panelShadow;
  final List<BoxShadow> raisedShadow;
  final double blurSigma;
  final bool isDark;

  @override
  QxGlass copyWith({
    Color? tint,
    Color? tintStrong,
    Color? border,
    Color? hairline,
    Color? glow,
    LinearGradient? glowGradient,
    List<BoxShadow>? panelShadow,
    List<BoxShadow>? raisedShadow,
    double? blurSigma,
    bool? isDark,
  }) =>
      QxGlass(
        tint: tint ?? this.tint,
        tintStrong: tintStrong ?? this.tintStrong,
        border: border ?? this.border,
        hairline: hairline ?? this.hairline,
        glow: glow ?? this.glow,
        glowGradient: glowGradient ?? this.glowGradient,
        panelShadow: panelShadow ?? this.panelShadow,
        raisedShadow: raisedShadow ?? this.raisedShadow,
        blurSigma: blurSigma ?? this.blurSigma,
        isDark: isDark ?? this.isDark,
      );

  @override
  QxGlass lerp(ThemeExtension<QxGlass>? other, double t) {
    if (other is! QxGlass) return this;
    return QxGlass(
      tint: Color.lerp(tint, other.tint, t) ?? tint,
      tintStrong: Color.lerp(tintStrong, other.tintStrong, t) ?? tintStrong,
      border: Color.lerp(border, other.border, t) ?? border,
      hairline: Color.lerp(hairline, other.hairline, t) ?? hairline,
      glow: Color.lerp(glow, other.glow, t) ?? glow,
      glowGradient: LinearGradient.lerp(glowGradient, other.glowGradient, t) ??
          glowGradient,
      panelShadow: BoxShadow.lerpList(panelShadow, other.panelShadow, t) ??
          panelShadow,
      raisedShadow: BoxShadow.lerpList(raisedShadow, other.raisedShadow, t) ??
          raisedShadow,
      blurSigma: blurSigma + (other.blurSigma - blurSigma) * t,
      isDark: t < 0.5 ? isDark : other.isDark,
    );
  }
}

/// 由当前 Brand 色板派生中性面板色。
/// 刻意不给强调色光晕、不给彩色投影：层级只靠实色与细线。
QxGlass buildQxGlass() {
  return QxGlass(
    isDark: Brand.isDark,
    blurSigma: UiTokens.glassBlur,
    tint: Brand.card,
    tintStrong: Brand.surfaceHigh,
    border: Brand.line,
    hairline: Brand.line.withOpacity(0.55),
    glow: Colors.transparent,
    glowGradient: const LinearGradient(
      colors: <Color>[Colors.transparent, Colors.transparent],
    ),
    panelShadow: const <BoxShadow>[],
    raisedShadow: const <BoxShadow>[],
  );
}

/// context.qx：ThemeData 里没注册扩展时自动回落，页面永远拿得到值。
extension QxThemeAccess on BuildContext {
  QxGlass get qx => Theme.of(this).extension<QxGlass>() ?? buildQxGlass();
}

/// 页面底：纯色。不放光斑、不放氛围渐变——内容自己建立层次。
///
/// 用 SizedBox.expand 给 child 一个 tight 约束，Column / ListView 拿到
/// loosened 约束会 unbounded，这一点和旧版一致。
class AmbientBackdrop extends StatelessWidget {
  const AmbientBackdrop({super.key, required this.child, this.intensity = 1.0});
  final Widget child;
  final double intensity;

  @override
  Widget build(BuildContext context) => SizedBox.expand(
        child: DecoratedBox(
          decoration: BoxDecoration(color: Brand.bg),
          child: child,
        ),
      );
}

/// 面：实心卡片 + 一道 1px 细线。无模糊、无渐变、无投影。
class GlassPanel extends StatelessWidget {
  const GlassPanel({
    super.key,
    required this.child,
    this.radius = UiTokens.rMd,
    this.padding,
    this.blur = true,
    this.strong = false,
    this.glow = false,
    this.clip = true,
    this.width,
    this.height,
  });
  final Widget child;
  final double radius;
  final EdgeInsetsGeometry? padding;
  final bool blur;
  final bool strong;
  final bool glow;
  final bool clip;
  final double? width;
  final double? height;

  @override
  Widget build(BuildContext context) {
    final QxGlass g = context.qx;
    Widget inner = DecoratedBox(
      decoration: BoxDecoration(
        color: strong ? g.tintStrong : g.tint,
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(color: g.border, width: 0.8),
      ),
      child: Padding(
        padding: padding ?? const EdgeInsets.all(UiTokens.s4),
        child: child,
      ),
    );
    if (clip) {
      inner = ClipRRect(
          borderRadius: BorderRadius.circular(radius), child: inner);
    }
    if (width != null || height != null) {
      inner = SizedBox(width: width, height: height, child: inner);
    }
    return inner;
  }
}

/// 筛选 / 线路 / 选集标签：选中用强调色实底，未选用次级实底，无发光。
class GlassChip extends StatelessWidget {
  const GlassChip({
    super.key,
    required this.label,
    this.selected = false,
    this.icon,
    this.onTap,
    this.compact = false,
  });
  final String label;
  final bool selected;
  final IconData? icon;
  final VoidCallback? onTap;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final QxGlass g = context.qx;
    final Color fg = selected ? Brand.onAccent : Brand.sub;
    final Widget body = AnimatedContainer(
      duration: UiTokens.fast,
      curve: UiTokens.ease,
      padding: EdgeInsets.symmetric(
        horizontal: compact ? UiTokens.s3 : UiTokens.s4,
        vertical: compact ? 7 : 9,
      ),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(UiTokens.rSm),
        color: selected ? Brand.accent : g.tintStrong,
        border: Border.all(
          color: selected ? Brand.accent : g.border,
          width: 1,
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          if (icon != null) ...<Widget>[
            Icon(icon, size: compact ? 12 : 14, color: fg),
            const SizedBox(width: 5),
          ],
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: compact ? UiTokens.t11 : UiTokens.t13,
              fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
              color: fg,
            ),
          ),
        ],
      ),
    );
    if (onTap == null) return body;
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: body,
    );
  }
}

/// 主操作按钮：强调色实底，按下轻微缩放，无渐变、无抬起光晕。
class GradientButton extends StatefulWidget {
  const GradientButton({
    super.key,
    required this.label,
    this.onTap,
    this.icon,
    this.expand = false,
    this.busy = false,
    this.subtle = false,
  });
  final String label;
  final VoidCallback? onTap;
  final IconData? icon;
  final bool expand;
  final bool busy;
  final bool subtle;

  @override
  State<GradientButton> createState() => _GradientButtonState();
}

class _GradientButtonState extends State<GradientButton> {
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    final QxGlass g = context.qx;
    final bool enabled = widget.onTap != null && !widget.busy;
    final Color fg = widget.subtle ? Brand.text : Brand.onAccent;
    final Widget content = Row(
      mainAxisSize: widget.expand ? MainAxisSize.max : MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      children: <Widget>[
        if (widget.busy)
          SizedBox(
            width: 15,
            height: 15,
            child: CircularProgressIndicator(strokeWidth: 2, color: fg),
          )
        else if (widget.icon != null)
          Icon(widget.icon, size: 17, color: fg),
        if (widget.icon != null || widget.busy) const SizedBox(width: UiTokens.s2),
        Text(
          widget.busy ? '请稍候…' : widget.label,
          style: TextStyle(
            fontSize: UiTokens.t14,
            fontWeight: FontWeight.w600,
            color: fg,
          ),
        ),
      ],
    );
    final Widget box = AnimatedScale(
      scale: _down ? 0.98 : 1.0,
      duration: UiTokens.fast,
      curve: UiTokens.ease,
      child: AnimatedContainer(
        duration: UiTokens.fast,
        padding: const EdgeInsets.symmetric(
            horizontal: UiTokens.s5, vertical: UiTokens.s3 + 2),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(UiTokens.rSm),
          color: widget.subtle ? g.tintStrong : Brand.accent,
          border: widget.subtle ? Border.all(color: g.border) : null,
        ),
        child: content,
      ),
    );
    return GestureDetector(
      onTapDown: enabled ? (_) => setState(() => _down = true) : null,
      onTapUp: enabled ? (_) => setState(() => _down = false) : null,
      onTapCancel: enabled ? () => setState(() => _down = false) : null,
      onTap: enabled ? widget.onTap : null,
      child: Opacity(opacity: enabled ? 1 : 0.55, child: box),
    );
  }
}

/// 1px 细分隔线（不抢戏）
class Hairline extends StatelessWidget {
  const Hairline({super.key, this.vertical = false, this.indent = 0});
  final bool vertical;
  final double indent;

  @override
  Widget build(BuildContext context) => Padding(
        padding: EdgeInsets.only(
          left: vertical ? 0 : indent,
          top: vertical ? indent : 0,
        ),
        child: SizedBox(
          width: vertical ? 1 : double.infinity,
          height: vertical ? double.infinity : 1,
          child: ColoredBox(color: context.qx.hairline),
        ),
      );
}

/// 骨架：两个中性色之间轻扫，不用彩色微光。
class SoftSkeleton extends StatefulWidget {
  const SoftSkeleton({
    super.key,
    this.width,
    this.height = 14,
    this.radius = UiTokens.rXs,
  });
  final double? width;
  final double height;
  final double radius;

  @override
  State<SoftSkeleton> createState() => _SoftSkeletonState();
}

class _SoftSkeletonState extends State<SoftSkeleton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c;

  @override
  void initState() {
    super.initState();
    _c = AnimationController(
        vsync: this, duration: const Duration(milliseconds: 1400))
      ..repeat();
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final QxGlass g = context.qx;
    return AnimatedBuilder(
      animation: _c,
      builder: (BuildContext c, Widget? _) => Container(
        width: widget.width,
        height: widget.height,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(widget.radius),
          gradient: LinearGradient(
            colors: <Color>[g.tintStrong, Brand.surfaceHigh, g.tintStrong],
            stops: <double>[0, 0.35 + _c.value * 0.3, 1],
            begin: Alignment.centerLeft,
            end: Alignment.centerRight,
          ),
        ),
      ),
    );
  }
}
