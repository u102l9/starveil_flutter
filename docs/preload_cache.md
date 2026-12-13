# 数据缓存与冷启动预加载

## 口径整理

1. 地址写死在 `lib/core/config/app_config.dart` 的 `baseUrl`，明确带 `http://`；
   删掉启动时的地址探测（`ServerEndpoint.resolve` 那次打 startup 的探针请求）。
2. 数据层只缓存**后端返回的数据 JSON**（里面带图片链接字符串）；
   图片文件只在「用户头像」这一种情况下落盘（见第 11 条）。
3. 缓存按页面拆成独立文件，各自带时间戳，方便以后单页刷新只更新自己那份。
4. 缓存放在 App 私有内部目录：`getApplicationDocumentsDirectory()/sv_cache/`；
   Android 上是 `/data/user/0/<包名>/app_flutter/sv_cache`，
   **不写** `/storage/emulated/0/Android/data/` 等外部存储路径。
5. 有效期 24 小时；「我的」页不缓存，用户资料每次冷启动重新取。
6. 冷启动先按 `config` 页的时间戳判断过期：
   - 未过期：不发网络，进 App 后各页直接展示自己的缓存；
   - 过期 / 不存在：调后端聚合接口 `v1.main/preload` 一次拿回全站数据，按页写入缓存。
7. 用户在某一页刷新时，走该页**现有单接口**，只刷新这一页数据并更新这一页缓存；
   聚合接口只用于冷启动预加载，与单页刷新是两条路径。
8. 开屏节奏：后台预加载拿到数据则最短展示 1.5s 后直接进首页；
   没拿到数据最长等 6s，到点直接进首页，加载任务继续在后台跑。
9. 缓存过期但**有旧缓存**：进首页先用旧缓存，后台静默跑聚合加载，
   成功后只写缓存、本次会话不刷新页面（下次打开软件生效）；
   用户中途手动刷新某页时，该页以用户刷新结果为准，后台任务跳过该页写入。
10. **无缓存**（首次安装）：进首页显示首次加载动画，后台**不设超时、
    自动重试直到加载成功**，成功后才写缓存并渲染数据；
    不再出现「超时 → 弹重试按钮」反复点几次才出来的情况。
    单次请求给足余量（连接 30s / 接收 10min），失败只做短暂退避继续下一轮。
11. 图片文件缓存：**只缓存用户头像**，按 URL 落到内部目录
    `sv_cache/avatar/`（24h 有效），展示优先读本地文件；海报等其它图片不落盘。

## 缓存页 key

| key | 内容 | 单页刷新用的接口 |
|---|---|---|
| `config` | startup 配置 + 筛选项 | 不单独刷新；过期由聚合接口整体更新 |
| `home` | 首页 7 个区块 | banner / category / featured / hot / guess / vodPhbAll / v1.vod |
| `browse` | 分类页首屏（分类树 / 筛选项 / 第一页影片 / 当前筛选） | v1.vod/types、v1.vod/filters、v1.vod |
| `rank` | 排行榜页首屏 | v1.vod/vodPhbAll |

「我的」页、收藏 / 历史 / 签到等用户态列表**不在缓存名单里**。
唯一例外是用户头像的**图片文件**：`AvatarCache` 按 URL 把图片字节落到
`sv_cache/avatar/<hash>`（与数据缓存同一个内部目录树），24h 有效，
`AvatarImage` 展示时优先读本地文件、没有才走网络并后台落盘。
换账号 / 登出会清掉头像文件缓存；海报等其它图片维持原样，不落盘。

单文件格式（`<page>.json`）：

```json
{
  "cachedAt": 1734000000000,
  "data": { "...": "该页后端返回的数据 JSON" }
}
```

写文件用「临时文件 + 改名」，避免中途退出留下半截 JSON；读坏了就当没缓存。

## 冷启动流程

