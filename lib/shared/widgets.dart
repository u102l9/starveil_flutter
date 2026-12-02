import 'dart:ui' show ImageFilter;
import 'package:flutter/material.dart';
import 'package:flutter/gestures.dart';
import 'package:cached_network_image/cached_network_image.dart';
import '../models/entities.dart';
import '../theme.dart';
import 'ui/kit.dart';
import 'ui/adaptive.dart';

/// 相对图片地址按内置 origin 补全。
/// origin 只参与图片拼接，绝不会作为文字显示到界面上。
String resolveImage(String pic, String origin) {
  if (pic.isEmpty) return '';
  var p = pic;
  if (p.startsWith('mac:')) p = p.substring(4);
  if (p.startsWith('http://') ||
      p.startsWith('https://') ||
      p.startsWith('//')) {
    return p.startsWith('//') ? 'https:$p' : p;
  }
  return '$origin/${p.replaceFirst(RegExp(r'^/+'), '')}';
}

/// 错误文案脱敏：Dio / Socket 异常里常带完整请求 URL，
/// 独立版不允许把接口地址回显给用户，统一换成友好提示。
String friendlyError(Object? e) {
  final s = '$e';
  List<String> leaky = <String>[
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

/// 品牌标识：暖金圆角块 + 播放三角 + 一颗小星。
class BrandMark extends StatelessWidget {
  BrandMark({super.key, this.size = 64, this.glow = true});
  final double size;
  final bool glow;

  @override
  Widget build(BuildContext context) {
    final QxGlass g = context.qx;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: <Color>[g.tintStrong, Brand.accentSoft],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(size * 0.24),
        border: Border.all(color: Brand.accent.withOpacity(0.55), width: 1.2),
        boxShadow: glow ? g.raisedShadow : g.panelShadow,
      ),
      alignment: Alignment.center,
      child: Text('旗',
          style: TextStyle(
              fontSize: size * 0.46,
              fontWeight: FontWeight.w700,
              color: Brand.accent)),
    );
  }
}

class PosterPlaceholder extends StatelessWidget {
  PosterPlaceholder({super.key, this.radius = 10});
  final double radius;

  @override
  Widget build(BuildContext context) {
    final QxGlass g = context.qx;
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            colors: <Color>[g.tintStrong, Brand.surfaceHigh],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
        ),
        child: Center(
          child: Icon(Icons.movie_outlined,
              size: 26, color: Brand.faint.withOpacity(0.8)),
        ),
      ),
    );
  }
}

class PosterImage extends StatelessWidget {
  PosterImage({
    super.key,
    required this.url,
    this.radius = 14,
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
        fadeInDuration: UiTokens.normal,
        fadeOutDuration: UiTokens.fast,
        placeholder: (_, __) => PosterPlaceholder(radius: radius),
        errorWidget: (_, __, ___) => PosterPlaceholder(radius: radius),
      ),
    );
  }
}

class TagChip extends StatelessWidget {
  TagChip(this.label, {super.key, this.gold = false, this.icon});
  final String label;
  final bool gold;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final QxGlass g = context.qx;
    final Color fg = gold ? Brand.accent : Brand.onImage;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: gold ? Brand.accentSoft : g.tintStrong.withOpacity(0.82),
        borderRadius: BorderRadius.circular(UiTokens.rXs),
        border: Border.all(
            color: gold ? Brand.accent.withOpacity(0.5) : g.border),
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: <Widget>[
        if (icon != null) ...<Widget>[
          Icon(icon, size: 11, color: fg),
          const SizedBox(width: 4),
        ],
        Text(label,
            maxLines: 1,
            style: TextStyle(
                fontSize: UiTokens.t11,
                fontWeight: FontWeight.w600,
                color: fg)),
      ]),
    );
  }
}

