import 'package:flutter/material.dart';
import 'package:cached_network_image/cached_network_image.dart';
import '../../theme.dart';
import '../../models/entities.dart';
import '../widgets.dart' show resolveImage, PosterPlaceholder;
import 'kit.dart';

/// 分区标题统一由 shared/widgets.dart 的 SectionHeader 提供（已升级为
/// 玻璃竖条 + 统一字阶），设计系统层不再重复定义同名类。

/// 评分角标：叠在海报右上，玻璃底 + 强调色数字。
class ScoreBadge extends StatelessWidget {
  const ScoreBadge({super.key, required this.score, this.small = false});
  final String score;
  final bool small;

  @override
  Widget build(BuildContext context) {
    final QxGlass g = context.qx;
    final String s = score.trim();
    if (s.isEmpty) return const SizedBox.shrink();
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: small ? 6 : 8,
        vertical: small ? 3 : 4,
      ),
      decoration: BoxDecoration(
        color: g.tintStrong.withOpacity(0.88),
        borderRadius: BorderRadius.circular(UiTokens.rXs),
        border: Border.all(color: g.border),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Icon(Icons.star_rounded,
              size: small ? 10 : 12, color: Brand.accent),
          const SizedBox(width: 3),
          Text(
            s,
            style: TextStyle(
              fontSize: small ? UiTokens.t11 : UiTokens.t12,
              fontWeight: FontWeight.w700,
              color: Brand.accent,
            ),
          ),
        ],
      ),
    );
  }
}

/// 影院海报卡：真实海报是主体，底部一层渐变遮罩保证文字可读，
/// 右上角评分角标、左上角更新角标；桌面端 hover 抬起 + 强调色描边，
/// 移动端点按缩放。所有交互反馈集中在这里，页面不用各自实现。
class CinemaPosterCard extends StatefulWidget {
  const CinemaPosterCard({
    super.key,
    required this.vod,
    required this.origin,
    this.onTap,
    this.note,
    this.showScore = true,
    this.width,
  });
  final VodItem vod;
  final String origin;
  final VoidCallback? onTap;
  final String? note;
  final bool showScore;
  final double? width;

  @override
  State<CinemaPosterCard> createState() => _CinemaPosterCardState();
}

class _CinemaPosterCardState extends State<CinemaPosterCard> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final QxGlass g = context.qx;
    final String url = resolveImage(widget.vod.pic, widget.origin);
    final String bottom = widget.note ??
        (widget.vod.remarks.isNotEmpty ? widget.vod.remarks : widget.vod.year);
    final Widget face = AnimatedContainer(
      duration: UiTokens.fast,
      curve: UiTokens.ease,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(UiTokens.rMd),
        border: Border.all(
          color: _hover ? Brand.accent.withOpacity(0.65) : g.border,
          width: _hover ? 1.4 : 1,
        ),
        boxShadow: _hover ? g.raisedShadow : g.panelShadow,
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(UiTokens.rMd),
        child: Stack(
          fit: StackFit.expand,
          children: <Widget>[
            if (url.isEmpty)
              PosterPlaceholder(radius: UiTokens.rMd)
            else
              CachedNetworkImage(
                imageUrl: url,
                fit: BoxFit.cover,
                placeholder: (_, __) => const Center(child: SoftSkeleton()),
                errorWidget: (_, __, ___) =>
                    PosterPlaceholder(radius: UiTokens.rMd),
              ),
            // 底部压暗：功能性遮罩，不是装饰渐变
            const Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: <Color>[
                      Color(0x00000000),
                      Color(0x33000000),
                      Color(0xCC000000),
                    ],
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    stops: <double>[0.42, 0.75, 1.0],
                  ),
                ),
              ),
            ),
            if (widget.showScore)
              Positioned(
                top: 7,
                right: 7,
                child: ScoreBadge(score: widget.vod.score, small: true),
              ),
            Positioned(
              bottom: 8,
              left: 9,
              right: 9,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Text(
                    widget.vod.name.isEmpty ? '未命名影片' : widget.vod.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: UiTokens.t13,
                      fontWeight: FontWeight.w600,
                      color: Colors.white,
                    ),
                  ),
                  if (bottom.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Text(
                        bottom,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: UiTokens.t11,
                          color: Color(0xCCFFFFFF),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );

    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        onTap: widget.onTap,
        child: AnimatedScale(
          scale: _hover ? 1.02 : 1.0,
          duration: UiTokens.fast,
          curve: UiTokens.ease,
          child: SizedBox(width: widget.width, child: face),
        ),
      ),
    );
  }
}

