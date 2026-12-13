#!/usr/bin/env python3
"""日志11 回归：workflow 的「仅 error 判失败」逻辑必须准确。

复刻 workflow 里的 grep 判定，用日志11 的真实行做输入：
  - 语法 error 行 → 判失败（终止构建）
  - info / warning 行（92+ 个 lint）→ 判通过，不阻塞打包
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


# 与 workflow 里的 grep -qE 完全一致
PAT = re.compile(r'^\s*error\s*-')


def gate(log_lines):
    return any(PAT.match(l) for l in log_lines)


def main():
    print('== 日志11 analyze 门禁回归 ==')
    # 日志11 里 analyzer 的真实输出（去掉 Actions 时间戳前缀）
    error_line = ("  error - features/player_page.dart:631:13 - "
                  "Expected 'else' or comma. - expected_else_or_comma")
    info_lines = [
        "   info - features/user_page.dart:16:3 - Constructors in '@immutable' "
        "classes should be declared as 'const'. - prefer_const_constructors_in_immutables",
        "   info - features/watch_together/room_player.dart:44:10 - "
        "The private field _rate could be 'final'. - prefer_final_fields",
        "   info - features/watch_together/watch_hub_page.dart:161:30 - "
        "Don't use 'BuildContext's across async gaps. - use_build_context_synchronously",
    ]
    warning_lines = [
        "warning - features/watch_together/room_client.dart:283:43 - "
        "Unnecessary cast. Try removing the cast. - unnecessary_cast",
        "warning - shared/video_loading.dart:350:7 - The value of the field "
        "_ticks isn't used. - unused_field",
    ]

    ok(gate([error_line] + info_lines + warning_lines),
       '日志11 原样（1 error + 99 issues）→ 判失败')
    ok(not gate(info_lines + warning_lines),
       '只有 info / warning（lint）→ 判通过，不阻塞打包')
    ok(not gate(["99 issues found.", ""]), '汇总行不误判')
    ok(gate(["  error - lib/a.dart:1:1 - undefined getter 'x' - undefined_getter"]),
       '其他 error 也能拦住')
    ok(not gate(["  ERROR - something", "error: not analyzer format"]),
       '非 analyzer 格式的 error 文本不误判')

    wf = (ROOT / '.github/workflows/build.yml').read_text(encoding='utf-8')
    ok(wf.count('grep -qE') == 2, '两个 job 都用了「仅 error 判失败」')
    ok(wf.count('dart analyze lib --no-fatal-warnings 2>&1 | tee') == 2,
       'analyzer 输出全量保留到日志')
    ok('voice_toggle' not in wf and 'patch_webrtc' not in wf,
       'CI 仍保留已移除的 WebRTC 降级 / 补丁步骤')
    ok("name: 旗星影视 构建" in wf and 'build-apk' in wf and 'build-exe' in wf,
       'workflow 两个打包 job 完整')

    # 真实源码断言（详情页已整体移除）
    ok(not (ROOT / 'lib/features/detail_page.dart').exists() and
       'DetailPage' not in (ROOT / 'lib/app.dart').read_text(encoding='utf-8'),
       '详情页文件 / 路由已移除')
    ok('class PlayerPage' in (ROOT / 'lib/features/player_page.dart').read_text(encoding='utf-8'),
       '唯一的播放页仍在')

    print(f'\n结果: {PASS} 通过 / {FAIL} 失败')
    return 0 if FAIL == 0 else 1


if __name__ == '__main__':
    sys.exit(main())
