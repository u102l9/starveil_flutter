import 'package:flutter/material.dart';
import 'package:flutter/gestures.dart';
import 'package:cached_network_image/cached_network_image.dart';
import '../models/entities.dart';
import '../theme.dart';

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
  Widget build(BuildContext context) => Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: Brand.surfaceHigh,
          borderRadius: BorderRadius.circular(size * 0.16),
          border: Border.all(color: Brand.accent, width: 1.2),
        ),
        alignment: Alignment.center,
        // 用品牌首字做标记，不再堆渐变、发光和装饰性矢量图形
        child: Text('旗',
            style: TextStyle(
                fontSize: size * 0.46,
                fontWeight: FontWeight.w500,
                color: Brand.accent)),
      );
}

class PosterPlaceholder extends StatelessWidget {
  PosterPlaceholder({super.key, this.radius = 10});
  final double radius;

  @override
  Widget build(BuildContext context) => ClipRRect(
        borderRadius: BorderRadius.circular(radius),
        child: Container(
          color: Brand.surfaceHigh,
          alignment: Alignment.center,
          child: Icon(Icons.image_outlined, size: 22, color: Brand.faint),
        ),
      );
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
  Widget build(BuildContext context) => Container(
        padding: EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
          color: gold ? Color(0x33F5B942) : Color(0x660A0D16),
          borderRadius: BorderRadius.circular(7),
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: <Widget>[
          if (icon != null) ...<Widget>[
            Icon(icon, size: 11, color: gold ? Brand.gold : Colors.white70),
            SizedBox(width: 3),
          ],
          Text(label,
              maxLines: 1,
              style: TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.w500,
                  color: gold ? Brand.gold : Colors.white)),
        ]),
      );
}

class VodCard extends StatelessWidget {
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
  Widget build(BuildContext context) {
    final String url = resolveImage(vod.pic, origin);
    final String note = vod.remarks.isNotEmpty ? vod.remarks : vod.year;
    final double score = double.tryParse(vod.score) ?? 0;
    final Widget card = PressScale(
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Expanded(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(9),
              child: Stack(
                fit: StackFit.expand,
                children: <Widget>[
                  // 真实海报是画面主体，不再用色块 / 矢量插画占位
                  PosterImage(url: url, radius: 9),
                  // 只压一层很轻的底部遮罩，保证角标与片名可读
                  Positioned(
                    bottom: 0,
                    left: 0,
                    right: 0,
                    height: 52,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          colors: <Color>[
                            Colors.transparent,
                            Color(0x66000000),
                          ],
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                        ),
                      ),
                    ),
                  ),
                  if (note.isNotEmpty)
                    Positioned(
                      left: 8,
                      bottom: 8,
                      child: Text(note,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                              fontSize: 10.5, color: Brand.onImage)),
                    ),
                  if (score > 0)
                    Positioned(
                      right: 8,
                      top: 8,
                      child: Container(
                        padding: EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(
                          color: Color(0xB3000000),
                          borderRadius: BorderRadius.circular(5),
                        ),
                        child: Text(score.toStringAsFixed(1),
                            style: TextStyle(
                                fontSize: 10.5, color: Brand.onImage)),
                      ),
                    ),
                ],
              ),
            ),
          ),
          SizedBox(height: 8),
          Text(
            vod.name.isEmpty ? '未命名影片' : vod.name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 13, color: Brand.text),
          ),
          SizedBox(height: 3),
          Text(
            [vod.typeName, vod.area].where((String e) => e.isNotEmpty).join(' · '),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 11, color: Brand.faint),
          ),
        ],
      ),
    );
    return FadeSlideIn(delay: (index % 8) * 28, child: card);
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
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (BuildContext c, BoxConstraints box) => GridView.builder(
          shrinkWrap: shrinkWrap,
          physics: shrinkWrap
              ? NeverScrollableScrollPhysics()
              : null,
          padding: padding,
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: gridColumnsFor(box.maxWidth),
            childAspectRatio: 0.62,
            crossAxisSpacing: 12,
            mainAxisSpacing: 14,
          ),
          itemCount: items.length,
          itemBuilder: (_, int i) => VodCard(
            vod: items[i],
            origin: origin,
            onTap: onTap == null ? null : () => onTap!(items[i]),
          ),
        ),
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
        padding: EdgeInsets.fromLTRB(18, 26, 18, 12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: <Widget>[
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(title,
                      style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w500,
                          color: Brand.text)),
                  if (subtitle != null)
                    Padding(
                      padding: EdgeInsets.only(top: 3),
                      child: Text(subtitle!,
                          maxLines: 1,
                          style: TextStyle(fontSize: 11, color: Brand.faint)),
                    ),
                ],
              ),
            ),
            if (onMore != null)
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: onMore,
                child: Row(children: <Widget>[
                  Text(action ?? '更多',
                      style: TextStyle(fontSize: 12, color: Brand.sub)),
                  Icon(Icons.arrow_forward_ios_rounded,
                      size: 12, color: Brand.sub),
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
    // Brand.card 现在是运行时 getter，不能做默认参数；留空到 build 里取当前色板
    this.color,
  });
  final Widget child;
  final EdgeInsets padding;
  final Color? color;

  @override
  Widget build(BuildContext context) => Container(
        decoration: BoxDecoration(
          color: color ?? Brand.card,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: Brand.line),
        ),
        child: Padding(padding: padding, child: child),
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
  Widget build(BuildContext context) => PressScale(
        onTap: onTap,
        child: Container(
          width: expand ? double.infinity : null,
          padding: EdgeInsets.symmetric(
              vertical: 14, horizontal: expand ? 0 : 24),
          decoration: BoxDecoration(
            gradient: Brand.goldGradient,
            borderRadius: BorderRadius.circular(15),
            boxShadow: onTap == null ? null : Brand.goldShadow,
          ),
          child: Row(
            mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: <Widget>[
              if (icon != null) ...<Widget>[
                Icon(icon, size: 19, color: Brand.ink),
                SizedBox(width: 8),
              ],
              Text(label,
                  style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w500,
                      color: Brand.ink)),
            ],
          ),
        ),
      );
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
              width: 30,
              height: 30,
              child: CircularProgressIndicator(
                  strokeWidth: 2.6, color: Brand.gold),
            ),
            SizedBox(height: 14),
            Text(label,
                style: TextStyle(fontSize: 12, color: Brand.faint)),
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
  /// 传入真实海报时优先用图片做空状态底图（不再全是矢量图标）。
  final String imageUrl;
  final String origin;

  @override
  Widget build(BuildContext context) => Center(
        child: Padding(
          padding: EdgeInsets.all(28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: SizedBox(
                  width: 108,
                  height: 148,
                  child: imageUrl.isNotEmpty
                      ? Stack(fit: StackFit.expand, children: <Widget>[
                          PosterImage(
                              url: resolveImage(imageUrl, origin), radius: 10),
                          DecoratedBox(
                              decoration: BoxDecoration(
                                  color: Color(0x66000000))),
                        ])
                      : PosterPlaceholder(radius: 10),
                ),
              ),
              SizedBox(height: 18),
              Text(title,
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 15, color: Brand.text)),
              if (subtitle != null) ...<Widget>[
                SizedBox(height: 7),
                Text(subtitle!,
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 12, color: Brand.sub)),
              ],
            ],
          ),
        ),
      );
}