class VodCard extends StatefulWidget {
  VodCard({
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
    final QxGlass g = context.qx;
    final String url = resolveImage(widget.vod.pic, widget.origin);
    final String note = widget.vod.remarks.isNotEmpty
        ? widget.vod.remarks
        : widget.vod.year;
    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: PressScale(
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: UiTokens.fast,
          curve: UiTokens.ease,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(UiTokens.rMd),
            border: Border.all(
              color: _hover
                  ? Brand.accent.withOpacity(0.6)
                  : g.border,
              width: _hover ? 1.3 : 1,
            ),
            boxShadow: _hover ? g.raisedShadow : g.panelShadow,
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(UiTokens.rMd),
            child: Stack(
              fit: StackFit.expand,
              children: <Widget>[
                PosterImage(url: url, radius: UiTokens.rMd),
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
                        stops: <double>[0.40, 0.72, 1.0],
                      ),
                    ),
                  ),
                ),
                Positioned(
                  top: 7,
                  right: 7,
                  child: _MiniScore(score: widget.vod.score),
                ),
                Positioned(
                  left: 9,
                  right: 9,
                  bottom: 9,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      Text(
                        widget.vod.name.isEmpty
                            ? '未命名影片'
                            : widget.vod.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                            fontSize: UiTokens.t13,
                            fontWeight: FontWeight.w600,
                            color: Colors.white),
                      ),
                      if (note.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 2),
                          child: Text(
                            note,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                                fontSize: UiTokens.t11,
                                color: Color(0xCCFFFFFF)),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 海报右上角评分角标（轻量版，避免 widgets ↔ cinema 循环 import）。
class _MiniScore extends StatelessWidget {
  _MiniScore({required this.score});
  final String score;

  @override
  Widget build(BuildContext context) {
    final QxGlass g = context.qx;
    final String s = score.trim();
    if (s.isEmpty) return const SizedBox.shrink();
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
      decoration: BoxDecoration(
        color: g.tintStrong.withOpacity(0.88),
        borderRadius: BorderRadius.circular(UiTokens.rXs),
        border: Border.all(color: g.border),
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: <Widget>[
        Icon(Icons.star_rounded, size: 10, color: Brand.accent),
        const SizedBox(width: 3),
        Text(s,
            style: TextStyle(
                fontSize: UiTokens.t11,
                fontWeight: FontWeight.w700,
                color: Brand.accent)),
      ]),
    );
  }
}

class VodGrid extends StatelessWidget {
  VodGrid({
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
          final double gap = Adaptive.gutter(box.maxWidth) * 0.5;
          return GridView.builder(
            key: const PageStorageKey<String>('vod_grid'),
            padding: padding,
            shrinkWrap: shrinkWrap,
            physics: shrinkWrap
                ? const NeverScrollableScrollPhysics()
                : null,
            itemCount: items.length,
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: cols,
              crossAxisSpacing: gap,
              mainAxisSpacing: gap,
              childAspectRatio: 0.68,
            ),
            itemBuilder: (BuildContext c, int i) => VodCard(
              vod: items[i],
              origin: origin,
              index: i,
              onTap: onTap == null ? null : () => onTap!(items[i]),
            ),
          );
        },
      );
}

class SectionHeader extends StatelessWidget {
  SectionHeader({
    super.key,
    required this.title,
    this.subtitle,
    this.action,
    this.onMore,
  });
  final String title;
  final String? subtitle;
  final String? action;
  final VoidCallback? onMore;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(
            UiTokens.s4, UiTokens.s6, UiTokens.s4, UiTokens.s3),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: <Widget>[
            Container(
              width: 3,
              height: 20,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(UiTokens.rPill),
                gradient: LinearGradient(
                  colors: <Color>[
                    Brand.accent,
                    Brand.accent.withOpacity(0.12),
                  ],
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                ),
              ),
            ),
            const SizedBox(width: UiTokens.s3),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                          fontSize: UiTokens.t17,
                          fontWeight: FontWeight.w600,
                          letterSpacing: 0.2,
                          color: Brand.text)),
                  if (subtitle != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 3),
                      child: Text(subtitle!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                              fontSize: UiTokens.t11,
                              color: Brand.faint)),
                    ),
                ],
              ),
            ),
            if (onMore != null)
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: onMore,
                child: Row(children: <Widget>[
                  Text(action ?? '查看全部',
                      style: TextStyle(
                          fontSize: UiTokens.t12, color: Brand.sub)),
                  const SizedBox(width: 2),
                  Icon(Icons.chevron_right_rounded,
                      size: 15, color: Brand.sub),
                ]),
              ),
          ],
        ),
      );
}

