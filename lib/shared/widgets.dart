import 'dart:ui' show ImageFilter;
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import '../models/entities.dart';
import '../theme.dart';
import 'ui/adaptive.dart';
import 'ui/kit.dart';

/// 相对图片地址按内置 origin 补全。
String resolveImage(String pic, String origin) {
  if (pic.isEmpty) return '';
  var p = pic;
  if (p.startsWith('mac:')) p = p.substring(4);
  if (p.startsWith('http://') || p.startsWith('https://') || p.startsWith('//')) {
    return p.startsWith('//') ? 'https:$p' : p;
  }
  return '$origin/${p.replaceFirst(RegExp(r'^/+'), '')}';
}

/// 错误文案脱敏。
String friendlyError(Object? e) {
  final s = '$e';
  const List<String> leaky = <String>[
    'http://', 'https://', 'DioException', 'SocketException',
    'Connection', 'ys.qist', 'icciu_api', 'api.php',
  ];
  for (final k in leaky) {
    if (s.contains(k)) return '内容暂时加载不出来，稍后再试试';
  }
  if (s.isEmpty || s == 'null') return '内容暂时加载不出来';
  return s.length > 70 ? '${s.substring(0, 70)}…' : s;
}

int gridColumnsFor(double width) {
  if (width >= 1180) return 6;
  if (width >= 900) return 5;
  if (width >= 620) return 4;
  return 3;
}

/// 海报占位。
class PosterPlaceholder extends StatelessWidget {
  const PosterPlaceholder({super.key, this.radius = 12});
  final double radius;

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: ColoredBox(
        color: scheme.surfaceContainerHigh,
        child: Icon(Icons.movie_outlined, size: 28, color: scheme.outline),
      ),
    );
  }
}

/// 海报图（圆角 + 缓存 + 占位）。
class PosterImage extends StatelessWidget {
  const PosterImage({
    super.key,
    required this.url,
    this.radius = 12,
    this.fit = BoxFit.cover,
  });
  final String url;
  final double radius;
  final BoxFit fit;

  @override
  Widget build(BuildContext context) {
    if (url.isEmpty) return PosterPlaceholder(radius: radius);
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: CachedNetworkImage(
        imageUrl: url,
        fit: fit,
        placeholder: (_, __) => PosterPlaceholder(radius: radius),
        errorWidget: (_, __, ___) => PosterPlaceholder(radius: radius),
      ),
    );
  }
}

/// 海报卡片：圆角海报 + 标题 + 副标题，标准 MD3 卡片。
class PosterCard extends StatelessWidget {
  const PosterCard({
    super.key,
    required this.vod,
    required this.origin,
    this.onTap,
    this.width,
  });
  final VodItem vod;
  final String origin;
  final VoidCallback? onTap;
  final double? width;

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final String url = resolveImage(vod.pic, origin);
    final String note = vod.remarks.isNotEmpty ? vod.remarks : vod.year;
    return SizedBox(
      width: width,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            AspectRatio(
              aspectRatio: 0.65,
              child: Stack(
                fit: StackFit.expand,
                children: <Widget>[
                  PosterImage(url: url),
                  if (vod.score.trim().isNotEmpty)
                    Positioned(
                      top: 6,
                      right: 6,
                      child: _PosterScore(score: vod.score, scheme: scheme),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            Text(
              vod.name.isEmpty ? '未命名影片' : vod.name,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                height: 1.3,
                color: scheme.onSurface,
              ),
            ),
            if (note.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 3),
                child: Text(
                  note,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _PosterScore extends StatelessWidget {
  const _PosterScore({required this.score, required this.scheme});
  final String score;
  final ColorScheme scheme;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
      decoration: BoxDecoration(
        color: scheme.primaryContainer,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Icon(Icons.star_rounded, size: 11, color: scheme.onPrimaryContainer),
          const SizedBox(width: 3),
          Text(
            score,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: scheme.onPrimaryContainer,
            ),
          ),
        ],
      ),
    );
  }
}

/// 横向片单。
class PosterRail extends StatelessWidget {
  const PosterRail({
    super.key,
    required this.items,
    required this.origin,
    required this.onTap,
    this.cardWidth = 128,
    this.height = 210,
  });
  final List<VodItem> items;
  final String origin;
  final void Function(VodItem) onTap;
  final double cardWidth;
  final double height;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: height,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: Spacing.lg),
        itemCount: items.length,
        separatorBuilder: (_, __) => const SizedBox(width: Spacing.md),
        itemBuilder: (_, int i) => PosterCard(
          vod: items[i],
          origin: origin,
          width: cardWidth,
          onTap: items[i].id > 0 ? () => onTap(items[i]) : null,
        ),
      ),
    );
  }
}

