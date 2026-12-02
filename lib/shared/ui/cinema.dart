import 'package:flutter/material.dart';
import 'package:cached_network_image/cached_network_image.dart';
import '../../theme.dart';
import '../../models/entities.dart';
import '../widgets.dart' show resolveImage, PosterPlaceholder;
import 'kit.dart';

/// 分区标题统一由 shared/widgets.dart 的 SectionHeader 提供，设计系统层
/// 不再重复定义同名类，也不再给每个分区套装饰竖条。

/// 评分角标：叠在海报右上，深底 + 金色数字，无描边、无玻璃。
class ScoreBadge extends StatelessWidget {
  const ScoreBadge({super.key, required this.score, this.small = false});
  final String score;
  final bool small;

  @override
  Widget build(BuildContext context) {
    final String s = score.trim();
    if (s.isEmpty) return const SizedBox.shrink();
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: small ? 6 : 8,
        vertical: small ? 3 : 4,
      ),
      decoration: BoxDecoration(
        color: const Color(0xC0000000),
        borderRadius: BorderRadius.circular(UiTokens.rXs),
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
              color: Colors.white,
            ),
          ),
        ],
      ),
    );
  }
}

/// 影院海报卡：真实海报是主体，底部一层黑色渐隐保证文字可读。
/// 桌面 hover 只做极轻的位移，不做彩色描边或发光。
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
    final String url = resolveImage(widget.vod.pic, widget.origin);
    final String bottom = widget.note ??
        (widget.vod.remarks.isNotEmpty ? widget.vod.remarks : widget.vod.year);
    final Widget face = ClipRRect(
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
          // 底部压暗：纯功能性遮罩，不是装饰渐变
          const Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: <Color>[
                    Color(0x00000000),
                    Color(0x26000000),
                    Color(0xD9000000),
                  ],
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  stops: <double>[0.48, 0.76, 1.0],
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
            bottom: 9,
            left: 10,
            right: 10,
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
                        color: Color(0xBFFFFFFF),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );

    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        onTap: widget.onTap,
        child: AnimatedScale(
          scale: _hover ? 1.015 : 1.0,
          duration: UiTokens.fast,
          curve: UiTokens.ease,
          child: SizedBox(width: widget.width, child: face),
        ),
      ),
    );
  }
}

/// 首页主视觉：整幅剧照 + 底部黑色渐隐 + 左侧信息层级。
///
/// 参考主流流媒体的 Hero 组织方式：不是「一圈胶囊 + 圆形渐变播放键」，
/// 而是眉标 / 片名 / 一行元信息 / 一个明确的文字按钮，全部左对齐。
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
    final String url = resolveImage(vod.pic, origin);
    final List<String> meta = <String>[
      if (vod.year.isNotEmpty) vod.year,
      if (vod.typeName.isNotEmpty) vod.typeName,
      if (vod.area.isNotEmpty) vod.area,
      if (vod.score.trim().isNotEmpty) '${vod.score.trim()} 分',
    ];
    return GestureDetector(
      onTap: onTap,
      child: Container(
        height: height,
        margin: const EdgeInsets.symmetric(horizontal: UiTokens.s4),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(UiTokens.rMd),
          color: Brand.surfaceHigh,
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(UiTokens.rMd),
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
                Container(color: Brand.surfaceHigh),
              // 左侧 + 底部双层黑色渐隐：只为保证白字在任意海报上都读得清。
              const DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: <Color>[
                      Color(0x99000000),
                      Color(0x00000000),
                    ],
                    begin: Alignment.centerLeft,
                    end: Alignment.centerRight,
                    stops: <double>[0.0, 0.72],
                  ),
                ),
              ),
              const DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: <Color>[
                      Color(0x00000000),
                      Color(0x66000000),
                      Color(0xF2000000),
                    ],
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    stops: <double>[0.30, 0.66, 1.0],
                  ),
                ),
              ),
              Positioned(
                left: UiTokens.s6,
                right: UiTokens.s6,
                bottom: UiTokens.s6,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    // 眉标：一根短线 + 分类，克制但给主视觉一个起点
                    if (meta.isNotEmpty)
                      Row(
                        children: <Widget>[
                          Container(
                            width: 14,
                            height: 2,
                            color: Brand.accent,
                          ),
                          const SizedBox(width: UiTokens.s2),
                          Expanded(
                            child: Text(
                              meta.join('  ·  '),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: UiTokens.t12,
                                fontWeight: FontWeight.w500,
                                color: Color(0xD9FFFFFF),
                              ),
                            ),
                          ),
                        ],
                      ),
                    if (meta.isNotEmpty) const SizedBox(height: UiTokens.s2),
                    Text(
                      vod.name.isEmpty ? '未命名影片' : vod.name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: UiTokens.t32,
                        fontWeight: FontWeight.w700,
                        color: Colors.white,
                        height: 1.18,
                        letterSpacing: -0.4,
                      ),
                    ),
                    if (vod.remarks.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: Text(
                          vod.remarks,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: UiTokens.t13,
                            color: Color(0xBFFFFFFF),
                          ),
                        ),
                      ),
                    const SizedBox(height: UiTokens.s4),
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: UiTokens.s4, vertical: 10),
                      decoration: BoxDecoration(
                        color: Brand.accent,
                        borderRadius: BorderRadius.circular(UiTokens.rSm),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          const Icon(Icons.arrow_forward_rounded,
                              size: 16, color: Colors.white),
                          const SizedBox(width: 6),
                          Text(
                            '查看详情',
                            style: TextStyle(
                              fontSize: UiTokens.t13,
                              fontWeight: FontWeight.w600,
                              color: Brand.onAccent,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 统一空态：一个朴素图标 + 两行文字 + 次级按钮，没有发光圆环。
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
    return Center(
      child: Padding(
        padding: EdgeInsets.all(compact ? UiTokens.s6 : UiTokens.s8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(icon,
                size: compact ? 32 : 40,
                color: Brand.faint),
            SizedBox(height: compact ? UiTokens.s3 : UiTokens.s4),
            Text(
              title,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: UiTokens.t15,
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
                      fontSize: UiTokens.t12, color: Brand.sub),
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