class SoftCard extends StatelessWidget {
  SoftCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(18),
  });
  final Widget child;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) => GlassPanel(
        radius: UiTokens.rLg,
        padding: padding,
        child: child,
      );
}

class GoldButton extends StatelessWidget {
  GoldButton({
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
  Widget build(BuildContext context) {
    final QxGlass g = context.qx;
    final bool enabled = onTap != null;
    final Widget face = Container(
      width: expand ? double.infinity : null,
      padding: const EdgeInsets.symmetric(
          horizontal: UiTokens.s5, vertical: UiTokens.s4),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(UiTokens.rSm),
        gradient: Brand.goldGradient,
        boxShadow: enabled ? g.raisedShadow : null,
      ),
      child: Row(
        mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.center,
        children: <Widget>[
          if (icon != null) ...<Widget>[
            Icon(icon, size: 17, color: Brand.onAccent),
            const SizedBox(width: UiTokens.s2),
          ],
          Text(label,
              style: TextStyle(
                  fontSize: UiTokens.t14,
                  fontWeight: FontWeight.w600,
                  color: Brand.onAccent)),
        ],
      ),
    );
    return Opacity(
      opacity: enabled ? 1 : 0.5,
      child: PressScale(onTap: onTap, child: face),
    );
  }
}

class LoadingView extends StatelessWidget {
  LoadingView({super.key, this.label = '正在加载…'});
  final String label;

  @override
  Widget build(BuildContext context) => Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            SizedBox(
              width: 26,
              height: 26,
              child: CircularProgressIndicator(
                  strokeWidth: 2.2, color: Brand.accent),
            ),
            const SizedBox(height: UiTokens.s4),
            Text(label,
                style: TextStyle(
                    fontSize: UiTokens.t12, color: Brand.faint)),
            const SizedBox(height: UiTokens.s5),
            const SoftSkeleton(width: 180, height: 8),
          ],
        ),
      );
}

class EmptyState extends StatelessWidget {
  EmptyState({
    super.key,
    required this.title,
    this.subtitle,
    this.icon = Icons.movie_filter_outlined,
    this.imageUrl = '',
    this.origin = '',
  });
  final String title;
  final String? subtitle;
  final IconData icon;
  final String imageUrl;
  final String origin;

  @override
  Widget build(BuildContext context) {
    final QxGlass g = context.qx;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(UiTokens.s8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Container(
              width: 78,
              height: 78,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: g.tintStrong,
                border: Border.all(color: g.border),
                boxShadow: <BoxShadow>[
                  BoxShadow(
                      color: Brand.accent.withOpacity(0.20),
                      blurRadius: 32,
                      spreadRadius: 2),
                ],
              ),
              child: Icon(icon,
                  size: 34, color: Brand.accent.withOpacity(0.85)),
            ),
            const SizedBox(height: UiTokens.s5),
            Text(title,
                textAlign: TextAlign.center,
                style: TextStyle(
                    fontSize: UiTokens.t15,
                    fontWeight: FontWeight.w600,
                    color: Brand.text)),
            if (subtitle != null)
              Padding(
                padding: const EdgeInsets.only(top: 7),
                child: Text(subtitle!,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                        fontSize: UiTokens.t12, color: Brand.faint)),
              ),
          ],
        ),
      ),
    );
  }
}

