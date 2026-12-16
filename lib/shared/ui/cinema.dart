import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import '../../theme.dart';
import '../../models/entities.dart';
import '../widgets.dart' show resolveImage, PosterPlaceholder, PosterImage;
import 'adaptive.dart';
import 'kit.dart';

/// 评分角标：中性深色小字，不给海报盖彩色块。
class ScoreBadge extends StatelessWidget {
  const ScoreBadge({super.key, required this.score, this.small = false});
  final String score;
  final bool small;

  @override
  Widget build(BuildContext context) {
    final String v = score.trim();
    if (v.isEmpty) return const SizedBox.shrink();
    return Container(
      padding: EdgeInsets.symmetric(
          horizontal: small ? UiTokens.s2 : UiTokens.s3,
          vertical: UiTokens.s1),
      decoration: BoxDecoration(
        color: const Color(0xB30E0F12),
        borderRadius: BorderRadius.circular(UiTokens.rXs),
      ),
      child: Text(v,
          style: TextStyle(
              fontSize: small ? UiTokens.t11 : UiTokens.t12,
              fontWeight: FontWeight.w600,
              color: Colors.white)),
    );
  }
}

/// 影视海报卡：2:3 海报在上、克制的文字在下，桌面 hover 只做明度反馈。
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
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final String url = resolveImage(widget.vod.pic, widget.origin);
    final String bottom = widget.note ??
        (widget.vod.remarks.isNotEmpty ? widget.vod.remarks : widget.vod.year);
    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        onTap: widget.onTap,
        child: AnimatedScale(
          scale: _hover ? 0.99 : 1.0,
          duration: UiTokens.fast,
          curve: UiTokens.ease,
          child: SizedBox(
            width: widget.width,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                AspectRatio(
                  aspectRatio: UiTokens.posterRatio,
                  child: Stack(
                    fit: StackFit.expand,
                    children: <Widget>[
                      PosterImage(url: url),
                      if (widget.showScore)
                        Positioned(
                            top: UiTokens.s2,
                            right: UiTokens.s2,
                            child: ScoreBadge(
                                score: widget.vod.score, small: true)),
                    ],
                  ),
                ),
                const SizedBox(height: UiTokens.s2),
                Text(
                  widget.vod.name.isEmpty ? '未命名影片' : widget.vod.name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                      fontSize: UiTokens.t14,
                      fontWeight: FontWeight.w500,
                      color: scheme.onSurface),
                ),
                if (bottom.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: UiTokens.s1),
                    child: Text(bottom,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            fontSize: UiTokens.t11,
                            color: scheme.onSurfaceVariant)),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 首页沉浸式主推位：大 backdrop 铺满 + 渐变遮罩 + 片名 + 两个按钮。
/// 不做模糊玻璃、不做彩色标签云；图片是主角，文字退后。
class HeroBanner extends StatelessWidget {
  const HeroBanner({
    super.key,
    required this.vod,
    required this.origin,
    this.onTap,
    this.onSecondary,
    this.height = 380,
  });
  final VodItem vod;
  final String origin;
  final VoidCallback? onTap;
  final VoidCallback? onSecondary;
  final double height;

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final String url = resolveImage(vod.pic, origin);
    final double pad = Adaptive.gutter(MediaQuery.of(context).size.width);
    final List<String> meta = <String>[
      if (vod.year.isNotEmpty) vod.year,
      if (vod.typeName.isNotEmpty) vod.typeName,
      if (vod.area.isNotEmpty) vod.area,
    ];
    return SizedBox(
      height: height,
      child: Stack(
        fit: StackFit.expand,
        children: <Widget>[
          if (url.isNotEmpty)
            PosterImage(url: url, radius: 0, fit: BoxFit.cover)
          else
            ColoredBox(color: scheme.surfaceContainerHigh),
          // 横向压暗左侧 + 底部渐隐到页面底色，保证片名可读。
          DecoratedBox(
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                colors: <Color>[
                  Color(0x660E0F12),
                  Color(0xB30E0F12),
                  Color(0xF20E0F12),
                ],
                stops: <double>[0.0, 0.45, 1.0],
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
              ),
            ),
          ),
          Padding(
            padding: EdgeInsets.fromLTRB(pad, UiTokens.s8, pad, UiTokens.s6),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.end,
              children: <Widget>[
                Text(
                  vod.name.isEmpty ? '未命名影片' : vod.name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                      fontSize: UiTokens.t24,
                      fontWeight: FontWeight.w600,
                      height: 1.3,
                      color: Colors.white),
                ),
                if (meta.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: UiTokens.s2),
                    child: Text(
                      meta.join('  ·  '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                          fontSize: UiTokens.t12, color: Colors.white70),
                    ),
                  ),
                const SizedBox(height: UiTokens.s4),
                Wrap(
                  spacing: UiTokens.s3,
                  children: <Widget>[
                    FilledButton.icon(
                      onPressed: onTap,
                      icon: const Icon(Icons.play_arrow_rounded, size: 20),
                      label: const Text('立即播放'),
                    ),
                    if (onSecondary != null)
                      OutlinedButton(
                        onPressed: onSecondary,
                        style: OutlinedButton.styleFrom(
                          foregroundColor: Colors.white,
                          side: const BorderSide(color: Colors.white54),
                        ),
                        child: const Text('更多片单'),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// 空态。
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
    final ColorScheme scheme = Theme.of(context).colorScheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(UiTokens.s5),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Text(title,
                textAlign: TextAlign.center,
                style: TextStyle(
                    fontSize: compact ? UiTokens.t14 : UiTokens.t16,
                    fontWeight: FontWeight.w600,
                    color: scheme.onSurface)),
            if (hint != null)
              Padding(
                padding: const EdgeInsets.only(top: UiTokens.s2),
                child: Text(hint!,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                        fontSize: UiTokens.t12,
                        color: scheme.onSurfaceVariant)),
              ),
            if (actionLabel != null && onAction != null)
              Padding(
                padding: const EdgeInsets.only(top: UiTokens.s4),
                child: OutlinedButton(
                    onPressed: onAction, child: Text(actionLabel!)),
              ),
          ],
        ),
      ),
    );
  }
}
