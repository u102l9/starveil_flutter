import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import '../core/config/app_config.dart';
import '../core/config/app_prefs.dart';
import '../core/platform/capabilities.dart';
import '../shared/widgets.dart';
import '../state/app_state.dart';
import '../shared/ui/kit.dart';
import '../theme.dart';

class LoginPage extends StatefulWidget {
  const LoginPage({super.key});
  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> {
  final TextEditingController _name = TextEditingController();
  final TextEditingController _pwd = TextEditingController();
  bool _busy = false;
  bool _agreed = false;
  String? _msg;

  @override
  void initState() {
    super.initState();
    AppPrefs.agreedTerms().then((bool v) {
      if (mounted) setState(() => _agreed = v);
    });
  }

  @override
  void dispose() {
    _name.dispose();
    _pwd.dispose();
    super.dispose();
  }

  Future<void> _login() async {
    if (!_agreed) {
      setState(() => _msg = '请先阅读并同意用户协议与隐私政策');
      return;
    }
    setState(() {
      _busy = true;
      _msg = null;
    });
    try {
      await context.read<AppState>().signIn(_name.text.trim(), _pwd.text.trim());
      if (mounted) context.pop(true);
    } catch (e) {
      if (mounted) setState(() => _msg = friendlyError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _deviceLogin() async {
    if (!_agreed) {
      setState(() => _msg = '请先阅读并同意用户协议与隐私政策');
      return;
    }
    setState(() {
      _busy = true;
      _msg = null;
    });
    try {
      final String token = 'device_${DateTime.now().millisecondsSinceEpoch}';
      await context.read<AppState>().signInDevice(token);
      if (mounted) context.pop(true);
    } catch (e) {
      if (mounted) setState(() => _msg = friendlyError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('登录')),
      body: AmbientBackdrop(
        child: SafeArea(
          child: ListView(
          padding: const EdgeInsets.fromLTRB(24, 24, 24, 32),
          children: <Widget>[
            Center(
              child: Container(
                width: 72,
                height: 72,
                decoration: BoxDecoration(
                  color: scheme.primaryContainer,
                  borderRadius: BorderRadius.circular(UiTokens.rMd),
                ),
                child: Icon(Icons.play_arrow_rounded, size: 42, color: scheme.onPrimaryContainer),
              ),
            ),
            const SizedBox(height: Spacing.xl),
            Center(
              child: Text(AppConfig.appName, style: Theme.of(context).textTheme.headlineSmall),
            ),
            const SizedBox(height: 8),
            Center(
              child: Text(AppConfig.slogan, style: Theme.of(context).textTheme.bodySmall),
            ),
            const SizedBox(height: Spacing.xxl),
            TextField(
              controller: _name,
              decoration: const InputDecoration(
                labelText: '用户名',
                prefixIcon: Icon(Icons.person_outline_rounded),
              ),
            ),
            const SizedBox(height: Spacing.md),
            TextField(
              controller: _pwd,
              obscureText: true,
              decoration: const InputDecoration(
                labelText: '密码',
                prefixIcon: Icon(Icons.lock_outline_rounded),
              ),
            ),
            const SizedBox(height: Spacing.lg),
            Row(
              children: <Widget>[
                Checkbox(
                  value: _agreed,
                  onChanged: (bool? v) async {
                    final bool next = v ?? false;
                    setState(() => _agreed = next);
                    await AppPrefs.setAgreedTerms(next);
                  },
                ),
                const SizedBox(width: 4),
                const Expanded(child: Text('我已阅读并同意', style: TextStyle(fontSize: UiTokens.t12))),
                GestureDetector(
                  onTap: () => context.push('/legal', extra: 'agreement'),
                  child: Text('《用户协议》', style: TextStyle(fontSize: UiTokens.t12, color: scheme.primary)),
                ),
                GestureDetector(
                  onTap: () => context.push('/legal', extra: 'privacy'),
                  child: Text('《隐私政策》', style: TextStyle(fontSize: UiTokens.t12, color: scheme.primary)),
                ),
              ],
            ),
            const SizedBox(height: Spacing.lg),
            FilledButton.icon(
              onPressed: _busy ? null : _login,
              icon: const Icon(Icons.login_rounded),
              label: Text(_busy ? '正在登录…' : '登录'),
            ),
            if (!Capabilities.smsAuth) ...<Widget>[
              const SizedBox(height: Spacing.md),
              OutlinedButton.icon(
                onPressed: _busy ? null : _deviceLogin,
                icon: const Icon(Icons.devices_rounded),
                label: const Text('设备账号快速登录'),
              ),
            ],
            if (_msg != null) ...<Widget>[
              const SizedBox(height: Spacing.lg),
              Center(
                child: Text(_msg!, textAlign: TextAlign.center, style: TextStyle(fontSize: UiTokens.t12, color: scheme.error)),
              ),
            ],
          ],
        ),
      ),
      ),
    );
  }
}
