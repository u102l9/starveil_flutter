import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:flutter/services.dart';
import '../core/platform/capabilities.dart';
import '../core/share/share_code.dart';
import '../core/share/share_navigator.dart';
import '../shared/ui/kit.dart';
import '../shared/widgets.dart';
import '../theme.dart';

/// 「我的 → 口令」：粘贴好友的分享口令 / 链接，直接进入指定页面。
/// 安卓与 Windows exe 都有这个入口（exe 端仅支持粘贴口令进入分享页面）。
class CommandPage extends StatefulWidget {
  const CommandPage({super.key});

  @override
  State<CommandPage> createState() => _CommandPageState();
}

class _CommandPageState extends State<CommandPage> {
  final TextEditingController _ctrl = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  Future<void> _readClipboard() async {
    try {
      final ClipboardData? d = await Clipboard.getData(Clipboard.kTextPlain);
      final String t = d?.text?.trim() ?? '';
      if (t.isNotEmpty) {
        _ctrl.text = t;
        setState(() => _error = null);
      }
    } catch (_) {}
  }

  void _open() {
    final String t = _ctrl.text.trim();
    if (t.isEmpty) {
      setState(() => _error = '请先粘贴分享口令或链接');
      return;
    }
    final bool ok = ShareNavigator.openText(context, t);
    if (!ok) {
      setState(() => _error = '没有识别到旗星影视的分享码，检查是否复制完整');
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: const BrandTopBar(title: '口令', showBack: true),
        body: AmbientBackdrop(
          child: ListView(
            padding: const EdgeInsets.all(Spacing.xl),
            children: <Widget>[
              Icon(Icons.key_rounded, size: 44, color: Brand.accent),
              const SizedBox(height: Spacing.lg),
              Text('好友分享，一键直达',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w600,
                      color: Brand.text)),
              const SizedBox(height: Spacing.md),
              Text(
                '复制好友发来的旗星影视分享口令，粘贴到下面，\n'
                '会自动进入对应影片、剧集或一起看房间。\n'
                '直接打开 App 时，也会自动识别剪贴板里的第一条口令。',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 12.5, height: 1.8, color: Brand.sub),
              ),
              const SizedBox(height: Spacing.xl),
              TextField(
                controller: _ctrl,
                maxLines: 5,
                minLines: 3,
                decoration: InputDecoration(
                  hintText: '粘贴分享口令 / 链接',
                  filled: true,
                  fillColor: Brand.surfaceContainerLow,
                  border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: BorderSide(color: Brand.line)),
                ),
                onChanged: (_) {
                  if (_error != null) setState(() => _error = null);
                },
              ),
              if (_error != null) ...<Widget>[
                const SizedBox(height: Spacing.sm),
                Text(_error!,
                    style: TextStyle(fontSize: 12, color: Brand.danger)),
              ],
              const SizedBox(height: Spacing.lg),
              Row(
                children: <Widget>[
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _readClipboard,
                      icon: const Icon(Icons.content_paste_rounded, size: 17),
                      label: const Text('读取剪贴板'),
                    ),
                  ),
                  const SizedBox(width: Spacing.md),
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: _open,
                      icon: const Icon(Icons.arrow_forward_rounded, size: 17),
                      label: const Text('进入页面'),
                    ),
                  ),
                ],
              ),
              if (Capabilities.isAndroid) ...<Widget>[
                const SizedBox(height: Spacing.md),
                OutlinedButton.icon(
                  onPressed: () => context.push('/scan'),
                  icon: const Icon(Icons.qr_code_scanner_rounded, size: 17),
                  label: const Text('扫码进入'),
                ),
              ],
              const SizedBox(height: Spacing.xl),
              Text('分享码经过加密，不会显示影片编号、房间码等参数',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 11, color: Brand.faint)),
            ],
          ),
        ),
      );
}
