import 'package:flutter/material.dart';
import '../../theme.dart';

/// 设计令牌：间距 / 圆角 / 字阶。
class UiTokens {
  const UiTokens._();

  static const double s1 = 4;
  static const double s2 = 8;
  static const double s3 = 12;
  static const double s4 = 16;
  static const double s5 = 20;
  static const double s6 = 24;
  static const double s8 = 32;
  static const double s10 = 40;
  static const double s12 = 48;

  static const double rXs = 8;
  static const double rSm = 10;
  static const double rMd = 12;
  static const double rLg = 16;
  static const double rXl = 20;
  static const double rPill = 999;

  static const Duration fast = Duration(milliseconds: 150);
  static const Duration normal = Duration(milliseconds: 240);
  static const Duration slow = Duration(milliseconds: 380);
  static const Curve ease = Curves.easeOutCubic;

  static const double contentMax = 1240;
  static const double readingMax = 720;

  static const double t11 = 11;
  static const double t12 = 12;
  static const double t13 = 13;
  static const double t14 = 14;
  static const double t15 = 15;
  static const double t17 = 17;
  static const double t20 = 20;
  static const double t26 = 26;
  static const double t32 = 32;
}

/// 主题扩展：MD3 tonal 层。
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
      glowGradient: LinearGradient.lerp(glowGradient, other.glowGradient, t) ?? glowGradient,
      panelShadow: BoxShadow.lerpList(panelShadow, other.panelShadow, t) ?? panelShadow,
      raisedShadow: BoxShadow.lerpList(raisedShadow, other.raisedShadow, t) ?? raisedShadow,
      blurSigma: blurSigma + (other.blurSigma - blurSigma) * t,
      isDark: t < 0.5 ? isDark : other.isDark,
    );
  }
}

QxGlass buildQxGlass() {
  return QxGlass(
    isDark: Brand.isDark,
    blurSigma: 8,
    tint: Brand.surfaceContainerLow,
    tintStrong: Brand.surfaceContainer,
    border: Brand.outlineVariant,
    hairline: Brand.outlineVariant.withValues(alpha: 0.55),
    glow: Colors.transparent,
    glowGradient: const LinearGradient(colors: <Color>[Colors.transparent, Colors.transparent]),
    panelShadow: const <BoxShadow>[],
    raisedShadow: const <BoxShadow>[],
  );
}

extension QxThemeAccess on BuildContext {
  QxGlass get qx => Theme.of(this).extension<QxGlass>() ?? buildQxGlass();
}

/// 页面底纯色。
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

/// 实色面板。
class GlassPanel extends StatelessWidget {
  const GlassPanel({
    super.key,
    required this.child,
    this.radius = UiTokens.rLg,
    this.padding,
    this.strong = false,
    this.width,
    this.height,
  });
  final Widget child;
  final double radius;
  final EdgeInsetsGeometry? padding;
  final bool strong;
  final double? width;
  final double? height;

  @override
  Widget build(BuildContext context) {
    Widget inner = Material(
      color: strong ? Brand.surfaceContainerHigh : Brand.surfaceContainerLow,
      borderRadius: BorderRadius.circular(radius),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: padding ?? const EdgeInsets.all(UiTokens.s4),
        child: child,
      ),
    );
    if (width != null || height != null) {
      inner = SizedBox(width: width, height: height, child: inner);
    }
    return inner;
  }
}

/// 筛选标签。
class GlassChip extends StatelessWidget {
  const GlassChip({
    super.key,
    required this.label,
    this.selected = false,
    this.onTap,
    this.compact = false,
  });
  final String label;
  final bool selected;
  final VoidCallback? onTap;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final Color bg = selected ? Brand.secondaryContainer : Brand.surfaceContainerHigh;
    final Color fg = selected ? Brand.onSecondaryContainer : Brand.onSurfaceVariant;
    final Widget body = Container(
      padding: EdgeInsets.symmetric(
        horizontal: compact ? UiTokens.s3 : UiTokens.s4,
        vertical: compact ? 7 : 9,
      ),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(UiTokens.rSm),
      ),
      child: Text(
        label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontSize: compact ? UiTokens.t11 : UiTokens.t13,
          fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
          color: fg,
        ),
      ),
    );
    if (onTap == null) return body;
    return GestureDetector(onTap: onTap, behavior: HitTestBehavior.opaque, child: body);
  }
}

/// 主操作按钮。
class GradientButton extends StatelessWidget {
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
  Widget build(BuildContext context) {
    final bool enabled = onTap != null && !busy;
    final Color bg = subtle ? Brand.secondaryContainer : Brand.accent;
    final Color fg = subtle ? Brand.onSecondaryContainer : Brand.onAccent;
    return Opacity(
      opacity: enabled ? 1 : 0.55,
      child: InkWell(
        onTap: enabled ? onTap : null,
        borderRadius: BorderRadius.circular(UiTokens.rMd),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: UiTokens.s5, vertical: UiTokens.s3 + 2),
          decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(UiTokens.rMd)),
          child: Row(
            mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: <Widget>[
              if (busy)
                SizedBox(width: 15, height: 15, child: CircularProgressIndicator(strokeWidth: 2, color: fg))
              else if (icon != null) ...<Widget>[
                Icon(icon, size: 17, color: fg),
                const SizedBox(width: UiTokens.s2),
              ],
              Text(
                busy ? '请稍候…' : label,
                style: TextStyle(fontSize: UiTokens.t14, fontWeight: FontWeight.w600, color: fg),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 细分割线。
class Hairline extends StatelessWidget {
  const Hairline({super.key, this.vertical = false, this.indent = 0});
  final bool vertical;
  final double indent;

  @override
  Widget build(BuildContext context) => SizedBox(
        width: vertical ? 1 : double.infinity,
        height: vertical ? double.infinity : 1,
        child: ColoredBox(color: context.qx.hairline),
      );
}

/// 骨架屏。
class SoftSkeleton extends StatelessWidget {
  const SoftSkeleton({super.key, this.width, this.height = 14, this.radius = UiTokens.rXs});
  final double? width;
  final double height;
  final double radius;

  @override
  Widget build(BuildContext context) => Container(
        width: width,
        height: height,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(radius),
          color: Brand.surfaceContainer,
        ),
      );
}

/// 分组列表。
class TonalGroup extends StatelessWidget {
  const TonalGroup({
    super.key,
    required this.children,
    this.title,
    this.padding = const EdgeInsets.symmetric(horizontal: UiTokens.s4),
  });
  final List<Widget> children;
  final String? title;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) => Padding(
        padding: padding,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            if (title != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(UiTokens.s2, UiTokens.s2, UiTokens.s2, UiTokens.s2),
                child: Text(
                  title!,
                  style: TextStyle(fontSize: UiTokens.t13, fontWeight: FontWeight.w700, color: Brand.accent),
                ),
              ),
            for (int i = 0; i < children.length; i++) ...<Widget>[
              if (i > 0) const SizedBox(height: 2),
              Material(
                color: Brand.surfaceContainerLow,
                borderRadius: BorderRadius.vertical(
                  top: Radius.circular(i == 0 ? UiTokens.rLg : 4),
                  bottom: Radius.circular(i == children.length - 1 ? UiTokens.rLg : 4),
                ),
                clipBehavior: Clip.antiAlias,
                child: children[i],
              ),
            ],
          ],
        ),
      );
}
