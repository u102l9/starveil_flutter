# 播放解析、分享口令、二维码与外部拉起

## 一、配置了解析接口的线路为什么播不了（本轮修复）

链路回顾：后台「播放线路」给某条线路配 `mode=parse` + `parse_api`，详情接口
`v1.vod/detail` 会通过 `source_mode` / `source_parse_api` 把这份配置一起下发；
客户端开播前调 `v1.vod/parse?vod_id&sid&nid&source&mode`，后端按 `source`
查线路、过按集闸门、拿原始地址、再送解析接口换可播地址。

原来有两个真问题：

1. **客户端把后台配置覆盖掉**：独立播放页默认给 `mode` 传 `direct`，
   后端 `getParse` 见到合法 `direct` 就直接用它，不再回落到
   `PlaySourceConfig::of($source)['mode']`。结果解析接口根本没被调用，
   需要解析的线路拿到的是原始地址，播放器起不来。
2. **解析失败立即掐死播放**：后端 `Parser::resolve` 只认
   `{"code":200,"url":...}` 这一种返回，纯文本 m3u8、`{"data":{"url":...}}`、
   `code:"200"` 等常见格式一律判失败；失败时 `getParse` 直接 `Json::fail(502)`，
   客户端显示「解析失败」且没有兜底。

修法：

- 播放页 `mode` 留空，让后端按线路配置决定；只有调用方明确指定
  `mode=parse` 时才强制解析。下一集预解析同理。
- `Parser::resolve` 兼容：纯文本直链（整段 / 逐行）、BOM 回显、
  无 `code` 的 JSON、`code` 为字符串 / 0 / success、`url` 放在
  `url` / `playurl` / `m3u8` / `data.url` 等位置。
- 解析失败 → 后端把**原始地址按直链下发**（带 `parse_error` 原因），
  客户端再兜一层 `v1.vod/playUrl` 取原始地址起播；全失败才给可读提示，
  不再一上来就「解析失败」。
- 部署提示：`server/qxysapi/` 要整体更新（含 `Service/Parser.php` 与
  `Controller/VodController.php`），老版本插件没有这些兼容。

## 二、口令 / 二维码 / 外部拉起

### 三种入口，一份分享码

`lib/core/share/share_code.dart` 把分享目标（影片、线路、集数、房间码等）
打包成 JSON，用 SHA256 派生密钥流异或 + base64url 加密，形如
`QXYS1.xxxx`。**口令里不出现任何明文参数**（影片 id、房间码、线路都加密）。

| 入口 | 内容 | 落地 |
|---|---|---|
| 口令 / 外部拉起 | `qxys://open?c=<加密码>` | 安卓 VIEW 过滤器拉起 App，App 自动识别进入指定页面 |
| 二维码 | `http://ys.qist.top:81/share.html?c=<加密码>` | 浏览器打开介绍页，页内「进入 APP 打开」按钮拉起 App；App 也能直接接管该链接 |
| 剪贴板 | 分享文案里含 `⟪QXYS1.…⟫` | 冷启动 / 回前台读取第一个剪贴板，识别后自动进入指定页面 |
| 软件内扫码 | 扫上面的二维码 | 仅安卓，`mobile_scanner` 识别后直接按分享码进页面 |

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

- `detail` → `/detail/:id`
- `player` → `/player`（带 sid / nid / 线路名，播放器按线路配置解析起播）
- `watch` → 解析出房间码后自动 `joinRoom`，进 `/watch/room`

详情页与播放页的分享面板都能**切换直达页面（详情页 / 播放页）**、
**选择播放源与剧集**；一起看房间页固定进房间。

「我的 → 口令」页（`lib/features/command_page.dart`）：安卓与 Windows exe
都能粘贴分享口令 / 链接进入指定页面，也可一键读取剪贴板。

### 平台边界

- 二维码邀请、软件内扫码、海报图片分享、外部拉起：`Capabilities.isAndroid` 才显示。
- Windows exe：只支持在「我的 → 口令」里粘贴口令进入分享页面。

## 三、海报图片分享

- `assets/poster_templates/poster_1..3.png`：3 套内置品牌模板
  （米色胶片 / 深色影院 / 朱红主视觉），1080×1600。
- `PosterView` 把模板底图、影片海报、片名、线路/集数、二维码合成为
  540×800 画板，二维码内容就是介绍页链接（扫码拉起 App 到同一页面）。
- 预览页可切模板，`RepaintBoundary` 导出 PNG 后由 `NativeShareBridge.sharePng`
  写进相册并调系统 `ACTION_SEND` 分享（安卓）；不引入 share_plus 等平台插件。
- 详情页、播放页、一起看房间页都能生成海报。

## 四、落地文件

- 加密 / 链接 / 文案：`lib/core/share/share_code.dart`
- 导航 / 剪贴板 / intent：`lib/core/share/share_navigator.dart`
- 分享面板 / 海报：`lib/shared/share_sheet.dart`
- 口令页 / 扫码页：`lib/features/command_page.dart`、`scan_page.dart`
- 安卓：`ci/android/app/src/main/AndroidManifest.xml`（VIEW 过滤器）、
  `.../MainActivity.kt`（`consumeIntentLink` / `sharePng` / `onNewIntent`）
- 介绍页：`server/share.html`
- 门禁：`tools/check_features.py` ⑨ 段覆盖解析回退、深链、二维码、海报与入口
