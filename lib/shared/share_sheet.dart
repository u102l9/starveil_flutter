import 'dart:io' show Directory, File, Platform;
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import 'package:path_provider/path_provider.dart';
import 'package:qr_flutter/qr_flutter.dart';
import '../core/platform/capabilities.dart';
import '../core/share/share_code.dart';
import '../core/share/share_navigator.dart';
import '../models/entities.dart';
import '../state/app_state.dart';
import '../theme.dart';
import 'widgets.dart';

/// 统一分享面板：口令 / 海报 / 二维码，三页共用。
///
/// [groups] 非空时面板里可以选播放源与剧集（详情页、播放页都支持），
/// 选完立刻生成对应的分享码，分享出去就是那一集。
Future<void> showShareSheet(
  BuildContext context, {
  required ShareTarget target,
  List<PlayGroup>? groups,
  int gi = 0,
  int ei = 0,
  String subtitle = '',
  bool showQr = false,
}) =>
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _ShareSheet(
        target: target,
        groups: groups,
        gi: gi,
        ei: ei,
        subtitle: subtitle,
        showQr: showQr,
      ),
    );

class _ShareSheet extends StatefulWidget {
  const _ShareSheet({
    required this.target,
    this.groups,
    required this.gi,
    required this.ei,
    required this.subtitle,
    required this.showQr,
  });
  final ShareTarget target;
  final List<PlayGroup>? groups;
  final int gi;
  final int ei;
  final String subtitle;
  final bool showQr;

  @override
  State<_ShareSheet> createState() => _ShareSheetState();
}

class _ShareSheetState extends State<_ShareSheet> {
  late int _gi = widget.gi;
  late int _ei = widget.ei;
  late bool _asPlayer = widget.target.type == ShareTarget.player;

  List<PlayGroup> get _groups => widget.groups ?? const <PlayGroup>[];

  /// 面板里选中的线路 / 集数 → 新的分享目标。
  ShareTarget get _current {
    final ShareTarget t = widget.target;
    if (_groups.isEmpty || _gi >= _groups.length) return t;
    final PlayGroup g = _groups[_gi];
    if (g.episodes.isEmpty) return t;
    final int ei = _ei.clamp(0, g.episodes.length - 1);
    final PlayEpisode e = g.episodes[ei];
    return ShareTarget(
      type: t.isWatch
          ? t.type
          : (_asPlayer ? ShareTarget.player : ShareTarget.detail),
      vodId: t.vodId,
      sid: g.sid > 0 ? g.sid : _gi + 1,
      nid: e.nid > 0 ? e.nid : ei + 1,
      gi: _gi,
      ei: ei,
      sourceKey: g.sourceKey.isNotEmpty ? g.sourceKey : g.from,
      sourceName: g.label,
      epName: e.name,
      name: t.name,
      pic: t.pic,
      roomCode: t.roomCode,
    );
  }

