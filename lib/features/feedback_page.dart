import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import '../core/network/api_response.dart';
import '../shared/widgets.dart';
import '../state/app_state.dart';
import '../theme.dart';
import '../shared/ui/kit.dart';

/// 留言反馈：真列表 + 真提交，不再是一个通用列表页占位。
class FeedbackPage extends StatefulWidget {
  FeedbackPage({super.key});
  @override
  State<FeedbackPage> createState() => _FeedbackPageState();
}

class _FeedbackPageState extends State<FeedbackPage> {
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
      final ApiEnvelope env = await _api.feedbackList(<String, dynamic>{
        'page': 1,
        'limit': 30,
      });
      if (mounted) setState(() => _rows = asMapList(env.payload));
    } catch (e) {
      if (mounted) setState(() => _error = friendlyError(e));
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _send() async {
    final String text = _ctrl.text.trim();
    if (text.isEmpty || _sending) return;
    if (context.read<AppState>().user == null) {
      if (mounted) context.push('/login');
      return;
    }
    setState(() => _sending = true);
    try {
      await _api.feedback(<String, dynamic>{'content': text});
      _ctrl.clear();
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('留言已提交，感谢反馈')));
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
        appBar: BrandTopBar(title: '留言反馈', showBack: true),
        body: AmbientBackdrop(child: Column(
          children: <Widget>[
            Expanded(child: _body()),
            _composer(),
          ],
        )),
      );

  Widget _body() {
    if (_loading) return LoadingView();
    if (_error != null) return ApiErrorView(_error!, onRetry: _load);
    if (_rows.isEmpty) {
      return EmptyState(
          title: '还没有留言', subtitle: '遇到问题或有想法，欢迎告诉我们');
    }
    return RefreshIndicator(
      color: Brand.accent,
      onRefresh: _load,
      child: ListView.separated(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
        itemCount: _rows.length,
        separatorBuilder: (_, __) => Divider(color: Brand.line),
        itemBuilder: (_, int i) {
          final Map<String, dynamic> r = _rows[i];
          return Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(children: <Widget>[
                  Text((r['user_nick_name'] ?? '用户').toString(),
                      style: TextStyle(fontSize: UiTokens.t12, color: Brand.sub)),
                  const Spacer(),
                  Text(_time(r['created_at']),
                      style: TextStyle(fontSize: UiTokens.t11, color: Brand.faint)),
                ]),
                const SizedBox(height: 8),
                Text((r['content'] ?? '').toString(),
                    style: TextStyle(
                        fontSize: UiTokens.t12, color: Brand.text, height: 1.65)),
              ],
            ),
          );
        },
      ),
    );
  }

  String _time(dynamic v) {
    final int t = v is int ? v : int.tryParse('$v') ?? 0;
    if (t <= 0) return '';
    final DateTime d = DateTime.fromMillisecondsSinceEpoch(t * 1000);
    return '${d.year}-${d.month.toString().padLeft(2, '0')}-'
        '${d.day.toString().padLeft(2, '0')}';
  }

  Widget _composer() => Container(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
        decoration: BoxDecoration(
            color: Brand.surfaceContainerLow,
            border: Border(top: BorderSide(color: Brand.line))),
        child: SafeArea(
          top: false,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: <Widget>[
              Expanded(
                child: TextField(
                  controller: _ctrl,
                  maxLength: 300,
                  maxLines: 3,
                  minLines: 1,
                  decoration: const InputDecoration(
                    hintText: '说点什么…（最多 300 字）',
                    counterText: '',
                    isDense: true,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              GestureDetector(
                onTap: _sending ? null : _send,
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
                  decoration: BoxDecoration(
                      color: Brand.accent,
                      borderRadius: BorderRadius.circular(UiTokens.rXs)),
                  child: Text(_sending ? '提交中' : '提交',
                      style: TextStyle(
                          fontSize: UiTokens.t12, color: Brand.onAccent)),
                ),
              ),
            ],
          ),
        ),
      );
}
