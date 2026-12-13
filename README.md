# 旗星影视

独立版客户端（Android APK + Windows 安装包）与配套的 **旗星后端插件**，同一个仓库。接口地址写死在代码里，界面不提供、也不展示任何服务器配置入口。

## 目录

```
.github/workflows/build.yml   CI：Android APK + Windows EXE
lib/                          Flutter 全部页面与网络层
ci/                           构建脚本、内置正式签名、Android 资源模板与双端图标
installer.iss                 Windows 安装包脚本（Inno Setup）
docs/preload_cache.md        数据缓存与冷启动聚合预加载契约
docs/sharing.md              服务端解析 / 分享口令 / 二维码 / 海报分享契约
server/qxysapi/               旗星后端插件源码（部署到站点 addons/qxysapi/）
server/icciu_api.php          站点根入口（部署到站点根目录）
pubspec.yaml / analysis_options.yaml
```

## 构建

推到仓库即触发 Actions，不需要任何 Secret：

- Android：Flutter 3.29.x + JDK 17，内置签名，`--split-per-abi` 按架构分包，
  产物 `旗星影视-ARM`（armeabi-v7a / arm64-v8a）与 `旗星影视-x86`（x86_64）
- Windows：Flutter 3.24.x + VS 2022 + Inno Setup，产物只有 `旗星影视-Windows` 安装包
- CI 限流防护：`ci/use_maven_mirrors.py` 切镜像优先的 Gradle 仓库，依赖缓存拆成
  restore + 失败也 save（带 run_id 逐轮累积），`ci/build_apk_with_retry.sh` 退避重试兜底

本地：

```bash
flutter pub get
flutter build apk --release
flutter build windows --release   # Windows 上
```

`android/` 与 `windows/` 平台骨架由 CI 用 `flutter create --org com.qxys --project-name fs` 生成，仓库里不放；`ci/` 下是生成后覆盖进去的资源与签名。

应用图标统一放在 `ci/`：Android 各密度 `mipmap-*` 在 `ci/android/app/src/main/res/`，Windows 多尺寸 ico 在 `ci/windows/app_icon.ico`，商店展示图在 `ci/icons/`。CI 生成骨架后会覆盖默认图标（安装包图标由 `installer.iss` 的 `SetupIconFile` 引用）。

## 数据加载

冷启动不再做地址探测：地址写死在 `AppConfig.baseUrl`（明确 `http://`）。
先在开屏图期间检查 `config` 缓存是否过期（24h）：未过期直接展示本地各页缓存，过期则调一次 `v1.main/preload` 聚合接口拿回全站数据并按页写入缓存；用户单页刷新走各自单接口、只更新那一页缓存。开屏数据就绪 1.5s 进首页、未就绪最长 6s；过期有旧缓存时后台静默更新下次生效，首次安装显示加载动画且不设超时、自动重试直到成功。「我的」页数据不缓存，缓存放 App 私有内部目录，头像图片单独落盘，详见 `docs/preload_cache.md`。

## 解析与分享

配置了解析接口的线路由**服务器**执行解析：是否解析只由后台「播放线路」
实时配置决定，客户端不再下发 mode，后端还会按 `vod_id + sid` 反查线路；
详情接口只给剧集名称、不给播放地址与解析接口，点播放时才由服务器返回
最终直链（需要解析的线路在服务器解析后再回直链）；
接口模板支持 `...?key=xxx&url=` 后面直接跟原始链接（也兼容 `{url}` 占位），
响应按 **code=200 且 url 非空即成功** 判定，url 就是直链；
解析不出直链就直接显示「解析失败」并带上具体原因，不回退原始地址、
不让客户端试 playUrl，完整请求明细写服务器日志。详见 `docs/sharing.md`。
口令（`qxys://`）、二维码（站点根 `share.html` 介绍页）、外部拉起、
手动粘贴口令、软件内扫码共用一份加密分享码，可直达播放页 / 一起看房间；
播放页 = 播放器 + 下方常驻详情区（信息卡 / 播放源 / 选集 / 猜你喜欢 / 评论），可就地换集换线路；分享时可选线路剧集，还能自选横版 / 竖版专用海报生成图片分享；
相册选图扫码仅安卓，exe 支持口令与海报保存分享（存到安装目录 `海报分享` 文件夹）、
不支持扫码；两端都不自动读剪贴板，口令只手动粘贴。详见 `docs/sharing.md`。

## 身份与包名

| 项 | 值 |
|---|---|
| 应用名 | 旗星影视 |
| Android 包名 | `com.qxys.fs` |
| MethodChannel | `com.qxys.fs/native` |
| Windows 主程序 | `fs.exe`（安装包与快捷方式显示「旗星影视」） |
| 接口地址 | `lib/core/config/app_config.dart` → `AppConfig.baseUrl` |

改包名要同步五处：workflow 的 `flutter create`、`ci/android/.../kotlin/com/qxys/fs/MainActivity.kt`、`native_bridge.dart` 的 channel、`ci/patch_android.py` 的默认 `app_id`、`installer.iss` 的 `MyAppExeName`。

## 已具备的功能

首页（主推大图 + 运营位 + 真实片库兜底）、分类与榜单、搜索（后端热词 + 本地历史）、详情（结构化选集 / 收藏 / 投屏入口）、播放（开播前鉴权取址 / 倍速 / 弹幕开关 / 投屏）、登录（设备账号 / 协议勾选）、我的（收藏 / 历史 / 签到 / 消息 / 会员 / 专题 / 直播 / 反馈）、关于（在线更新 / 清除历史 / 用户协议 / 隐私政策 / 联系方式）、首启公告弹窗、网络失败重试。

## 插件部署

见 `server/qxysapi/README.md`。站点根 `icciu_api.php` 会优先引导 `addons/qxysapi`，找不到再回退旧目录 `addons/starveilapi`，线上可以平滑切换。

## 约束清单（避免重复踩坑）

- workflow 不写空 `env:` / 孤立 `env:`、不传 `dart-define`、不依赖任何 Secret；改完先做 YAML 空值校验
- 插件目录名 = `info.ini` 的 `name` = 入口类名，三者必须一致
- `icciu_api.php` 文件名不能改（客户端写死）
- 插件 PHP 保持 7.4 语法；ThinkPHP 5.0 的 count/select 用两个独立 Query；startup 可选字段必须独立降级
- `v1.vod/detail` 双读 `vod_id` / `id`；`featured/hot/guess` 同时下发 `vods` 与 `list`
- 详情用 `vod_play_list`，播放器开播前调 `playUrl`
- 主题只用 Flutter 3.24 / 3.29 都存在的 API
- 不删 `flutter create` 生成的 Gradle 骨架，签名由 `ci/patch_android.py` 最小注入
- 界面任何位置都不回显接口地址，异常由 `friendlyError()` 脱敏
- 宿主可能缺 FastAdmin 的 `__()`：`Qxysapi.php` 内联 + `src/global_compat.php` 双份 polyfill，覆盖全局 / `think` / `think\addons` 三个命名空间，后台启用插件不再报 `Call to undefined function think\addons\__()`