  @override
  Widget build(BuildContext context) {
    final ShareTarget t = _current;
    return SafeArea(
      child: Container(
        decoration: BoxDecoration(
          color: Brand.surface,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(22)),
        ),
        padding: const EdgeInsets.fromLTRB(20, 14, 20, 24),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Center(
                child: Container(
                  width: 38, height: 4,
                  decoration: BoxDecoration(
                      color: Brand.line,
                      borderRadius: BorderRadius.circular(2)),
                ),
              ),
              const SizedBox(height: 16),
              Text('分享这部好片',
                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600,
                      color: Brand.text)),
              const SizedBox(height: 4),
              Text(_tipOf(t),
                  style: TextStyle(fontSize: 12, color: Brand.faint)),
              // 直达页面：详情页 / 播放页（一起看固定进房间）
              if (!t.isWatch) ...<Widget>[
                const SizedBox(height: 12),
                Row(
                  children: <Widget>[
                    Text('直达', style: TextStyle(fontSize: 11, color: Brand.faint)),
                    const SizedBox(width: 10),
                    ChoiceChip(
                      label: const Text('详情页', style: TextStyle(fontSize: 11)),
                      selected: !_asPlayer,
                      selectedColor: Brand.accent,
                      onSelected: (_) => setState(() => _asPlayer = false),
                    ),
                    const SizedBox(width: 8),
                    ChoiceChip(
                      label: const Text('播放页', style: TextStyle(fontSize: 11)),
                      selected: _asPlayer,
                      selectedColor: Brand.accent,
                      onSelected: (_) => setState(() => _asPlayer = true),
                    ),
                  ],
                ),
              ],
              // 播放源 / 剧集选择
              if (_groups.isNotEmpty) ...<Widget>[
                const SizedBox(height: 16),
                Row(
                  children: <Widget>[
                    Expanded(
                      child: _Picker(
                        label: '播放源',
                        value: _groups[_gi.clamp(0, _groups.length - 1)].label,
                        items: _groups.map((PlayGroup g) => g.label).toList(),
                        onPick: (int i) => setState(() {
                          _gi = i;
                          _ei = 0;
                        }),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _Picker(
                        label: '剧集',
                        value: _groups[_gi.clamp(0, _groups.length - 1)]
                                .episodes.isEmpty
                            ? '默认'
                            : _groups[_gi.clamp(0, _groups.length - 1)]
                                .episodes[_ei.clamp(
                                    0,
                                    _groups[_gi.clamp(0, _groups.length - 1)]
                                            .episodes.length - 1)]
                                .name,
                        items: _groups[_gi.clamp(0, _groups.length - 1)]
                            .episodes
                            .map((PlayEpisode e) => e.name)
                            .toList(),
                        onPick: (int i) => setState(() => _ei = i),
                      ),
                    ),
                  ],
                ),
              ],
              const SizedBox(height: 18),
              _ShareTile(Icons.key_rounded, '复制分享口令',
                  '好友复制后打开 App 自动直达', () async {
                await ShareNavigator.copyCommand(context, t);
                if (context.mounted) Navigator.of(context).pop();
              }),
              // 海报图片分享：安卓 / Windows exe 都支持（可选横版 / 竖版）
              _ShareTile(Icons.image_outlined, '生成海报分享',
                  '自选横版 / 竖版 · 大二维码与影片详情', () {
                Navigator.of(context).pop();
                showPosterPreview(context, target: t,
                    subtitle: widget.subtitle);
              }),
              if (widget.showQr) ...<Widget>[
                const SizedBox(height: 16),
                Center(
                  child: Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(14)),
                    child: QrImageView(
                      data: ShareCode.webLink(t),
                      size: 168,
                      backgroundColor: Colors.white,
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                Center(
                  child: Text('扫码打开介绍页，点「进入 APP 打开」即可加入房间',
                      style: TextStyle(fontSize: 11, color: Brand.faint)),
                ),
                if (Capabilities.isAndroid)
                  _ShareTile(Icons.qr_code_scanner_rounded, '在软件里扫码',
                      '扫好友的分享二维码直接进房间', () {
                    Navigator.of(context).pop();
                    context.push('/scan');
                  }),
              ],
            ],
          ),
        ),
      ),
    );
  }

  String _tipOf(ShareTarget t) {
    if (t.isWatch) return '邀请好友一起看，口令与二维码都直达房间';
    final String src = t.sourceName.trim().isNotEmpty ? ' · ${t.sourceName}' : '';
    final String ep = t.epName.trim().isNotEmpty ? ' · ${t.epName}' : '';
    return '${t.name}$src$ep';
  }
}

class _Picker extends StatelessWidget {
  const _Picker({
    required this.label,
    required this.value,
    required this.items,
    required this.onPick,
  });
  final String label;
  final String value;
  final List<String> items;
  final ValueChanged<int> onPick;

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(label, style: TextStyle(fontSize: 11, color: Brand.faint)),
          const SizedBox(height: 5),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            decoration: BoxDecoration(
                color: Brand.surfaceContainerLow,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: Brand.line)),
            child: DropdownButton<int>(
              value: null,
              hint: Text(value,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 12.5, color: Brand.text)),
              isExpanded: true,
              underline: const SizedBox.shrink(),
              items: <DropdownMenuItem<int>>[
                for (int i = 0; i < items.length; i++)
                  DropdownMenuItem<int>(
                      value: i,
                      child: Text(items[i],
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 12.5))),
              ],
              onChanged: (int? i) {
                if (i != null) onPick(i);
              },
            ),
          ),
        ],
      );
}

