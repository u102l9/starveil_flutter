#!/usr/bin/env python3
"""视频加载遮罩状态机测试（真实执行 Python，复刻 VideoLoadWatcher 判定逻辑）。

黑屏优化的核心不是画得多好看，而是「什么时候盖、什么时候揭」：
盖早了挡住画面、揭早了又露黑屏。这里把判定逻辑抽出来逐帧验证，
并核对 Dart 源码里的 8 秒慢提示 / 15 秒强制揭盖常量。
"""
# ---------------------------------------------------------------------------
# Windows runner 的 Python stdout 默认 cp1252：日志12 里中文 print 直接抛
# UnicodeEncodeError，把整个打包 step 挂掉（Linux UTF-8 不会暴露）。
# 在任何输出之前强制把 stdout / stderr 切成 UTF-8，两端行为一致。
# reconfigure 需要 Python 3.7+；老版本 / 非标准流一律静默跳过。
# ---------------------------------------------------------------------------
import sys as _sys
try:
    _sys.stdout.reconfigure(encoding='utf-8', errors='replace')
    _sys.stderr.reconfigure(encoding='utf-8', errors='replace')
except Exception:
    pass
# ---------------------------------------------------------------------------
import pathlib
import sys

PASS = FAIL = 0


def ok(cond, name):
    global PASS, FAIL
    if cond:
        PASS += 1
        print(f"  PASS  {name}")
    else:
        FAIL += 1
        print(f"  FAIL  {name}")


class CoverState:
    """复刻 _VideoLoadWatcherState._check 的状态转移。"""

    def __init__(self, resolving=True, enabled=True):
        self.cover = True
        self.phase = 'resolving' if resolving else 'connecting'
        self.saw_buffering = False
        self.started = False
        self.resolving = resolving
        self.enabled = enabled

    def tick(self, buffering=False, playing=False, position_ms=0, force=False):
        if force:
            if self.cover:
                self.cover = False
            return
        if not self.enabled:
            self.cover = False
            return
        if self.resolving:
            self.phase = 'resolving'
            return
        if buffering:
            self.saw_buffering = True
            self.cover = True
            self.phase = 'buffering'
            return
        ready = (self.saw_buffering or playing or position_ms > 0) and not buffering
        if ready and self.cover:
            self.started = True
            self.cover = False
            self.phase = 'connecting'

    def set_resolving(self, v):
        if v and not self.resolving:
            self.cover = True
            self.saw_buffering = False
            self.started = False
            self.phase = 'resolving'
        elif not v and self.resolving:
            self.phase = 'connecting'
        self.resolving = v


def label(phase, seconds):
    if seconds >= 8:
        return '网络有点慢，还在努力加载'
    if phase == 'resolving':
        return '正在获取播放地址…' if seconds >= 3 else '正在准备播放…'
    if phase == 'connecting':
        return '正在连接视频…' if seconds >= 3 else '马上就好…'
    return '缓冲中，马上继续播放'


def main():
    print("== 视频加载遮罩状态机 ==")

    # 1. 解析阶段（还没拿到播放地址）必须一直盖着黑屏
    st = CoverState(resolving=True)
    for _ in range(20):
        st.tick(buffering=False, playing=False, position_ms=0)
    ok(st.cover and st.phase == 'resolving', '解析中始终盖住，不露黑屏')

    # 2. 打开视频后：先缓冲，再出画面
    st.set_resolving(False)
    for _ in range(10):
        st.tick(buffering=True, playing=False, position_ms=0)
    ok(st.cover and st.saw_buffering, '缓冲中保持遮罩')
    st.tick(buffering=False, playing=True, position_ms=0)
    ok(not st.cover, '缓冲结束立刻揭盖')

    # 3. 本地秒开（从未观察到 buffering=true）也能揭盖
    st2 = CoverState(resolving=False)
    st2.tick(buffering=False, playing=True, position_ms=0)
    ok(not st2.cover, '秒开视频不会一直盖着动画')

    # 4. 播放中二次缓冲：显示「缓冲中」而不是一直黑
    st.tick(buffering=True, playing=True, position_ms=30000)
    ok(st.cover and st.phase == 'buffering', '二次缓冲显示缓冲中文案')
    st.tick(buffering=False, playing=True, position_ms=30000)
    ok(not st.cover, '二次缓冲结束再次揭盖')

    # 5. 15 秒兜底：哪怕播放器状态一直不就绪，也强制揭盖
    st3 = CoverState(resolving=False)
    for _ in range(75):  # 200ms * 75 = 15s
        st3.tick(buffering=False, playing=False, position_ms=0)
    ok(st3.cover, '状态一直不就绪时遮罩仍在（等待兜底）')
    st3.tick(force=True)
    ok(not st3.cover, '15 秒强制揭盖，动画不会永远挡着视频')

    # 6. 外部已有错误页：立即揭盖，别盖住错误提示
    st4 = CoverState(resolving=False, enabled=False)
    st4.tick(buffering=False, playing=False, position_ms=0)
    ok(not st4.cover, 'enabled=false 时立刻揭盖显示错误')

    # 7. 重新换集：回到解析阶段要重新盖住
    st.set_resolving(True)
    ok(st.cover and st.phase == 'resolving', '换集重新盖住旧画面')
    st.set_resolving(False)
    ok(st.phase == 'connecting', '换集解析完成后切回连接阶段')

    # 8. 文案分阶段 + 慢速提示
    ok(label('resolving', 0) == '正在准备播放…', '0-2s 准备文案')
    ok(label('resolving', 4) == '正在获取播放地址…', '3-7s 解析文案')
    ok(label('connecting', 4) == '正在连接视频…', '3-7s 连接文案')
    ok('慢' in label('buffering', 9), '超过 8 秒出现慢速提示')
    ok(label('buffering', 2) == '缓冲中，马上继续播放', '缓冲文案')

    # 9. Dart 源码常量一致性
    src = (pathlib.Path(__file__).resolve().parents[1]
           / 'lib/shared/video_loading.dart').read_text(encoding='utf-8')
    ok('_seconds >= 8' in src, 'Dart 源码里有 8 秒慢提示')
    ok('Duration(seconds: 15)' in src, 'Dart 源码里有 15 秒强制揭盖')
    ok('SweepGradient(' in src and 'RotationTransition(' in src,
       'Dart 源码里确实有旋转光环动画')
    ok('onRetry' in src and 'onSwitchSource' in src, '慢速时可重试 / 换线路')

    print(f"\n结果: {PASS} 通过 / {FAIL} 失败")
    return 0 if FAIL == 0 else 1


if __name__ == '__main__':
    sys.exit(main())
