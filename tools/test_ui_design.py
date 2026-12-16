#!/usr/bin/env python3
"""影院玻璃设计系统落地门禁（v7.7 双端视觉重构）。

锁死四件事：
  1. 三层设计系统（kit / cinema / adaptive）存在且被主题注册；
  2. 所有内容页都接入 AmbientBackdrop + 设计令牌，不再散落硬编码装饰；
  3. 双端自适应布局标记仍在（宽屏左右 / 窄屏上下、全屏、保活）；
  4. pubspec 没被偷偷加新依赖 —— 之前 Gradle/Maven 限流已经坑过一次打包，
     视觉重构坚持纯自绘，不引入任何第三方 UI 包。
"""
import sys as _sys
try:
    _sys.stdout.reconfigure(encoding='utf-8', errors='replace')
    _sys.stderr.reconfigure(encoding='utf-8', errors='replace')
except Exception:
    pass

import collections
import pathlib
import posixpath
import re

ROOT = pathlib.Path(__file__).resolve().parents[1]
LIB = ROOT / 'lib'
PASS = FAIL = 0


def strip_cs(s):
    """剔除注释 / 字符串，避免文档里的类名造成误报。"""
    out, i, n = [], 0, len(s)
    while i < n:
        if s.startswith('//', i):
            j = s.find('\n', i)
            j = n if j < 0 else j
            out.append(' ' * (j - i)); i = j
        elif s.startswith('/*', i):
            j = s.find('*/', i + 2)
            j = n if j < 0 else j + 2
            out.append(' ' * (j - i)); i = j
        elif s[i] in "'\"":
            q, j = s[i], i + 1
            while j < n:
                if s[j] == '\\':
                    j += 2; continue
                if s[j] == q:
                    j += 1; break
                j += 1
            out.append(' ' * (j - i)); i = j
        else:
            out.append(s[i]); i += 1
    return ''.join(out)


def undefined_symbols(texts):
    """静态模拟 dart analyze 的「未定义符号」：项目内定义的类 / 顶层函数，
    引用了却没 import（或 show 子句漏了），一律报出来。

    tree-sitter 只解析语法，抓不到类型错误；日志3 的 context.push、
    日志2 的 ScoreBadge / Adaptive / QxGlass 都是这样漏到 CI 的。
    Dart 的 import 不传递、show 只放行列出的符号，所以这个检查是可靠的。

    Windows runner 上 `str(Path.relative_to())` 会是 `lib\\theme.dart`，
    而 Dart 源码里的 import 永远是正斜杠。这里把所有 key 统一成 posix，
    否则 import 解析全落空（Linux 本地全绿、Windows 挂）。
    """
    # 统一成 posix：既接受调用方给的 Windows 风格 key，也让内部
    # posixpath 计算出的 target 一定命中 defs 的 key。
    norm = lambda p: str(p).replace('\\', '/')
    texts = {norm(p): t for p, t in texts.items()}
    clean = {p: strip_cs(t) for p, t in texts.items()}
    defs = collections.defaultdict(set)
    for p, t in clean.items():
        for m in re.finditer(
                r'(?m)^(?:class|mixin|extension|typedef|enum)\s+(\w+)', t):
            defs[p].add(m.group(1))
        for m in re.finditer(
                r'(?m)^(?:[A-Za-z_]\w*(?:<[^>]+>)?)\s+(\w+)\s*\(', t):
            defs[p].add(m.group(1))
    allsyms = set().union(*defs.values()) if defs else set()
    problems = []
    for p, t in clean.items():
        avail = set()
        for line in texts[p].splitlines():
            m = re.match(r"\s*import\s+'([^']+)'\s*(.*);", line.strip())
            if not m:
                continue
            path, tail = m.group(1), m.group(2)
            if path.startswith(('package:', 'dart:')):
                continue
            target = posixpath.normpath(
                posixpath.join(posixpath.dirname(p), path))
            show = None
            hide = set()
            sm = re.search(r'show\s+([^;]+)', tail)
            if sm:
                show = set(re.findall(r'\w+', sm.group(1)))
            hm = re.search(r'hide\s+([^;]+)', tail)
            if hm:
                hide = set(re.findall(r'\w+', hm.group(1)))
            for s in defs.get(target, ()):
                if show is not None and s not in show:
                    continue
                if s in hide:
                    continue
                avail.add(s)
        for s in allsyms:
            if s.startswith('_') or s in defs[p] or s in avail:
                continue
            if re.search(r'\b' + re.escape(s) + r'\b', t):
                problems.append((p, s))
    return problems


