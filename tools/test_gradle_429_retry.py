#!/usr/bin/env python3
"""日志0_1 回归：Gradle 依赖被 Maven Central 限流（429）时，构建必须能自愈。

真实起 bash 跑 ci/build_apk_with_retry.sh，用 flutter 桩复现四种场景：
  1. 首次成功            → 只跑 1 次
  2. 前两次 429、第三次成功 → 退避重试后成功
  3. 非限流的真实编译错误   → 立即失败，不重试（保留现场）
  4. 一直 429             → 达到上限后失败，不无限循环

另外静态断言 workflow 已接入脚本、Gradle 缓存、两端自检，且旧的
Windows 三段重试 / analyze 门禁 / 编码兜底没被改坏。
"""
import sys as _sys
try:
    _sys.stdout.reconfigure(encoding='utf-8', errors='replace')
    _sys.stderr.reconfigure(encoding='utf-8', errors='replace')
except Exception:
    pass

import os
import pathlib
import shutil
import subprocess
import sys
import tempfile

ROOT = pathlib.Path(__file__).resolve().parents[1]
# 日志1：Windows runner 的 Git Bash 子进程里，Windows 风格绝对路径
# （D:\a\_temp\...\count）在 bash 重定向中不可用，桩文件的计数永远读不回，
# 4 个真实用例会集体误报 FAIL，把整个 EXE job 挡在编译之前。
# 该回归验证的是 Android/Linux 专用的 ci/build_apk_with_retry.sh，
# 由 Android job 在 Linux 上真跑；Windows 侧只执行静态断言。
IS_WINDOWS = sys.platform.startswith('win')
PASS = FAIL = 0


def ok(cond, name):
    global PASS, FAIL
    if cond:
        PASS += 1
        print(f'  PASS  {name}')
    else:
        FAIL += 1
        print(f'  FAIL  {name}')


STUB = r'''#!/usr/bin/env bash
n=0
f="${QXYS_STUB_COUNT_FILE}"
if [ -f "$f" ]; then n=$(cat "$f"); fi
n=$((n + 1)); echo "$n" > "$f"
case "${QXYS_STUB_MODE}" in
  ok)
    echo "Built build/app/outputs/flutter-apk/app-release.apk"
    exit 0 ;;
  fail429)
    if [ "$n" -lt "${QXYS_STUB_SUCCEED_AT:-99}" ]; then
      echo "FAILURE: Build failed with an exception."
      echo "Could not GET https://repo.maven.apache.org/maven2/x.pom Received status code 429 from server: Too Many Requests"
      echo "[!] Gradle threw an error while downloading artifacts from the network."
      exit 1
    fi
    echo "Built build/app/outputs/flutter-apk/app-release.apk"
    exit 0 ;;
  failOther)
    echo "FAILURE: Build failed with an exception."
    echo "  error - lib/a.dart:1:1 - undefined getter 'x' - undefined_getter"
    exit 1 ;;
  always429)
    echo "Received status code 429 from server: Too Many Requests"
    exit 1 ;;
  *)
    echo "unknown stub mode"; exit 2 ;;
esac
'''


def run_case(script_src, mode, max_tries, succeed_at, extra=None):
    """在临时目录里用真 bash + flutter 桩跑一次重试脚本。"""
    with tempfile.TemporaryDirectory() as td:
        d = pathlib.Path(td)
        bindir = d / 'bin'
        bindir.mkdir()
        stub = bindir / 'flutter'
        stub.write_text(STUB, encoding='utf-8')
        try:
            stub.chmod(0o755)
        except Exception:
            pass
        (d / 'ci').mkdir()
        (d / 'ci' / 'build_apk_with_retry.sh').write_text(script_src, encoding='utf-8')
        count_file = d / 'count'
        env = dict(os.environ)
        env['PATH'] = str(bindir) + os.pathsep + env.get('PATH', '')
        env['QXYS_STUB_MODE'] = mode
        # 传给 bash 的一律用相对文件名：POSIX / Git Bash 都识别，
        # 避免 Windows 绝对路径里的反斜杠在 shell 里被吞掉。
        env['QXYS_STUB_COUNT_FILE'] = 'count'
        env['QXYS_STUB_SUCCEED_AT'] = str(succeed_at)
        env['QXYS_MAX_TRIES'] = str(max_tries)
        env['QXYS_BASE_WAIT'] = '30'
        env['QXYS_RETRY_WAIT'] = '0'   # 测试不真睡，只验证循环行为
        if extra:
            env.update(extra)
        r = subprocess.run(['bash', 'ci/build_apk_with_retry.sh'], cwd=d,
                           env=env, capture_output=True, timeout=120)
        out = (r.stdout or b'').decode('utf-8', 'replace')
        err = (r.stderr or b'').decode('utf-8', 'replace')
        n = count_file.read_text(encoding='utf-8').strip() if count_file.exists() else '0'
        return r.returncode, n, out + err


