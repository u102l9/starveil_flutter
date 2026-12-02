#!/usr/bin/env python3
"""回归测试：日志11 那个语法错误必须被门禁抓到，修复后必须通过。

不依赖 Flutter SDK；把真实 detail_page.dart 复制成两种版本，分别跑门禁。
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
import shutil
import subprocess
import sys
import tempfile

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


BROKEN = """            if (_error.isNotEmpty)
              Center(child: Text('出错'))
            if (!_loading && _error.isEmpty) ...<Widget>[
              Positioned(child: Text('控制条')),
            ],
"""
FIXED = """            if (_error.isNotEmpty)
              Center(child: Text('出错'))
            else if (!_loading) ...<Widget>[
              Positioned(child: Text('控制条')),
            ],
"""


def run_gate(d, expect_fail, name):
    r = subprocess.run([sys.executable, 'tools/check_dart_syntax.py'],
                       cwd=d, capture_output=True, text=True, encoding='utf-8', errors='replace')
    # 日志13：Windows 上 subprocess 的 reader thread 若崩过，r.stdout 可能为 None，
    # 直接 `in r.stdout` 会 TypeError。统一兜成空串再判。
    out = r.stdout or ''
    if expect_fail:
        ok(r.returncode != 0, f'{name}：门禁拦截成功')
        ok("Expected 'else' or comma" in out or '缺少逗号' in out,
           f'{name}：错误信息命中「缺少逗号或 else」')
    else:
        ok(r.returncode == 0, f'{name}：门禁放行')
        ok('问题 0' in out, f'{name}：报告 0 问题')


def main():
    print('== 日志11 语法门禁回归 ==')
    real = ROOT / 'lib/features/detail_page.dart'
    ok('else if (!_loading) ...<Widget>[' in real.read_text(encoding='utf-8'),
       '真实源码已修复为 else if 链')

    with tempfile.TemporaryDirectory() as td:
        d = pathlib.Path(td)
        (d / 'lib/features').mkdir(parents=True)
        (d / 'tools').mkdir()
        shutil.copy(ROOT / 'tools/check_dart_syntax.py',
                    d / 'tools/check_dart_syntax.py')
        # 造一个只有集合 if 的最小 Dart 文件
        snippet = '''import 'package:flutter/material.dart';

Widget build(bool loading, String error) => Row(
      children: <Widget>[
%s      ],
    );
'''
        target = d / 'lib/features/case.dart'
        target.write_text(snippet % BROKEN, encoding='utf-8')
        run_gate(d, True, '断裂的 if 链（日志11 原样）')
        target.write_text(snippet % FIXED, encoding='utf-8')
        run_gate(d, False, '修复后的 else if 链')

        # 两个独立 if 用逗号分隔：合法
        target.write_text(snippet % """            if (error.isNotEmpty)
              Center(child: Text('e')),
            if (!loading)
              Text('ok'),
""", encoding='utf-8')
        run_gate(d, False, '两个 if 用逗号分隔（合法写法）')

        # 真实全量 lib 复制过去跑一次
        shutil.rmtree(d / 'lib')
        shutil.copytree(ROOT / 'lib', d / 'lib')
        run_gate(d, False, '真实 40 个 Dart 文件全量通过')

    # CI 两个 job 都必须引用门禁
    wf = (ROOT / '.github/workflows/build.yml').read_text(encoding='utf-8')
    ok('tools/check_dart_syntax.py' in wf, 'workflow 已接入门禁')
    print(f'\n结果: {PASS} 通过 / {FAIL} 失败')
    return 0 if FAIL == 0 else 1


if __name__ == '__main__':
    sys.exit(main())
