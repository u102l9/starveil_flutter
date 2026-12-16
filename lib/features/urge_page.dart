import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import '../core/network/api_response.dart';
import '../shared/widgets.dart';
import '../state/app_state.dart';
import '../theme.dart';
import '../shared/ui/kit.dart';

/// 催更：可带影片（从播放页跳进来自动填好），也可手动写片名；
/// 提交落到 v1.gbook/urge，下面列出最近催更，不是一句 toast 了事。
class UrgePage extends StatefulWidget {
  UrgePage({super.key, this.vodId = 0, this.vodName = ''});
  final int vodId;
  final String vodName;

  @override
  State<UrgePage> createState() => _UrgePageState();
}

class _UrgePageState extends State<UrgePage> {
  final TextEditingController _ctrl = TextEditingController();
  List<Map<String, dynamic>> _rows = <Map<String, dynamic>>[];
  bool _loading = true;
  bool _sending = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  dynamic get _api => context.read<AppState>().api;

  Future<void> _load() async {
    if (_api == null) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final ApiEnvelope env = await _api.urgeList(<String, dynamic>{
        'page': 1,
        'limit': 20,
      });
      if (mounted) setState(() => _rows = asMapList(env.payload));
    } catch (e) {
      if (mounted) setState(() => _error = friendlyError(e));
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _send() async {
    if (_sending) return;
    if (context.read<AppState>().user == null) {
      if (mounted) context.push('/login');
      return;
    }
    setState(() => _sending = true);
    try {
      await _api.urge(<String, dynamic>{
        'vod_id': widget.vodId,
        'vod_name': widget.vodName,
        'content': _ctrl.text.trim(),
      });
      _ctrl.clear();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('催更已提交，我们会尽快更新')));
      }
      await _load();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(friendlyError(e))));
      }
    }
    if (mounted) setState(() => _sending = false);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: BrandTopBar(title: '催更', showBack: true),
        body: AmbientBackdrop(child: ListView(
          padding: const EdgeInsets.only(bottom: 24),
          children: <Widget>[
            _target(),
            _form(),
            _section(),
            _list(),
          ],
        )),
      );

  Widget _target() => Container(
        margin: const EdgeInsets.fromLTRB(16, 16, 16, 4),
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
            color: Brand.surfaceContainerLow,
            borderRadius: BorderRadius.circular(UiTokens.rMd),
            border: Border.all(color: Colors.transparent)),
        child: Row(children: <Widget>[
          Icon(Icons.alarm_rounded, size: 19, color: Brand.accent),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              widget.vodName.isNotEmpty
                  ? '催更《${widget.vodName}》'
                  : '想看哪部更新？告诉我们片名',
              style: TextStyle(fontSize: UiTokens.t12, color: Brand.text),
            ),
          ),
        ]),
      );

  Widget _form() => Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            TextField(
              controller: _ctrl,
              maxLength: 300,
              maxLines: 3,
              minLines: 2,
              decoration: const InputDecoration(
                hintText: '补充说明：想看哪一集 / 哪个线路 / 资源问题…',
                counterText: '',
                isDense: true,
              ),
            ),
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: GoldButton(
                  label: _sending ? '提交中…' : '提交催更',
                  icon: Icons.send_rounded,
                  onTap: _sending ? null : _send),
            ),
          ],
        ),
      );

  Widget _section() => Padding(
        padding: const EdgeInsets.fromLTRB(16, 24, 16, 8),
        child: Text('最近的催更',
            style: TextStyle(fontSize: UiTokens.t12, color: Brand.text)),
      );

  Widget _list() {
    if (_loading) return const Padding(
        padding: EdgeInsets.all(24),
        child: Center(child: CircularProgressIndicator(strokeWidth: 2)));
    if (_error != null) return ApiErrorView(_error!, onRetry: _load);
    if (_rows.isEmpty) {
      return Padding(
        padding: const EdgeInsets.all(24),
        child: EmptyState(title: '还没有催更', subtitle: '提交后会出现在这里'),
      );
    }
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Column(
        children: <Widget>[
          for (final Map<String, dynamic> r in _rows)
            Container(
              margin: const EdgeInsets.only(bottom: 8),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                  color: Brand.surfaceContainerLow,
                  borderRadius: BorderRadius.circular(UiTokens.rMd),
                  border: Border.all(color: Colors.transparent)),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  if ((r['vod_name'] ?? '').toString().isNotEmpty)
                    Text('《${r['vod_name']}》',
                        style: TextStyle(
                            fontSize: UiTokens.t12, color: Brand.accent)),
                  const SizedBox(height: 8),
                  Text((r['content'] ?? '').toString(),
                      style: TextStyle(
                          fontSize: UiTokens.t12, color: Brand.text, height: 1.6)),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
