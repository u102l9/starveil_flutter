import 'package:dio/dio.dart';
import '../config/endpoint.dart';
import 'api_paths.dart';
import 'api_response.dart';
import 'cookie_store.dart';

class QixingApi {
  QixingApi(
    this.endpoint, {
    Dio? dio,
    CookieStore? cookies,
  })  : _cookies = cookies ?? CookieStore(),
        _dio = dio ??
            Dio(BaseOptions(
              connectTimeout: const Duration(seconds: 12),
              receiveTimeout: const Duration(seconds: 20),
              sendTimeout: const Duration(seconds: 20),
              validateStatus: (_) => true,
              responseType: ResponseType.json,
              headers: const {'Accept': 'application/json'},
            )) {
    _dio.interceptors.add(CookieInterceptor(_cookies));
  }

  final ServerEndpoint endpoint;
  final Dio _dio;
  final CookieStore _cookies;

  CookieStore get cookies => _cookies;
  Dio get dio => _dio;
  Future<void> restore() => _cookies.load();
  Future<void> logout() => _cookies.clear();

  Future<ApiEnvelope> call(
    String path, {
    String method = 'GET',
    Map<String, dynamic>? query,
    dynamic data,
    bool cms = false,
    int? successCode,
    Options? options,
  }) async {
    final uri = cms ? endpoint.cms(path, query) : endpoint.plugin(path, query);
    // 与原 Kotlin 客户端一致：POST 走表单编码（PHP 端 Input 读 $_POST），
    // 而不是 JSON body；DELETE / GET 走 query。
    dynamic body = data;
    Options? opt = options;
    if ((method == 'POST' || method == 'PUT') && data is Map) {
      body = FormData.fromMap(
          data.map((k, v) => MapEntry('$k', v == null ? '' : '$v')));
      opt = (options ?? Options())
          .copyWith(contentType: 'application/x-www-form-urlencoded');
    }
    final env = await requestEnvelope(
      _dio,
      uri,
      method: method,
      data: body,
      successCode: successCode ?? (cms ? 1 : 200),
      options: opt,
    );
    env.ensureOk();
    return env;
  }

  // 启动 / 首页
  Future<ApiEnvelope> startup() => call(ApiPaths.startup);
  /// 冷启动聚合预加载：后端一次返回 config/home/browse/rank 四页数据。
  /// 单独刷新某一页时仍走上面那些单接口，不走这里。
  Future<ApiEnvelope> preload({Duration? timeout, Duration? connect}) => call(
        ApiPaths.preload,
        options: Options(
          connectTimeout: connect ?? const Duration(seconds: 8),
          receiveTimeout: timeout ?? const Duration(seconds: 10),
          sendTimeout: const Duration(seconds: 10),
        ),
      );
  Future<ApiEnvelope> category([Map<String, dynamic>? q]) =>
      call(ApiPaths.category, query: q);
  Future<ApiEnvelope> banner() => call(ApiPaths.banner);
  Future<ApiEnvelope> links() => call(ApiPaths.links);
  Future<ApiEnvelope> featured() => call(ApiPaths.featured);
  Future<ApiEnvelope> hot() => call(ApiPaths.hot);
  Future<ApiEnvelope> guess() => call(ApiPaths.guess);
  Future<ApiEnvelope> push() => call(ApiPaths.push);
  Future<ApiEnvelope> messages([Map<String, dynamic>? q]) =>
      call(ApiPaths.messages, query: q);
  Future<ApiEnvelope> messageRead(List<int> ids) =>
      call(ApiPaths.messageRead, method: 'POST', data: {'ids': ids.join(',')});
  Future<ApiEnvelope> version() => call(ApiPaths.version);

  // 影片
  Future<ApiEnvelope> vod([Map<String, dynamic>? q]) =>
      call(ApiPaths.vodList, query: q);
  Future<ApiEnvelope> vodTypes([Map<String, dynamic>? q]) =>
      call(ApiPaths.vodTypes, query: q);

  /// 片库筛选项（年份/地区/语言/剧情分类/排序），后端从 type_extend + 片库去重聚合并兜底，
  /// 不会再出现「分类页连年份、地区、语言都没有」。
  /// 筛选配置由后端按大类下发；不传分类时后端用「全部」那一组。
  Future<ApiEnvelope> vodFilters({int type = 0, String typeName = ''}) =>
      call(ApiPaths.vodFilters, query: <String, dynamic>{
        if (type > 0) 'type': type,
        if (typeName.isNotEmpty) 'type_name': typeName,
      });

  /// 播放线路配置：线路中文名 / 播放模式 / 自定义 UA / 解析接口。
  Future<ApiEnvelope> vodSources() => call(ApiPaths.vodSources);

