# 播放解析、分享口令、二维码与外部拉起

## 一、服务端解析契约

链路：后台「播放线路」给某条线路配 `mode=parse` + `parse_api`（线路专用），
或配「全局解析接口」；客户端开播前调
`v1.vod/parse?vod_id&sid&nid&source`，**后端在服务器上**按 `source` 查线路、
过按集闸门、拿原始地址，再调解析接口换可播地址。

- **服务器单权威**：是否解析、用哪个解析接口，只由后台「播放线路」的实时
  配置决定；客户端不下发 `mode`，后端也忽略任何 `mode` 入参。旧版让客户端
  `mode` 覆盖配置，24h 缓存 / 分享拉起 / 房间广播里的 `direct` 会把解析线路
  压成直链，解析接口根本没被调用——「服务器测试能拿到直链、软件还是失败」
  多数就是这里。`PlaySourceConfig::resolveSource()` 还会按 `vod_id + sid` 从
  片库 `vod_play_from` 反查真实线路 key，客户端传空 / 中文名也能命中配置。
- 解析接口模板：主用形态是**参数位已经留好**，例如
  `https://jx.fupi.top/api/?key=1d25f973fc6edd7805fd4&url=`，
  后面直接跟需要解析的原始链接。也兼容 `{url}` 占位（原样替换）和
  `...?key=xxx` 没写 url 参数（自动补 `?url=` / `&url=`）两种形态。
  一律**原样拼接优先**，urlencode 只在原地址含中文 / 空格、curl 拒绝
  原样 URL 时兜底。旧版不管接口是否已留 `url=` 都再补一次参数名，
  请求变成 `...&url=&url=xxx`，解析站只拿到空地址——这是「服务器测试
  正常、App 里一直解析失败」的直接原因。
- 解析接口响应约定：`{"code":200,"url":"直链","msg":"解析成功"}`
  只是示例；**判定口径是 code=200 且 url 非空即解析成功，url 就是直链**。
  不强求以 http 开头或带 m3u8/mp4 扩展名（真实直链常是 `/play/xxx`
  这类无扩展名路径），也不强求 msg 内容。code!=200 即使带 url 也判失败。
- 成功：后端只把**解析出的直链**（`url` + 线路 UA）下发给客户端；
  解析接口地址、原始地址都留在后端，不暴露给客户端。
- 失败：`Json::fail(502, '解析失败：<原因>')` 业务响应，客户端直接显示
  「解析失败」并给重试入口；**不回退原始地址**、不调 `v1.vod/playUrl`
  试直链，播放页 / 一起看房间两处一致。
  服务端所有拼法/UA 尝试有 40s 总预算，客户端把 `v1.vod/parse` 单独
  放宽到 60s 接收超时，不会让客户端先超时误报失败。
  失败原因带上接口的具体回应（code!=200 的 msg、空内容、非 JSON、请求失败），
  完整请求明细（接口地址 / 请求 URL / UA / HTTP 状态 / 响应片段）写服务器
  `error_log` 的 `[qxys]` 行，排障直接看日志。
- `mode=direct` 的线路仍按配置原样下发地址（这是线路配置，不是失败回退）。
- `Parser::resolve` 还兼容纯文本直链（整段 / 逐行）、BOM 回显、无 `code`
  的 JSON、`url` 放在 `url` / `playurl` / `m3u8` / `data.url` 等位置；
  只有确实拿不到直链才算解析失败。
- 部署提示：`server/qxysapi/` 要整体更新（含 `Service/Parser.php`、
  `Support/PlaySourceConfig.php` 与 `Controller/VodController.php`），
  旧插件没有 `v1.vod/parse` 或会让客户端 mode 覆盖配置。验证方式：在服务器
  上直接访问 `…/icciu_api.php?v1.vod/parse&vod_id=…&sid=…&nid=…&source=…`
  看是否返回 `{code:200,data:{url:直链}}`。
- 回归：`tools/test_parser.py` 起本地假解析接口、用真实 PHP `Parser::resolve`
  跑通 `?key=xxx&url=` 主用模板（断言不再补成 `url=&url=`）、code=200 且
  url 为无扩展名直链即成功、code!=200 带 url 仍失败、`{url}` 占位 /
  纯文本 / 抓包里那种 `url": "https://...` 半 JSON 脏前缀 / 各种失败原因，
  CI 的 Android job 接入。

