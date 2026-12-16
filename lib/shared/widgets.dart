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

/// 列数走统一断点：紧凑 2~3、中等 4、宽 6。
int gridColumnsFor(double width) => Adaptive.posterColumns(width);

/// 海报占位：同色系纯色块，固定尺寸、不转圈、不加图标。
class PosterPlaceholder extends StatelessWidget {
  const PosterPlaceholder({super.key, this.radius = UiTokens.rXs});
  final double radius;

  @override
  Widget build(BuildContext context) => ClipRRect(
        borderRadius: BorderRadius.circular(radius),
        child: ColoredBox(
          color: Theme.of(context).colorScheme.surfaceContainerHigh,
        ),
      );
}

/// 海报图（圆角 + 缓存 + 占位）。
class PosterImage extends StatelessWidget {
  const PosterImage({
    super.key,
    required this.url,
    this.radius = UiTokens.rXs,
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

/// 海报卡片：2:3 海报在上，字在下且克制。首页 / 分类 / 榜单 / 搜索共用一套。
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
        borderRadius: BorderRadius.circular(UiTokens.rXs),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            // 尺寸先固定：慢网络下逐块出图不会顶动布局。
            AspectRatio(
              aspectRatio: UiTokens.posterRatio,
              child: Stack(
                fit: StackFit.expand,
                children: <Widget>[
                  PosterImage(url: url),
                  if (vod.score.trim().isNotEmpty)
                    Positioned(
                      top: UiTokens.s2,
                      right: UiTokens.s2,
                      child: _PosterScore(score: vod.score, scheme: scheme),
                    ),
                ],
              ),
            ),
            const SizedBox(height: UiTokens.s2),
            Text(
              vod.name.isEmpty ? '未命名影片' : vod.name,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: UiTokens.t14,
                fontWeight: FontWeight.w500,
                height: 1.35,
                color: scheme.onSurface,
              ),
            ),
            if (note.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: UiTokens.s1),
                child: Text(
                  note,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                      fontSize: UiTokens.t12, color: scheme.onSurfaceVariant),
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
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: UiTokens.s2, vertical: UiTokens.s1),
        decoration: BoxDecoration(
          color: const Color(0xB30E0F12),
          borderRadius: BorderRadius.circular(UiTokens.rXs),
        ),
        child: Text(
          score,
          maxLines: 1,
          style: const TextStyle(
              fontSize: UiTokens.t11,
              fontWeight: FontWeight.w600,
              color: Colors.white),
        ),
      );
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
    this.padding = const EdgeInsets.symmetric(horizontal: Spacing.lg),
  });
  final List<VodItem> items;
  final String origin;
  final void Function(VodItem) onTap;
  final double cardWidth;
  final double height;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: height,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: padding,
        itemCount: items.length,
        separatorBuilder: (_, __) => const SizedBox(width: UiTokens.s3),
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

/// 分区标题：左对齐，右侧只有一个"更多"文字按钮，不要图标不要计数角标。
class SectionHeader extends StatelessWidget {
  const SectionHeader({
    super.key,
    required this.title,
    this.subtitle,
    this.onMore,
    this.padding = const EdgeInsets.fromLTRB(
        Spacing.lg, Spacing.xl, Spacing.lg, Spacing.sm),
  });
  final String title;
  final String? subtitle;
  final VoidCallback? onMore;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: padding,
      child: Row(
        children: <Widget>[
          Expanded(
            child: Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: UiTokens.t18,
                fontWeight: FontWeight.w600,
                color: scheme.onSurface,
              ),
            ),
          ),
          if (onMore != null)
            TextButton(
                onPressed: onMore,
                child: Text('更多',
                    style: TextStyle(
                        fontSize: UiTokens.t12,
                        color: scheme.onSurfaceVariant))),
        ],
      ),
    );
  }
}