class ApiErrorView extends StatelessWidget {
  ApiErrorView(this.message, {super.key, this.onRetry});
  final String message;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final QxGlass g = context.qx;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(UiTokens.s8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Container(
              width: 82,
              height: 82,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: g.tintStrong,
                border: Border.all(color: g.border),
                boxShadow: <BoxShadow>[
                  BoxShadow(
                      color: Brand.accent.withOpacity(0.18),
                      blurRadius: 34,
                      spreadRadius: 2),
                ],
              ),
              child: Icon(Icons.wifi_off_rounded,
                  size: 36, color: Brand.accent.withOpacity(0.85)),
            ),
            const SizedBox(height: UiTokens.s5),
            Text(friendlyError(message),
                textAlign: TextAlign.center,
                style: TextStyle(
                    fontSize: UiTokens.t15,
                    fontWeight: FontWeight.w600,
                    color: Brand.text)),
            const SizedBox(height: 7),
            Text('检查一下网络，稍后再试',
                style: TextStyle(
                    fontSize: UiTokens.t12, color: Brand.faint)),
            if (onRetry != null) ...<Widget>[
              const SizedBox(height: UiTokens.s5),
              GoldButton(label: '重新加载', onTap: onRetry, expand: false),
            ],
          ],
        ),
      ),
    );
  }
}

class AsyncList<T> extends StatefulWidget {
  AsyncList({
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
    // 只认显式 token，绝不因为父页面 rebuild 换了 Future 对象就重载。
    if (widget.reloadKey != null && old.reloadKey != widget.reloadKey) {
      _future = widget.loader();
    }
  }

  void _retry() => setState(() => _future = widget.loader());

  @override
  Widget build(BuildContext context) => FutureBuilder<T>(
        future: _future,
        builder: (BuildContext c, AsyncSnapshot<T> s) {
          if (s.connectionState != ConnectionState.done) {
            return LoadingView();
          }
          if (s.hasError) {
            return ApiErrorView(friendlyError(s.error), onRetry: _retry);
          }
          if (!s.hasData) {
            return EmptyState(title: '这里还空着', subtitle: '稍后再来看看吧');
          }
          return widget.builder(c, s.data as T);
        },
      );
}

/// 自定义顶栏：不用 Material AppBar 的模板感。
/// 左侧品牌小标，中间标题，右侧操作区；底部一条极细分隔线。
class BrandTopBar extends StatelessWidget implements PreferredSizeWidget {
  BrandTopBar({
    super.key,
    required this.title,
    this.subtitle,
    this.actions = const <Widget>[],
    this.showBack = false,
    this.onBack,
    this.leading,
  });

  final String title;
  final String? subtitle;
  final List<Widget> actions;
  final bool showBack;
  final VoidCallback? onBack;
  final Widget? leading;

  @override
  Size get preferredSize => const Size.fromHeight(64);

  @override
  Widget build(BuildContext context) {
    final QxGlass g = context.qx;
    return ClipRect(
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: g.blurSigma, sigmaY: g.blurSigma),
        child: Container(
          height: preferredSize.height,
          decoration: BoxDecoration(
            color: g.tint.withOpacity(0.82),
            border: Border(bottom: BorderSide(color: g.border, width: 0.8)),
          ),
          padding: const EdgeInsets.symmetric(horizontal: UiTokens.s4),
          child: SafeArea(
            bottom: false,
            child: Row(
              children: <Widget>[
                if (showBack)
                  _RoundIcon(
                    icon: Icons.arrow_back_ios_new_rounded,
                    onTap: onBack ?? () => Navigator.of(context).maybePop(),
                  )
                else if (leading != null)
                  leading!
                else
                  const SizedBox(width: 2),
                const SizedBox(width: UiTokens.s3),
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                              fontSize: UiTokens.t17,
                              fontWeight: FontWeight.w600,
                              letterSpacing: 0.2,
                              color: Brand.text)),
                      if (subtitle != null)
                        Text(subtitle!,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                                fontSize: UiTokens.t11,
                                color: Brand.faint)),
                    ],
                  ),
                ),
                for (final Widget a in actions) ...<Widget>[
                  const SizedBox(width: UiTokens.s2),
                  a,
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _RoundIcon extends StatelessWidget {
  _RoundIcon({required this.icon, this.onTap});
  final IconData icon;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final QxGlass g = context.qx;
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: 34,
        height: 34,
        decoration: BoxDecoration(
          color: g.tintStrong,
          shape: BoxShape.circle,
          border: Border.all(color: g.border),
        ),
        child: Icon(icon, size: 17, color: Brand.text),
      ),
    );
  }
}

