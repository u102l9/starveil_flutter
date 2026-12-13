/// 与 server/qxysapi/src/Kernel.php 的 ROUTES 一一对应。
/// 点号（v1.main/startup）是后端 action 反射分发的一部分，不能改成 /v1/main。
class ApiPaths {
  static const prefix = 'icciu_api.php/';

  // 启动与配置
  static const startup = 'v1.main/startup';
  /// 冷启动预加载：一次拿回各页数据（与单页刷新用的单接口不同）。
  static const preload = 'v1.main/preload';
  static const category = 'v1.main/category';
  static const banner = 'v1.main/banner';
  static const links = 'v1.main/links';
  static const featured = 'v1.main/featured';
  static const hot = 'v1.main/hot';
  static const guess = 'v1.main/guess';
  static const push = 'v1.main/push';
  static const messages = 'v1.main/messages';
  static const messageRead = 'v1.main/messageRead';
  static const version = 'v1.main/version';

  // 影片
  static const vodList = 'v1.vod';
  static const vodTypes = 'v1.vod/types';
  static const vodFilters = 'v1.vod/filters';
  static const vodSources = 'v1.vod/sources';
  static const vodDetail = 'v1.vod/detail';
  static const playUrl = 'v1.vod/playUrl';
  static const vodParse = 'v1.vod/parse';
  static const vodRankAll = 'v1.vod/vodPhbAll';
  static const vodRank = 'v1.vod/vodphb';
  static const vodProgress = 'v1.vod/videoProgress';

  // 专题 / 直播
  static const topicList = 'v1.topic/topicList';
  static const topicDetail = 'v1.topic/topicDetail';
  static const liveList = 'v1.zhibo';

  // 账号
  static const login = 'v1.auth/login';
  static const register = 'v1.auth/register';
  static const registerSms = 'v1.auth/registerSms';
  static const deviceLogin = 'v1.auth/deviceLogin';
  static const findPassSms = 'v1.auth/findpasssms';
  static const findPass = 'v1.auth/findpass';

  // 用户
  static const sign = 'v1.user/sign';
  static const userInfo = 'v1.user/detail';
  static const userProfile = 'v1.user/index';
  static const userAvatar = 'v1.upload/user';
  static const withdrawQrcode = 'v1.upload/withdraw';

  // 会员 / 金币
  static const buyCard = 'v1.user/buy';
  static const upgradeGroup = 'v1.user/group';
  static const groupScores = 'v1.user/groups';
  static const order = 'v1.user/order';
  static const pay = 'v1.user/pay';
  static const payTip = 'v1.user/payTip';
  static const goldTip = 'v1.user/goldTip';
  static const goldWithdraw = 'v1.user/goldWithdrawApply';
  static const taskList = 'v1.user/task';
  static const shareScore = 'v1.user/shareScore';
  static const shareInfo = 'v1.user/shareInfo';

  // 观影 / 收藏 / 试看
  static const viewSeconds = 'v1.user/viewSeconds';
  static const videoProgressList = 'v1.user/videoProgressList';
  static const favs = 'v1.user/favs';
  static const favCheck = 'v1.user/favCheck';
  static const ulog = 'v1.user/ulog';
  static const delVlog = 'v1.user/vlog';
  static const checkVodTrySee = 'v1.user/checkVodTrySee';
  static const buyPopedom = 'v1.user/buypopedom';

  // 社区
  static const comment = 'v1.comment';
  static const feedback = 'v1.gbook';
  static const gbookUrge = 'v1.gbook/urge';

  // 一起看：WS 优先，连不上自动降级到 HTTP 兼容房间
  static const watchConfig = 'v1.watch/config';
  static const watchRoom = 'v1.watch/room';
  static const watchHistory = 'v1.watch/history';
  static const watchPing = 'v1.watch/ping';

  // 激励视频
  static const adSession = 'v1.ad/session';
  static const adProgress = 'v1.ad/progress';
  static const adComplete = 'v1.ad/complete';

  // 短剧 / 弹幕（CMS）
  static const shortPlayUnlock = 'v1.shortplay/unlock';
  static const cmsDanmakuList = 'danmaku/get_list';
  static const cmsDanmakuSend = 'danmaku/send';

  static const List<String> all = <String>[
    startup, preload, category, banner, links, featured, hot, guess, push, messages,
    messageRead, version, vodList, vodTypes, vodFilters, vodSources, vodDetail,
    vodRankAll, vodRank, playUrl, vodParse, vodProgress, topicList, topicDetail,
    liveList, login, register, registerSms, deviceLogin, findPassSms, findPass,
    sign, userInfo, userProfile, userAvatar, withdrawQrcode, buyCard,
    upgradeGroup, groupScores, order, pay, payTip, goldTip, goldWithdraw,
    taskList, shareScore, shareInfo, viewSeconds, videoProgressList, favs,
    favCheck, ulog, delVlog, checkVodTrySee, buyPopedom, comment, feedback, gbookUrge,
    watchConfig, watchRoom, watchHistory, watchPing, adSession,
    adProgress, adComplete, shortPlayUnlock,
  ];
}