def ok(cond, name):
    global PASS, FAIL
    if cond:
        PASS += 1
        print(f'  PASS  {name}')
    else:
        FAIL += 1
        print(f'  FAIL  {name}')


def r(rel):
    return (ROOT / rel).read_text(encoding='utf-8')


def main():
    print('== 影院玻璃设计系统 / 双端自适应门禁 ==')

    # ---- ① 设计系统三层 ----
    for f in ('lib/shared/ui/kit.dart', 'lib/shared/ui/cinema.dart',
              'lib/shared/ui/adaptive.dart'):
        ok((ROOT / f).exists(), f'设计系统文件存在 {f}')

    kit = r('lib/shared/ui/kit.dart')
    cinema = r('lib/shared/ui/cinema.dart')
    adaptive = r('lib/shared/ui/adaptive.dart')
    ok('class UiTokens' in kit and 'class QxGlass extends ThemeExtension' in kit,
       'UiTokens + QxGlass ThemeExtension')
    ok('copyWith({' in kit and 'QxGlass lerp(' in kit and
       'Color.lerp' in kit,
       'ThemeExtension 实现 copyWith / lerp（切主题可平滑过渡）')
    ok('extension QxThemeAccess on BuildContext' in kit and
       'QxGlass get qx' in kit,
       'context.qx 读取扩展，带未注册回落')
    ok('class GlassPanel' in kit and 'class GlassChip' in kit and
       'class GradientButton' in kit and 'class AmbientBackdrop' in kit and
       'class Hairline' in kit and 'class SoftSkeleton' in kit,
       '玻璃面板 / 胶囊 / 渐变按钮 / 氛围底 / 细线 / 微光骨架齐备')
    ok('BackdropFilter' not in kit.replace('不用 BackdropFilter', ''),
       '氛围底/玻璃面板不用 BackdropFilter（长列表零额外合成开销）')
    ok("import 'dart:ui' show ImageFilter;" in r('lib/shared/widgets.dart'),
       '固定面积顶栏/底栏用真模糊且已正确 import')
    ok('class HeroBanner' in cinema and 'class ScoreBadge' in cinema and
       'class CinemaPosterCard' in cinema and
       'class EmptyStateView' in cinema,
       '影视专用组件齐备（主视觉 / 评分 / 海报卡 / 空态）')
    ok('MouseRegion' in cinema and 'AnimatedScale' in cinema,
       '桌面 hover 抬起反馈（键鼠设备可用性）')
    ok('class ContentWidth' in adaptive and
       'class CinemaPageBody' in adaptive and
       'class AdaptiveSplit' in adaptive,
       '自适应：内容宽度约束 / 页面外壳 / 双端分栏')
    ok('PageStorageKey' in adaptive,
       '窗口尺寸变化时用 PageStorageKey 保留滚动位置')
    ok('MediaQuery' in adaptive or 'BoxConstraints' in adaptive,
       '按窗口实际宽度判断，不判断设备类型')

    # ---- ② 主题注册 ----
    theme = r('lib/theme.dart')
    ok('buildQxGlass' in theme and
       'extensions: <ThemeExtension<dynamic>>[glass]' in theme,
       'buildBrandTheme 注册 QxGlass 扩展')
    ok('cardTheme:' in theme and 'chipTheme:' in theme and
       'sliderTheme:' in theme and 'dialogTheme:' in theme and
       'bottomSheetTheme:' in theme and 'switchTheme:' in theme,
       '原生控件主题统一（卡片 / Chip / 滑块 / 对话框 / 底栏 / 开关）')
    ok('UiTokens.t' in theme and 'UiTokens.r' in theme,
       '主题字阶 / 圆角走统一令牌')
    # Brand 静态色板保留（旧页面 200+ 处引用不能断）
    for name in ('bg', 'surface', 'surfaceHigh', 'card', 'text', 'sub',
                 'faint', 'line', 'danger', 'accent', 'accentSoft',
                 'onAccent', 'onImage', 'gold', 'goldDeep', 'ink',
                 'blue', 'hero', 'goldGradient', 'coolGradient',
                 'posterFade', 'softShadow', 'goldShadow', 'isDark'):
        ok(re.search(r'static\s+\w+(?:<\w+>)?\s+(?:get\s+)?' + name + r'\b',
                     theme) is not None or f'get {name} =>' in theme,
           f'Brand.{name} 仍可用（向后兼容）')

    # ---- ③ 全站复用组件升级，构造签名不变 ----
    w = r('lib/shared/widgets.dart')
    ok("import 'ui/kit.dart';" in w, 'widgets.dart 接入设计系统')
    for cls in ('BrandMark', 'PosterPlaceholder', 'PosterImage', 'TagChip',
                'VodCard', 'VodGrid', 'SectionHeader', 'SoftCard',
                'GoldButton', 'LoadingView', 'EmptyState', 'ApiErrorView',
                'BrandTopBar', 'BarIcon', 'GlassBottomNav', 'InfoPill',
                'SoftButton', 'PressScale', 'PosterRail', 'PosterBackdrop'):
        ok(f'class {cls} ' in w or f'class {cls} extends' in w,
           f'全站复用组件 {cls} 保留')
    ok('MouseRegion' in w and 'AnimatedContainer' in w,
       'VodCard 桌面 hover / 移动端点按反馈')
    ok('GlassPanel(' in w, 'SoftCard 委托玻璃面板')
    ok('PageStorageKey' in w, 'VodGrid 保留滚动位置')

    # ---- ④ 所有页面都接入设计系统 ----
    pages = sorted((LIB / 'features').rglob('*.dart'))
    no_import, no_backdrop = [], []
    for f in pages:
        rel = str(f.relative_to(ROOT))
        t = f.read_text(encoding='utf-8')
        # 状态/数据类不渲染 UI，跳过
        # 状态/数据类不渲染 UI；开屏页是纯品牌图，刻意不接设计系统与氛围底
        if f.name in ('room_client.dart', 'room_player_host.dart',
                       'generic_page.dart', 'splash_page.dart'):
            continue
        if 'ui/kit.dart' not in t:
            no_import.append(rel)
        if 'AmbientBackdrop(' not in t and f.name != 'notice_dialog.dart':
            no_backdrop.append(rel)
    ok(not no_import, f'所有 UI 页面 import 设计系统（缺 {no_import}）')
    ok(not no_backdrop, f'所有 UI 页面接氛围底（缺 {no_backdrop}）')
    ok(len(pages) >= 20, f'覆盖页面数 {len(pages)}')

    # ---- ⑤ 重点页面深度改造 ----
    home = r('lib/features/home_page.dart')
    ok('HeroBanner(' in home and "import '../shared/ui/cinema.dart';" in home,
       '首页主视觉换成 HeroBanner')
    shell = r('lib/features/shell.dart')
    ok('QxGlass g = context.qx' in shell and 'g.tintStrong' in shell and
       'g.panelShadow' in shell,
       '桌面侧栏玻璃化')
    ok(not (ROOT / 'lib/features/detail_page.dart').exists(),
       '详情页已整体移除')
    mp = r('lib/shared/media_detail.dart')
    ok('context.read<AppState>()' not in mp or
       "package:provider/provider.dart" in mp,
       '选集面板用了 context.read 却没 import provider')
    wrp = r('lib/features/watch_together/watch_room_page.dart')
    ok('c.qx.tintStrong' in wrp and 'Hairline(vertical: true)' in wrp,
       '一起看桌面右侧玻璃面板 + 细高光分隔')

    # ---- ⑥ 双端自适应 / 功能标记未被视觉重构破坏 ----
    resp = r('lib/shared/responsive.dart')
    ok('isWideDesktop' in resp and 'desktopLeftWidth' in resp and
       'desktopRoomSideWidth' in resp,
       '宽屏判定与左右宽度工具保留')
    ok('isWideDesktop(context)' in r('lib/features/player_page.dart') and
       'RoomPaneLayout.fill' in wrp,
       '播放页桌面 / 房间 fill 布局保留')
    ok('Positioned.fill(child: _videoLayer(origin, poster))' in
       r('lib/features/watch_together/room_player.dart'),
       '视频铺满容器，不再只露一角')
    ok('RoomPlayerHost.instance.pause()' in
       r('lib/features/watch_together/room_player.dart'),
       '一起看播放器跨页保活未破坏')
    ok('allow_seek' in r('server/qxysapi/src/Watch/RoomStore.php') and
       'permission_changed' in r('server/qxysapi/ws/room_server.php'),
       '房主进度权限双通道未破坏')

    # ---- ⑦ 零新增依赖（打包稳定性红线）----
    pub = r('pubspec.yaml')
    deps = re.findall(r'^  ([a-z_]+):', pub, re.M)
    # 基线：Flutter 3.24.5 兼容钉子也算原有依赖，不是本次视觉重构新加的。
    allowed = {'flutter', 'dio', 'shared_preferences', 'go_router',
               'provider', 'cached_network_image', 'media_kit',
               'media_kit_video', 'media_kit_libs_video',
               'url_launcher', 'path_provider', 'intl', 'sdk',
               'cupertino_icons', 'flutter_localizations',
               'flutter_lints', 'package_info_plus',
               'assets',  # flutter: 下的资源清单，不是依赖
               'screen_brightness_android',
               # 分享功能依赖（纯 Dart 加密 / 二维码 / 安卓扫码），非 UI 特效包
               'crypto', 'qr_flutter', 'mobile_scanner'}
    extra = [d for d in deps if d not in allowed]
    ok(not extra, f'pubspec 零新增 UI/特效依赖（多出 {extra}）')
    ok('hux' not in pub and 'shadcn' not in pub and
       'getwidget' not in pub and 'liquid_glass' not in pub and
       'flutter_ui_collection' not in pub,
       '未引入参考仓库的第三方组件包（纯自绘）')

    # ---- ⑧ CI 接入 ----
    wf = r('.github/workflows/build.yml')
    ok(wf.count('tools/test_ui_design.py') == 2,
       '两个 job 都跑设计系统门禁')
    mf = r('tools/overlay_manifest.txt')
    for f in ('lib/shared/ui/kit.dart', 'lib/shared/ui/cinema.dart',
              'lib/shared/ui/adaptive.dart', 'lib/theme.dart',
              'lib/shared/widgets.dart', 'tools/test_ui_design.py'):
        ok(f in mf, f'overlay_manifest 登记 {f}')

    # ---- ⑨ 日志2 回归：静态拦住「未定义符号」-----------------------------
    # CI 两个 job 都挂在 dart analyze 的 3 个 error：
    #   ScoreBadge isn't defined / Undefined name 'Adaptive' /
    #   Undefined class 'QxGlass'
    # 根因是推上去的 theme.dart / widgets.dart 是没覆盖全的旧版本。
    # 本地 13 个自检 + tree-sitter 全是语法级，抓不到类型错误，
    # 所以这里在构建前自检里把同类问题直接拦住。
    # 用 as_posix()：Windows 上 str() 会给出 lib\theme.dart，
    # 后面所有硬编码 key 都是正斜杠，不统一就 KeyError（日志 Windows EXE 打包日志1）。
    dart = {f.relative_to(ROOT).as_posix(): f.read_text(encoding='utf-8')
            for f in sorted(LIB.rglob('*.dart'))}
    ok(all('\\' not in k for k in dart),
       'Dart 文件 key 统一 posix 分隔符（Windows runner 不炸）')
    probs = undefined_symbols(dart)
    ok(not probs, f'全仓库 {len(dart)} 个 Dart 文件无「引用了但没 import / '
       f'show 漏」的项目符号（问题 {probs[:5]}）')

    # 模拟 Windows runner：pathlib 返回反斜杠 key。门禁必须既不崩、也不误报，
    # 且三个负面用例照样能构造（本地 Linux 全绿不算数，得在这边先验证）。
    win_dart = {k.replace('/', '\\'): v for k, v in dart.items()}
    try:
        win_probs = undefined_symbols(win_dart)
        ok(not win_probs,
           f'模拟 Windows 反斜杠路径：门禁不崩且不误报（问题 {win_probs[:3]}）')
        win_bad = dict(win_dart)
        win_bad[r'lib\theme.dart'] = win_dart[r'lib\theme.dart'].replace(
            'show UiTokens, QxGlass, buildQxGlass;',
            'show UiTokens, buildQxGlass;')
        ok(any(s == 'QxGlass' for _, s in undefined_symbols(win_bad)),
           '模拟 Windows 反斜杠路径：负面用例仍能抓到漏 import')
    except Exception as e:
        ok(False, f'模拟 Windows 反斜杠路径不崩（{type(e).__name__}: {e}）')

    # 负面用例：把修复逐个人为撤销，门禁必须能抓到（证明不是恒真断言）。
    bad1 = dict(dart)
    bad1['lib/theme.dart'] = dart['lib/theme.dart'].replace(
        'show UiTokens, QxGlass, buildQxGlass;',
        'show UiTokens, buildQxGlass;')
    ok(any(s == 'QxGlass' for _, s in undefined_symbols(bad1)),
       '负面：theme.dart show 漏 QxGlass 会被拦住')
    bad2 = dict(dart)
    bad2['lib/shared/widgets.dart'] = dart['lib/shared/widgets.dart'].replace(
        "import 'ui/adaptive.dart';\n", '')
    ok(any(s == 'Adaptive' for _, s in undefined_symbols(bad2)),
       '负面：widgets.dart 漏 adaptive.dart import 会被拦住')
    bad3 = dict(dart)
    bad3['lib/shared/widgets.dart'] = dart['lib/shared/widgets.dart'].replace(
        '_PosterScore(score: vod.score, scheme: scheme)',
        'ScoreBadge(score: vod.score, scheme: scheme)')
    ok(any(s == 'ScoreBadge' for _, s in undefined_symbols(bad3)),
       '负面：widgets.dart 引用 cinema.dart 的 ScoreBadge 会被拦住')

    # 三个具体修复标记，确认推上去的就是修好的版本
    ok('show UiTokens, QxGlass, buildQxGlass;' in theme,
       'theme.dart 显式导入 QxGlass 类型')
    ok("import 'ui/adaptive.dart';" in w,
       'widgets.dart 显式导入 Adaptive')
    ok('_PosterScore' in w and 'ScoreBadge(' not in w,
       'widgets.dart 用内部评分角标，不再跨库引用 ScoreBadge')
    # context.qx 是 kit.dart 的扩展，用到的文件必须 import
    qx_missing = [p for p, t in dart.items()
                  if ('context.qx' in t or 'c.qx' in t)
                  and p != 'lib/shared/ui/kit.dart'
                  and ('ui/kit.dart' not in t and "'kit.dart'" not in t)]
    ok(not qx_missing, f'context.qx 使用文件都有 kit.dart import（缺 {qx_missing}）')

    print(f'\n结果: {PASS} 通过 / {FAIL} 失败')
    return 0 if FAIL == 0 else 1


if __name__ == '__main__':
    _sys.exit(main())