  /// 统一取最终播放地址：后端在**服务器上**按线路配置决定 direct 还是 parse，
  /// 解析成功只把直链下发，失败返回非 200 的业务码与可读 msg 由客户端
  /// 直接显示「解析失败」。客户端不下发 mode、也不做任何直链回退：
  /// 是否解析只由后台「播放线路」配置说了算，避免旧缓存 / 分享拉起把
  /// 解析线路压成直链。
  Future<ApiEnvelope> parsePlay({
    required int vodId,
    required int sid,
    required int nid,
    String source = '',
  }) =>
      call(
        ApiPaths.vodParse,
        query: <String, dynamic>{
          'vod_id': vodId,
          'sid': sid,
          'nid': nid,
          'source': source,
        },
        // 服务器要调第三方解析接口（含重试拼法），比普通 JSON 接口慢；
        // 单独放宽到 60s，别让客户端 20s 默认超时抢先报「解析失败」。
        options: Options(
          connectTimeout: const Duration(seconds: 12),
          receiveTimeout: const Duration(seconds: 60),
          sendTimeout: const Duration(seconds: 12),
        ),
      );
  // 后端 VodController::getDetail() 读的是 vod_id；旧版只传 id，
  // 影片信息接口会拿到 404「影片不存在」。两个键一起传，兼容新旧实现。
  Future<ApiEnvelope> vodDetail(int id) =>
      call(ApiPaths.vodDetail, query: {'vod_id': id, 'id': id});
  /// 过闸门后取单集真实地址。详情里的 urls[].url 在付费墙开启时会置空，
  /// 必须由播放器开播前调这里拿，不能直接用详情里那个字段。
  Future<ApiEnvelope> playUrl(int vodId, int sid, int nid) => call(
        ApiPaths.playUrl,
        query: <String, dynamic>{'vod_id': vodId, 'sid': sid, 'nid': nid},
      );

  Future<ApiEnvelope> vodRankAll([Map<String, dynamic>? q]) =>
      call(ApiPaths.vodRankAll, query: q);
  Future<ApiEnvelope> vodRank([Map<String, dynamic>? q]) =>
      call(ApiPaths.vodRank, query: q);
  Future<ApiEnvelope> getProgress(Map<String, dynamic> q) =>
      call(ApiPaths.vodProgress, query: q);
  Future<ApiEnvelope> setProgress(Map<String, dynamic> d) =>
      call(ApiPaths.vodProgress, method: 'POST', data: d);

  // 专题 / 直播
  Future<ApiEnvelope> topicList([Map<String, dynamic>? q]) =>
      call(ApiPaths.topicList, query: q);
  Future<ApiEnvelope> topicDetail(int id) =>
      call(ApiPaths.topicDetail, query: {'topic_id': id});
  Future<ApiEnvelope> liveList([Map<String, dynamic>? q]) =>
      call(ApiPaths.liveList, query: q);

  // 账号
  Future<ApiEnvelope> login(String name, String pwd) => call(
        ApiPaths.login,
        method: 'POST',
        data: {'user_name': name, 'user_pwd': pwd},
      );
  Future<ApiEnvelope> register(Map<String, dynamic> d) =>
      call(ApiPaths.register, method: 'POST', data: d);
  Future<ApiEnvelope> registerSms(String phone) =>
      call(ApiPaths.registerSms, query: {'phone': phone});
  Future<ApiEnvelope> deviceLogin(String token) =>
      call(ApiPaths.deviceLogin, method: 'POST', data: {'token': token});
  Future<ApiEnvelope> findPassSms(String phone) =>
      call(ApiPaths.findPassSms, query: {'phone': phone});
  Future<ApiEnvelope> findPass(Map<String, dynamic> d) =>
      call(ApiPaths.findPass, method: 'POST', data: d);
  Future<ApiEnvelope> userInfo() => call(ApiPaths.userInfo);
  Future<ApiEnvelope> updateProfile(Map<String, dynamic> d) =>
      call(ApiPaths.userProfile, method: 'POST', data: d);

  // 会员 / 订单 / 任务
  Future<ApiEnvelope> groups() => call(ApiPaths.groupScores);
  Future<ApiEnvelope> order([Map<String, dynamic>? q]) =>
      call(ApiPaths.order, query: q);
  Future<ApiEnvelope> createOrder(Map<String, dynamic> d) =>
      call(ApiPaths.order, method: 'POST', data: d);
  Future<ApiEnvelope> payTip() => call(ApiPaths.payTip);
  Future<ApiEnvelope> goldTip() => call(ApiPaths.goldTip);
  Future<ApiEnvelope> goldWithdraw(Map<String, dynamic> d) =>
      call(ApiPaths.goldWithdraw, method: 'POST', data: d);
  Future<ApiEnvelope> upgradeGroup(Map<String, dynamic> d) =>
      call(ApiPaths.upgradeGroup, method: 'POST', data: d);
  Future<ApiEnvelope> buyCard(String cardNo, String pwd) => call(
        ApiPaths.buyCard,
        method: 'POST',
        data: {'card_no': cardNo, 'card_pwd': pwd},
      );
  Future<ApiEnvelope> task([Map<String, dynamic>? q]) =>
      call(ApiPaths.taskList, query: q);
  Future<ApiEnvelope> claimTask(Map<String, dynamic> d) =>
      call(ApiPaths.taskList, method: 'POST', data: d);
  Future<ApiEnvelope> sign() => call(ApiPaths.sign);
  Future<ApiEnvelope> doSign() =>
      call(ApiPaths.sign, method: 'POST', data: <String, dynamic>{});
  Future<ApiEnvelope> shareInfo() => call(ApiPaths.shareInfo);
  Future<ApiEnvelope> shareScore() =>
      call(ApiPaths.shareScore, method: 'POST', data: <String, dynamic>{});

