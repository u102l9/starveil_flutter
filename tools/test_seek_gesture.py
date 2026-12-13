#!/usr/bin/env python3
"""播放器滑动 seek / 无用控件清理回归。

1) 用纯 Python 复刻 PlayerSeekGesture 的位移→秒数映射，验证累计位移、
   正负方向、片头/片尾夹紧、时长未知时的兜底上限；
2) 静态断言三处播放器都接入共用手势层、松手只提交一次、
   投屏/电量/发弹幕占位/下载等死控件确实被删干净、而倍速/选集等
   真控件还在；
3) 断言 workflow 两端都接入本回归、覆盖包清单已登记新文件。
"""
import sys as _sys
try:
    _sys.stdout.reconfigure(encoding='utf-8', errors='replace')
    _sys.stderr.reconfigure(encoding='utf-8', errors='replace')
except Exception:
    pass

import pathlib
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


def map_target(base_ms, duration_ms, accum_dx, seconds_per_pixel=0.25):
    """与 lib/shared/player_seek_gesture.dart 的 _update 完全同构。"""
    delta_sec = round(accum_dx * seconds_per_pixel)
    max_ms = duration_ms if duration_ms > 0 else 2147483000
    ms = base_ms + delta_sec * 1000
    return max(0, min(ms, max_ms))


def main():
    print('== 播放器滑动 seek / 无用控件清理回归 ==')

    # ---- 1) 映射逻辑（不依赖 Flutter SDK） ----
    dur = 3600 * 1000
    ok(map_target(120000, dur, 400) == 220000, '右滑 400px → 前进 100 秒')
    ok(map_target(120000, dur, -400) == 20000, '左滑 400px → 后退 100 秒')
    ok(map_target(120000, dur, 200 + 200) == 220000,
       '多帧 delta 累加而不是只看最后一帧')
    ok(map_target(30000, dur, -10000) == 0, '后退越过片头 → 夹到 0')
    ok(map_target(3500000, dur, 10000) == dur, '前进越过片尾 → 夹到总时长')
    ok(map_target(0, 0, 400) == 100000, '时长未知 → 仍可前进且用兜底上限')
    ok(map_target(0, 0, -400) == 0, '时长未知 + 后退 → 夹到 0')
    ok(map_target(60000, dur, 0) == 60000, '零位移 → 目标不变')

    # ---- 2) 共用手势层存在且契约完整 ----
    g = r('lib/shared/player_seek_gesture.dart')
    for needle in ('class PlayerSeekGesture', 'onHorizontalDragStart',
                   'onHorizontalDragUpdate', 'onHorizontalDragEnd',
                   'onHorizontalDragCancel', 'onDoubleTap', 'onSeek',
                   'IgnorePointer', 'secondsPerPixel', 'clamp(0, maxMs)'):
        ok(needle in g, f'手势层含 {needle}')
    ok('withOpacity' in g and 'withValues' not in g,
       '只用 3.24/3.29 都有的 withOpacity，不用 withValues')
    ok('setState(() {})' in g and 'onSeek!(target)' in g,
       '拖动只本地预览，松手才回调一次')

    # ---- 3) 两处播放器都接入 ----
    players = {
        'lib/features/player_page.dart': '独立播放页',
        'lib/features/watch_together/room_player.dart': '一起看房间',
    }
    for rel, label in players.items():
        t = r(rel)
        ok('PlayerSeekGesture(' in t, f'{label}接入共用手势层')
        ok('onDoubleTap:' in t, f'{label}双击播放/暂停未丢')
        ok('onSeek:' in t, f'{label}松手 seek 回调已接')
        ok('void _seekTo(Duration target)' in t, f'{label}有统一跳转方法')
        ok('ValueKey<int>(_surfaceEpoch)' in t or
           'ValueKey<int>(surfaceEpoch)' in t,
           f'{label}后台恢复重建纹理未丢')

    # ---- 4) 没用的控件确实删干净 ----
    pp = r('lib/features/player_page.dart')
    rp = r('lib/features/watch_together/room_player.dart')
    dead = ('NativeBridge.cast', 'onCast:', 'tv_outlined', 'cast_rounded',
            'battery_full', '点我发送弹幕', '暂不支持下载', 'Icons.download_outlined')
    for rel, label in players.items():
        t = r(rel)
        for d in dead:
            ok(d not in t, f'{label}已移除死控件 {d}')
    # 重复弹幕图标：全屏底栏原来有两个都绑 onToggleDanmaku 的图标
    ctl = r('lib/shared/player_controls.dart')
    ok(ctl.count('onTap: onToggleDanmaku') == 1,
       '全屏底栏只留一个弹幕开关，重复图标已删')
    ok('controls: (state) => const SizedBox.shrink()' in pp and
       'class InlineControls' in ctl and 'InlineControls(' in pp,
       '播放器必须用覆盖式自定义控件并关掉 media_kit 自带控件')
    ok('Brand.surfaceContainerLow' not in ctl,
       '控件不该是画面下方的不透明工具栏')
    # 详情页已移除：选集 / 线路面板接在播放页里
    ok(not (ROOT / 'lib/features/detail_page.dart').exists() and
       'MediaDetail(' in pp and "_sectionTitle('选集'" in
       (ROOT / 'lib/shared/media_detail.dart').read_text(encoding='utf-8'),
       '详情页已删且播放源/选集详情区加回播放页')
    ok('PopupMenuButton<double>' in ctl, '播放页倍速菜单仍在')
    ok('Icons.replay_10_rounded' in rp and 'Icons.forward_10_rounded' in rp,
       '房间页 ±10 秒按钮仍在')

    # ---- 5) workflow / manifest ----
    wf = r('.github/workflows/build.yml')
    ok(wf.count('tools/test_seek_gesture.py') == 2, '两个 job 都接入本回归')
    ok('set +e' in wf and 'build_once()' in wf, 'Windows 三段重试未被改坏')
    ok(wf.count('grep -qE') == 2, '只按 error 判失败的门禁未变')
    ok(wf.count("PYTHONIOENCODING: 'utf-8'") == 2, '两端编码兜底未变')

    mf = r('tools/overlay_manifest.txt')
    for must in ('lib/shared/player_seek_gesture.dart',
                 'tools/test_seek_gesture.py',
                 'tools/test_gradle_429_retry.py'):
        ok(must in mf, f'overlay_manifest 已登记 {must}')

    # ---- 6) Windows 自检不再自挂 ----
    retry = r('tools/test_gradle_429_retry.py')
    ok('IS_WINDOWS' in retry and "env['QXYS_STUB_COUNT_FILE'] = 'count'" in retry,
       '日志1：429 回归在 Windows 跳过桩用例 + 相对计数文件，不再误报 FAIL')

    print(f'\n结果: {PASS} 通过 / {FAIL} 失败')
    return 0 if FAIL == 0 else 1


if __name__ == '__main__':
    sys.exit(main())