class _ShareTile extends StatelessWidget {
  const _ShareTile(this.icon, this.title, this.subtitle, this.onTap);
  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => ListTile(
        contentPadding: EdgeInsets.zero,
        leading: Icon(icon, color: Brand.accent),
        title: Text(title, style: const TextStyle(fontSize: 14)),
        subtitle: Text(subtitle,
            style: TextStyle(fontSize: 11.5, color: Brand.faint)),
        onTap: onTap,
      );
}

/// 海报版式：竖版 540x800 / 横版 800x450（导出 ×2）。
enum PosterOrientation { portrait, landscape }

/// 海报预览：横版 / 竖版自选，导出 PNG 后系统分享（安卓）或保存到下载目录（exe）。
Future<void> showPosterPreview(
  BuildContext context, {
  required ShareTarget target,
  String subtitle = '',
}) =>
    showDialog<void>(
      context: context,
      builder: (_) => _PosterPreview(target: target, subtitle: subtitle),
    );

class _PosterPreview extends StatefulWidget {
  const _PosterPreview({required this.target, required this.subtitle});
  final ShareTarget target;
  final String subtitle;

  @override
  State<_PosterPreview> createState() => _PosterPreviewState();
}

class _PosterPreviewState extends State<_PosterPreview> {
  PosterOrientation _orientation = PosterOrientation.portrait;
  final GlobalKey _posterKey = GlobalKey();
  bool _busy = false;

  /// 固定逻辑画板；导出 pixelRatio=2 → 竖 1080x1600 / 横 1600x900。
  double get _boardW =>
      _orientation == PosterOrientation.landscape ? 800 : 540;
  double get _boardH =>
      _orientation == PosterOrientation.landscape ? 450 : 800;

  /// exe 没有系统分享通道：PNG 存到**安装目录下的独立文件夹**。
  /// `Platform.resolvedExecutable` 是 exe 自身完整路径，父目录即安装目录；
  /// 装到 Program Files 等只读位置时回退到应用文档目录，返回实际路径。
  Future<String> _savePng(List<int> bytes, String name) async {
    try {
      final String sep = Platform.pathSeparator;
      final String installDir = File(Platform.resolvedExecutable).parent.path;
      Directory dir = Directory('$installDir${sep}海报分享');
      bool writable = true;
      try {
        if (!await dir.exists()) await dir.create(recursive: true);
        // 先写探针再删掉，确认目录真的可写（安装目录常无写权限）
        final File probe = File('${dir.path}${sep}.write_test');
        await probe.writeAsString('ok');
        await probe.delete();
      } catch (_) {
        writable = false;
      }
      if (!writable) {
        final Directory docs = await getApplicationDocumentsDirectory();
        dir = Directory('${docs.path}${sep}旗星影视${sep}海报分享');
        if (!await dir.exists()) await dir.create(recursive: true);
      }
      final String path = '${dir.path}${sep}$name.png';
      await File(path).writeAsBytes(bytes, flush: true);
      return path;
    } catch (_) {
      return '';
    }
  }

