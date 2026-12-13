import 'package:flutter/foundation.dart';
import '../core/cache/avatar_cache.dart';
import '../core/cache/page_cache.dart';
import '../core/config/app_config.dart';
import '../core/config/endpoint.dart';
import '../core/config/play_source.dart';
import '../core/network/api_client.dart';
import '../core/share/share_code.dart';
import '../core/network/api_response.dart';

enum BootStatus { loading, ready, failed }

/// 独立版状态：地址写死在 AppConfig，界面上不出现任何服务器字样。
///
/// 冷启动分两条路：
///   - config 缓存未过期（24h）：直接读本地各页缓存，不发任何网络请求；
///   - config 缓存过期 / 不存在：调聚合接口 v1.main/preload 一次拿回全站数据，
///     按页写入各自缓存，再进首页。
/// 用户在某一页主动刷新时，由该页走自己的单接口并只更新自己那份缓存。
///
/// 「我的」页不在缓存名单里：登录资料每次冷启动都重新取，不落盘。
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

  /// 按页拆分的数据缓存（仅 JSON，不含图片文件）。
  final PageCache cache = PageCache();

  /// 本次启动的后台预加载任务是否结束（失败也会置 true）。
  /// 开屏据此决定 1.5s 正常进首页，还是最长 6s 超时进首页。
  bool preloadDone = false;
  String? preloadError;

  /// 启动时是否存在过缓存（哪怕已过期）。有缓存就走「旧缓存 + 后台静默更新」，
  /// 无缓存走「首次加载动画，等后台加载完」。
  bool hasCache = false;

  /// 无缓存首次加载中：首页显示首次加载动画，等后台任务完成。
  bool firstLoadPending = false;

  /// 无缓存首次加载完成后 +1，让已挂载的页面重新读一次刚写好的缓存。
  /// 有缓存的「后台静默更新」不 bump：本次会话继续用旧缓存，下次打开生效。
  int dataVersion = 0;

  /// init() 代号：retry() 会自增，让上一轮的后台重试循环自行退出，
  /// 避免多个预加载任务同时写缓存。
  int _generation = 0;

  /// 冷启动由外部链接 / 剪贴板口令带进来的目标页，开屏结束后消费。
  ShareTarget? pendingShare;
  ShareTarget? takePendingShare() {
    final ShareTarget? t = pendingShare;
    pendingShare = null;
    return t;
  }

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

  /// 片库筛选项元数据（分类页刷新后会覆盖这里）。
  Map<String, dynamic> filtersMeta = <String, dynamic>{};

  int get todayUpdates =>
      int.tryParse('${startupPayload['today_updates'] ?? 0}') ?? 0;

  String get agreementUrl => '${startupPayload['agreement_url'] ?? ''}'.trim();
  String get privacyUrl => '${startupPayload['privacy_url'] ?? ''}'.trim();
  String get contactEmail => '${startupPayload['contact_email'] ?? ''}'.trim();
  String get supportUrl => '${startupPayload['support_url'] ?? ''}'.trim();

  /// 取某一页的缓存数据；页面首次展示用它，用户刷新时才走网络。
  Future<Map<String, dynamic>?> pageData(String key) async =>
      (await cache.read(key))?.data;

  Future<void> init() async {
    final int gen = ++_generation;
    status = BootStatus.loading;
    error = null;
    preloadDone = false;
    preloadError = null;
    hasCache = false;
    firstLoadPending = false;
    notifyListeners();
    try {
      // 地址写死且写清了 scheme（http://ys.qist.top:81），
      // 不再做 ServerEndpoint.resolve 的探测请求：那一次请求打的正是 startup，
      // 响应体直接丢掉，纯属多一个 RTT。
      final ServerEndpoint ep = ServerEndpoint.parse(AppConfig.baseUrl);
      final QixingApi client = QixingApi(ep);
      await client.restore();
      endpoint = ep;
      api = client;

      // 启动只看 config 这一页的时间戳；同时确认是否存在过任意一份缓存。
      final CachedPage? cfg = await cache.read('config');
      bool any = cfg != null;
      if (!any) {
        for (final String k in PageCache.pages) {
          if (await cache.read(k) != null) {
            any = true;
            break;
          }
        }
      }
      hasCache = any;
      if (cfg != null) _applyConfig(cfg.data);

      if (cfg != null && cfg.isFresh(PageCache.ttl)) {
        // 缓存未过期：不发网络，进 App 直接展示各页缓存。
        status = BootStatus.ready;
        preloadDone = true;
      } else {
        // 缓存过期或首次安装：聚合预加载放到后台跑，开屏不干等。
        status = BootStatus.ready;
        firstLoadPending = !any;
        _startBackgroundPreload(client, hasCache: any, generation: gen);
      }
      notifyListeners();
      // 「我的」页不缓存：每次冷启动重新取用户资料。
      await refreshUser();
    } catch (e) {
      error = '$e';
      status = BootStatus.failed;
      preloadDone = true;
      firstLoadPending = false;
      notifyListeners();
    }
  }

  /// 后台跑聚合预加载：成功只写缓存，有旧缓存时不通知页面（下次打开生效）；
  /// 无缓存时 bump dataVersion，让首页结束首次加载动画、读新缓存渲染。
  void _startBackgroundPreload(
    QixingApi client, {
    required bool hasCache,
    required int generation,
  }) {
    _runBackground(client, hasCache, generation);
  }

  Future<void> _runBackground(
      QixingApi client, bool hadCache, int generation) async {
    if (!hadCache) {
      // 首次安装：不设超时、不弹重试，后台一直重试到加载成功为止。
      // 首页保持「首次加载数据…」动画，成功后才写缓存并渲染。
      // 每次请求本身给足超时余量（聚合接口一次要查全站数据，可能很慢），
      // 失败只做短暂退避继续下一轮，绝不结束任务。
      int attempt = 0;
      while (_generation == generation) {
        attempt++;
        try {
          await _runPreload(client, background: true, firstLoad: true);
          preloadError = null;
          break;
        } catch (e) {
          preloadError = '$e';
        }
        final int waitMs = (attempt < 5 ? attempt : 5) * 800;
        await Future<void>.delayed(Duration(milliseconds: waitMs));
      }
      if (_generation != generation) return;
      preloadDone = true;
      firstLoadPending = false;
      dataVersion++;
      notifyListeners();
      return;
    }
    // 有旧缓存：后台静默更新，失败就继续用旧缓存，本次会话不打扰用户。
    try {
      await _runPreload(client, background: true);
      preloadError = null;
    } catch (e) {
      preloadError = '$e';
    } finally {
      if (_generation != generation) return;
      preloadDone = true;
      firstLoadPending = false;
      notifyListeners();
    }
  }

  /// 聚合接口一次拿回全站数据，按页分别写入各自缓存。
  /// [background] = true 时跳过用户中途刷新过的页，不覆盖较新的单接口结果。
  Future<void> _runPreload(
    QixingApi client, {
    bool background = false,
    bool firstLoad = false,
  }) async {
    final ApiEnvelope env = firstLoad
        ? await client.preload(
            connect: const Duration(seconds: 30),
            timeout: const Duration(minutes: 10),
          )
        : await client.preload();
    final Map<String, dynamic> groups = asMap(env.payload);
    Map<String, dynamic> newConfig = <String, dynamic>{};
    for (final String key in PageCache.pages) {
      final dynamic v = groups[key];
      if (v is! Map) continue;
      final Map<String, dynamic> data = asMap(v);
      if (key == 'config') newConfig = data;
      if (background && cache.wasUserRefreshed(key)) continue;
      await cache.write(key, data);
    }
    // 首次加载成功后内存里还没有 startup 配置，必须立刻应用；
    // 有旧缓存的后台静默更新不动内存态，下次打开软件才生效。
    if (newConfig.isNotEmpty && (!background || firstLoad)) {
      _applyConfig(newConfig);
    }
  }

  /// config 页缓存内容：{'startup': envelope raw, 'filters': envelope raw}
  void _applyConfig(Map<String, dynamic> d) {
    startupData = asMap(d['startup']);
    final Map<String, dynamic> f = asMap(d['filters']);
    final dynamic payload = f['data'];
    filtersMeta = asMap(payload is Map ? payload : f);
  }

  /// 手动触发一次聚合预加载（例如设置里「重新同步」）。
  Future<void> preloadNow() async {
    final QixingApi? client = api;
    if (client == null) return;
    try {
      await _runPreload(client);
      preloadError = null;
      dataVersion++;
    } catch (e) {
      preloadError = '$e';
    }
    notifyListeners();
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
    await _afterAuthChange();
  }

  Future<void> signInDevice(String token) async {
    await api!.deviceLogin(token);
    await _afterAuthChange();
  }

  /// 登录态变了，startup 里的 VIP 广告屏蔽 / 未读数与身份相关：
  /// 清掉 config 缓存，下次启动自然会重新跑一次聚合预加载。
  Future<void> _afterAuthChange() async {
    await cache.clear('config');
    await AvatarCache.instance.clear();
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
    await cache.clear('config');
    await AvatarCache.instance.clear();
    authVersion++;
    notifyListeners();
  }
}
