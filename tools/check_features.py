#!/usr/bin/env python3
"""功能一致性自检：语音已移除 / 房间历史 / 签到 / 返回 / 播放器 / 线路排序。

不需要 Flutter / PHP SDK，几秒内跑完；CI 在打包前两端强制执行。
"""
# Windows runner 的 Python stdout 默认 cp1252：中文 print 会 UnicodeEncodeError。
import sys as _sys
try:
    _sys.stdout.reconfigure(encoding='utf-8', errors='replace')
    _sys.stderr.reconfigure(encoding='utf-8', errors='replace')
except Exception:
    pass

import pathlib
import sys

ROOT = pathlib.Path(__file__).resolve().parents[1]
r = lambda p: (ROOT / p).read_text(encoding='utf-8')
errors = []


def ck(cond, name):
    if not cond:
        errors.append(name)


pub = r('pubspec.yaml')
client = r('lib/features/watch_together/room_client.dart')
hub = r('lib/features/watch_together/watch_hub_page.dart')
room = r('lib/features/watch_together/watch_room_page.dart')
rp = r('lib/features/watch_together/room_player.dart')
pp = r('lib/features/player_page.dart')
prefs = r('lib/core/config/app_prefs.dart')
paths = r('lib/core/network/api_paths.dart')
api = r('lib/core/network/api_client.dart')
app = r('lib/app.dart')
settings = r('lib/features/settings_page.dart')
user = r('lib/features/user_page.dart')
vl = r('lib/shared/video_loading.dart')
ci = r('.github/workflows/build.yml')
store = r('server/qxysapi/src/Watch/RoomStore.php')
wc = r('server/qxysapi/src/Controller/WatchController.php')
kernel = r('server/qxysapi/src/Kernel.php')
cfg = r('server/qxysapi/src/Support/PlaySourceConfig.php')
vods = r('server/qxysapi/src/Repo/Vods.php')
admin = r('server/qxysapi/src/Admin/Page/PlaySourcesPage.php')

# ① 语音交流整体移除（真机首次权限会 native crash）
ck('flutter_webrtc' not in pub, 'pubspec 仍残留 flutter_webrtc 依赖')
ck(not (ROOT / 'lib/features/watch_together/voice.dart').exists(),
   'voice.dart 仍存在（语音桥接没删干净）')
ck(not (ROOT / 'lib/features/watch_together/voice_webrtc.dart').exists(),
   'voice_webrtc.dart 仍存在')
ck('getUserMedia' not in client and 'getUserMedia' not in room,
   '房间代码仍采集麦克风')
ck('RECORD_AUDIO' not in r('ci/android/app/src/main/AndroidManifest.xml'),
   'AndroidManifest 仍申请麦克风权限')
for gone in ('ci/patch_webrtc.py', 'tools/voice_toggle.py',
             'tools/voice_signaling_test.py', 'tools/test_webrtc_patch.py',
             'optional/voice_webrtc.dart'):
    ck(not (ROOT / gone).exists(), f'语音残留文件没删：{gone}')
ck('patch_webrtc' not in ci and 'voice_toggle' not in ci,
   'CI 仍编译 / 降级 WebRTC 原生库')

# ② 房间消息：房主 close 前一直保留，重新加入加载完整房间信息
ck('public function history(' in store, 'RoomStore 缺只读 history()')
ck("'history' => self::historyOf($state)" in store,
   'history() 没有下发完整聊天历史')
ck('public function getHistory()' in wc, 'WatchController 缺 getHistory')
ck("'getHistory'" in kernel, 'Kernel 路由没注册 getHistory')
ck('watchHistory' in paths and 'watchHistory(String code)' in api,
   '客户端没接 v1.watch/history')
ck('_loadRemoteHistory()' in client, '进房没有主动拉完整房间信息')
ck('_restoreLocalNotes(' in client and '_persistNotes()' in client,
   '缺本地消息缓存兜底')
ck('roomNotes' in prefs and 'clearRoomNotes' in prefs,
   'AppPrefs 缺按房间码的本地缓存')
ck('AppPrefs.clearRoomNotes(c)' in client, 'closeRoom 没清本地消息缓存')
ck("if (t == 'left' && status != WatchStatus.inRoom) return;" in client,
   'left 回执又把消息清空了')