  Future<void> _share() async {
    setState(() => _busy = true);
    try {
      await Future<void>.delayed(const Duration(milliseconds: 120));
      final dynamic obj = _posterKey.currentContext?.findRenderObject();
      if (obj is! RenderRepaintBoundary) return;
      final ui.Image image = await obj.toImage(pixelRatio: 2.0);
      final ByteData? data =
          await image.toByteData(format: ui.ImageByteFormat.png);
      if (data == null) return;
      final String name =
          '旗星影视-${widget.target.name}'.replaceAll(RegExp(r'[\\/:*?"<>|]'), '');
      final List<int> bytes = data.buffer.asUint8List();
      late final bool ok;
      String saved = '';
      if (Capabilities.isAndroid) {
        ok = await NativeShareBridge.sharePng(bytes, name);
      } else {
        saved = await _savePng(bytes, name);
        ok = saved.isNotEmpty;
      }
      if (!mounted) return;
      if (!ok) {
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(
            const SnackBar(content: Text('海报生成未成功，可稍后重试')));
      } else if (saved.isNotEmpty) {
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(
            SnackBar(content: Text('海报已保存到：$saved')));
      }
    } catch (_) {
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final double ratio = _boardW / _boardH;
    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 30),
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
            color: Brand.surface, borderRadius: BorderRadius.circular(18)),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Text('选择海报版式',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600,
                      color: Brand.text)),
              const SizedBox(height: 12),
              // 预览：按画板比例缩放，RepaintBoundary 内始终是固定逻辑尺寸
              LayoutBuilder(
                builder: (BuildContext c, BoxConstraints box) {
                  double w = box.maxWidth - 20;
                  double h = w / ratio;
                  final double maxH = 420;
                  if (h > maxH) {
                    h = maxH;
                    w = h * ratio;
                  }
                  return SizedBox(
                    width: w,
                    height: h,
                    child: FittedBox(
                      fit: BoxFit.contain,
                      child: RepaintBoundary(
                        key: _posterKey,
                        child: SizedBox(
                          width: _boardW,
                          height: _boardH,
                          child: PosterView(
                            target: widget.target,
                            orientation: _orientation,
                            subtitle: widget.subtitle,
                            origin: context.read<AppState>().origin,
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
              const SizedBox(height: 14),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: <Widget>[
                  for (final PosterOrientation o in PosterOrientation.values)
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      child: ChoiceChip(
                        label: Text(o == PosterOrientation.portrait
                            ? '竖版海报'
                            : '横版海报'),
                        selected: _orientation == o,
                        selectedColor: Brand.accent,
                        onSelected: (_) => setState(() => _orientation = o),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 6),
              Row(
                children: <Widget>[
                  Expanded(
                    child: TextButton(
                      onPressed: () => Navigator.of(context).pop(),
                      child: const Text('关闭'),
                    ),
                  ),
                  Expanded(
                    child: FilledButton(
                      onPressed: _busy ? null : _share,
                      child: Text(_busy
                          ? '生成中…'
                          : (Capabilities.isAndroid ? '分享图片' : '保存并分享')),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 超过 max 个字符就截断加省略号（详情过多不铺满版面）。
String clipText(String s, int max) {
  final String t = s.trim();
  if (t.length <= max) return t;
  return '${t.substring(0, max)}…';
}

/// 海报画板：一套专用底图（横/竖各一张），各内容区域按固定坐标叠加。
/// 二维码逻辑尺寸 150（导出 ×2 = 300px），白底安静区由底图预留，足够扫。
class PosterView extends StatelessWidget {
  const PosterView({
    super.key,
    required this.target,
    required this.orientation,
    required this.origin,
    this.subtitle = '',
  });
  final ShareTarget target;
  final PosterOrientation orientation;
  final String origin;
  final String subtitle;

  static const Color _ink = Color(0xFF7A2E2E);
  static const Color _subInk = Color(0xFF9A7A5A);

  String get _asset => orientation == PosterOrientation.landscape
      ? 'assets/poster/poster_landscape.png'
      : 'assets/poster/poster_portrait.png';

  String get _image => resolveImage(target.pic, origin);
  String get _detail => clipText(
      _detailLine(),
      orientation == PosterOrientation.landscape ? 36 : 20);

  String _detailLine() {
    final List<String> bits = <String>[];
    if (target.sourceName.trim().isNotEmpty) bits.add(target.sourceName.trim());
    if (target.epName.trim().isNotEmpty) bits.add(target.epName.trim());
    if (target.isWatch && target.roomCode.isNotEmpty) bits.add('一起看房间');
    if (subtitle.trim().isNotEmpty) bits.add(subtitle.trim());
    return bits.isEmpty ? '好片，随时开场' : bits.join(' · ');
  }

  @override
  Widget build(BuildContext context) => Stack(
        fit: StackFit.expand,
        children: <Widget>[
          Image.asset(_asset, fit: BoxFit.fill),
          if (orientation == PosterOrientation.portrait)
            ..._portrait()
          else
            ..._landscape(),
        ],
      );

  Widget _posterImage(double left, double top, double w, double h,
          double radius) =>
      Positioned(
        left: left,
        top: top,
        width: w,
        height: h,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(radius),
          child: _image.isEmpty
              ? const SizedBox.expand()
              : Image.network(_image,
                  fit: BoxFit.cover,
                  errorBuilder: (_, __, ___) => const SizedBox.expand()),
        ),
      );

  Widget _qr(double left, double top) => Positioned(
        left: left,
        top: top,
        width: 150,
        height: 150,
        child: QrImageView(
          data: ShareCode.webLink(target),
          size: 150,
          padding: const EdgeInsets.all(0),
          backgroundColor: Colors.white,
        ),
      );

  /// 竖版：品牌(40..110) / 海报(60,128,420x292) / 详情(60,436..586)
  ///       / 二维码(54,607) / 提示(240,620..760)
  List<Widget> _portrait() => <Widget>[
        _posterImage(66, 134, 408, 280, 10),
        // 品牌标题
        Positioned(
          left: 112,
          top: 48,
          width: 380,
          child: Text('旗星影视',
              style: TextStyle(
                  fontSize: 30,
                  fontWeight: FontWeight.w700,
                  color: _ink,
                  decoration: TextDecoration.none)),
        ),
        // 详情区
        Positioned(
          left: 60,
          top: 440,
          width: 420,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Text(clipText(target.name, 12),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                      fontSize: 30,
                      fontWeight: FontWeight.w700,
                      color: _ink,
                      decoration: TextDecoration.none)),
              const SizedBox(height: 10),
              Text(_detail,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                      fontSize: 17,
                      color: _subInk,
                      decoration: TextDecoration.none)),
              const SizedBox(height: 8),
              Text(clipText(_slogan(), 30),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                      fontSize: 14,
                      height: 1.6,
                      color: _subInk,
                      decoration: TextDecoration.none)),
            ],
          ),
        ),
        // 二维码：白框 40..218 × 598..766，内容 150 居中偏上
        _qr(54, 607),
        // 提示区
        Positioned(
          left: 240,
          top: 670,
          width: 240,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Text('扫码直达',
                  style: const TextStyle(
                      fontSize: 24,
                      fontWeight: FontWeight.w700,
                      color: _ink,
                      decoration: TextDecoration.none)),
              const SizedBox(height: 10),
              Text('好片，随时开场\n浏览器打开介绍页 → 进入 APP',
                  style: const TextStyle(
                      fontSize: 13,
                      height: 1.7,
                      color: _subInk,
                      decoration: TextDecoration.none)),
            ],
          ),
        ),
      ];

  /// 横版：海报(42,46,328x278) / 品牌(96,352) / 详情(400,48..252)
  ///       / 二维码(620,267) / 提示(400,290..400)
  List<Widget> _landscape() => <Widget>[
        _posterImage(42, 46, 328, 278, 8),
        Positioned(
          left: 100,
          top: 352,
          width: 260,
          child: Text('旗星影视',
              style: const TextStyle(
                  fontSize: 27,
                  fontWeight: FontWeight.w700,
                  color: _ink,
                  decoration: TextDecoration.none)),
        ),
        // 详情区
        Positioned(
          left: 400,
          top: 52,
          width: 370,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Text(clipText(target.name, 10),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                      fontSize: 32,
                      fontWeight: FontWeight.w700,
                      color: _ink,
                      decoration: TextDecoration.none)),
              const SizedBox(height: 14),
              Text(_detail,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                      fontSize: 17,
                      height: 1.6,
                      color: _subInk,
                      decoration: TextDecoration.none)),
              const SizedBox(height: 12),
              Text(clipText(_slogan(), 36),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                      fontSize: 14,
                      height: 1.6,
                      color: _subInk,
                      decoration: TextDecoration.none)),
            ],
          ),
        ),
        // 二维码：白框 610..780 × 262..422，内容 150 居中
        _qr(620, 267),
        // 提示区
        Positioned(
          left: 400,
          top: 292,
          width: 190,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Text('扫码直达',
                  style: const TextStyle(
                      fontSize: 23,
                      fontWeight: FontWeight.w700,
                      color: _ink,
                      decoration: TextDecoration.none)),
              const SizedBox(height: 10),
              Text('好片，随时开场\n浏览器打开介绍页\n→ 进入 APP 打开',
                  style: const TextStyle(
                      fontSize: 12.5,
                      height: 1.7,
                      color: _subInk,
                      decoration: TextDecoration.none)),
            ],
          ),
        ),
      ];

  String _slogan() => target.isWatch
      ? '和好友一起看，进度同步不错过'
      : '旗星影视 · 复制口令或扫码，打开即直达这一集';
}
