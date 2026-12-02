# 旗星后端插件（qxysapi）v3.0.0

旗星影视客户端配套的 macCMS V10 / FastAdmin 接口插件。不覆盖 CMS 核心文件，全部表用 `cuican_*` 前缀。

## 目录契约（改名必须三者一致）

| 项 | 值 |
|---|---|
| 插件目录 | `addons/qxysapi/` |
| 入口类 | `Qxysapi.php` → `class Qxysapi`，`namespace addons\qxysapi` |
| `info.ini` | `name = qxysapi` |
| PHP 命名空间 | `Qxys\Api\...`（`src/autoload.php` 映射） |
| 站点根入口 | `icciu_api.php`（**文件名不能改**，客户端写死 `/icciu_api.php/v1.*`） |

自动加载同时兼容旧前缀 `Starveil\Api\`；站点根入口先找 `addons/qxysapi`，找不到回退 `addons/starveilapi`，所以从旧版切过来可以「先传入口、后换目录」，不会 500。

## 部署

1. 把本目录整个放到站点 `addons/qxysapi/`。
2. 把 `server/icciu_api.php` 放到站点根（与 `index.php` 同级）。
3. 后台「应用 → 插件」启用 **旗星后端插件**，`install()` 幂等建表 / 迁移。
4. 后台「首页装修」`?a=banner / featured / hot / guess / blocks / links / tabs` 可选配片；**不配也有数据**（`Repo\HomeFallback` 从 `mac_vod` 兜底）。

从 v2.x 升级：数据表 `cuican_*` 与 `runtime/starveil_schema.version` 沿用旧值，不丢配置、不重跑迁移。

## 接口（客户端 `/icciu_api.php/v1.*`）

| 分组 | 主要动作 |
|---|---|
| main | startup / banner / featured / hot / guess / category / links / push / messages / version |
| vod | 列表 / 详情 / playUrl / types / 榜单 / 播放进度 |
| user | 登录态 / 收藏 / 历史 / 签到 / 订单 / 会员 |
| auth | 登录 / 注册 / 设备登录 / 登出 |
| 其它 | 专题 / 直播 / 评论 / 留言 / 弹幕 / 上传 / 激励视频 / 支付回调 |

`startup` 新增的产品字段：`app_name` / `app_slogan` / `contact_email` / `support_url` / `search_hot`（后台没配自动取片库热榜）/ `announcement`（最新全站公告）/ `today_updates`。全部在 `Service\AppMeta` 里独立降级，任一查询失败都不会让整个 startup 500。

## 已知约束（踩过的坑，别再踩）

1. **PHP 7.4**：不用 `readonly` / `match` / 联合类型 / 构造提升 / 尾逗号 / `str_*`；`static fn` 里不能访问 `$this`。`src/compat.php` 提供 8.x 函数兜底。
2. **ThinkPHP 5.0.24**：`count()` 与 `select()` 必须用两个独立构建的 Query，clone 复用会报 `Invalid parameter number`。
3. **startup 任一字段抛错 = 整包 500**：可选字段一律 `try/catch` 降级，见 `safeList()` / `AppMeta`。
4. **参数名**：`v1.vod/detail` 同时兼容 `vod_id` 与 `id`；`topicDetail` 兼容 `topic_id` 与 `id`。客户端以 `vod_id` 为主。
5. **首页运营表为空**：`Repo\HomeFallback` 兜底；`featured/hot/guess` 同时下发 `vods` 与 `list` 两个别名（旧客户端只读 `list`）；`category` 兜底返回扁平影片列表，不要返回 block 结构（旧客户端会渲染成假卡片）。
6. **详情播放源**：返回结构化 `vod_play_list[]`；`urls[].url` 付费墙下会置空，播放器必须开播前调 `v1.vod/playUrl?vod_id&sid&nid`。
7. **mac_user.group_id 是 varchar 逗号串**（`"1,3"`），会员判定不能 `(int)` 强转。
8. **后台多选字段**要在 `Admin/Actions.php` 的 `SELECT_SETTINGS` / `MULTI_SETTINGS` 登记，否则存成空串。本版新增字段都是只读计算，不新增设置项。
9. **CDN 签名**只签配置域名下的地址；第三方直链原样给，`cdn_preview` 模式防御性置空。
10. **apikey / keytime 不是安全机制**，后端不校验，别当防刷用。
11. **宿主缺 `__()`**：macCMS 精简版没有 FastAdmin 的 `application/common.php`，`think\addons` 框架读插件信息时会报 `Call to undefined function think\addons\__()`。`Qxysapi.php` 内联一份 polyfill，`src/global_compat.php` 再供 `admin.php` / `entry.php` / `autoload.php` / 站点根 `icciu_api.php` 加载；全局 / `think` / `think\addons` 三个命名空间都兜住，**不改 CMS 核心文件**。

## 自检

```bash
php -l src/Kernel.php
bash tools/php74-lint.sh
php tests/contract.php
bash tests/smoke.sh
```

后台首页装修独立入口：`/addons/qxysapi/admin.php`（复用 macCMS 后台登录态，不依赖伪静态）。