/// 分区标题。
class SectionHeader extends StatelessWidget {
  const SectionHeader({
    super.key,
    required this.title,
    this.subtitle,
    this.onMore,
  });
  final String title;
  final String? subtitle;
  final VoidCallback? onMore;

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(Spacing.lg, Spacing.xl, Spacing.lg, Spacing.sm),
      child: Row(
        children: <Widget>[
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                    color: scheme.onSurface,
                  ),
                ),
                if (subtitle != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text(
                      subtitle!,
                      style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
                    ),
                  ),
              ],
            ),
          ),
          if (onMore != null)
            TextButton(onPressed: onMore, child: const Text('查看全部')),
        ],
      ),
    );
  }
}

/// 空态。
class EmptyState extends StatelessWidget {
  const EmptyState({
    super.key,
    required this.title,
    this.subtitle,
    this.icon = Icons.movie_filter_outlined,
  });
  final String title;
  final String? subtitle;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(Spacing.xxl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(icon, size: 56, color: scheme.outline),
            const SizedBox(height: Spacing.lg),
            Text(
              title,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: scheme.onSurface),
            ),
            if (subtitle != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  subtitle!,
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 13, color: scheme.onSurfaceVariant),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// 错误态。
class ErrorState extends StatelessWidget {
  const ErrorState(this.message, {super.key, this.onRetry});
  final Object? message;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(Spacing.xxl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(Icons.wifi_off_rounded, size: 56, color: scheme.outline),
            const SizedBox(height: Spacing.lg),
            Text(
              friendlyError(message),
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: scheme.onSurface),
            ),
            const SizedBox(height: 8),
            Text(
              '检查一下网络，稍后再试',
              style: TextStyle(fontSize: 13, color: scheme.onSurfaceVariant),
            ),
            if (onRetry != null) ...<Widget>[
              const SizedBox(height: Spacing.lg),
              OutlinedButton.icon(
                onPressed: onRetry,
                icon: const Icon(Icons.refresh_rounded),
                label: const Text('重新加载'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// 加载态。
class LoadingState extends StatelessWidget {
  const LoadingState({super.key});
  @override
  Widget build(BuildContext context) {
    return const Center(child: CircularProgressIndicator());
  }
}

/// 异步列表容器。
class AsyncList<T> extends StatefulWidget {
  const AsyncList({
    super.key,
    required this.loader,
    required this.builder,
    this.reloadKey,
  });
  final Future<T> Function() loader;
  final Widget Function(BuildContext, T) builder;
  final Object? reloadKey;

  @override
  State<AsyncList<T>> createState() => _AsyncListState<T>();
}

class _AsyncListState<T> extends State<AsyncList<T>> {
  late Future<T> _future;

  @override
  void initState() {
    super.initState();
    _future = widget.loader();
  }

  @override
  void didUpdateWidget(covariant AsyncList<T> old) {
    super.didUpdateWidget(old);
    if (widget.reloadKey != null && old.reloadKey != widget.reloadKey) {
      _future = widget.loader();
    }
  }

  void _retry() => setState(() => _future = widget.loader());

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<T>(
      future: _future,
      builder: (BuildContext c, AsyncSnapshot<T> s) {
        if (s.connectionState != ConnectionState.done) {
          return const LoadingState();
        }
        if (s.hasError) {
          return ErrorState(s.error, onRetry: _retry);
        }
        if (!s.hasData) {
          return const EmptyState(title: '这里还空着', subtitle: '稍后再来看看吧');
        }
        return widget.builder(c, s.data as T);
      },
    );
  }
}

/// 品牌标识。
class BrandMark extends StatelessWidget {
  const BrandMark({super.key, this.size = 64});
  final double size;

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: scheme.primary,
        borderRadius: BorderRadius.circular(size * 0.22),
      ),
      child: Icon(Icons.play_arrow_rounded, size: size * 0.5, color: scheme.onPrimary),
    );
  }
}

/// 海报卡片别名（兼容旧页面），桌面 hover 轻抬 + 内部评分角标。
class VodCard extends StatefulWidget {
  const VodCard({
    super.key,
    required this.vod,
    required this.origin,
    this.onTap,
    this.index = 0,
  });
  final VodItem vod;
  final String origin;
  final VoidCallback? onTap;
  final int index;