/// 首页主视觉卡：大图 + 左右双向渐变 + 片名 / 简介 / 评分 + 播放入口。
class HeroBanner extends StatelessWidget {
  const HeroBanner({
    super.key,
    required this.vod,
    required this.origin,
    this.onTap,
    this.height = 260,
  });
  final VodItem vod;
  final String origin;
  final VoidCallback? onTap;
  final double height;

  @override
  Widget build(BuildContext context) {
    final QxGlass g = context.qx;
    final String url = resolveImage(vod.pic, origin);
    return GestureDetector(
      onTap: onTap,
      child: Container(
        height: height,
        margin: const EdgeInsets.symmetric(horizontal: UiTokens.s4),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(UiTokens.rXl),
          boxShadow: g.raisedShadow,
          border: Border.all(color: g.border),
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(UiTokens.rXl),
          child: Stack(
            fit: StackFit.expand,
            children: <Widget>[
              if (url.isNotEmpty)
                CachedNetworkImage(
                  imageUrl: url,
                  fit: BoxFit.cover,
                  errorWidget: (_, __, ___) =>
                      Container(color: Brand.surfaceHigh),
                )
              else
                Container(
                  decoration: BoxDecoration(gradient: Brand.coolGradient),
                ),
              DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: <Color>[
                      Brand.bg.withOpacity(0.10),
                      Brand.bg.withOpacity(0.55),
                      Brand.bg.withOpacity(0.94),
                    ],
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    stops: const <double>[0.0, 0.48, 1.0],
                  ),
                ),
              ),
              Positioned(
                left: UiTokens.s5,
                right: UiTokens.s5,
                bottom: UiTokens.s5,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        ScoreBadge(score: vod.score),
                        if (vod.year.isNotEmpty) ...<Widget>[
                          const SizedBox(width: UiTokens.s2),
                          GlassChip(label: vod.year, compact: true),
                        ],
                      ],
                    ),
                    const SizedBox(height: UiTokens.s2),
                    Text(
                      vod.name.isEmpty ? '未命名影片' : vod.name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: UiTokens.t26,
                        fontWeight: FontWeight.w700,
                        color: Colors.white,
                        height: 1.25,
                      ),
                    ),
                    if (vod.remarks.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Text(
                          vod.remarks,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: UiTokens.t12,
                            color: Color(0xD9FFFFFF),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              Positioned(
                right: UiTokens.s5,
                bottom: UiTokens.s5,
                child: Container(
                  width: 46,
                  height: 46,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: Brand.goldGradient,
                    boxShadow: g.raisedShadow,
                  ),
                  child: Icon(Icons.play_arrow_rounded,
                      size: 26, color: Brand.onAccent),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 统一空态：图标放在一个发光圆环里，配一行主文案与一行轻说明。
class EmptyStateView extends StatelessWidget {
  const EmptyStateView({
    super.key,
    required this.title,
    this.hint,
    this.icon = Icons.movie_filter_outlined,
    this.actionLabel,
    this.onAction,
    this.compact = false,
  });
  final String title;
  final String? hint;
  final IconData icon;
  final String? actionLabel;
  final VoidCallback? onAction;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final QxGlass g = context.qx;
    return Center(
      child: Padding(
        padding: EdgeInsets.all(compact ? UiTokens.s5 : UiTokens.s8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Container(
              width: compact ? 58 : 76,
              height: compact ? 58 : 76,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: g.tintStrong,
                border: Border.all(color: g.border),
                boxShadow: <BoxShadow>[
                  BoxShadow(
                      color: Brand.accent.withOpacity(0.18),
                      blurRadius: 30,
                      spreadRadius: 2),
                ],
              ),
              child: Icon(icon,
                  size: compact ? 26 : 34,
                  color: Brand.accent.withOpacity(0.85)),
            ),
            SizedBox(height: compact ? UiTokens.s4 : UiTokens.s5),
            Text(
              title,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: compact ? UiTokens.t14 : UiTokens.t15,
                fontWeight: FontWeight.w600,
                color: Brand.text,
              ),
            ),
            if (hint != null)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  hint!,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                      fontSize: UiTokens.t12, color: Brand.faint),
                ),
              ),
            if (actionLabel != null && onAction != null)
              Padding(
                padding: const EdgeInsets.only(top: UiTokens.s5),
                child: GradientButton(
                    label: actionLabel!, onTap: onAction, subtle: true),
              ),
          ],
        ),
      ),
    );
  }
}