class ApiErrorView extends StatelessWidget {
  ApiErrorView(this.message, {super.key, this.onRetry});
  final String message;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) => Center(
        child: Padding(
          padding: EdgeInsets.all(28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Container(
                width: 82,
                height: 82,
                decoration: BoxDecoration(
                    shape: BoxShape.circle, gradient: Brand.hero),
                child: Icon(Icons.wifi_off_rounded,
                    size: 36, color: Brand.gold),
              ),
              SizedBox(height: 18),
              Text(friendlyError(message),
                  textAlign: TextAlign.center,
                  style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w500,
                      color: Brand.text)),
              SizedBox(height: 8),
              Text('检查一下网络，稍后再试',
                  style: TextStyle(fontSize: 12, color: Brand.faint)),
              if (onRetry != null) ...<Widget>[
                SizedBox(height: 20),
                GoldButton(label: '重新加载', onTap: onRetry, expand: false),
              ],
            ],
          ),
        ),
      );
}

/// 通用异步列表。
///
/// 用 [loader] 闭包而不是立即创建的 Future：父页面每次 rebuild 都会产生新的
/// Future 对象，如果按引用比较就重载，切主题 / 切 Tab / 登录态变化都会白白发请求。
/// 这里只在 initState 调一次，之后只有 [reloadKey] 变化（如 authVersion）或
/// 用户点「重新加载」才会再取数。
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
  Size get preferredSize => Size.fromHeight(64);

  @override
  Widget build(BuildContext context) => Container(
        height: preferredSize.height,
        decoration: BoxDecoration(
          color: Brand.bg,
          border: Border(bottom: BorderSide(color: Brand.line, width: 0.6)),
        ),
        padding: EdgeInsets.symmetric(horizontal: 16),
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
                SizedBox(width: 2),
              SizedBox(width: 12),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w500,
                            color: Brand.text)),
                  ],
                ),
              ),
              for (final w in actions) ...<Widget>[
                SizedBox(width: 8),
                w,
              ],
            ],
          ),
        ),
      );
}

class _RoundIcon extends StatelessWidget {
  _RoundIcon({required this.icon, this.onTap});
  final IconData icon;
  final VoidCallback? onTap;

  // 调用方从来不传尺寸，之前留了一个带默认值的可选参数被 analyzer 判为
  // unused_element_parameter；改成类常量，语义不变。
  static const double _size = 36;

  @override
  Widget build(BuildContext context) => GestureDetector(
        onTap: onTap,
        child: Container(
          width: _size,
          height: _size,
          decoration: BoxDecoration(
            color: Brand.surfaceHigh,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: Brand.line),
          ),
          child: Icon(icon, size: 17, color: Brand.text),
        ),
      );
}

/// 顶栏右侧的圆形图标按钮。
class BarIcon extends StatelessWidget {
  BarIcon({super.key, required this.icon, this.onTap, this.badge = false});
  final IconData icon;
  final VoidCallback? onTap;
  final bool badge;