ck('已退出页面，房间与消息仍保留' in client,
   '主动离开没有保留房间数据')
ck('if (v is! List || v.isEmpty) return;' in client,
   '空 history 会把本地缓存冲掉（旧后端会白屏）')
ck("_codeCtrl.text = last" in hub, '一起看入口没回填上次房间码')
ck('RoomVideoPane(' in room and 'Expanded(child: _messageList())' in room,
   '房间页视频在上 / 消息在下的布局被改了')

# ③ 签到任务页不再是空壳
ck("path: '/task'" in app, '没有 /task 路由')
ck("route: '/task'" in user, '我的页签到入口没指向真实页面')
ck('class TaskPage' in r('lib/features/task_page.dart'), '缺签到任务页')
tp = r('lib/features/task_page.dart')
for needle in ('api.sign()', '.doSign()', 'api.task()',
               'claimTask(', "'立即签到'", "'领取'"):
    ck(needle in tp, f'签到页缺功能：{needle}')

# ④ 桌面 / 手机都能返回
ck('LogicalKeyboardKey.escape' in app, 'EXE 没有 Escape 返回')
ck('_router.canPop()' in app, 'Escape 没有走路由 pop')
ck('Navigator.of(context).maybePop()' in settings, '设置页没有可见返回键')
ck('showBack: true' in tp and 'showBack: true' in pp,
   '签到页 / 播放页缺返回键')

# ⑤ 播放器：单击显隐 / 双击暂停 / 自动隐藏 / 后台恢复 / 进度
for f, label in ((pp, '播放页'), (rp, '房间页')):
    ck('onDoubleTap:' in f, f'{label}播放器没有双击手势')
    ck('didChangeAppLifecycleState' in f, f'{label}缺前后台生命周期处理')
    ck('ValueKey<int>(_surfaceEpoch)' in f or 'ValueKey<int>(surfaceEpoch)' in f,
       f'{label}后台回来没有重建视频纹理')
ck('_toggleControls' in pp and '_resetHideTimer' in pp,
   '播放页缺「单击显隐 + 4 秒自动隐藏」')
ck('if (_controlsVisible)' in pp, '播放页控件没有按状态隐藏')
ck('_togglePlay()' in pp and '_togglePlay' in rp,
   '双击播放/暂停没接上')
ck('_reportProgress()' in pp, '缺观看进度上报')
ck("'position': pos < 0 ? 0 : pos" in pp,
   '观看历史上报的不是影片内真实位置')
ck('Duration(seconds: 10)' in pp,
   '进度上报周期还是 30 秒（短看退出记不上）')
ck('_restoreProgress(r.progressSec)' in pp and 'progress_sec' in pp,
   '不会从起播响应带回的进度继续播放（或又变回单独请求）')
ck('看到 $mm:$ss' in r('lib/features/my_library_page.dart'),
   '观看历史列表没展示进度')

# ⑥ 后端播放源名称映射排序
ck("'sort' =>" in cfg and 'uasort($out' in cfg,
   '播放源配置缺排序字段 / 全表排序')
ck('guessSortFromName' in cfg, '线路1/2/3 没按名称数字自动推断顺序')
ck('public static function autoSort()' in cfg, '缺一键自动排序')
ck("'auto_sort'" in admin, '后台播放线路页缺自动排序入口')
ck("'source_sort'" in vods and 'usort($sources' in vods,
   '详情接口没有按排序值下发线路')
ck('preg_match' in vods and "source_name" in vods,
   '详情接口缺名称数字兜底排序')

# ⑦ 加载动画与协议回归
ck('class VideoLoadingOverlay' in vl and 'class VideoLoadWatcher' in vl,
   '缺加载动画组件')
ck("'time': t," in client and "'t': 'anchor'," in client,
   '锚点字段又撞名了')
ck('WatchMode.http' in client and 'WatchMode.websocket' in client,
   '双通道丢失')
ck('tools/check_features.py' in ci, 'CI 未跑本自检')

# ⑧ 播放器水平滑动前进/后退 + 死控件清理（三处统一）
ck((ROOT / 'lib/shared/player_seek_gesture.dart').exists(),
   '缺共用手势层 player_seek_gesture.dart')
