import 'package:flutter/material.dart';
import '../../theme.dart';

/// 设计令牌。
///
/// 参考 Hux UI / shadcn_flutter 的 token 思路：间距、圆角、动效、字阶全部收
/// 到一处，页面里不再出现散落的 8 / 12 / 14 / BorderRadius.circular(…)。
/// 颜色不放在这里：颜色随深浅模式与强调色运行时变化，交给 QxGlass / Brand。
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

  // 圆角阶梯：越大越"浮"，越小越"实"
  static const double rXs = 8;
  static const double rSm = 12;
  static const double rMd = 16;
  static const double rLg = 22;
  static const double rXl = 28;
  static const double rPill = 999;

  // 动效
  static const Duration fast = Duration(milliseconds: 160);
  static const Duration normal = Duration(milliseconds: 260);
  static const Duration slow = Duration(milliseconds: 420);
  static const Curve ease = Curves.easeOutCubic;

  // 大屏内容最大宽度：官方自适应建议里明确点名「不要全宽拉伸文本 / 输入框」
  static const double contentMax = 1240;
  static const double readingMax = 720;

  // 字阶（统一行高，避免每个页面自己写 height）
  static const double t11 = 11;
  static const double t12 = 12;
  static const double t13 = 13;
  static const double t14 = 14;
  static const double t15 = 15;
  static const double t17 = 17;
  static const double t20 = 20;
  static const double t26 = 26;
  static const double t32 = 32;

  static const double glassBlur = 18;
  static const double glassBlurHeavy = 28;
}

/// 影院玻璃主题扩展。
///
/// verygood.ventures 的 ThemeExtension 做法：把官方 ThemeData 没覆盖的
/// 「玻璃层 / 光晕 / 层级阴影」集中定义，widget 里用 context.qx 读取，
/// 不再把半透明色值硬编码到几十个 Container 里。
/// copyWith / lerp 都实现，切深浅模式与强调色时能平滑过渡。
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

/// 由当前 Brand 色板派生玻璃层。Brand.apply() 之后每次 buildBrandTheme()
/// 都会重算，所以切换深浅 / 强调色时玻璃与光晕同步变化。
QxGlass buildQxGlass() {
  final bool dark = Brand.isDark;
  final Color accent = Brand.accent;
  return QxGlass(
    isDark: dark,
    blurSigma: UiTokens.glassBlur,
    tint: dark
        ? Color.alphaBlend(accent.withOpacity(0.045), const Color(0xB3161A22))
        : Color.alphaBlend(accent.withOpacity(0.035), const Color(0xDFFFFFFF)),
    tintStrong: dark
        ? Color.alphaBlend(accent.withOpacity(0.075), const Color(0xCC1B2029))
        : Color.alphaBlend(accent.withOpacity(0.055), const Color(0xE6FFFFFF)),
    border: dark
        ? const Color(0x2AFFFFFF)
        : const Color(0x1A0B1220),
    hairline: dark ? const Color(0x14FFFFFF) : const Color(0x10000000),
    glow: accent.withOpacity(dark ? 0.30 : 0.18),
    glowGradient: LinearGradient(
      colors: <Color>[
        accent.withOpacity(dark ? 0.20 : 0.10),
        accent.withOpacity(0.0),
      ],
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
    ),
    panelShadow: <BoxShadow>[
      BoxShadow(
        color: dark ? const Color(0x55000000) : const Color(0x14000000),
        blurRadius: dark ? 26 : 18,
        offset: const Offset(0, 10),
      ),
    ],
    raisedShadow: <BoxShadow>[
      BoxShadow(
        color: accent.withOpacity(dark ? 0.22 : 0.14),
        blurRadius: 24,
        offset: const Offset(0, 8),
      ),
      BoxShadow(
        color: dark ? const Color(0x66000000) : const Color(0x18000000),
        blurRadius: 40,
        offset: const Offset(0, 16),
      ),
    ],
  );
}

/// context.qx：ThemeData 里没注册扩展时自动回落，页面永远拿得到值。
extension QxThemeAccess on BuildContext {
  QxGlass get qx => Theme.of(this).extension<QxGlass>() ?? buildQxGlass();
}

/// 影院氛围底：两团很淡的强调色光晕 + 底部压暗。
///
/// 纯 DecoratedBox，不用 BackdropFilter，滚动长列表时零额外合成开销；
/// 深色下让黑底不再是死黑，浅色下只有极淡的一层暖光。
class AmbientBackdrop extends StatelessWidget {
  const AmbientBackdrop({super.key, required this.child, this.intensity = 1.0});
  final Widget child;
  final double intensity;

  @override
  Widget build(BuildContext context) {
    final QxGlass g = context.qx;
    final bool dark = g.isDark;
    return SizedBox.expand(
      child: DecoratedBox(
      decoration: BoxDecoration(color: Brand.bg),
      child: Stack(
        children: <Widget>[
          Positioned(
            top: -180,
            left: -140,
            child: _Orb(
              size: 420,
              color: Brand.accent.withOpacity(
                  (dark ? 0.13 : 0.07) * intensity),
            ),
          ),
          Positioned(
            top: 240,
            right: -220,
            child: _Orb(
              size: 520,
              color: Brand.accent.withOpacity(
                  (dark ? 0.07 : 0.045) * intensity),
            ),
          ),
          Positioned.fill(
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: <Color>[
                      Colors.transparent,
                      Brand.bg.withOpacity(dark ? 0.55 : 0.30),
                      Brand.bg,
                    ],
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    stops: const <double>[0.0, 0.55, 1.0],
                  ),
                ),
              ),
            ),
          ),
          // 必须给 tight 约束：Column / ListView 拿到 loosened 约束会 unbounded。
          Positioned.fill(child: child),
        ],
      ),
      ),
    );
  }
}

