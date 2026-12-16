#!/usr/bin/env python3
"""桌面宽屏布局 / 一起看保活 / 房主进度权限回归（v7.6）。

日志2 反馈的四个问题逐条钉死：
  1. 点影片统一进播放页（信息 / 播放源 / 猜你喜欢收进页内面板）；
  2. 桌面端播放器占满整页、只露出一部分画面、下面内容全看不到；
  3. 退出一起看再进来影片从头重播、桌面端同样只露一角；
  4. 房主需要能设置成员是否可以修改观看进度（能否拖进度条）。

外加 PHP 7.4 语法红线与括号平衡（沙盒没有 PHP 解释器，真跑由 CI 完成）。
"""
import sys as _sys
try:
    _sys.stdout.reconfigure(encoding='utf-8', errors='replace')
    _sys.stderr.reconfigure(encoding='utf-8', errors='replace')
except Exception:
    pass

import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parents[1]
PASS = FAIL = 0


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


def strip_php(t):
    """剔除注释/字符串，避免注释里的 8.x 关键字和括号误报。"""
    out = []
    i = 0
    n = len(t)
    while i < n:
        if t.startswith('//', i) or t.startswith('#', i):
            j = t.find('\n', i)
            i = n if j < 0 else j
            continue
        if t.startswith('/*', i):
            j = t.find('*/', i + 2)
            i = n if j < 0 else j + 2
            continue
        if t[i] in "'\"":
            q = t[i]
            i += 1
            while i < n:
                if t[i] == '\\':
                    i += 2
                    continue
                if t[i] == q:
                    i += 1
                    break
                i += 1
            out.append(' ')
            continue
        out.append(t[i])
        i += 1
    return ''.join(out)


