import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import '../core/network/api_response.dart';
import '../shared/widgets.dart';
import '../state/app_state.dart';
import '../theme.dart';
import '../shared/ui/kit.dart';

/// 签到 / 每日任务。
///
/// 之前这里指向 GenericPage（通用列表），只能把 `v1.user/task` 的原始
/// 行渲染成一张表，签到按钮、积分余额、领取奖励全都没有 = 空壳。
/// 现在直接对接后端三个真实接口：
///   GET  v1.user/sign        → 今日是否已签 / 账户积分 / 签到可得积分
///   POST v1.user/sign        → 执行签到（后端写 cuican_sign + 加积分）
///   GET  v1.user/task        → 每日任务列表（标题 / 分值 / 进度 / 是否领取）
///   POST v1.user/task        → 领取已完成任务的奖励
class TaskPage extends StatefulWidget {
  TaskPage({super.key});

  @override
  State<TaskPage> createState() => _TaskPageState();
}

class _TaskPageState extends State<TaskPage> {
  bool _loading = true;
  bool _busy = false;
  String _error = '';
  Map<String, dynamic> _sign = <String, dynamic>{};
  List<Map<String, dynamic>> _tasks = <Map<String, dynamic>>[];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  AppState get _state => context.read<AppState>();

  Future<void> _load() async {
    if (!mounted) return;
    setState(() {
      _loading = true;
      _error = '';
    });
    final api = _state.api;
    if (api == null || !_state.isLoggedIn) {
      if (mounted) {
        setState(() {
          _loading = false;
          _sign = <String, dynamic>{};
          _tasks = <Map<String, dynamic>>[];
        });
      }
      return;
    }
    try {
      ApiEnvelope signEnv;
      try {
        signEnv = await api.sign();
      } catch (_) {
        // 老后端没有签到状态接口：用任务列表自己的数据兜底，不整页报错
        signEnv = ApiEnvelope(<String, dynamic>{'code': 200}, 200);
      }
      final ApiEnvelope taskEnv = await api.task();
      if (!mounted) return;
      final Map<String, dynamic> s = asMap(signEnv.payload);
      final List<dynamic> raw = taskEnv.list.isNotEmpty
          ? taskEnv.list
          : asMap(taskEnv.payload)['list'] is List
              ? asMap(taskEnv.payload)['list'] as List<dynamic>
              : <dynamic>[];
      setState(() {
        _sign = s;
        _tasks = raw
            .whereType<Map>()
            .map((Map e) => Map<String, dynamic>.from(e))
            .toList();
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = friendlyError(e);
        _loading = false;
      });
    }
  }

  int _i(dynamic v) => v is int ? v : int.tryParse('$v') ?? 0;

  bool get _signed => _i(_sign['signed']) == 1;
  int get _points => _i(_sign['points']);
  int get _signPoints => _i(_sign['sign_points']);