for f, label in ((pp, '播放页'), (rp, '房间页')):
    ck('PlayerSeekGesture(' in f, f'{label}没接入滑动 seek 手势层')
    ck('onSeek:' in f and 'void _seekTo(Duration target)' in f,
       f'{label}缺松手统一跳转')
    ck('onDoubleTap:' in f, f'{label}双击播放/暂停被改没了')
    for dead in ('NativeBridge.cast', 'onCast:', 'tv_outlined',
                 'cast_rounded', 'battery_full', '点我发送弹幕',
                 '暂不支持下载', 'Icons.download_outlined'):
        ck(dead not in f, f'{label}仍残留没用的控件：{dead}')

# ⑨ 桌面宽屏布局 / 一起看保活 / 房主进度权限
resp = r('lib/shared/responsive.dart')
host = r('lib/features/watch_together/room_player_host.dart')
wrp = r('lib/features/watch_together/watch_room_page.dart')
wss = r('server/qxysapi/ws/room_server.php')
ck('isWideDesktop' in pp and '_desktopSide()' in pp,
   '独立播放页缺桌面右侧信息栏')
ck('isWideDesktop' in wrp and 'RoomPaneLayout.fill' in wrp,
   '一起看房间页缺桌面左侧大画面布局')
ck('isWideDesktop' in resp and 'desktopLeftWidth' in resp and
   'desktopRoomSideWidth' in resp, '缺宽屏判定 / 左右宽度工具')
ck('class RoomPlayerHost' in host and 'isCurrent(String key)' in host and
   'void release()' in host, '缺一起看播放器跨页面保活宿主')
ck('RoomPlayerHost.instance.player' in rp and
   '_player.dispose()' not in rp, '房间页仍在销毁 Player（重进会从头播）')
ck(rp.count('Positioned.fill(child: _videoLayer(origin, poster))') == 2,
   '全屏 / 桌面 fill 的视频没有铺满容器（仍只露一角）')
ck('bool allowSeek = true' in client and 'setSeekPermission' in client and
   'permission_changed' in client, '客户端缺房主进度权限')
ck('set_permission' in store and 'permission_changed' in store and
   'set_permission' in wss and 'permission_changed' in wss,
   'HTTP / WS 双通道缺进度权限同步')
ck('SwitchListTile(' in wrp and 'Widget _permissionBar' in wrp,
   '房间页缺房主进度权限开关')
ck('onChanged: _canSeek' in rp, '锁定时进度条仍可拖动')

# ⑧ 首次加载 / 双端开屏 / 视频预加载 回归
splash_src = r('lib/features/splash_page.dart')
vp_src = r('lib/shared/video_preload.dart')
state_src = r('lib/state/app_state.dart')
ck('splash_windows.png' in splash_src and 'Capabilities.isWindows' in splash_src,
   'Windows exe 开屏没用按安卓视觉重排的横版图')
ck('while (_generation == generation)' in state_src and
   'firstLoad: true' in state_src and
   'Duration(minutes: 10)' in state_src,
   '首次加载不再超时弹重试（应无限重试直到成功）')
ck('bufferSize: 96 * 1024 * 1024' in vp_src and 'play: true' in vp_src,
   '视频预加载：mpv 大 cache + 进页即播')
ck('resolveNextEpisodeUrl' not in vp_src,
   '详情页专属的下一集预解析未随详情页一起删掉')
ck('videoPlayerConfiguration' in pp, '播放页未接入预加载配置')
ctl = r('lib/shared/player_controls.dart')
ck('controls: (state) => const SizedBox.shrink()' in pp and
   'InlineControls(' in pp and 'FullControls(' in pp and
   'class InlineControls' in ctl,
   '播放器控件没恢复成原来那套覆盖式控件（或 SDK 默认控件没关）')
ck('SeekRow(' in ctl and 'onFullscreen' in ctl,
   '播放控件缺进度条 / 全屏入口')
ck('Brand.surfaceContainerLow' not in ctl and '_Ctrl(' not in pp,
   '播放器下面仍残留不透明工具栏')

# ⑧b 详情页整体移除 / 后台「播放解析」卡片移除 回归
ck(not (ROOT / 'lib/features/detail_page.dart').exists() and
   'DetailPage' not in app and "path: '/detail/:id'" not in app,
   '详情页文件或路由仍存在')