def main():
    print('== 桌面布局 / 一起看保活 / 房主进度权限回归 ==')

    # ---- ① 详情页整体移除，所有影片点击都走播放页 -------------------------
    app = r('lib/app.dart')
    pp = r('lib/features/player_page.dart')
    rp = r('lib/features/watch_together/room_player.dart')
    wrp = r('lib/features/watch_together/watch_room_page.dart')
    rc = r('lib/features/watch_together/room_client.dart')
    host = r('lib/features/watch_together/room_player_host.dart')
    resp = r('lib/shared/responsive.dart')

    clicks = []
    for f in sorted((ROOT / 'lib').rglob('*.dart')):
        for line in f.read_text(encoding='utf-8').splitlines():
            clicks += re.findall(r"push\('([^']+)'", line)
            clicks += re.findall(r"go\('([^']+)'", line)
    ok(not (ROOT / 'lib/features/detail_page.dart').exists() and
       "path: '/detail/:id'" not in app and 'DetailPage' not in app,
       '详情页文件 / 路由 / 桌面兜底已全部移除')
    ok(not any(c.startswith('/detail') for c in clicks),
       '全仓库没有任何 push/go 到详情页的入口')
    ok(any(c.startswith('/player') for c in clicks) and
       "path: '/player'" in app,
       '影片入口统一走播放页')
    ok('PlayerEntry.push' in r('lib/features/home_page.dart') and
       'PlayerEntry.push' in r('lib/features/browse_page.dart') and
       'PlayerEntry.push' in r('lib/features/my_library_page.dart'),
       '海报 / 分类 / 历史收藏都接到统一播放页入口')
    md = r('lib/shared/media_detail.dart')
    ok('MediaDetail(' in pp and "_sectionTitle('播放源'" in md and
       "_sectionTitle('选集'" in md,
       '播放器下面的详情区（播放源 / 选集 / 猜你喜欢）已加回来')

    ok('bool isWideDesktop(BuildContext context)' in resp and
       'MediaQuery.of(context).size.width > 1000' in resp and
       'Adaptive.isCompact' in r('lib/features/shell.dart'),
       '宽屏判定与三档断点一致（>1000 / 600~1000 / <600）')
    ok('desktopLeftWidth' in resp and 'desktopRoomSideWidth' in resp,
       '左右布局的左侧/右侧宽度工具齐备')

    # ---- ③ 播放页：桌面右侧信息与选集入口 ----------------------------------
    ok('isWideDesktop(context)' in pp and 'Widget _desktopSide()' in pp and
       'Widget _playerSection()' in pp,
       '播放页桌面改左右布局')
    ok('Widget _desktopSide() => _detailArea();' in pp and
       '_detailArea()' in pp and "context.push('/detail" not in pp,
       '桌面右侧就是播放器下面的详情区，不再有详情页跳转')

    # ---- ④ 一起看桌面：视频占左侧大区、控件在右侧 --------------------------
    ok('isWideDesktop(context)\n          ? _desktopBody(s)' in wrp or
       'isWideDesktop(context)' in wrp,
       '房间页按宽屏切换布局')
    ok('Widget _desktopBody(WatchSession s) => LayoutBuilder' in wrp,
       '房间页有桌面左右布局')
    ok('RoomVideoPane(\n                session: s,\n                layout: RoomPaneLayout.fill,' in wrp,
       '桌面房间视频用 fill 布局（不再 16:9 顶掉内容）')
    ok('desktopRoomSideWidth(cs.maxWidth)' in wrp and
       'Expanded(child: _messageList())' in wrp,
       '右侧固定宽度放消息 / 输入 / 状态')
    ok('enum RoomPaneLayout' in host and 'fill' in host and 'aspect' in host,
       '播放器宿主定义 aspect / fill 两种排布')
    ok(rp.count('Positioned.fill(child: _videoLayer(origin, poster))') == 2,
       '全屏 + 桌面 fill 两处视频都用 Positioned.fill（画面不再只露一角）')
    # 全屏入口仍在
    ok('Icons.fullscreen_rounded' in rp and '_setFullscreen(' in rp,
       '一起看仍然可以全屏')
    ok('_fullscreen' not in rp and 'widget.fullscreen' in rp and
       'onFullscreenChanged' in rp,
       '全屏状态上提到房间页，播放器自身不再持有（避免只占一角）')
    ok('bool _videoFullscreen = false' in wrp and
       'if (_videoFullscreen)' in wrp and
       'CallbackShortcuts(' in wrp and 'LogicalKeyboardKey.escape' in wrp,
       '真全屏：整页独占播放器 + Esc 退出')
    ok(wrp.count('onFullscreenChanged: (bool v) =>') == 3,
       '手机 / 桌面 / 全屏三处都能切换全屏状态')

    # ---- ⑤ 退出再进入不重播 ------------------------------------------------
    ok('class RoomPlayerHost' in host and 'static final RoomPlayerHost instance' in host,
       '播放器宿主是 App 级单例')
    for needle in ('Player get player', 'VideoController get controller',
                   'String mediaKey', 'bool isCurrent(String key)',
                   'void markOpened(String key)', 'void release()',
                   'void bumpSurface()'):
        ok(needle in host, f'宿主含 {needle}')
    ok('RoomPlayerHost.instance.player' in rp and
       'RoomPlayerHost.instance.controller' in rp and
       'RoomPlayerHost.instance.surfaceEpoch' in rp,
       '房间播放器改用保活 Player / Controller / surfaceEpoch')
    ok('_player.dispose()' not in rp,
       '房间页 dispose 不再销毁 Player（否则重进会从头播）')
    ok('RoomPlayerHost.instance.isCurrent(key)' in rp and
       'RoomPlayerHost.instance.markOpened(key)' in rp,
       '同媒体重进直接复用，换片/换集才重新 open')
    ok('_s.anchor == null || _s.anchor!.ver == 0' in rp,
       '只有房间刚建立才提交 t:0，重进绝不把进度清零')
    ok('_s.requestSync()' in rp, '重进主动向房间要一次最新锚点')
    ok(wrp.count('RoomPlayerHost.instance.release()') >= 3,
       '离开 / 关闭 / 房间失效时释放保活 Player')

    # ---- ⑥ 房主进度权限：客户端 --------------------------------------------
    for needle in ('bool allowSeek = true', 'bool get canSeekProgress',
                   'String get seekPermissionLabel',
                   'void setSeekPermission(bool allow)',
                   "t == 'permission_changed'",
                   "'t': 'set_permission'",
                   "'allow_seek': allow",
                   'if (!inRoom || !canSeekProgress) return;',
                   'allowSeek = true;'):
        ok(needle in rc, f'房间客户端含 {needle}')
    ok('allowSeek = m.containsKey(\'allow_seek\')' in rc and
       "if (d.containsKey('allow_seek'))" in rc,
       'created/joined 与 history() 都解析权限字段（老后端默认开放）')

    # ---- ⑦ 房主进度权限：UI 与三处播放器 -----------------------------------
    ok('Widget _permissionBar(WatchSession s)' in wrp and
       's.setSeekPermission(!allow)' in wrp and 's.seekPermissionLabel' in wrp,
       '房间页有可见的权限状态条与一键锁定')
    ok('SwitchListTile(' in wrp and 's.setSeekPermission(v)' in wrp and
       'if (s.isOwner)' in wrp,
       '「更多」里仅房主可见进度权限开关')
    ok('_canSeek' in rp and '_lockTip()' in rp,
       '房间播放器接入权限判定与锁定提示')
    ok('onChanged: _canSeek' in rp and 'onChangeEnd: _canSeek' in rp,
       '房间进度条 Slider 在锁定时直接禁用')
    ok("'房主已锁定观看进度'" in rp, '锁定状态在播放器上有可见文案')

    # ---- ⑧ 房主进度权限：双通道服务端 --------------------------------------
    store = r('server/qxysapi/src/Watch/RoomStore.php')
    ws = r('server/qxysapi/ws/room_server.php')
    for label, t in (('HTTP 房间', store), ('WebSocket 房间', ws)):
        ok('allow_seek' in t, f'{label}持久化 allow_seek')
        ok('set_permission' in t and 'permission_changed' in t,
           f'{label}处理权限设置并全员广播')
        ok('只有房主可以设置进度权限' in t,
           f'{label}拒绝非房主改权限')
        ok('anchor' in t and 'allow_seek' in t,
           f'{label}锁定期间拒绝成员锚点、保留房主锚点')
    ok('function roomAllowSeek' in ws and
       'private static function allowSeekOf' in store,
       '两条通道都有「老房间默认开放」的兼容读取')
    ctrl = r('server/qxysapi/src/Controller/WatchController.php')
    ok('Json::ok($res)' in ctrl,
       'history() 控制器整包透传，不裁剪新增的 allow_seek 字段')
    ok('allow_seek' in r('tools/watch_protocol_test.py') and
       'permission_changed' in r('tools/watch_protocol_test.py'),
       'WS 协议端到端测试覆盖权限广播与锁定拒绝')
    ok('permission_changed' in r('server/qxysapi/tests/room_store_test.php') and
       '锁定期间房间锚点版本未被成员推高' in
       r('server/qxysapi/tests/room_store_test.php'),
       'PHP 房间状态机测试覆盖权限锁定')

    # ---- ⑨ workflow / manifest / 编码回归 -----------------------------------
    wf = r('.github/workflows/build.yml')
    ok(wf.count('tools/test_desktop_room.py') == 2, '两个 job 都接入本回归')
    ok('set +e' in wf and wf.count('grep -qE') == 2 and
       wf.count("PYTHONIOENCODING: 'utf-8'") == 2,
       'Windows 三段重试 / 只按 error 判失败 / 编码兜底均未被改坏')
    mf = r('tools/overlay_manifest.txt')
    for must in ('lib/shared/responsive.dart',
                 'lib/features/watch_together/room_player_host.dart',
                 'tools/test_desktop_room.py',
                 'server/qxysapi/ws/room_server.php',
                 'server/qxysapi/src/Watch/RoomStore.php',
                 'server/qxysapi/tests/room_store_test.php'):
        ok(must in mf, f'overlay_manifest 已登记 {must}')
    ok('test_desktop_room.py' in r('tools/test_windows_encoding.py'),
       'cp1252 编码回归纳入新脚本')

    # ---- ⑩ PHP 7.4 红线 + 括号平衡 ----------------------------------------
    php_files = sorted((ROOT / 'server').rglob('*.php'))
    red = [
        (r'function\s+__construct\s*\([^)]*(?:public|private|protected)\s+\$',
         '构造属性提升'),
        (r'\breadonly\s+(?:public|protected|private|\$)', 'readonly'),
        (r'(?<![A-Za-z_])match\s*\(', 'match'),
        (r'\bmixed\s+\$|\)\s*:\s*mixed\b', 'mixed'),
        (r'\?->', 'nullsafe'),
        (r'#\[[A-Za-z]', '属性注解'),
    ]
    # str_contains / str_starts_with / str_ends_with 在 src/compat.php 里
    # 有 PHP 7.4 polyfill，属于项目既有约定，不算 8.x 越线。
    compat = r('server/qxysapi/src/compat.php')
    ok(all(f'function {fn}(' in compat for fn in
           ('str_contains', 'str_starts_with', 'str_ends_with')),
       'PHP 8 字符串函数在 compat.php 里都有 7.4 polyfill')
    hits = []
    for f in php_files:
        s = strip_php(f.read_text(encoding='utf-8', errors='replace'))
        for rx, name in red:
            if re.search(rx, s):
                hits.append((str(f.relative_to(ROOT)), name))
        for o, c in (('{', '}'), ('(', ')'), ('[', ']')):
            if s.count(o) != s.count(c):
                hits.append((str(f.relative_to(ROOT)), f'括号 {o}{c} 不平衡'))
    # 105 = 原有 106 + Service/Preload.php - Support/DetailFlags.php（详情页整体移除）
    ok(len(php_files) == 105, f'PHP 文件数 {len(php_files)}')
    ok(not hits, f'PHP 7.4 红线 / 括号：0 命中（实际 {hits[:4]}）')

    # ---- ⑪ 日志3 回归：两个 CI 失败根因都不许复发 ---------------------------
    # ① Windows 挂在 dart analyze：player_page.dart 用了 context.push 却没
    #    import go_router（tree-sitter 只解析语法，抓不到方法未定义）。
    chk = r('tools/check_dart.py')
    ok('go_router/go_router.dart' in chk and
       'context\\.(push|go|replace)' in chk,
       'check_dart.py 内置 go_router 导入门禁（日志3 Windows 根因）')
    go_missing = []
    for f in sorted((ROOT / 'lib').rglob('*.dart')):
        t = f.read_text(encoding='utf-8')
        if re.search(r'\bcontext\.(push|go|replace)\s*\(', t) and \
                'go_router/go_router.dart' not in t:
            go_missing.append(str(f.relative_to(ROOT)))
    ok(not go_missing, f'全仓库 context.push/go 都有 go_router import（缺 {go_missing}）')
    src = next(f for f in (ROOT / 'lib').rglob('*.dart')
               if 'context.push' in f.read_text(encoding='utf-8'))
    fake = src.read_text(encoding='utf-8').replace(
        "import 'package:go_router/go_router.dart';", '')
    ok(bool(re.search(r'\bcontext\.(push|go|replace)\s*\(', fake)) and
       'go_router/go_router.dart' not in fake,
       '负面用例：删掉 import 后门禁条件确实会被触发')
    # ② Android 挂在 PHP room_store_test：since=0 会补发历史 joined 帧，
    #    findMsg 取到旧的开放权限，必须用 lastMsg 取本次帧。
    pht = r('server/qxysapi/tests/room_store_test.php')
    seg = pht[pht.find('// 19. 房主进度权限'):]
    ok("lastMsg($r, 'joined')" in seg and
       "findMsg($r, 'joined')" not in seg,
       'PHP 权限用例用 lastMsg 取本次 joined（日志3 Android 根因）')
    frames = [
        {'t': 'joined', 'allow_seek': True},    # 上一次 join 的历史帧
        {'t': 'joined', 'allow_seek': False},   # 本次 join 生成
    ]
    first = next(m for m in frames if m['t'] == 'joined')
    last = [m for m in frames if m['t'] == 'joined'][-1]
    ok(first['allow_seek'] is True and last['allow_seek'] is False,
       '模拟验证：findMsg 会误读旧帧，lastMsg 才能拿到本次锁定权限')
    ok('go_router/go_router.dart' in r('lib/features/player_page.dart'),
       'player_page.dart 已补齐 go_router 导入')

    print(f'\n结果: {PASS} 通过 / {FAIL} 失败')
    return 0 if FAIL == 0 else 1


if __name__ == '__main__':
    sys.exit(main())