  @override
  Widget build(BuildContext context) => GestureDetector(
        onTap: onTap,
        child: Container(
          width: 36,
          height: 36,
          decoration: BoxDecoration(
            color: Brand.surfaceHigh,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: Brand.line),
          ),
          child: Stack(
            alignment: Alignment.center,
            children: <Widget>[
              Icon(icon, size: 18, color: Brand.text),
              if (badge)
                Positioned(
                  right: 8,
                  top: 8,
                  child: CircleAvatar(radius: 3, backgroundColor: Brand.gold),
                ),
            ],
          ),
        ),
      );
}

/// 自定义底部导航：磨砂底 + 选中项金色胶囊 + 顶部小金条。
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
  Widget build(BuildContext context) => Container(
        decoration: BoxDecoration(
          color: Brand.surface,
          border: Border(top: BorderSide(color: Brand.line, width: 0.7)),
        ),
        child: SafeArea(
          top: false,
          child: SizedBox(
            height: 62,
            child: Row(
              children: <Widget>[
                for (var i = 0; i < items.length; i++)
                  Expanded(
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () => onTap(i),
                      child: _NavCell(item: items[i], active: i == index),
                    ),
                  ),
              ],
            ),
          ),
        ),
      );
}

class _NavCell extends StatelessWidget {
  _NavCell({required this.item, required this.active});
  final BrandTabItem item;
  final bool active;

  @override
  Widget build(BuildContext context) => Stack(
        alignment: Alignment.topCenter,
        children: <Widget>[
          AnimatedContainer(
            duration: Duration(milliseconds: 220),
            curve: Curves.easeOutCubic,
            width: active ? 22 : 0,
            height: 2,
            decoration: BoxDecoration(
              color: Brand.accent,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: <Widget>[
              AnimatedScale(
                duration: Duration(milliseconds: 220),
                curve: Curves.easeOutCubic,
                scale: active ? 1.08 : 1.0,
                child: Icon(
                  active ? item.activeIcon : item.icon,
                  size: 21,
                  color: active ? Brand.accent : Brand.faint,
                ),
              ),
              SizedBox(height: 4),
              Text(item.label,
                  style: TextStyle(
                    fontSize: 10.5,
                    color: active ? Brand.accent : Brand.faint,
                  )),
            ],
          ),
        ],
      );
}

class InfoPill extends StatelessWidget {
  InfoPill(this.text, {super.key, this.gold = false, this.icon});
  final String text;
  final bool gold;
  final IconData? icon;

  @override
  Widget build(BuildContext context) => Container(
        padding: EdgeInsets.symmetric(horizontal: 9, vertical: 4),
        decoration: BoxDecoration(
          color: gold ? Brand.gold.withOpacity(0.14) : Brand.surfaceHigh,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
              color: gold ? Brand.gold.withOpacity(0.4) : Brand.line),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            if (icon != null) ...<Widget>[
              Icon(icon, size: 11, color: gold ? Brand.gold : Brand.sub),
              SizedBox(width: 4),
            ],
            Text(text,
                style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w500,
                    color: gold ? Brand.gold : Brand.sub)),
          ],
        ),
      );
}

/// 次要按钮：描边 + 透明底，和 GoldButton 成对使用。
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
  Widget build(BuildContext context) => PressScale(
        onTap: onTap,
        child: Container(
          width: expand ? double.infinity : null,
          padding: EdgeInsets.symmetric(
              vertical: 13, horizontal: expand ? 0 : 20),
          decoration: BoxDecoration(
            color: Brand.surfaceHigh,
            borderRadius: BorderRadius.circular(15),
            border: Border.all(color: Brand.line),
          ),
          child: Row(
            mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: <Widget>[
              if (icon != null) ...<Widget>[
                Icon(icon, size: 17, color: Brand.text),
                SizedBox(width: 7),
              ],
              Text(label,
                  style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w500,
                      color: Brand.text)),
            ],
          ),
        ),
      );
}


/// 列表项入场：轻微上移 + 淡入，按 index 错峰。
/// 只做一次（didUpdateWidget 不重放），滚动回来看同一张卡片不会反复闪。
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
          duration: Duration(milliseconds: 130),
          curve: Curves.easeOutCubic,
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
  Widget build(BuildContext context) => SizedBox(
        height: height,
        width: double.infinity,
        child: Stack(
          fit: StackFit.expand,
          children: <Widget>[
            if (url.isNotEmpty)
              Image.network(
                url,
                fit: BoxFit.cover,
                color: Color(0xFF000000).withOpacity(0.22),
                colorBlendMode: BlendMode.darken,
                errorBuilder: (_, __, ___) =>
                    Container(color: Brand.surface),
              )
            else
              Container(color: Brand.surface),
            DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  // 始终用黑色压暗再过渡到页面底色：浅色模式下也不会把海报压成发白
                  colors: <Color>[
                    Color(0x00000000),
                    Colors.black.withOpacity(darken),
                    Brand.bg,
                  ],
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                ),
              ),
            ),
            child,
          ],
        ),
      );
}