ck('context.push(\'/detail' not in r('lib/features/home_page.dart') and
   'context.push(\'/detail' not in r('lib/features/browse_page.dart') and
   'context.push(\'/detail' not in r('lib/features/my_library_page.dart') and
   "path: '/detail" not in app,
   '仍有页面跳转到详情页')
ck("static const String detail" not in r('lib/core/share/share_code.dart') and
   "ShareTarget.detail" not in r('lib/shared/share_sheet.dart'),
   '分享码 / 面板里仍保留详情页目标')
ck("path: '/player'" in app and 'PlayerEntry' in r('lib/core/navigation/player_entry.dart'),
   '播放页统一入口缺失')
ck('MediaDetail(' in pp and
   r('lib/shared/media_detail.dart').count('_sectionTitle(') >= 2 and
   'lib/shared/media_detail.dart' in (ROOT / 'tools/overlay_manifest.txt').read_text(encoding='utf-8'),
   '播放器下面的详情区没加回来（信息卡 / 播放源 / 选集 / 猜你喜欢 / 评论）')
md_src = r('lib/shared/media_detail.dart')
ck('const TextStyle(' not in md_src.split('color: Brand')[0].split('fontSize: 13')[0][-200:] or
   'const TextStyle(\n' not in md_src,
   '详情区仍可能在 const TextStyle 里放非常量 Brand 颜色')
ck('showMediaPicker' not in pp and '_openPicker' not in pp,
   '详情区不该是弹窗，必须常驻在播放页里')
ck("_sectionTitle('播放源'" in r('lib/shared/media_detail.dart') and
   "_sectionTitle('选集'" in r('lib/shared/media_detail.dart') and
   "_sectionTitle('猜你喜欢'" in r('lib/shared/media_detail.dart') and
   "_TabCell('评论', 1)" in r('lib/shared/media_detail.dart'),
   '详情区缺播放源 / 选集 / 猜你喜欢 / 评论')
settings_page = r('server/qxysapi/src/Admin/Page/SettingsPage.php')
ck('playerCard' not in settings_page and 'save_player' not in settings_page and
   'savePlayer' not in r('server/qxysapi/src/Admin/Page/SettingsSave.php'),
   '运营设置里仍残留「播放解析」卡片 / 保存逻辑')
ck('save_global' in r('server/qxysapi/src/Admin/Page/PlaySourcesPage.php') and
   'parse_api[]' in r('server/qxysapi/src/Admin/Page/PlaySourcesPage.php'),
   '解析接口应只保留在「内容 → 播放线路」里')

# ⑨ 服务端解析 / 分享口令 / 二维码 / 外部拉起 回归
parser_php = r('server/qxysapi/src/Service/Parser.php')
vc_php = r('server/qxysapi/src/Controller/VodController.php')
psc = r('server/qxysapi/src/Support/PlaySourceConfig.php')
ac = r('lib/core/network/api_client.dart')
rp = r('lib/features/watch_together/room_player.dart')
wf = r('.github/workflows/build.yml')
mf = r('ci/android/app/src/main/AndroidManifest.xml')
kt = r('ci/android/app/src/main/kotlin/com/qxys/fs/MainActivity.kt')
sc = r('lib/core/share/share_code.dart')
sn = r('lib/core/share/share_navigator.dart')
ss = r('lib/shared/share_sheet.dart')
cmd = r('lib/features/command_page.dart')
scan = r('lib/features/scan_page.dart')
ck('looksLikeUrl' in parser_php and 'pickUrl' in parser_php,
   '解析接口未兼容纯文本直链 / 多结构 JSON')
# 主用接口模板 `...?key=xxx&url=`：参数位已留好，后面直接跟原始地址。
# 旧版一律再补 &url=，实际请求 url=&url=xxx，解析站拿到空地址。
ck("preg_match('/[?&]url=$/i'" in parser_php and 'twoWays' in parser_php,
   '接口模板未识别已留好的 url= 位 / 不是原样拼接优先')
ck('MAX_TOTAL' in parser_php and 'microtime(true)' in parser_php,
   '服务端解析缺总时长预算（失败时会拖爆客户端超时）')