class BarIcon extends StatelessWidget {
  BarIcon({super.key, required this.icon, this.onTap, this.badge = false});
  final IconData icon;
  final VoidCallback? onTap;
  final bool badge;

  @override
  Widget build(BuildContext context) {
    final QxGlass g = context.qx;
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: 34,
        height: 34,
        decoration: BoxDecoration(
          color: g.tintStrong,
          shape: BoxShape.circle,
          border: Border.all(color: g.border),
        ),
        child: Stack(
          alignment: Alignment.center,
          children: <Widget>[
            Icon(icon, size: 17, color: Brand.text),
            if (badge)
              Positioned(
                right: 7,
                top: 6,
                child: Container(
                  width: 6,
                  height: 6,
                  decoration: BoxDecoration(
                    color: Brand.danger,
                    shape: BoxShape.circle,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class BrandTabItem {
  BrandTabItem({
    required this.icon,
    required this.activeIcon,
    required this.label,
  });
  final IconData icon;
  final IconData activeIcon;
  final String label;
}

class GlassBottomNav extends StatelessWidget {
  GlassBottomNav({
    super.key,
    required this.index,
    required this.items,
    required this.onTap,
  });
  final int index;
  final List<BrandTabItem> items;
  final ValueChanged<int> onTap;

  @override
  Widget build(BuildContext context) {
    final QxGlass g = context.qx;
    return ClipRect(
      child: BackdropFilter(
        filter: ImageFilter.blur(
            sigmaX: UiTokens.glassBlurHeavy,
            sigmaY: UiTokens.glassBlurHeavy),
        child: Container(
          decoration: BoxDecoration(
            color: g.tintStrong.withOpacity(0.90),
            border: Border(top: BorderSide(color: g.border, width: 0.8)),
            boxShadow: g.panelShadow,
          ),
          child: SafeArea(
            top: false,
            child: SizedBox(
              height: 64,
              child: Row(
                children: <Widget>[
                  for (var i = 0; i < items.length; i++)
                    Expanded(
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () => onTap(i),
                        child: _NavCell(
                            item: items[i], active: i == index),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _NavCell extends StatelessWidget {
  _NavCell({required this.item, required this.active});
  final BrandTabItem item;
  final bool active;

  @override
  Widget build(BuildContext context) {
    final QxGlass g = context.qx;
    return AnimatedContainer(
      duration: UiTokens.fast,
      curve: UiTokens.ease,
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: <Widget>[
          AnimatedContainer(
            duration: UiTokens.fast,
            width: active ? 24 : 0,
            height: 2.5,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(UiTokens.rPill),
              gradient: Brand.goldGradient,
              boxShadow: active ? g.raisedShadow : null,
            ),
          ),
          const SizedBox(height: 5),
          Icon(
            active ? item.activeIcon : item.icon,
            size: 21,
            color: active ? Brand.accent : Brand.faint,
          ),
          const SizedBox(height: 3),
          Text(item.label,
              style: TextStyle(
                fontSize: UiTokens.t11,
                fontWeight: active ? FontWeight.w600 : FontWeight.w400,
                color: active ? Brand.accent : Brand.faint,
              )),
        ],
      ),
    );
  }
}

class InfoPill extends StatelessWidget {
  InfoPill(this.text, {super.key, this.gold = false, this.icon});
  final String text;
  final bool gold;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final QxGlass g = context.qx;
    return Container(
      padding: const EdgeInsets.symmetric(
          horizontal: UiTokens.s3, vertical: 6),
      decoration: BoxDecoration(
        color: gold ? Brand.accentSoft : g.tint,
        borderRadius: BorderRadius.circular(UiTokens.rPill),
        border: Border.all(
            color: gold ? Brand.accent.withOpacity(0.5) : g.border),
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: <Widget>[
        if (icon != null) ...<Widget>[
          Icon(icon, size: 12, color: gold ? Brand.accent : Brand.sub),
          const SizedBox(width: 5),
        ],
        Text(text,
            maxLines: 1,
            style: TextStyle(
                fontSize: UiTokens.t11,
                fontWeight: FontWeight.w500,
                color: gold ? Brand.accent : Brand.sub)),
      ]),
    );
  }
}

class SoftButton extends StatelessWidget {
  SoftButton({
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
  Widget build(BuildContext context) {
    final QxGlass g = context.qx;
    return PressScale(
      onTap: onTap,
      child: Container(
        width: expand ? double.infinity : null,
        padding: const EdgeInsets.symmetric(
            horizontal: UiTokens.s4, vertical: UiTokens.s3),
        decoration: BoxDecoration(
          color: g.tint,
          borderRadius: BorderRadius.circular(UiTokens.rSm),
          border: Border.all(color: g.border),
        ),
        child: Row(
          mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          children: <Widget>[
            if (icon != null) ...<Widget>[
              Icon(icon, size: 15, color: Brand.sub),
              const SizedBox(width: UiTokens.s2),
            ],
            Text(label,
                style: TextStyle(
                    fontSize: UiTokens.t13,
                    fontWeight: FontWeight.w500,
                    color: Brand.text)),
          ],
        ),
      ),
    );
  }
}

class FadeSlideIn extends StatefulWidget {
  FadeSlideIn({super.key, required this.child, this.delay = 0, this.offset = 12});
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
    duration: Duration(milliseconds: 340),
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

/// 按压反馈：按下去缩 0.975，松开回弹。所有可点卡片/按钮共用。
class PressScale extends StatefulWidget {
  PressScale({super.key, required this.child, this.onTap});
  final Widget child;
  final VoidCallback? onTap;

  @override
  State<PressScale> createState() => _PressScaleState();
}

class _PressScaleState extends State<PressScale> {
  bool _down = false;

  @override
  Widget build(BuildContext context) => GestureDetector(
        onTapDown: widget.onTap == null
            ? null
            : (_) => setState(() => _down = true),
        onTapUp: widget.onTap == null
            ? null
            : (_) => setState(() => _down = false),
        onTapCancel:
            widget.onTap == null ? null : () => setState(() => _down = false),
        onTap: widget.onTap,
        child: AnimatedScale(
          duration: UiTokens.fast,
          curve: UiTokens.ease,
          scale: (_down && widget.onTap != null) ? 0.975 : 1.0,
          child: widget.child,
        ),
      );
}

/// 横向片单：手机端手指滑动，桌面端支持鼠标滚轮横向滚动、拖拽与左右箭头。
///
/// 桌面端「只能上下滑」的根因是横滑 ListView 默认不消费鼠标滚轮的纵向 delta；
/// 这里把 PointerScrollEvent 的 scrollDelta.dy 映射成横向位移，并且给箭头按钮
/// 做 animateTo，宽屏下不会再只有首屏那几部片。
class PosterRail extends StatefulWidget {
  PosterRail({
    super.key,
    required this.items,
    required this.origin,
    required this.onTap,
    this.cardWidth = 132,
    this.height = 232,
    this.showArrows = false,
  });
  final List<VodItem> items;
  final String origin;
  final void Function(VodItem) onTap;
  final double cardWidth;
  final double height;
  final bool showArrows;

  @override
  State<PosterRail> createState() => _PosterRailState();
}

class _PosterRailState extends State<PosterRail> {
  final ScrollController _c = ScrollController();
  bool _canLeft = false;
  bool _canRight = true;

  @override
  void initState() {
    super.initState();
    _c.addListener(_sync);
    WidgetsBinding.instance.addPostFrameCallback((_) => _sync());
  }

  void _sync() {
    if (!_c.hasClients || !mounted) return;
    final bool l = _c.offset > 8;
    final bool r = _c.offset < _c.position.maxScrollExtent - 8;
    if (l != _canLeft || r != _canRight) {
      setState(() {
        _canLeft = l;
        _canRight = r;
      });
    }
  }

  void _step(bool right) {
    if (!_c.hasClients) return;
    final double target = (_c.offset +
            (right ? 1 : -1) * widget.cardWidth * 3.2)
        .clamp(0.0, _c.position.maxScrollExtent);
    _c.animateTo(target,
        duration: Duration(milliseconds: 320), curve: Curves.easeOutCubic);
  }

  @override
  void dispose() {
    _c.removeListener(_sync);
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SizedBox(
        height: widget.height,
        child: Stack(
          children: <Widget>[
            // 鼠标滚轮 → 横向滚动（桌面端关键）
            Listener(
              onPointerSignal: (PointerSignalEvent e) {
                if (e is PointerScrollEvent && _c.hasClients) {
                  final double dy = e.scrollDelta.dy;
                  final double dx = e.scrollDelta.dx;
                  final double delta = dx.abs() > dy.abs() ? dx : dy;
                  _c.jumpTo((_c.offset + delta)
                      .clamp(0.0, _c.position.maxScrollExtent));
                }
              },
              child: ScrollConfiguration(
                // 允许鼠标拖拽横滑
                behavior: ScrollConfiguration.of(context).copyWith(
                  dragDevices: <PointerDeviceKind>{
                    PointerDeviceKind.touch,
                    PointerDeviceKind.mouse,
                    PointerDeviceKind.stylus,
                  },
                ),
                child: ListView.separated(
                  controller: _c,
                  scrollDirection: Axis.horizontal,
                  padding: EdgeInsets.symmetric(horizontal: 18),
                  itemCount: widget.items.length,
                  separatorBuilder: (_, __) => SizedBox(width: 12),
                  itemBuilder: (_, int i) => SizedBox(
                    width: widget.cardWidth,
                    child: VodCard(
                      vod: widget.items[i],
                      origin: widget.origin,
                      index: i,
                      onTap: widget.items[i].id > 0
                          ? () => widget.onTap(widget.items[i])
                          : null,
                    ),
                  ),
                ),
              ),
            ),
            if (widget.showArrows && _canLeft)
              Positioned(
                left: 4,
                top: 0,
                bottom: 32,
                child: _RailArrow(
                    icon: Icons.chevron_left_rounded, onTap: () => _step(false)),
              ),
            if (widget.showArrows && _canRight)
              Positioned(
                right: 4,
                top: 0,
                bottom: 32,
                child: _RailArrow(
                    icon: Icons.chevron_right_rounded, onTap: () => _step(true)),
              ),
          ],
        ),
      );
}

class _RailArrow extends StatelessWidget {
  _RailArrow({required this.icon, required this.onTap});
  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Center(
        child: GestureDetector(
          onTap: onTap,
          child: Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              color: Brand.surface.withOpacity(0.92),
              borderRadius: BorderRadius.circular(17),
              border: Border.all(color: Brand.line),
            ),
            child: Icon(icon, size: 20, color: Brand.text),
          ),
        ),
      );
}

/// 大幅图片头：真实海报铺满 + 模糊层 + 前景信息。
/// 首页、详情页、登录页共用，保证「该用图片的地方用图片」。
class PosterBackdrop extends StatelessWidget {
  PosterBackdrop({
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
    final QxGlass g = context.qx;
    return SizedBox(
      height: height,
      child: Stack(
        fit: StackFit.expand,
        children: <Widget>[
          if (url.isNotEmpty)
            CachedNetworkImage(
              imageUrl: url,
              fit: BoxFit.cover,
              errorWidget: (_, __, ___) =>
                  ColoredBox(color: Brand.surfaceHigh),
            )
          else
            DecoratedBox(
                decoration: BoxDecoration(gradient: g.glowGradient)),
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: <Color>[
                  Brand.bg.withOpacity(darken * 0.4),
                  Brand.bg.withOpacity(darken),
                  Brand.bg,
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