```
开屏图（数据就绪 1.5s / 未就绪最长 6s）
  └─ AppState.init()
       ├─ ServerEndpoint.parse(写死的 http://ys.qist.top:81)  ← 无探测请求
       ├─ 恢复 cookie
       ├─ 读 config 缓存时间戳 + 确认是否存在任意旧缓存
       │    ├─ 未过期(24h) → 不发网络，各页直接展示本地缓存
       │    └─ 过期/不存在 → 后台启动 GET v1.main/preload
       │         ├─ 有旧缓存 → 首页用旧缓存；成功只写缓存，不通知页面
       │         │             （下次打开生效）；跳过用户中途刷新过的页
       │         └─ 无缓存   → 首页首次加载动画；完成 bump dataVersion
       │                       让页面读新缓存渲染；失败给重试入口
       └─ refreshUser()（「我的」页数据不缓存）
  └─ context.go('/shell')
```
开屏只按 `preloadDone` 判断可否提前进首页，超时（6s）无条件进首页；
后台任务始终独立运行，不受开屏退出影响。`_generation` 代号保证用户
触发重试时上一轮后台循环自行退出，不会有两个任务同时写缓存。

首次加载分支用 `firstLoad: true` 调 `QixingApi.preload`（长超时），
成功后立刻把 config 里的 startup 配置应用到内存（否则首启会缺公告 /
播放线路 / 热词），并 bump `dataVersion` 让页面读刚写好的缓存。

## 单页刷新流程

- 首页：下拉或点刷新 → 7 个单接口并发 → 覆盖 `home.json` 及其时间戳。
- 分类页 / 排行榜页：下拉或点刷新 → 该页单接口 → 覆盖 `browse.json` / `rank.json`。
- 单页刷新会 `markUserRefreshed(key)`：后台聚合预加载完成时跳过该页，
  不会用聚合数据把用户刚刷新的较新结果覆盖掉。
- 其余页缓存的时间戳互不牵连；启动只按 `config` 判过期。

## 后端聚合接口

`GET /icciu_api.php/v1.main/preload`，注册在
`server/qxysapi/src/Kernel.php` 的 `main` 路由白名单，实现见
`server/qxysapi/src/Service/Preload.php`。

响应外壳仍是 `{code,msg,data}`，`data` 按缓存页 key 分组，
每组就是该页要落盘的数据（客户端 `AppState._runPreload` 原样按页写入）：

```
data: {
  config: { startup: <envelope raw>, filters: <envelope raw> },
  home:   { banner: <envelope raw>, category: ..., ..., library: ... },
  browse: { rows, total, filters, topId, topName, types, meta },
  rank:   { rows, total, filters, topId, topName, types, meta }
}
```

`<envelope raw>` 与单接口响应同构（`{code:200,msg:'success',data:{...}}`），
客户端用 `ApiEnvelope(raw, 200)` 还原，缓存数据与网络结果结构一致。
`browse` / `rank` 是分类页、排行榜页首屏快照，字段与
`lib/features/browse_page.dart` 的 `_snapshot` / `_restore` 对齐。

部署：把更新后的 `server/qxysapi/` 传到站点 `addons/qxysapi/` 即可；
老客户端不调这个接口，行为不变。


## 视频预加载

- `lib/shared/video_preload.dart`：播放器统一用
  `PlayerConfiguration(bufferSize: 96MB)`，把 libmpv 的 demuxer cache
  从默认 32MB 提上去；播放当前位置时会持续把**后面的 HLS 切片**预读进缓存。
- 进播放页拿到地址即 `open(..., play: true)` 起播，不等用户再点播放；
  播放统一走 `openVideo()`（UA 透传 + 版本兜底）。
- 播放页下方常驻详情区（`lib/shared/media_detail.dart`）：影片信息卡、
  播放源横排、选集、猜你喜欢与「详情 / 评论」两个标签；点选集或线路
  直接回调播放页换集、重新走一次服务器解析起播，宽屏时详情区放右侧。
- 播放器控件沿用原来详情页那套覆盖式渐变条（`lib/shared/player_controls.dart`）：
  `InlineControls`（进度条 + 全屏）盖在画面上，`FullControls` 用于全屏；
  `Video` 必须 `controls: (state) => const SizedBox.shrink()`，否则点画面会
  弹出 media_kit 自带的默认控件。

## 双端开屏图

- 安卓：`assets/splash/splash.png`（1440x3200 竖版 QHD，用户提供的原图）
- Windows exe：`assets/splash/splash_windows.png`（1920x1080 横版），
  按安卓开屏同一套品牌视觉重排生成：米色底 / 胶片齿孔竖边 / 斜胶片带 /
  朱红五角星圆角框 / "旗星影视"标题 / 深棕与金色装饰线，配色完全一致。
- `SplashPage` 按 `Capabilities.isWindows` 选图，避免宽窗口下把安卓竖图
  拉伸裁切。开屏图是内置资源，不属于用户数据缓存，也不走图片缓存目录。