  void _tip(String text) {
    if (!mounted || text.isEmpty) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _doSign() async {
    if (_busy || _signed) return;
    setState(() => _busy = true);
    try {
      final ApiEnvelope env = await _state.api!.doSign();
      _tip(env.msg.isEmpty ? '签到完成' : env.msg);
      await _state.refreshUser();
      await _load();
    } catch (e) {
      _tip(friendlyError(e));
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _claim(String key) async {
    if (_busy || key.isEmpty) return;
    setState(() => _busy = true);
    try {
      final ApiEnvelope env =
          await _state.api!.claimTask(<String, dynamic>{'key': key});
      _tip(env.msg.isEmpty ? '已领取' : env.msg);
      await _state.refreshUser();
      await _load();
    } catch (e) {
      _tip(friendlyError(e));
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    context.watch<AppState>();
    return Scaffold(
      appBar: BrandTopBar(title: '签到任务', showBack: true),
      body: AmbientBackdrop(child: RefreshIndicator(
        onRefresh: _load,
        color: Brand.accent,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
          children: <Widget>[
            if (!_state.isLoggedIn) ..._guest() else ..._content(),
          ],
        ),
      )),
    );
  }

  List<Widget> _guest() => <Widget>[
        const SizedBox(height: 60),
        Icon(Icons.task_alt_rounded, size: 44, color: Brand.faint),
        const SizedBox(height: 16),
        Text('登录后可签到领积分、查看每日任务',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 13.5, color: Brand.sub)),
        const SizedBox(height: 22),
        Center(
          child: SizedBox(
            width: 180,
            child: GoldButton(
                label: '去登录',
                icon: Icons.login_rounded,
                onTap: () async {
                  await context.push('/login');
                  await _load();
                }),
          ),
        ),
      ];

  List<Widget> _content() => <Widget>[
        _balanceCard(),
        const SizedBox(height: 14),
        SectionHeader(title: '每日任务'),
        const SizedBox(height: 8),
        if (_loading)
          const Padding(
            padding: EdgeInsets.all(36),
            child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
          )
        else if (_error.isNotEmpty)
          _ErrorCard(message: _error, onRetry: _load)
        else if (_tasks.isEmpty)
          Padding(
            padding: const EdgeInsets.all(30),
            child: Center(
                child: Text('今天没有可做的任务',
                    style: TextStyle(fontSize: 12.5, color: Brand.faint))),
          )
        else
          for (final Map<String, dynamic> t in _tasks) _taskCard(t),
        const SizedBox(height: 16),
        Text('任务进度由服务端按当天数据计算；签到与分享会自动发奖，其余任务完成后点「领取」。',
            style: TextStyle(fontSize: 11, color: Brand.faint, height: 1.6)),
      ];

  Widget _balanceCard() => Container(
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(
          color: Brand.surfaceContainerLow,
          borderRadius: BorderRadius.circular(UiTokens.rMd),
          border: Border.all(color: Brand.line),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: <Widget>[
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text('我的积分',
                          style: TextStyle(fontSize: 12, color: Brand.sub)),
                      const SizedBox(height: 6),
                      Text('$_points',
                          style: TextStyle(
                              fontSize: 30,
                              fontWeight: FontWeight.w500,
                              color: Brand.text)),
                    ],
                  ),
                ),
                if (_signPoints > 0 && !_signed)
                  Text('今日签到 +$_signPoints',
                      style: TextStyle(fontSize: 11.5, color: Brand.accent)),
              ],
            ),
            const SizedBox(height: 16),
            SizedBox(
              width: double.infinity,
              child: GoldButton(
                label: _signed
                    ? '今日已签到'
                    : _busy
                        ? '正在签到…'
                        : '立即签到',
                icon: _signed
                    ? Icons.check_circle_outline_rounded
                    : Icons.today_rounded,
                onTap: _signed || _busy ? null : _doSign,
              ),
            ),
          ],
        ),
      );

  Widget _taskCard(Map<String, dynamic> t) {
    final String title = (t['title'] ?? '每日任务').toString();
    final String key = (t['key'] ?? '').toString();
    final int points = _i(t['points']);
    final int target = (_i(t['target']) > 0) ? _i(t['target']) : 1;
    final int progress = _i(t['progress']);
    final bool done = t['done'] == true || t['done'] == 1 || progress >= target;
    final bool claimed = t['claimed'] == true || t['claimed'] == 1;
    return Container(
      margin: const EdgeInsets.only(bottom: 9),
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 12),
      decoration: BoxDecoration(
        color: Brand.surfaceContainerLow,
        borderRadius: BorderRadius.circular(UiTokens.rMd),
        border: Border.all(color: Brand.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: Text(title,
                    style: TextStyle(fontSize: 13.5, color: Brand.text)),
              ),
              if (points > 0)
                Text('+$points 积分',
                    style: TextStyle(fontSize: 11.5, color: Brand.accent)),
            ],
          ),
          const SizedBox(height: 10),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: (progress / target).clamp(0.0, 1.0).toDouble(),
              minHeight: 5,
              backgroundColor: Brand.surfaceHigh,
              valueColor: AlwaysStoppedAnimation<Color>(Brand.accent),
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: <Widget>[
              Text('$progress / $target',
                  style: TextStyle(fontSize: 11, color: Brand.sub)),
              const Spacer(),
              if (claimed)
                Text('已领取',
                    style: TextStyle(fontSize: 11.5, color: Brand.faint))
              else if (done && key.isNotEmpty && _canManualClaim(key))
                GestureDetector(
                  onTap: _busy ? null : () => _claim(key),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 14, vertical: 7),
                    decoration: BoxDecoration(
                        color: Brand.accent,
                        borderRadius: BorderRadius.circular(8)),
                    child: Text('领取',
                        style: TextStyle(
                            fontSize: 11.5, color: Brand.onAccent)),
                  ),
                )
              else if (done)
                Text('已完成',
                    style: TextStyle(fontSize: 11.5, color: Brand.accent))
              else
                Text('进行中',
                    style: TextStyle(fontSize: 11.5, color: Brand.faint)),
            ],
          ),
        ],
      ),
    );
  }

  /// 签到 / 分享由各自接口自动发奖，后端 postTask 会回「无需手动领取」，
  /// 前端不显示按钮，免得用户点了拿个报错。
  bool _canManualClaim(String key) =>
      key != 'sign' && key != 'share' && key != 'daily_sign' && key != 'share_vod';
}

class _ErrorCard extends StatelessWidget {
  const _ErrorCard({required this.message, required this.onRetry});
  final String message;
  final Future<void> Function() onRetry;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(22),
        decoration: BoxDecoration(
          color: Brand.surfaceContainerLow,
          borderRadius: BorderRadius.circular(UiTokens.rMd),
          border: Border.all(color: Brand.line),
        ),
        child: Column(
          children: <Widget>[
            Text(message,
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 12.5, color: Brand.sub, height: 1.6)),
            const SizedBox(height: 14),
            SoftButton(
                label: '重新加载',
                icon: Icons.refresh_rounded,
                onTap: () => onRetry()),
          ],
        ),
      );
}