class _Orb extends StatelessWidget {
  const _Orb({required this.size, required this.color});
  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: RadialGradient(
            colors: <Color>[color, color.withOpacity(0)],
          ),
        ),
      );
}

/// 玻璃面板：模糊 + 半透明着色 + 一道细高光边 + 层级阴影。
/// 全站卡片 / 侧栏 / 房间右侧面板 / 选集区统一用它。
class GlassPanel extends StatelessWidget {
  const GlassPanel({
    super.key,
    required this.child,
    this.radius = UiTokens.rLg,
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
    final Color base = strong ? g.tintStrong : g.tint;
    // 磨砂感来自「斜向柔光渐变 + 半透明着色 + 细边 + 层级阴影」，
    // 不用 BackdropFilter：长列表滚动时不做全屏纹理拷贝，零额外合成开销。
    // 真正的模糊只留给固定面积的顶栏 / 底栏（widgets.dart）。
    Widget inner = DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(radius),
        gradient: LinearGradient(
          colors: <Color>[
            Color.alphaBlend(
                Colors.white.withOpacity(blur ? 0.05 : 0.0), base),
            base.withOpacity(0.88),
            base.withOpacity(0.70),
          ],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          stops: const <double>[0.0, 0.45, 1.0],
        ),
        border: Border.all(color: g.border, width: 1),
        boxShadow: glow ? g.raisedShadow : g.panelShadow,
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

/// 玻璃胶囊：筛选 / 线路 / 选集 / 状态标签。选中态带一圈强调色微光。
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
    final Color fg = selected ? Brand.accent : Brand.sub;
    final Widget body = AnimatedContainer(
      duration: UiTokens.fast,
      curve: UiTokens.ease,
      padding: EdgeInsets.symmetric(
        horizontal: compact ? UiTokens.s3 : UiTokens.s4,
        vertical: compact ? 6 : 9,
      ),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(UiTokens.rPill),
        color: selected ? Brand.accentSoft : g.tint,
        border: Border.all(
          color: selected ? Brand.accent.withOpacity(0.62) : g.border,
          width: selected ? 1.2 : 1,
        ),
        boxShadow: selected
            ? <BoxShadow>[
                BoxShadow(
                    color: Brand.accent.withOpacity(0.20),
                    blurRadius: 14,
                    offset: const Offset(0, 3)),
              ]
            : null,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          if (icon != null) ...<Widget>[
            Icon(icon, size: compact ? 12 : 14, color: fg),
            const SizedBox(width: 6),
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

/// 主操作按钮：强调色渐变 + 抬起阴影 + 按下轻微缩放。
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
    final Widget content = Row(
      mainAxisSize: widget.expand ? MainAxisSize.max : MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      children: <Widget>[
        if (widget.busy)
          SizedBox(
            width: 15,
            height: 15,
            child: CircularProgressIndicator(
                strokeWidth: 2, color: Brand.onAccent),
          )
        else if (widget.icon != null)
          Icon(widget.icon, size: 17, color: Brand.onAccent),
        if (widget.icon != null || widget.busy) const SizedBox(width: UiTokens.s2),
        Text(
          widget.busy ? '请稍候…' : widget.label,
          style: TextStyle(
            fontSize: UiTokens.t14,
            fontWeight: FontWeight.w600,
            color: widget.subtle ? Brand.accent : Brand.onAccent,
            letterSpacing: 0.2,
          ),
        ),
      ],
    );
    final Widget box = AnimatedScale(
      scale: _down ? 0.97 : 1.0,
      duration: UiTokens.fast,
      curve: UiTokens.ease,
      child: AnimatedContainer(
        duration: UiTokens.fast,
        padding: const EdgeInsets.symmetric(
            horizontal: UiTokens.s5, vertical: UiTokens.s3 + 2),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(UiTokens.rSm),
          gradient: widget.subtle ? null : Brand.goldGradient,
          color: widget.subtle ? Brand.accentSoft : null,
          border: widget.subtle
              ? Border.all(color: Brand.accent.withOpacity(0.5))
              : null,
          boxShadow: widget.subtle ? null : g.raisedShadow,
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

/// 细分隔线（比 Divider 更轻，玻璃层里不抢戏）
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

/// 骨架微光：加载态不再是死灰色块。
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
            colors: <Color>[
              g.tintStrong,
              Brand.accent.withOpacity(g.isDark ? 0.10 : 0.06),
              g.tintStrong,
            ],
            stops: <double>[
              0,
              0.35 + _c.value * 0.3,
              1,
            ],
            begin: Alignment.centerLeft,
            end: Alignment.centerRight,
          ),
        ),
      ),
    );
  }
}
