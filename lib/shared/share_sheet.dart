import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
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
              // 海报图片分享：仅安卓（Windows exe 只支持粘贴口令进入页面）
              if (Capabilities.isAndroid)
                _ShareTile(Icons.image_outlined, '生成海报分享',
                    '内置 3 套模板 · 含二维码与影片信息', () {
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

/// 海报预览：3 套内置模板切换，导出 PNG 交给系统分享。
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
  int _template = 1;
  final GlobalKey _posterKey = GlobalKey();
  bool _busy = false;

  Future<void> _share() async {
    setState(() => _busy = true);
    try {
      // 等一帧，保证海报图与二维码都已绘制进 RepaintBoundary
      await Future<void>.delayed(const Duration(milliseconds: 120));
      final dynamic obj = _posterKey.currentContext?.findRenderObject();
      if (obj is! RenderRepaintBoundary) return;
      final ui.Image image = await obj.toImage(pixelRatio: 2.0);
      final ByteData? data =
          await image.toByteData(format: ui.ImageByteFormat.png);
      if (data == null) return;
      final String name =
          '旗星影视-${widget.target.name}'.replaceAll(RegExp(r'[\\/:*?"<>|]'), '');
      final bool ok = await NativeShareBridge.sharePng(
          data.buffer.asUint8List(), name);
      if (mounted && !ok) {
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(
            const SnackBar(content: Text('海报分享未成功，可稍后重试')));
      }
    } catch (_) {
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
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
              Text('选择海报模板',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600,
                      color: Brand.text)),
              const SizedBox(height: 12),
              // 固定 540x800 的画板（与模板 1080x1600 同比例），按屏宽缩放。
              LayoutBuilder(
                builder: (BuildContext c, BoxConstraints box) {
                  final double w = (box.maxWidth - 20).clamp(180.0, 360.0);
                  return SizedBox(
                    width: w,
                    height: w * 800 / 540,
                    child: RepaintBoundary(
                      key: _posterKey,
                      child: FittedBox(
                        fit: BoxFit.fill,
                        child: SizedBox(
                          width: 540,
                          height: 800,
                          child: PosterView(
                            target: widget.target,
                            template: _template,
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
                  for (int i = 1; i <= 3; i++)
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      child: ChoiceChip(
                        label: Text('模板 $i',
                            style: TextStyle(
                                fontSize: 11,
                                color: _template == i
                                    ? Colors.white
                                    : Brand.text)),
                        selected: _template == i,
                        selectedColor: Brand.accent,
                        onSelected: (_) => setState(() => _template = i),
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
                      child: Text(_busy ? '生成中…' : '分享图片'),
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

/// 海报画板：模板底图 + 影片海报 + 影片详情 + 二维码（内容为介绍页链接）。
class PosterView extends StatelessWidget {
  const PosterView({
    super.key,
    required this.target,
    required this.template,
    required this.origin,
    this.subtitle = '',
  });
  final ShareTarget target;
  final int template;
  final String origin;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    final bool dark = template == 2;
    final Color text = dark ? const Color(0xFFF7F1E4) : const Color(0xFF7A2E2E);
    final Color sub = dark
        ? const Color(0xFFD8C7A8)
        : const Color(0xFF9A7A5A);
    final String poster = resolveImage(target.pic, origin);
    return Stack(
      fit: StackFit.expand,
      children: <Widget>[
        Image.asset('assets/poster_templates/poster_$template.png',
            fit: BoxFit.fill),
        // 影片海报（模板预留的方框位 250..830 × 250..1020 → 比例 0.675）
        Positioned(
          left: 130,
          top: 125,
          width: 280,
          height: 380,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(9),
            child: poster.isEmpty
                ? Container(color: const Color(0xFFE7DBC4))
                : Image.network(poster,
                    fit: BoxFit.cover,
                    errorBuilder: (_, __, ___) =>
                        Container(color: const Color(0xFFE7DBC4))),
          ),
        ),
        // 影片详情
        Positioned(
          left: 140,
          right: 140,
          top: 530,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: <Widget>[
              Text(target.name,
                  maxLines: 2,
                  textAlign: TextAlign.center,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                      fontSize: 27,
                      fontWeight: FontWeight.w700,
                      color: text,
                      decoration: TextDecoration.none)),
              const SizedBox(height: 7),
              Text(_detailLine(),
                  maxLines: 2,
                  textAlign: TextAlign.center,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                      fontSize: 13,
                      color: sub,
                      decoration: TextDecoration.none)),
              if (subtitle.trim().isNotEmpty) ...<Widget>[
                const SizedBox(height: 5),
                Text(subtitle.trim(),
                    maxLines: 2,
                    textAlign: TextAlign.center,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        fontSize: 11.5,
                        color: sub,
                        decoration: TextDecoration.none)),
              ],
            ],
          ),
        ),
        // 二维码 + 品牌
        Positioned(
          left: 140,
          right: 140,
          bottom: 62,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: <Widget>[
              Container(
                padding: const EdgeInsets.all(7),
                color: Colors.white,
                child: QrImageView(
                  data: ShareCode.webLink(target),
                  size: 92,
                  backgroundColor: Colors.white,
                ),
              ),
              const SizedBox(width: 16),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Text('旗星影视',
                      style: TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.w700,
                          color: text,
                          decoration: TextDecoration.none)),
                  const SizedBox(height: 5),
                  Text('扫码直达 · 好片随时开场',
                      style: TextStyle(
                          fontSize: 11,
                          color: sub,
                          decoration: TextDecoration.none)),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }

  String _detailLine() {
    final List<String> bits = <String>[];
    if (target.sourceName.trim().isNotEmpty) bits.add(target.sourceName.trim());
    if (target.epName.trim().isNotEmpty) bits.add(target.epName.trim());
    if (target.isWatch && target.roomCode.isNotEmpty) {
      bits.add('一起看房间');
    }
    return bits.isEmpty ? '好片，随时开场' : bits.join(' · ');
  }
}
