import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import '../core/config/app_config.dart';
import '../core/config/app_prefs.dart';
import '../core/platform/capabilities.dart';
import '../shared/widgets.dart';
import '../state/app_state.dart';
import '../theme.dart';
import '../shared/ui/kit.dart';

class LoginPage extends StatefulWidget {
  LoginPage({super.key});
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
      // 必须走 AppState.signIn：它会刷新用户资料并通知所有页面重建。
      // 以前直接 api.login 后 pop，AppState 不发通知，「我的」永远停在未登录。
      await context
          .read<AppState>()
          .signIn(_name.text.trim(), _pwd.text.trim());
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
      final String token =
          'device_${DateTime.now().millisecondsSinceEpoch}';
      await context.read<AppState>().signInDevice(token);
      if (mounted) context.pop(true);
    } catch (e) {
      if (mounted) setState(() => _msg = friendlyError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: BrandTopBar(title: '登录', showBack: true),
        body: AmbientBackdrop(child: Stack(
          children: <Widget>[
            Positioned.fill(
              child: PosterBackdrop(
                url: context.watch<AppState>().backdropPoster,
                height: MediaQuery.of(context).size.height,
                darken: 0.86,
                child: SizedBox.shrink(),
              ),
            ),
            ListView(
          padding: EdgeInsets.fromLTRB(24, 32, 24, 30),
          children: <Widget>[
            Center(
              child: Container(
                width: 64,
                height: 64,
                decoration: BoxDecoration(
                  color: Brand.primaryContainer,
                  borderRadius: BorderRadius.circular(UiTokens.rLg),
                ),
                child: Icon(Icons.play_circle_filled_rounded,
                    size: 34, color: Brand.onPrimaryContainer),
              ),
            ),
            const SizedBox(height: UiTokens.s5),
            Center(
              child: Text(AppConfig.appName,
                  style: TextStyle(
                      fontSize: UiTokens.t26,
                      fontWeight: FontWeight.w700,
                      color: Brand.onImage)),
            ),
            const SizedBox(height: 6),
            Center(
              child: Text(AppConfig.slogan,
                  style: TextStyle(
                      fontSize: UiTokens.t12,
                      color: Brand.onImage.withOpacity(0.78))),
            ),
            SizedBox(height: 32),
            TextField(
              controller: _name,
              decoration: InputDecoration(
                hintText: '用户名',
                prefixIcon: Icon(Icons.person_outline_rounded, size: 19),
              ),
            ),
            SizedBox(height: 12),
            TextField(
              controller: _pwd,
              obscureText: true,
              decoration: InputDecoration(
                hintText: '密码',
                prefixIcon: Icon(Icons.lock_outline_rounded, size: 19),
              ),
            ),
            SizedBox(height: 18),
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: <Widget>[
                SizedBox(
                  width: 24,
                  height: 24,
                  child: Checkbox(
                    value: _agreed,
                    activeColor: Brand.accent,
                    checkColor: Brand.onAccent,
                    side: BorderSide(color: Brand.faint),
                    onChanged: (bool? v) async {
                      final bool next = v ?? false;
                      setState(() => _agreed = next);
                      await AppPrefs.setAgreedTerms(next);
                    },
                  ),
                ),
                SizedBox(width: 6),
                Text('我已阅读并同意',
                    style: TextStyle(
                        fontSize: 12,
                        color: Brand.onImage.withOpacity(0.82))),
                GestureDetector(
                  onTap: () => context.push('/legal', extra: 'agreement'),
                  child: Text('《用户协议》',
                      style: TextStyle(fontSize: 12, color: Brand.accent)),
                ),
                GestureDetector(
                  onTap: () => context.push('/legal', extra: 'privacy'),
                  child: Text('《隐私政策》',
                      style: TextStyle(fontSize: 12, color: Brand.accent)),
                ),
              ],
            ),
            SizedBox(height: 20),
            GoldButton(
              label: _busy ? '正在登录…' : '登录',
              icon: Icons.login_rounded,
              onTap: _busy ? null : _login,
            ),
            if (!Capabilities.smsAuth) ...<Widget>[
              SizedBox(height: 12),
              SoftButton(
                label: '设备账号快速登录',
                icon: Icons.devices_rounded,
                expand: true,
                onTap: _busy ? null : _deviceLogin,
              ),
            ],
            if (_msg != null) ...<Widget>[
              SizedBox(height: 18),
              Center(
                child: Text(_msg!,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                        fontSize: 12.5, color: Brand.danger)),
              ),
            ],
          ],
            ),
          ],
        )),
      );
}