  @override
  State<VodCard> createState() => _VodCardState();
}

class _VodCardState extends State<VodCard> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final String url = resolveImage(widget.vod.pic, widget.origin);
    final String note = widget.vod.remarks.isNotEmpty ? widget.vod.remarks : widget.vod.year;
    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              AspectRatio(
                aspectRatio: 0.65,
                child: Stack(
                  fit: StackFit.expand,
                  children: <Widget>[
                    PosterImage(url: url),
                    if (widget.vod.score.trim().isNotEmpty)
                      Positioned(
                        top: 6,
                        right: 6,
                        child: _MiniScore(score: widget.vod.score),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 8),
              Text(
                widget.vod.name.isEmpty ? '未命名影片' : widget.vod.name,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, height: 1.3, color: scheme.onSurface),
              ),
              if (note.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 3),
                  child: Text(note, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant)),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 内部评分角标（不与 cinema.dart 交叉引用）。
class _MiniScore extends StatelessWidget {
  const _MiniScore({required this.score});
  final String score;

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
      decoration: BoxDecoration(color: scheme.primaryContainer, borderRadius: BorderRadius.circular(6)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Icon(Icons.star_rounded, size: 11, color: scheme.onPrimaryContainer),
          const SizedBox(width: 3),
          Text(score, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: scheme.onPrimaryContainer)),
        ],
      ),
    );
  }
}

/// 海报网格。
class VodGrid extends StatelessWidget {
  const VodGrid({
    super.key,
    required this.items,
    required this.origin,
    this.onTap,
    this.shrinkWrap = true,
    this.padding = const EdgeInsets.symmetric(horizontal: 18, vertical: 8),
  });
  final List<VodItem> items;
  final String origin;
  final void Function(VodItem)? onTap;
  final bool shrinkWrap;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (BuildContext c, BoxConstraints box) {
          final int cols = gridColumnsFor(box.maxWidth);
          return GridView.builder(
            key: const PageStorageKey<String>('vod_grid'),
            padding: padding,
            shrinkWrap: shrinkWrap,
            physics: shrinkWrap ? const NeverScrollableScrollPhysics() : null,
            itemCount: items.length,
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: cols,
              crossAxisSpacing: Adaptive.gutter(box.maxWidth),
              mainAxisSpacing: Adaptive.gutter(box.maxWidth),
              childAspectRatio: 0.56,
            ),
            itemBuilder: (BuildContext c, int i) => PosterCard(
              vod: items[i],
              origin: origin,
              onTap: onTap == null ? null : () => onTap!(items[i]),
            ),
          );
        },
      );
}

/// 信息标签。
class InfoPill extends StatelessWidget {
  const InfoPill(this.text, {super.key, this.gold = false});
  final String text;
  final bool gold;

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: gold ? scheme.primaryContainer : scheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w500,
          color: gold ? scheme.onPrimaryContainer : scheme.onSurfaceVariant,
        ),
      ),
    );
  }
}

/// 标签。
class TagChip extends StatelessWidget {
  const TagChip(this.label, {super.key, this.gold = false});
  final String label;
  final bool gold;

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: gold ? scheme.primaryContainer : scheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w600,
          color: gold ? scheme.onPrimaryContainer : scheme.onSurfaceVariant,
        ),
      ),
    );
  }
}

/// 加载态。
class LoadingView extends StatelessWidget {
  const LoadingView({super.key, this.label = '正在加载…'});
  final String label;

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          const SizedBox(width: 26, height: 26, child: CircularProgressIndicator(strokeWidth: 2.2)),
          const SizedBox(height: Spacing.lg),
          Text(label, style: TextStyle(fontSize: 12, color: scheme.outline)),
        ],
      ),
    );
  }
}

/// 错误态（兼容旧名）。
class ApiErrorView extends StatelessWidget {
  const ApiErrorView(this.message, {super.key, this.onRetry});
  final String message;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) => ErrorState(message, onRetry: onRetry);
}

/// 顶栏。
class BrandTopBar extends StatelessWidget implements PreferredSizeWidget {
  const BrandTopBar({
    super.key,
    required this.title,
    this.subtitle,
    this.actions = const <Widget>[],
    this.showBack = false,
    this.onBack,
  });
  final String title;
  final String? subtitle;
  final List<Widget> actions;
  final bool showBack;
  final VoidCallback? onBack;

  @override
  Size get preferredSize => const Size.fromHeight(64);

  @override
  Widget build(BuildContext context) => AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(title),
            if (subtitle != null)
              Text(subtitle!, style: Theme.of(context).textTheme.bodySmall),
          ],
        ),
        actions: actions,
        leading: showBack ? BackButton(onPressed: onBack) : null,
      );
}

/// 图标按钮。
class BarIcon extends StatelessWidget {
  const BarIcon({super.key, required this.icon, this.onTap, this.badge = false});
  final IconData icon;
  final VoidCallback? onTap;
  final bool badge;

  @override
  Widget build(BuildContext context) => IconButton(
        icon: badge
            ? Badge(child: Icon(icon))
            : Icon(icon),
        onPressed: onTap,
      );
}

