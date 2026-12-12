import 'dart:ui' show ImageFilter;
import 'package:flutter/material.dart';
import 'package:cached_network_image/cached_network_image.dart';
import '../../theme.dart';
import '../../models/entities.dart';
import '../widgets.dart' show resolveImage, PosterPlaceholder;
import 'kit.dart';

/// 分区标题统一由 shared/widgets.dart 的 SectionHeader 提供（Kazumi 式
/// 强调色小标题 + 计数 + 文字「查看全部」），设计系统层不再重复定义。

/// 评分角标：M3 小色块，叠在海报右上。不再是半透明玻璃 + 描边。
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
        color: Brand.primaryContainer,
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
              color: Brand.onPrimaryContainer,
            ),
          ),
        ],
      ),
    );
  }
}

/// 影视卡片（借鉴 Kazumi BangumiCardV）：海报在上、文字在下方实色区。
///
/// 不再把标题压在海报上、不再叠黑色渐隐。海报保持 0.65 竖版比例，
/// 标题最多两行；桌面 hover 只有极轻的位移，不做彩色描边。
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
    final Widget face = Material(
      color: Brand.surfaceContainerLow,
      borderRadius: BorderRadius.circular(UiTokens.rMd),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          AspectRatio(
            aspectRatio: 0.65,
            child: Stack(
              fit: StackFit.expand,
              children: <Widget>[
                if (url.isEmpty)
                  PosterPlaceholder(radius: 0)
                else
                  CachedNetworkImage(
                    imageUrl: url,
                    fit: BoxFit.cover,
                    placeholder: (_, __) => const Center(child: SoftSkeleton()),
                    errorWidget: (_, __, ___) =>
                        PosterPlaceholder(radius: 0),
                  ),
                if (widget.showScore)
                  Positioned(
                    top: 6,
                    right: 6,
                    child: ScoreBadge(score: widget.vod.score, small: true),
                  ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(
                UiTokens.s2, UiTokens.s2, UiTokens.s2, UiTokens.s3),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Text(
                  widget.vod.name.isEmpty ? '未命名影片' : widget.vod.name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: UiTokens.t13,
                    fontWeight: FontWeight.w600,
                    height: 1.3,
                    color: Brand.text,
                  ),
                ),
                if (bottom.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 3),
                    child: Text(
                      bottom,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: UiTokens.t11,
                        color: Brand.onSurfaceVariant,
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

/// 首页主推：海报模糊铺底，前景左清晰海报 + 右信息，右侧渐变压暗托底。
/// 海报是竖版，直接铺满横幅会变形，所以背景放大模糊、前景放清晰竖版海报，
/// 信息区永远落在实色底上，深浅主题下都保证可读。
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
    final double h = height.clamp(160.0, 240.0);
    final String url = resolveImage(vod.pic, origin);
    final List<String> meta = <String>[
      if (vod.year.isNotEmpty) vod.year,
      if (vod.typeName.isNotEmpty) vod.typeName,
      if (vod.area.isNotEmpty) vod.area,
      if (vod.score.trim().isNotEmpty) '${vod.score.trim()} 分',
    ];
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: UiTokens.s4),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(UiTokens.rLg),
        child: SizedBox(
          height: h,
          child: Stack(
            fit: StackFit.expand,
            children: <Widget>[
              // 背景：海报放大模糊，撑满横幅
              if (url.isNotEmpty)
                ImageFiltered(
                  imageFilter: ImageFilter.blur(
                      sigmaX: 30, sigmaY: 30, tileMode: TileMode.decal),
                  child: Transform.scale(
                    scale: 1.3,
                    child: CachedNetworkImage(
                      imageUrl: url,
                      fit: BoxFit.cover,
                      errorWidget: (_, __, ___) =>
                          ColoredBox(color: Brand.surfaceContainerLow),
                    ),
                  ),
                )
              else
                ColoredBox(color: Brand.surfaceContainerLow),
              // 遮罩：左透右压，把信息区垫在实色上
              DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: <Color>[
                      Brand.surfaceContainerLow.withOpacity(0.10),
                      Brand.surfaceContainerLow.withOpacity(0.58),
                      Brand.surfaceContainerLow,
                    ],
                    stops: const <double>[0.0, 0.55, 1.0],
                    begin: Alignment.centerLeft,
                    end: Alignment.centerRight,
                  ),
                ),
              ),
              // 前景：左清晰海报 + 右信息
              Padding(
                padding: const EdgeInsets.all(UiTokens.s4),
                child: Row(
                  children: <Widget>[
                    ClipRRect(
                      borderRadius: BorderRadius.circular(UiTokens.rSm),
                      child: AspectRatio(
                        aspectRatio: 0.65,
                        child: url.isEmpty
                            ? PosterPlaceholder(radius: 0)
                            : CachedNetworkImage(
                                imageUrl: url,
                                fit: BoxFit.cover,
                                errorWidget: (_, __, ___) =>
                                    PosterPlaceholder(radius: 0),
                              ),
                      ),
                    ),
                    const SizedBox(width: UiTokens.s4),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisAlignment: MainAxisAlignment.center,
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          Text('今日推荐',
                              style: TextStyle(
                                  fontSize: UiTokens.t12,
                                  fontWeight: FontWeight.w700,
                                  color: Brand.accent)),
                          const SizedBox(height: UiTokens.s2),
                          Text(
                            vod.name.isEmpty ? '未命名影片' : vod.name,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: UiTokens.t20,
                              fontWeight: FontWeight.w700,
                              height: 1.25,
                              color: Brand.text,
                            ),
                          ),
                          if (meta.isNotEmpty)
                            Padding(
                              padding: const EdgeInsets.only(top: 5),
                              child: Text(
                                meta.join('  ·  '),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                    fontSize: UiTokens.t12,
                                    color: Brand.onSurfaceVariant),
                              ),
                            ),
                          if (vod.remarks.isNotEmpty)
                            Padding(
                              padding: const EdgeInsets.only(top: 5),
                              child: Text(
                                vod.remarks,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                    fontSize: UiTokens.t12,
                                    color: Brand.sub),
                              ),
                            ),
                          const SizedBox(height: UiTokens.s3),
                          GestureDetector(
                            onTap: onTap,
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: UiTokens.s4, vertical: 9),
                              decoration: BoxDecoration(
                                color: Brand.accent,
                                borderRadius:
                                    BorderRadius.circular(UiTokens.rMd),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: <Widget>[
                                  Icon(Icons.play_arrow_rounded,
                                      size: 16, color: Brand.onAccent),
                                  const SizedBox(width: 4),
                                  Text('立即播放',
                                      style: TextStyle(
                                          fontSize: UiTokens.t12,
                                          fontWeight: FontWeight.w600,
                                          color: Brand.onAccent)),
                                ],
                              ),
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

/// 统一空态（借鉴 Kazumi GeneralEmptyState）：tonal 图标块 + 两行文字
/// + FilledButton.tonal 动作，没有发光圆环。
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
  Widget build(BuildContext context) => Center(
        child: SingleChildScrollView(
          primary: false,
          padding: EdgeInsets.all(compact ? UiTokens.s5 : UiTokens.s8),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Container(
                  width: compact ? 56 : 76,
                  height: compact ? 56 : 76,
                  decoration: BoxDecoration(
                    color: Brand.secondaryContainer,
                    borderRadius:
                        BorderRadius.circular(compact ? 18 : 24),
                  ),
                  child: Icon(icon,
                      size: compact ? 28 : 36,
                      color: Brand.onSecondaryContainer),
                ),
                SizedBox(height: compact ? UiTokens.s4 : UiTokens.s6),
                Text(
                  title,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: compact ? UiTokens.t14 : UiTokens.t17,
                    fontWeight: FontWeight.w700,
                    color: Brand.text,
                  ),
                ),
                if (hint != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 7),
                    child: Text(
                      hint!,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                          fontSize: UiTokens.t12,
                          color: Brand.onSurfaceVariant),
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
        ),
      );
}