ck('receiveTimeout: const Duration(seconds: 60)' in ac,
   '客户端未给解析接口单独放宽超时')
# 口径：code=200 且 url 非空即成功，url 就是直链（不强求扩展名）。
ck("$v === ''" in parser_php and 'strlen($v) > 2048' in parser_php,
   'JSON 直链判定仍强制 looksLikeUrl（会误拒无扩展名直链）')
ck('extractUrl' in parser_php and "preg_match('#^(https?:)?//#i'" in parser_php,
   '半 JSON 脏前缀未抽干净 / 纯文本判定仍按中间 .m3u8 模糊命中')
# 服务器解析、成功只回直链、失败直接判解析失败，任何一端都不许回退原始地址。
ck("Json::fail(502, '解析失败：' . $result['msg'])" in vc_php and
   "'parse_error'" not in vc_php,
   '后端解析失败未直接判失败 / 仍下发原始直链')
ck('Parser::resolve($api, $url, $ua)' in vc_php and
   "'url' => $result['url']" in vc_php,
   '后端未在服务器上执行解析并只下发解析出的直链')
# 服务器单权威：客户端不下发 mode，后端也不读客户端 mode（旧版把缓存 /
# 分享拉起里的 direct 当权威，配置成解析的线路就被压成直链，解析接口
# 根本没被调用，于是「服务器测试能拿到直链、软件还是获取失败」）。
ck("$requested" not in vc_php and 'PlaySourceConfig::resolveSource' in vc_php,
   '后端仍让客户端 mode 覆盖线路配置 / 未按 sid 反查线路')
ck("'mode': mode" not in ac and 'mode: widget.mode' not in pp,
   '客户端仍在下发 mode 覆盖后台解析线路配置')
ck("Json::fail(502, '解析失败：' . $result['msg'])" in vc_php,
   '后端解析失败未把可读原因下发客户端')
ck('function resolveSource(' in psc and 'vod_play_from' in psc,
   '线路匹配缺按 sid 从片库反查（source 传空/中文名就会漏配解析接口）')
ck('api.playUrl' not in rp and '解析失败' in rp,
   '一起看房间解析失败仍回退 playUrl 直链')
# 解析接口绝不进前端 / 详情不给播放地址 / 起播才给最终地址
ck("'global_parse_api'" not in r('server/qxysapi/src/Service/Startup.php') and
   "'global_parse_api'" not in vc_php and
   "'parse_api'" not in r('server/qxysapi/src/Support/PlaySourceConfig.php').split('public static function payload')[1].split('}')[0],
   'startup / sources / 线路表仍在下发解析接口')
ck("'source_parse_api'" not in r('server/qxysapi/src/Repo/Vods.php') and
   "'player_info' => [" not in r('server/qxysapi/src/Repo/Vods.php').split('private function playSources')[1],
   '影片详情仍在下发解析接口 / 播放器配置')
ck("'url' => (string)$episode['url']" not in r('server/qxysapi/src/Repo/Vods.php').split('private function playSources')[1],
   '影片详情仍在下发 urls[].url 播放地址')
ck('globalParseApi' not in r('lib/core/config/play_source.dart') and
   'parseApi' not in r('lib/models/entities.dart') and
   'parse_api' not in r('lib/features/watch_together/watch_hub_page.dart'),
   '客户端仍保留解析接口字段')
ck('viewProgress(' in vc_php and "'progress_sec' => $progress" in vc_php,
   '起播响应没合并观看进度（客户端会多一次 videoProgress 请求）')
ck('getProgress(' not in pp and 'videoProgress' not in pp,
   '播放页仍在单独请求观看进度')
ck('api.guess()' not in r('lib/shared/media_detail.dart') and
   "_loadGuessFromCache" in r('lib/shared/media_detail.dart'),
   '详情区仍单独请求 guess（抓包里 2.9s 的慢接口）')
ck('if (index == 1) _loadComments()' in r('lib/shared/media_detail.dart'),
   '评论接口没做成切标签懒加载')
ck('Timer.periodic(const Duration(seconds: 10)' in pp and
   'Timer(const Duration(seconds: 3)' not in pp and
   'if (pos <= 0) return;' in pp,
   '仍在发 3 秒后空上报 / 未过滤 position=0 的空请求')