def main():
    print('== 日志0_1 Gradle 429 限流退避回归 ==')
    script = ROOT / 'ci' / 'build_apk_with_retry.sh'
    ok(script.exists(), 'ci/build_apk_with_retry.sh 存在')
    if script.exists():
        src = script.read_text(encoding='utf-8')
        ok('429' in src and 'Too Many Requests' in src, '脚本识别 429 限流')
        ok('seq 1' in src and 'sleep' in src, '脚本含多次退避重试')
        ok('set +e' in src, '脚本自带 set +e（不被父 step 的 -e 提前杀掉）')

    bash = shutil.which('bash')
    if bash and not IS_WINDOWS:
        rc, n, _ = run_case(src, 'ok', 5, 1)
        ok(rc == 0 and n == '1', '首次成功：只构建 1 次')
        rc, n, _ = run_case(src, 'fail429', 5, 3)
        ok(rc == 0 and n == '3', '连续 429 后第 3 次成功：退避重试生效')
        rc, n, _ = run_case(src, 'failOther', 5, 1)
        ok(rc != 0 and n == '1', '非限流编译错误：立即失败，不白等 5 轮')
        rc, n, _ = run_case(src, 'always429', 3, 99)
        ok(rc != 0 and n == '3', '一直 429：达到上限即失败，不无限循环')
    else:
        why = ('Windows runner 的 Git Bash 桩路径不兼容，'
               '真实用例由 Android job 在 Linux 执行' if IS_WINDOWS
               else '环境无 bash')
        for name in ('首次成功：只构建 1 次', '连续 429 后第 3 次成功：退避重试生效',
                     '非限流编译错误：立即失败，不白等 5 轮',
                     '一直 429：达到上限即失败，不无限循环'):
            print(f'  SKIP  {name}（{why}）')

    wf = (ROOT / '.github/workflows/build.yml').read_text(encoding='utf-8')
    ok('bash ci/build_apk_with_retry.sh' in wf, 'Android job 已改用退避重试脚本')
    # ---- 5 次重试全撞 429 的根治回归 ----
    # 根因不是「退避不够久」，而是 actions/cache 只在 job 成功时存档：
    # 失败 → 不存档 → 下次从零下载 → 又 429 的死循环。加上镜像与分包。
    ok('--split-per-abi' in src and 'app-x86_64-release.apk' not in src,
       '重试脚本已改为按 ABI 分包构建')
    ok('ci/use_maven_mirrors.py' in wf and
       (ROOT / 'ci' / 'use_maven_mirrors.py').exists(),
       'workflow 已接入 Maven 镜像切换脚本')
    mirror = (ROOT / 'ci' / 'use_maven_mirrors.py').read_text(encoding='utf-8')
    ok('maven.aliyun.com/repository/public' in mirror and
       'maven-central.storage-download.googleapis.com' in mirror,
       '镜像脚本同时配阿里云与 Google Cloud 镜像')
    ok('settings.gradle.kts' in mirror and 'build.gradle.kts' in mirror,
       '镜像脚本覆盖 pluginManagement 与 allprojects 两处仓库')
    ok('actions/cache/restore@v5' in wf and 'actions/cache/save@v5' in wf and
       'if: always()' in wf,
       '缓存拆成 restore + 失败也 save（打破限流死循环）')
    ok('github.run_id' in wf and '~/.pub-cache' in wf,
       '缓存 key 逐 run 累积且覆盖 pub-cache 里的原生 jar')
    ok('旗星影视-ARM' in wf and '旗星影视-x86' in wf and
       '旗星影视-Android' not in wf,
       'x86 与 arm 分开打包，不再上传混装 fat APK')
    ok('旗星影视-便携版' not in wf, '便携版已不再打包')
    ok('~/.gradle/caches' in wf, 'Android job 已缓存 Gradle 依赖（减少 429 概率）')
    ok(wf.count('tools/test_gradle_429_retry.py') == 2, '两个 job 都接入本回归')
    ok('set +e' in wf and 'build_once()' in wf, 'Windows 三段重试未被改坏')
    ok(wf.count('grep -qE') == 2, '两个 job 的只按 error 判失败未变')
    ok(wf.count("PYTHONIOENCODING: 'utf-8'") == 2, '两端 UTF-8 编码兜底未变')

    mf = ROOT / 'tools' / 'overlay_manifest.txt'
    listed = [ln.strip() for ln in mf.read_text(encoding='utf-8').splitlines()
              if ln.strip() and not ln.strip().startswith('#')]
    for must in ('ci/build_apk_with_retry.sh', 'ci/use_maven_mirrors.py',
                 'tools/test_gradle_429_retry.py'):
        ok(must in listed, f'overlay_manifest 已登记 {must}')

    print(f'\n结果: {PASS} 通过 / {FAIL} 失败')
    return 0 if FAIL == 0 else 1


if __name__ == '__main__':
    sys.exit(main())
