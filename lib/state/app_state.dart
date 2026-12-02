import 'package:flutter/foundation.dart';
import 'package:dio/dio.dart';
import '../core/config/app_config.dart';
import '../core/config/endpoint.dart';
import '../core/config/play_source.dart';
import '../core/network/api_client.dart';
import '../core/network/api_response.dart';

enum BootStatus { loading, ready, failed }

/// 独立版状态：地址写死在 AppConfig，界面上不出现任何服务器字样。
///
/// 登录态修复：以前登录接口成功了但 AppState 不发通知，AppShell 的
/// IndexedStack 里 UserPage 的 AsyncList 一直握着首次那个 401 future，
/// 于是「提示登录成功、我的页还是未登录」。现在登录/登出都走这里，
/// 统一刷新用户资料并 bump authVersion，我的页据此重新取数。
class AppState extends ChangeNotifier {
  BootStatus status = BootStatus.loading;
  String? error;
  ServerEndpoint? endpoint;
  QixingApi? api;
  Map<String, dynamic> startupData = <String, dynamic>{};

  /// 登录态版本号。任何登录/登出/资料变化都自增，页面据此重建。
  int authVersion = 0;
  Map<String, dynamic>? _user;

  /// 已收藏的 vod_id 集合。详情页与收藏列表共用这一份：
  /// 在列表里删掉一部片，返回详情页时按钮立刻变回「收藏」。
  final Set<int> _favIds = <int>{};
  bool isFav(int vodId) => _favIds.contains(vodId);
  void setFav(int vodId, bool value) {
    if (value) {
      if (_favIds.add(vodId)) notifyListeners();
    } else if (_favIds.remove(vodId)) {
      notifyListeners();
    }
  }
  void removeFav(int vodId) => setFav(vodId, false);
  void clearFavs() {
    if (_favIds.isEmpty) return;
    _favIds.clear();
    notifyListeners();
  }

  Map<String, dynamic>? get user => _user;
  bool get isLoggedIn =>
      (int.tryParse('${_user?['user_id'] ?? _user?['id'] ?? 0}') ?? 0) > 0;

  /// 仅用于拼接相对图片地址，界面上永远不展示。
  String get origin => endpoint?.origin ?? '';

  Map<String, dynamic> get startupPayload {
    final d = startupData['data'];
    return asMap(d is Map ? d : startupData);
  }

  List<String> get searchHot {
    final v = startupPayload['search_hot'];
    if (v is List) {
      return v.map((dynamic e) => '$e').where((String e) => e.trim().isNotEmpty).toList();
    }
    return <String>[];
  }

  Map<String, dynamic>? get announcement {
    final v = startupPayload['announcement'];
    return v is Map ? asMap(v) : null;
  }

  /// 后端「播放线路」页配置的线路表：key -> PlaySource。
  Map<String, PlaySource> get playSources => PlaySource.parseAll(
        startupPayload['play_sources'],
        globalParseApi: '${startupPayload['global_parse_api'] ?? ''}',
      );

  PlaySource sourceOf(String key) =>
      playSources[key] ?? PlaySource.fallback(key,
          globalParseApi: '${startupPayload['global_parse_api'] ?? ''}');

  /// 首页加载到的真实海报地址池。登录页 / 关于页 / 空状态拿它当背景图，
  /// 不再是一整屏矢量图标与色块。只缓存不通知，避免 build 期间刷新。
  final List<String> posters = <String>[];
  void cachePosters(Iterable<String> urls) {
    posters
      ..clear()
      ..addAll(urls.where((String u) => u.isNotEmpty).take(24));
  }
  String get backdropPoster => posters.isEmpty ? '' : posters.first;

  /// 片库筛选项元数据（v1.vod/filters 会刷新这里）。
  Map<String, dynamic> filtersMeta = <String, dynamic>{};

  int get todayUpdates =>
      int.tryParse('${startupPayload['today_updates'] ?? 0}') ?? 0;

  String get agreementUrl => '${startupPayload['agreement_url'] ?? ''}'.trim();
  String get privacyUrl => '${startupPayload['privacy_url'] ?? ''}'.trim();
  String get contactEmail => '${startupPayload['contact_email'] ?? ''}'.trim();
  String get supportUrl => '${startupPayload['support_url'] ?? ''}'.trim();

  Future<void> init() async {
    status = BootStatus.loading;
    error = null;
    notifyListeners();
    try {
      final ep = await ServerEndpoint.resolve(
        AppConfig.baseUrl,
        Dio(BaseOptions(
          connectTimeout: const Duration(seconds: 6),
          validateStatus: (_) => true,
          responseType: ResponseType.plain,
        )),
      );
      final client = QixingApi(ep);
      await client.restore();
      endpoint = ep;
      api = client;
      try {
        startupData = (await client.startup()).raw;
      } catch (_) {
        startupData = <String, dynamic>{};
      }
      try {
        filtersMeta = asMap((await client.vodFilters()).payload);
      } catch (_) {
        filtersMeta = <String, dynamic>{};
      }
      status = BootStatus.ready;
      // 冷启动也拉一次资料：已登录用户不必先点一次登录才看到「我的」。
      await refreshUser();
    } catch (e) {
      error = '$e';
      status = BootStatus.failed;
      notifyListeners();
    }
  }

  Future<void> retry() => init();

  /// 立刻刷新用户资料并通知所有监听者。401/网络失败一律当成游客，不抛。
  Future<void> refreshUser() async {
    try {
      final env = await api!.userInfo();
      _user = asMap(env.payload);
    } catch (_) {
      _user = null;
    }
    // 换账号 / 退出：旧账号的收藏状态不能带到新账号
    if (!isLoggedIn) clearFavs();
    authVersion++;
    notifyListeners();
  }

  Future<void> signIn(String name, String pwd) async {
    await api!.login(name, pwd);
    await refreshUser();
  }

  Future<void> signInDevice(String token) async {
    await api!.deviceLogin(token);
    await refreshUser();
  }

  Future<void> logout() async {
    try {
      await api!.call('v1.auth/logout', method: 'POST', data: <String, dynamic>{});
    } catch (_) {
      // 后端没这个接口也不影响本地退出
    }
    await api?.logout();
    _user = null;
    clearFavs();
    authVersion++;
    notifyListeners();
  }
}