### 播放地址与解析接口的安全边界

- **解析接口绝不下发前端**：`startup` 不再带 `global_parse_api`，
  `v1.vod/sources` 与 `PlaySourceConfig::payload()` 不带 `parse_api`，
  详情不带 `source_parse_api` / `source.parse_api` / `player_info.parse2`。
  客户端的 `PlaySource` / `PlayGroup` 里已彻底删掉解析接口字段。
- **拿影片数据不给地址**：`v1.vod/detail` 的 `urls[]` 只有 `nid` 与 `name`
  （剧集名称），没有 `url`；原始地址 / CDN 签名地址都不进详情响应。
  列表与聚合接口的 `VodItem` DTO 本来也不含播放地址。
- **点播放才给最终地址**：客户端请求 `v1.vod/parse?vod_id&sid&nid&source`，
  服务器过按集闸门 → 按后台「播放线路」配置：
  `direct` 直接回该集播放地址，`parse` 在服务器上调解析接口拿到直链后回直链；
  解析不出来直接 `解析失败：原因`，不回退、不下发任何解析接口信息。
  响应只含 `url` / `ua` / 观看进度三个字段。
- 起播响应顺手带 `progress_sec` / `source_index` / `episode_index`，
  客户端不再单独请求 `v1.vod/videoProgress`。

### 进播放页的请求收敛（按抓包实测）

原来一次进页要发 7 个请求，现在：
- `v1.main/guess`（实测 2.9s）：详情区的「猜你喜欢」改读 home 页缓存，
  聚合预加载早就把同一份数据写进去了，不再单独请求；
- `v1.comment`：改成切到「评论」标签才懒加载一次；
- `v1.vod/videoProgress`：合并进起播响应；
- 弹幕 `api.php/danmaku/get_list`：只在起播地址解析成功后才拉；
- `v1.user/viewSeconds`：去掉 3 秒后那次空上报，且只在真的在播、
  `position > 0` 时才发，不再连发两次 `seconds=0 / position=0`；
- `v1.vod/detail`：本次会话缓存一份线路/剧集列表，分享面板、播放源弹层、
  选集弹层、下一集共用，不重复请求。

## 二、口令 / 二维码 / 外部拉起

### 三种入口，一份分享码

`lib/core/share/share_code.dart` 把分享目标（影片、线路、集数、房间码等）
打包成 JSON，用 SHA256 派生密钥流异或 + base64url 加密，形如
`QXYS1.xxxx`。**口令里不出现任何明文参数**（影片 id、房间码、线路都加密）。

| 入口 | 内容 | 落地 |
|---|---|---|
| 外部拉起 | `qxys://open?c=<加密码>` | 安卓 VIEW 过滤器拉起 App，App 自动识别进入指定页面 |
| 二维码 | `http://ys.qist.top:81/share.html?c=<加密码>` | 浏览器打开介绍页，页内「进入 APP 打开」按钮拉起 App；App 也能直接接管该链接 |
| 口令粘贴 | 分享文案里含 `⟪QXYS1.…⟫` | 手动粘贴到「我的 → 口令」页进入指定页面；软件不自动读剪贴板 |
| 软件内扫码 | 扫上面的二维码 | 仅安卓，`mobile_scanner` 识别后直接按分享码进页面 |
| 相册选图扫码 | 从系统相册选一张含二维码的图片 | 仅安卓，`ACTION_OPEN_DOCUMENT` 复制到缓存后走 `analyzeImage` 离线解析 |

口令文案示例（优化后）：

```
【旗星影视】好友给你分享《片名》 · 线路「XX」 · 第N集
复制这段口令，打开旗星影视即可直达
⟪QXYS1.xxxx⟫
好片，随时开场
```

### 介绍页

`server/share.html` 是纯静态页，**部署到站点根目录**（与 `icciu_api.php`
同级），二维码链接才打得开。页面显示品牌介绍、拉起 App 按钮、复制口令按钮。

### 直达页面