ck('class _ClockText' in r('lib/shared/player_controls.dart') and
   "label: '播放源'" in r('lib/shared/player_controls.dart') and
   "label: '选集'" in r('lib/shared/player_controls.dart') and
   "label: '90'" not in r('lib/shared/player_controls.dart'),
   '全屏控件没换成实时时钟 / 播放源与选集没拆成两个按钮')

ck('tools/test_parser.py' in wf,
   'CI 未接入服务器解析链路真实回归')
tp = r('tools/test_parser.py')
ck("'/api/?key=1d25f973fc6edd7805fd4&url='" in tp and
   "p.count('url=') == 1" in tp and 'PLAIN_DIRECT' in tp,
   '回归未覆盖真实接口模板 / 无扩展名直链 / 不重复补 url 参数')
ck("'/halfjson'" in tp and 'DIRTY_DIRECT' in tp,
   '回归未覆盖抓包里那种带 url": " 前缀的半 JSON 响应')
ck("'/bad_with_url'" in tp,
   '回归未覆盖 code!=200 即使带 url 也不算成功')
ck('解析失败' in pp and 'api.playUrl' not in pp and
   'widget.url.trim()' not in pp,
   '播放页解析失败仍回退 playUrl / 原始直链')
ck('api.playUrl' not in vp_src and 'parsePlay' not in vp_src,
   '视频预加载层不该再取播放地址（服务端解析只在播放页发生）')
ck('解析失败' in pp and '_neutral' not in pp,
   '播放页未直接显示解析失败 / 仍把原因中性化')
ck('android:scheme="qxys"' in mf and 'share.html' in mf,
   '安卓 manifest 缺深链 / 二维码链接过滤器')
ck('consumeIntentLink' in kt and 'sharePng' in kt and 'onNewIntent' in kt,
   '原生桥缺 intent 链接读取或海报系统分享')
ck('base64UrlEncode' in sc and 'QXYS1.' in sc and
   'qxysLink' in sc and 'webLink' in sc and 'fromText' in sc,
   '分享码加密 / 三类入口链接 / 文本识别不全')
ck('captureExternal' in sn and 'consumeIntentLink' in sn and
   "path: '/command'" in app and "path: '/scan'" in app,
   '外部拉起 / 口令页与扫码页路由不全')
ck('Clipboard.getData' not in sn and 'Clipboard.getData' not in cmd and
   '_readClipboard' not in cmd and '软件不会自动读取剪贴板' in cmd,
   '口令仍在自动读剪贴板（应只能手动粘贴）')
ck('Clipboard.setData' in sn, '复制分享口令的写入能力被误删')
ck('QrImageView' in ss and 'poster_landscape.png' in ss and
   'poster_portrait.png' in ss and 'showPosterPreview' in ss,
   '海报二维码 / 横竖专用底图 / 导出分享不全')
ck('PosterOrientation' in ss and 'clipText' in ss and
   'size: 150' in ss and 'pixelRatio: 2.0' in ss,
   '海报版式自选 / 详情截断 / 大二维码与高清导出不全')
ck('_savePng' in ss and 'Platform.resolvedExecutable' in ss and
   '海报分享' in ss and '.write_test' in ss,
   'exe 海报未保存到安装目录独立文件夹（含只读回退探测）')
ck('analyzeImage' in scan and 'pickImagePath' in sn and
   'pickImagePath' in kt and 'onActivityResult' in kt,
   '相册选图扫码链路不全')
ck("title: '口令'" in cmd and "title: '口令'" in user,
   '我的页口令入口缺失')
ck('MobileScanner(' in scan and 'ShareNavigator.openText' in scan,
   '软件内扫码进入房间缺失')
ck('qxys://open?c=' in r('server/share.html'),
   '介绍页缺拉起 App 按钮')
ck('showQr: true' in r('lib/features/watch_together/watch_room_page.dart'),
   '一起看房间缺二维码邀请')
ck('_openShare()' in pp, '播放页分享面板入口缺失')

print(f'功能自检｜硬问题 {len(errors)}')
for e in errors[:30]:
    print('  FAIL ', e)
if errors:
    sys.exit(1)
print('  PASS  语音移除 / 房间历史 / 签到 / 返回 / 播放器 / 线路排序 全部通过')
