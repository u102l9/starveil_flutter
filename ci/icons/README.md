# 旗星影视 图标资源（朱红版）

主色：星形 #DB110A，边框/粗线 #7A2E2E，细线 #A8802B，底色 #EFE7D8。

- `play_store_512.png`：应用商店展示图
- `app_icon_1024.png`：1024×1024 原始圆角透明外角 PNG（商店/官网/启动页展示）
- `windows_small_preview.png`：Windows 16–64px 小尺寸预览

实际生效的启动图标：`ci/android/app/src/main/res/mipmap-*/`（Android）与 `ci/windows/app_icon.ico`（Windows，含 16/24/32/48/64/128/256 七种尺寸）。
CI 用 `flutter create` 生成平台骨架后会把它们覆盖进去，仓库内不放 `android/`、`windows/` 骨架。