/// 空态：具体文案，必要时给动作。
class EmptyState extends StatelessWidget {
  const EmptyState({
    super.key,
    required this.title,
    this.subtitle,
    this.icon = Icons.movie_filter_outlined,
    this.onRetry,
    this.retryLabel = '重新加载',
  });
  final String title;
  final String? subtitle;
  final IconData icon;
  final VoidCallback? onRetry;
  final String retryLabel;

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(Spacing.xl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Text(title,
                textAlign: TextAlign.center,
                style: TextStyle(
                    fontSize: UiTokens.t16,
                    fontWeight: FontWeight.w600,
                    color: scheme.onSurface)),
            if (subtitle != null)
              Padding(
                padding: const EdgeInsets.only(top: UiTokens.s2),
                child: Text(subtitle!,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                        fontSize: UiTokens.t12,
                        color: scheme.onSurfaceVariant)),
              ),
            if (onRetry != null) ...<Widget>[
              const SizedBox(height: UiTokens.s4),
              OutlinedButton(onPressed: onRetry, child: Text(retryLabel)),
            ],
          ],
        ),
      ),
    );
  }
}

/// 错误态：说人话，不弹 raw 错误码，带重试动作。
class ErrorState extends StatelessWidget {
  const ErrorState(this.message, {super.key, this.onRetry});
  final Object? message;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(Spacing.xl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Text(friendlyError(message),
                textAlign: TextAlign.center,
                style: TextStyle(
                    fontSize: UiTokens.t16,
                    fontWeight: FontWeight.w600,
                    color: scheme.onSurface)),
            const SizedBox(height: UiTokens.s2),
            Text('检查一下网络，稍后再试',
                style: TextStyle(
                    fontSize: UiTokens.t12, color: scheme.onSurfaceVariant)),
            if (onRetry != null) ...<Widget>[
              const SizedBox(height: UiTokens.s4),
              OutlinedButton.icon(
                onPressed: onRetry,
                icon: const Icon(Icons.refresh_rounded, size: 20),
                label: const Text('重新加载'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// 加载态：固定尺寸纯色块占位 + 具体文案，不用转圈。
class LoadingState extends StatelessWidget {
  const LoadingState({super.key, this.label = '正在加载内容…'});
  final String label;

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          SizedBox(
            width: 96,
            height: 144,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: scheme.surfaceContainerHigh,
                borderRadius: BorderRadius.circular(UiTokens.rXs),
              ),
            ),
          ),
          const SizedBox(height: UiTokens.s4),
          Text(label,
              style: TextStyle(
                  fontSize: UiTokens.t12, color: scheme.onSurfaceVariant)),
        ],
      ),
    );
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

/// 海报卡片（兼容旧名）：与 PosterCard 同一套视觉，桌面 hover 只提明度。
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
    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: UiTokens.fast,
          curve: UiTokens.ease,
          decoration: BoxDecoration(
            color: _hover ? scheme.surfaceContainerHigh : Colors.transparent,
            borderRadius: BorderRadius.circular(UiTokens.rXs),
          ),
          child: Padding(
            padding: const EdgeInsets.all(UiTokens.s1),
            child: PosterCard(
              vod: widget.vod,
              origin: widget.origin,
              onTap: widget.onTap,
            ),
          ),
        ),
      ),
    );
  }
}

/// 内部评分角标：中性深色，不用彩色胶囊。
class _MiniScore extends StatelessWidget {
  const _MiniScore({required this.score});
  final String score;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(
            horizontal: UiTokens.s2, vertical: UiTokens.s1),
        decoration: BoxDecoration(
          color: const Color(0xB30E0F12),
          borderRadius: BorderRadius.circular(UiTokens.rXs),
        ),
        child: Text(score,
            style: const TextStyle(
                fontSize: UiTokens.t11,
                fontWeight: FontWeight.w600,
                color: Colors.white)),
      );
}