class BrandTabItem {
  const BrandTabItem({required this.icon, required this.activeIcon, required this.label});
  final IconData icon;
  final IconData activeIcon;
  final String label;
}

/// 底部导航。
class GlassBottomNav extends StatelessWidget {
  const GlassBottomNav({
    super.key,
    required this.index,
    required this.items,
    required this.onTap,
  });
  final int index;
  final List<BrandTabItem> items;
  final ValueChanged<int> onTap;

  @override
  Widget build(BuildContext context) => NavigationBar(
        selectedIndex: index,
        onDestinationSelected: onTap,
        destinations: <NavigationDestination>[
          for (final BrandTabItem item in items)
            NavigationDestination(
              icon: Icon(item.icon),
              selectedIcon: Icon(item.activeIcon),
              label: item.label,
            ),
        ],
      );
}

/// 主按钮。
class GoldButton extends StatelessWidget {
  const GoldButton({
    super.key,
    required this.label,
    this.icon,
    this.onTap,
    this.expand = true,
  });
  final String label;
  final IconData? icon;
  final VoidCallback? onTap;
  final bool expand;

  @override
  Widget build(BuildContext context) => SizedBox(
        width: expand ? double.infinity : null,
        child: FilledButton.icon(
          onPressed: onTap,
          icon: icon != null ? Icon(icon) : const SizedBox.shrink(),
          label: Text(label),
        ),
      );
}

/// 次按钮。
class SoftButton extends StatelessWidget {
  const SoftButton({
    super.key,
    required this.label,
    this.icon,
    this.onTap,
    this.expand = false,
  });
  final String label;
  final IconData? icon;
  final VoidCallback? onTap;
  final bool expand;

  @override
  Widget build(BuildContext context) => SizedBox(
        width: expand ? double.infinity : null,
        child: OutlinedButton.icon(
          onPressed: onTap,
          icon: icon != null ? Icon(icon) : const SizedBox.shrink(),
          label: Text(label),
        ),
      );
}

/// 卡片。
class SoftCard extends StatelessWidget {
  const SoftCard({super.key, required this.child, this.padding = const EdgeInsets.all(Spacing.lg)});
  final Widget child;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) => GlassPanel(
        padding: padding,
        child: child,
      );
}

/// 海报背景头。
class PosterBackdrop extends StatelessWidget {
  const PosterBackdrop({
    super.key,
    required this.url,
    required this.child,
    this.height = 320,
    this.darken = 0.42,
  });
  final String url;
  final Widget child;
  final double height;
  final double darken;

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    return SizedBox(
      height: height,
      child: Stack(
        fit: StackFit.expand,
        children: <Widget>[
          if (url.isNotEmpty)
            PosterImage(url: url, radius: 0)
          else
            ColoredBox(color: scheme.surfaceContainerHigh),
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: <Color>[
                  scheme.surface.withValues(alpha: darken * 0.4),
                  scheme.surface.withValues(alpha: darken),
                  scheme.surface,
                ],
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                stops: const <double>[0.0, 0.5, 1.0],
              ),
            ),
          ),
          child,
        ],
      ),
    );
  }
}

/// 入场动画。
class FadeSlideIn extends StatefulWidget {
  const FadeSlideIn({super.key, required this.child, this.delay = 0, this.offset = 12});
  final Widget child;
  final int delay;
  final double offset;

  @override
  State<FadeSlideIn> createState() => _FadeSlideInState();
}

class _FadeSlideInState extends State<FadeSlideIn> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 340),
  );

  @override
  void initState() {
    super.initState();
    Future<void>.delayed(Duration(milliseconds: widget.delay), () {
      if (mounted) _c.forward();
    });
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: _c,
        builder: (BuildContext c, Widget? child) => Opacity(
          opacity: Curves.easeOutCubic.transform(_c.value),
          child: Transform.translate(
            offset: Offset(0, widget.offset * (1 - _c.value)),
            child: child,
          ),
        ),
        child: widget.child,
      );
}

/// 按压缩放反馈。
class PressScale extends StatefulWidget {
  const PressScale({super.key, required this.child, this.onTap});
  final Widget child;
  final VoidCallback? onTap;

  @override
  State<PressScale> createState() => _PressScaleState();
}

class _PressScaleState extends State<PressScale> {
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTapDown: widget.onTap == null ? null : (_) => setState(() => _down = true),
      onTapUp: widget.onTap == null ? null : (_) => setState(() => _down = false),
      onTapCancel: widget.onTap == null ? null : () => setState(() => _down = false),
      onTap: widget.onTap,
      child: AnimatedScale(
        duration: const Duration(milliseconds: 120),
        scale: (_down && widget.onTap != null) ? 0.97 : 1.0,
        child: widget.child,
      ),
    );
  }
}
