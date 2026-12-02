import 'package:dio/dio.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 与原项目 QixingCookieJar 行为一致：对同 host 全量发 cookie，
/// 登出只清本地（不调后端），不影响其它设备会话。
class CookieStore {
  final Map<String, String> _cookies = <String, String>{};
  static const _key = 'sv_cookies';

  Future<void> load() async {
    final sp = await SharedPreferences.getInstance();
    final s = sp.getString(_key);
    if (s == null || s.isEmpty) return;
    for (final part in s.split(';')) {
      final i = part.indexOf('=');
      if (i > 0) {
        _cookies[part.substring(0, i).trim()] = part.substring(i + 1).trim();
      }
    }
  }

  Future<void> save() async {
    final sp = await SharedPreferences.getInstance();
    await sp.setString(_key, header);
  }

  Future<void> clear() async {
    _cookies.clear();
    final sp = await SharedPreferences.getInstance();
    await sp.remove(_key);
  }

  void absorb(Response<dynamic> res) {
    final raw = res.headers['set-cookie'];
    if (raw == null) return;
    for (final line in raw) {
      final first = line.split(';').first;
      final i = first.indexOf('=');
      if (i > 0) {
        final name = first.substring(0, i).trim();
        final value = first.substring(i + 1).trim();
        if (value.isEmpty || value == 'deleted') {
          _cookies.remove(name);
        } else {
          _cookies[name] = value;
        }
      }
    }
  }

  void absorbAndSave(Response<dynamic> res) {
    absorb(res);
    save();
  }

  String get header =>
      _cookies.entries.map((e) => '${e.key}=${e.value}').join('; ');
  Map<String, String> get all => Map<String, String>.unmodifiable(_cookies);
  bool get isLoggedIn => _cookies.isNotEmpty;
}

class CookieInterceptor extends Interceptor {
  CookieInterceptor(this.store);
  final CookieStore store;

  @override
  void onRequest(RequestOptions options, RequestInterceptorHandler handler) {
    if (store.isLoggedIn) options.headers['Cookie'] = store.header;
    handler.next(options);
  }

  @override
  void onResponse(Response<dynamic> response, ResponseInterceptorHandler handler) {
    store.absorbAndSave(response);
    handler.next(response);
  }
}