- `player` → `/player`（带 sid / nid / 线路名，播放器按线路配置解析起播）；
  口令 / 二维码 / 外部拉起一律直达这里。播放页 = 播放器 + 下方常驻详情区
  （信息卡 / 播放源 / 选集 / 猜你喜欢 / 评论），宽屏时详情区放播放器右侧。
  播放器点画面显示的是覆盖式控件（播放/暂停 + 进度条 + 全屏），
  `Video` 关掉 media_kit 自带控件；全屏后顶部是返回条 + 24 小时制
  实时时钟（时分秒，原来的 90 秒快进已去掉），底部进度/倍速 +
  「播放源」「选集」两个独立按钮，各自开自己的弹层。
- `watch` → 解析出房间码后自动 `joinRoom`，进 `/watch/room`

分享面板能**选择播放源与剧集**；一起看房间页固定进房间。
旧分享码里若仍是 `detail` 目标，解密后按播放页处理，不会报错。

### 平台边界

- 口令（复制 / 手动粘贴进入）、二维码邀请展示、海报图片分享：
  **安卓与 Windows exe 都支持**。
- 软件内扫码（相机 / 相册选图）、外部拉起：仅安卓。
- 两端都**不自动读取剪贴板**，口令只能在「我的 → 口令」页手动粘贴使用；
  写剪贴板（复制分享口令 / 邀请码）不受影响。
- exe 的「生成海报分享」= 导出 PNG 到安装目录下的 `海报分享` 文件夹
  并提示完整路径，由用户自行转发；没有系统分享面板与相册扫码。

### 我的页口令入口

「我的 → 口令」页（`lib/features/command_page.dart`）：安卓与 Windows exe
都能手动粘贴分享口令 / 链接进入指定页面，不再提供读取剪贴板按钮。

## 三、海报图片分享（一套专用底图，横竖两版）

一套海报专用图片，只有横版 / 竖版两张底图，不再做多套模板；
区域在底图里就画好骨架，Flutter 侧按同一套坐标叠加内容，严格不越界。

| 版式 | 逻辑画板 → 导出尺寸 | 影片海报位 | 详情区 | 二维码位（含白底安静区） | 扫码提示区 |
|---|---|---|---|---|---|
| 竖版 | 540×800 → 1080×1600 | (66,134) 408×280 | (60,440) 420 宽 | (54,607) 150×150 | (240,670) |
| 横版 | 800×450 → 1600×900 | (42,46) 328×278 | (400,52) 370 宽 | (620,267) 150×150 | (400,292) |

- 底图：`assets/poster/poster_portrait.png`、`poster_landscape.png`，
  画外框 / 胶片齿孔 / 海报位 / 详情分隔线 / 二维码大白底框 / 品牌星框。
- 二维码逻辑 150×150，`pixelRatio: 2.0` 导出后是 **300×300 px**，
  外加底图的白色安静区，横竖两版都足够扫。
- 详情过多一律截断：片名竖 12 / 横 10 字，线路·集数·简介合并
  竖 20 / 横 36 字，标语竖 30 / 横 36 字，超出补 `…`（`clipText`），
  并配 `maxLines` + `TextOverflow.ellipsis` 双保险。
- 面板里 `ChoiceChip` 自选「竖版海报 / 横版海报」，二维码内容始终是
  介绍页链接（扫码 → 介绍页 → 拉起 App 到同一页面）。
- 安卓导出后写相册并调系统 `ACTION_SEND`；exe 保存到
  `Platform.resolvedExecutable` 父目录下的 `海报分享` 文件夹并提示完整路径，
  安装目录只读时（如 Program Files）自动回退到应用文档目录 `旗星影视/海报分享`。
- 播放页、一起看房间页都能生成海报。

## 四、落地文件

- 加密 / 链接 / 文案：`lib/core/share/share_code.dart`
- 导航 / intent：`lib/core/share/share_navigator.dart`
- 分享面板 / 海报：`lib/shared/share_sheet.dart`
- 口令页 / 扫码页：`lib/features/command_page.dart`、`scan_page.dart`（相机 + 相册选图）
- 海报专用底图：`assets/poster/poster_portrait.png`、`poster_landscape.png`
- 安卓：`ci/android/app/src/main/AndroidManifest.xml`（VIEW 过滤器）、
  `.../MainActivity.kt`（`consumeIntentLink` / `sharePng` / `onNewIntent`）
- 介绍页：`server/share.html`
- 门禁：`tools/check_features.py` ⑨ 段覆盖服务端解析 / 禁止回退、深链、二维码、海报与入口
