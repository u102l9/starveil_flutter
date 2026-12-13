#!/usr/bin/env python3
"""编码回归：所有 CI 会执行的 Python 脚本必须在 cp1252（Windows 默认）下能跑。

windows-2022 的 Python stdout 默认 cp1252，中文 print 会抛
UnicodeEncodeError，日志12 里第一行 print 就把整个 EXE 打包挂了。
本测试用 PYTHONIOENCODING=cp1252 真实起子进程跑每个脚本，断言无编码崩溃。
"""
import os
import pathlib
import subprocess
import sys

try:
    sys.stdout.reconfigure(encoding='utf-8', errors='replace')
    sys.stderr.reconfigure(encoding='utf-8', errors='replace')
except Exception:
    pass

ROOT = pathlib.Path(__file__).resolve().parents[1]
# CI 里真正会执行的脚本（Android 全跑、Windows 跑其中一部分）
SCRIPTS = [
    'tools/check_dart.py',
    'tools/check_dart_syntax.py',
    'tools/check_features.py',
    'tools/test_syntax_gate.py',
    'tools/test_analyze_gate.py',
    'tools/video_loading_state_test.py',
    'tools/test_android_patch.py',
    'tools/test_gradle_429_retry.py',
    'tools/test_seek_gesture.py',
    'tools/test_desktop_room.py',
    'tools/test_ui_design.py',
    'tools/test_watch_flow.py',
    'tools/watch_protocol_test.py',
    'ci/patch_android.py',
    'ci/patch_kotlin.py',
]
PASS = FAIL = 0


def ok(cond, name):
    global PASS, FAIL
    if cond:
        PASS += 1
        print(f'  PASS  {name}')
    else:
        FAIL += 1
        print(f'  FAIL  {name}')


def main():
    print('== 编码回归（PYTHONIOENCODING=cp1252 真实子进程） ==')
    env = dict(os.environ)
    env['PYTHONIOENCODING'] = 'cp1252'

    for rel in SCRIPTS:
        f = ROOT / rel
        if not f.exists():
            ok(False, f'{rel}: 文件不存在')
            continue
        # ci/patch_*.py 会改工作区文件：放到临时副本里跑，零副作用。
        if rel.startswith('ci/'):
            import tempfile
            import shutil
            with tempfile.TemporaryDirectory() as td:
                d = pathlib.Path(td)
                (d / rel).parent.mkdir(parents=True, exist_ok=True)
                shutil.copy(ROOT / rel, d / rel)
                try:
                    r = subprocess.run([sys.executable, rel], cwd=d, env=env,
                                       capture_output=True, timeout=120)
                except subprocess.TimeoutExpired:
                    ok(False, f'{rel}: 超时')
                    continue
        else:
            try:
                r = subprocess.run([sys.executable, rel], cwd=ROOT, env=env,
                                   capture_output=True, timeout=180)
            except subprocess.TimeoutExpired:
                ok(False, f'{rel}: 超时')
                continue
        err = (r.stderr or b'').decode('utf-8', errors='replace')
        crashed = ('UnicodeEncodeError' in err or 'charmap' in err or
                   'UnicodeDecodeError' in err)
        # 只验证「编码不崩」：缺依赖 / 没模板 / 断言失败都由各自测试覆盖。
        ok(not crashed, f'{rel}: cp1252 下无编码崩溃 (exit={r.returncode})')
        if crashed:
            print('        ', err.strip().splitlines()[-1][:160])

    # 静态兜底：每个脚本都必须带 UTF-8 reconfigure
    for rel in SCRIPTS:
        f = ROOT / rel
        if f.exists():
            src = f.read_text(encoding='utf-8')
            ok('reconfigure' in src and 'utf-8' in src,
               f'{rel}: 自带 UTF-8 输出兜底')

    wf = (ROOT / '.github/workflows/build.yml').read_text(encoding='utf-8')
    ok(wf.count("PYTHONIOENCODING: 'utf-8'") == 2,
       'workflow 两个 job 都设了 PYTHONIOENCODING=utf-8')
    ok('test_windows_encoding.py' in wf, 'CI 已接入本编码回归')

    # 覆盖包清单完整性（日志12 根因：清单散落漏文件）
    mf = ROOT / 'tools/overlay_manifest.txt'
    ok(mf.exists(), '覆盖包 manifest 存在')
    if mf.exists():
        listed = [ln.strip() for ln in mf.read_text(encoding='utf-8').splitlines()
                  if ln.strip() and not ln.strip().startswith('#')]
        for must in ['lib/features/watch_together/room_client.dart',
                     'lib/features/watch_together/room_player.dart',
                     'lib/features/task_page.dart',
                     'lib/core/navigation/player_entry.dart',
                     'lib/shared/media_picker.dart',
                     'lib/features/player_page.dart',
                     'ci/patch_kotlin.py',
                     'tools/test_windows_encoding.py',
                     '.github/workflows/build.yml']:
            ok(must in listed, f'manifest 含 {must}')
        ok(all((ROOT / n).exists() for n in listed),
           f'manifest 里 {len(listed)} 个文件全部真实存在')

    print(f'\n结果: {PASS} 通过 / {FAIL} 失败')
    return 0 if FAIL == 0 else 1


if __name__ == '__main__':
    sys.exit(main())
