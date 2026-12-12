import 'dart:ui' show ImageFilter;
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import '../../theme.dart';
import '../../models/entities.dart';
import '../widgets.dart' show resolveImage, PosterPlaceholder, PosterImage;
import 'kit.dart';

/// 评分角标。
class ScoreBadge extends StatelessWidget {
  const ScoreBadge({super.key, required this.score, this.small = false});
  final String score;
  final bool small;

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final String s = score.trim();
    if (s.isEmpty) return const SizedBox.shrink();
    return Container(
      padding: EdgeInsets.symmetric(horizontal: small ? 6 : 8, vertical: small ? 3 : 4),
      decoration: BoxDecoration(
        color: scheme.primaryContainer,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Icon(Icons.star_rounded, size: small ? 10 : 12, color: scheme.onPrimaryContainer),
          const SizedBox(width: 3),
          Text(
            s,
            style: TextStyle(fontSize: small ? 11 : 12, fontWeight: FontWeight.w700, color: scheme.onPrimaryContainer),
          ),
        ],
      ),
    );
  }
}

/// 影视海报卡：海报在上、文字在下，桌面 hover 轻抬。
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
    final String bottom = widget.note ?? (widget.vod.remarks.isNotEmpty ? widget.vod.remarks : widget.vod.year);
    final Widget face = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        AspectRatio(
          aspectRatio: 0.65,
          child: Stack(
            fit: StackFit.expand,
            children: <Widget>[
              PosterImage(url: url, radius: 0),
              if (widget.showScore)
                Positioned(top: 6, right: 6, child: ScoreBadge(score: widget.vod.score, small: true)),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(8, 8, 8, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Text(
                widget.vod.name.isEmpty ? '未命名影片' : widget.vod.name,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, height: 1.3, color: scheme.onSurface),
              ),
              if (bottom.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 3),
                  child: Text(
                    bottom,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant),
                  ),
                ),
            ],
          ),
        ),
      ],
    );

    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        onTap: widget.onTap,
        child: AnimatedScale(
          scale: _hover ? 1.02 : 1.0,
          duration: const Duration(milliseconds: 150),
          child: Card(
            margin: EdgeInsets.zero,
            clipBehavior: Clip.antiAlias,
            child: SizedBox(width: widget.width, child: face),
          ),
        ),
      ),
    );
  }
}

/// 首页主推：海报模糊铺底 + 清晰海报 + 标题 + 播放按钮。
class HeroBanner extends StatelessWidget {
  const HeroBanner({
    super.key,
    required this.vod,
    required this.origin,
    this.onTap,
    this.height = 200,
  });
  final VodItem vod;
  final String origin;
  final VoidCallback? onTap;
  final double height;

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final String url = resolveImage(vod.pic, origin);
    final List<String> meta = <String>[
      if (vod.year.isNotEmpty) vod.year,
      if (vod.typeName.isNotEmpty) vod.typeName,
      if (vod.area.isNotEmpty) vod.area,
    ];
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: Spacing.lg),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(20),
        child: SizedBox(
          height: height,
          child: Stack(
            fit: StackFit.expand,
            children: <Widget>[
              if (url.isNotEmpty)
                ImageFiltered(
                  imageFilter: ImageFilter.blur(sigmaX: 28, sigmaY: 28, tileMode: TileMode.decal),
                  child: Transform.scale(
                    scale: 1.3,
                    child: PosterImage(url: url, radius: 0),
                  ),
                )
              else
                ColoredBox(color: scheme.surfaceContainerHigh),
              DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: <Color>[
                      scheme.surface.withValues(alpha: 0.1),
                      scheme.surface.withValues(alpha: 0.7),
                      scheme.surface,
                    ],
                    stops: const <double>[0.0, 0.6, 1.0],
                    begin: Alignment.centerLeft,
                    end: Alignment.centerRight,
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.all(Spacing.lg),
                child: Row(
                  children: <Widget>[
                    ClipRRect(
                      borderRadius: BorderRadius.circular(12),
                      child: AspectRatio(aspectRatio: 0.65, child: PosterImage(url: url)),
                    ),
                    const SizedBox(width: Spacing.lg),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: <Widget>[
                          Text('今日推荐', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: scheme.primary)),
                          const SizedBox(height: 8),
                          Text(
                            vod.name.isEmpty ? '未命名影片' : vod.name,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700, height: 1.2, color: scheme.onSurface),
                          ),
                          if (meta.isNotEmpty)
                            Padding(
                              padding: const EdgeInsets.only(top: 8),
                              child: Text(
                                meta.join('  ·  '),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(fontSize: 13, color: scheme.onSurfaceVariant),
                              ),
                            ),
                          const SizedBox(height: 16),
                          FilledButton.icon(
                            onPressed: onTap,
                            icon: const Icon(Icons.play_arrow_rounded, size: 20),
                            label: const Text('立即播放'),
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
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Icon(icon, size: compact ? 40 : 56, color: scheme.outline),
          const SizedBox(height: 16),
          Text(title, textAlign: TextAlign.center, style: TextStyle(fontSize: compact ? 14 : 16, fontWeight: FontWeight.w600, color: scheme.onSurface)),
          if (hint != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(hint!, textAlign: TextAlign.center, style: TextStyle(fontSize: 13, color: scheme.onSurfaceVariant)),
            ),
          if (actionLabel != null && onAction != null)
            Padding(
              padding: const EdgeInsets.only(top: 16),
              child: OutlinedButton(onPressed: onAction, child: Text(actionLabel!)),
            ),
        ],
      ),
    );
  }
}