  // 观影 / 收藏 / 试看 / 购买
  Future<ApiEnvelope> progressList() => call(ApiPaths.videoProgressList);
  Future<ApiEnvelope> favs([Map<String, dynamic>? q]) =>
      call(ApiPaths.favs, query: q);
  Future<ApiEnvelope> addUlog(Map<String, dynamic> d) =>
      call(ApiPaths.ulog, method: 'POST', data: d);
  Future<ApiEnvelope> delUlog(Map<String, dynamic> d) =>
      call(ApiPaths.ulog, method: 'DELETE', query: d);
  Future<ApiEnvelope> favCheck(int vodId) => call(
        ApiPaths.favCheck,
        query: <String, dynamic>{'vod_id': vodId},
      );
  Future<ApiEnvelope> delVlog(Map<String, dynamic> d) =>
      call(ApiPaths.delVlog, method: 'DELETE', query: d);
  Future<ApiEnvelope> trySee(int vodId, int episode) => call(
        ApiPaths.checkVodTrySee,
        query: {'vod_id': vodId, 'episode_number': episode},
      );
  Future<ApiEnvelope> viewSeconds(Map<String, dynamic> d) =>
      call(ApiPaths.viewSeconds, method: 'POST', data: d);
  Future<ApiEnvelope> buyPopedom(Map<String, dynamic> d) =>
      call(ApiPaths.buyPopedom, method: 'POST', data: d);

  // 社区
  Future<ApiEnvelope> comment([Map<String, dynamic>? q]) =>
      call(ApiPaths.comment, query: q);
  Future<ApiEnvelope> postComment(Map<String, dynamic> d) =>
      call(ApiPaths.comment, method: 'POST', data: d);
  Future<ApiEnvelope> feedback(Map<String, dynamic> d) =>
      call(ApiPaths.feedback, method: 'POST', data: d);
  Future<ApiEnvelope> feedbackList([Map<String, dynamic>? q]) =>
      call(ApiPaths.feedback, query: q);
  Future<ApiEnvelope> urge(Map<String, dynamic> d) =>
      call(ApiPaths.gbookUrge, method: 'POST', data: d);
  Future<ApiEnvelope> urgeList([Map<String, dynamic>? q]) =>
      call(ApiPaths.gbookUrge, query: q);
  Future<ApiEnvelope> watchConfig() => call(ApiPaths.watchConfig);
  Future<ApiEnvelope> watchPing() => call(ApiPaths.watchPing);
  /// 重新加入房间时主动拉完整房间信息（聊天历史 / 成员 / 媒体 / 锚点）。
  Future<ApiEnvelope> watchHistory(String code) => call(
        ApiPaths.watchHistory,
        query: <String, dynamic>{'code': code.trim().toUpperCase()},
      );
  /// 一次请求同时提交待发消息（msgs 为 JSON 字符串）并拉回 since 之后的事件。
  Future<ApiEnvelope> watchRoom(Map<String, dynamic> d) =>
      call(ApiPaths.watchRoom, method: 'POST', data: d);

  // 激励视频（仅手机端）
  Future<ApiEnvelope> adSession(int vodId, int episode) => call(
        ApiPaths.adSession,
        method: 'POST',
        data: {'vod_id': vodId, 'episode_number': episode},
      );
  Future<ApiEnvelope> adProgress(String token, int position) => call(
        ApiPaths.adProgress,
        method: 'POST',
        data: {'token': token, 'position': position},
      );
  Future<ApiEnvelope> adComplete(String token) => call(
        ApiPaths.adComplete,
        method: 'POST',
        data: {'token': token},
      );
  Future<ApiEnvelope> shortPlayUnlock(Map<String, dynamic> d) =>
      call(ApiPaths.shortPlayUnlock, method: 'POST', data: d);

  // 弹幕（CMS 原生，成功码 1）
  Future<ApiEnvelope> danmakuList(int vodId, int sid, int nid) => call(
        ApiPaths.cmsDanmakuList,
        cms: true,
        query: {'vod_id': vodId, 'sid': sid, 'nid': nid, 'limit': 500},
      );
  Future<ApiEnvelope> danmakuSend(Map<String, dynamic> d) =>
      call(ApiPaths.cmsDanmakuSend, cms: true, method: 'POST', data: d);

  // H5 支付页地址（交给系统浏览器）
  Uri payPage(Map<String, dynamic> q) => endpoint.plugin(ApiPaths.pay, q);
}