/// 海报网格：列数跟断点走，固定尺寸占位避免逐块出图跳动。
class VodGrid extends StatelessWidget {
  const VodGrid({
    super.key,
    required this.items,
    required this.origin,
    this.onTap,
    this.shrinkWrap = true,
    this.padding = const EdgeInsets.symmetric(
        horizontal: UiTokens.s4, vertical: UiTokens.s2),
  });
  final List<VodItem> items;
  final String origin;
  final void Function(VodItem)? onTap;
  final bool shrinkWrap;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (BuildContext c, BoxConstraints box) {
          final int cols = Adaptive.posterColumns(box.maxWidth);
          final double gap = Adaptive.gutter(box.maxWidth) >= 24
              ? UiTokens.s4
              : UiTokens.s3;
          return GridView.builder(
            key: const PageStorageKey<String>('vod_grid'),
            padding: padding,
            shrinkWrap: shrinkWrap,
            physics: shrinkWrap ? const NeverScrollableScrollPhysics() : null,
            itemCount: items.length,
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: cols,
              crossAxisSpacing: gap,
              mainAxisSpacing: gap,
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

/// 信息标签：同色系纯色块，无描边。
class InfoPill extends StatelessWidget {
  const InfoPill(this.text, {super.key, this.gold = false});
  final String text;
  final bool gold;

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(
          horizontal: UiTokens.s3, vertical: UiTokens.s1),
      decoration: BoxDecoration(
        color: gold ? scheme.primary : scheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(UiTokens.rXs),
      ),
      child: Text(
        text,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontSize: UiTokens.t11,
          color: gold ? scheme.onPrimary : scheme.onSurfaceVariant,
        ),
      ),
    );
  }
}

/// 标签：同色系纯色块。
class TagChip extends StatelessWidget {
  const TagChip(this.label, {super.key, this.gold = false});
  final String label;
  final bool gold;

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(
          horizontal: UiTokens.s3, vertical: UiTokens.s1),
      decoration: BoxDecoration(
        color: gold ? scheme.primary : scheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(UiTokens.rXs),
      ),
      child: Text(
        label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontSize: UiTokens.t11,
          color: gold ? scheme.onPrimary : scheme.onSurfaceVariant,
        ),
      ),
    );
  }
}

/// 加载态：纯色块占位 + 具体文案，不用转圈。
class LoadingView extends StatelessWidget {
  const LoadingView({super.key, this.label = '正在加载内容…'});
  final String label;

  @override
  Widget build(BuildContext context) => LoadingState(label: label);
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
  Size get preferredSize => const Size.fromHeight(56);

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

  /// 触控目标至少 44；图标统一 24 线性风格，不配彩色底块。
  @override
  Widget build(BuildContext context) => IconButton(
        icon: badge ? Badge(child: Icon(icon, size: 24)) : Icon(icon, size: 24),
        iconSize: 24,
        constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
        padding: EdgeInsets.zero,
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
            PosterImage(url: url, radius: 0, fit: BoxFit.cover)
          else
            ColoredBox(color: scheme.surfaceContainerHigh),
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: <Color>[
                  const Color(0x000E0F12),
                  Color(0xB30E0F12).withOpacity(darken),
                  scheme.surface,
                ],
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                stops: const <double>[0.0, 0.55, 1.0],
              ),
            ),
          ),
          child,
        ],
      ),
    );
  }
}

/// 兼容旧调用点：只在真正挂载时做 0.98 + opacity，180ms ease-out；
/// 不做整页淡入、不做位移、不做交错列表动画。
class FadeSlideIn extends StatefulWidget {
  const FadeSlideIn({super.key, required this.child, this.delay = 0, this.offset = 12});
  final Widget child;
  final int delay;
  final double offset;

  @override
  State<FadeSlideIn> createState() => _FadeSlideInState();
}

class _FadeSlideInState extends State<FadeSlideIn>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: UiTokens.normal,
  )..forward();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: _c,
        builder: (BuildContext c, Widget? child) => Opacity(
          opacity: 0.6 + 0.4 * Curves.easeOut.transform(_c.value),
          child: Transform.scale(
            scale: 0.98 + 0.02 * Curves.easeOut.transform(_c.value),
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
        duration: UiTokens.fast,
        curve: UiTokens.ease,
        scale: (_down && widget.onTap != null) ? 0.98 : 1.0,
        child: widget.child,
      ),
    );
  }
}
