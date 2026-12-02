#!/usr/bin/env python3
# 把 Android 工程的 Kotlin Gradle 插件（KGP）对齐到 2.2.0。
#
# ============ 日志6 的根因 ============
# Flutter 3.29.3 的模板在 android/settings.gradle.kts 里写的是 Kotlin 1.8.22
# （不是 2.1 —— 我上一版判断错了）。日志6 里本脚本把它升到了 1.9.22，
# 但 2026 年的 pub 插件链把 kotlin-stdlib 解析到了 2.2.0：
#
#   Class 'kotlin.Unit' was compiled with an incompatible version of Kotlin.
#   The actual metadata version is 2.2.0, but the compiler version 1.9.0 can read ...
#   e: Unresolved reference: listOf / let / lazy / it / all / isNotEmpty ...
#   Execution failed for task ':wakelock_plus:compileReleaseKotlin'
#
# Flutter 自己在日志末尾弹出的 Fix 也是这句话：
#   [!] Your project requires a newer version of the Kotlin Gradle plugin.
#
# 编译器版本（1.9.0 metadata）读不了依赖的 stdlib（2.2.0 metadata），
# 于是整个标准库符号全部 unresolved。唯一干净解是让编译器与 stdlib 同版本。
#
# ============ 为什么 2.2.0 是安全的 ============
# Kotlin 官方兼容表：KGP 2.2.0–2.2.10 支持 Gradle 7.6.3–8.14、AGP 7.3.1–8.10.0。
# Android 官方表：Kotlin 2.2 需要 AGP 7.3.1–8.10。
# 本工程 Flutter 3.29.3 模板 = AGP 8.7.0 + Gradle 8.10.2，完全在支持区间内，
# 不需要动 AGP、Gradle wrapper、compileSdk、ndkVersion。
#
# 同理，KGP 2.2.0 也原生支持 screen_brightness_android 2.1.7 用的
# compilerOptions {} DSL，以及旧插件的 kotlinOptions {}（仅 deprecated）。
#
# ============ 设计约束 ============
# - 只升不降：已是 2.2.x / 更高则跳过，绝不降级破坏新模板
# - 只替换版本号字面量，绝不覆盖整个 gradle 文件
#   （第一轮 unsupported Gradle project 就是手写 gradle 盖掉骨架触发的）
# - 兼容 Groovy / Kotlin DSL 两种模板的三种写法
# - 改完自检：若仍有 < 2.2.0 的声明，直接 exit 1 让 CI 立刻失败，
#   不再像 v1.5 那样"打印 WARN 后正常退出"，白跑 5 分钟才报错
# ---------------------------------------------------------------------------
# Windows runner 的 Python stdout 默认 cp1252：中文 print 会抛
# UnicodeEncodeError 把打包 step 挂掉（日志12）。输出前强制切 UTF-8。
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

TARGET = '2.2.0'
MIN = (2, 2, 0)

PATTERNS = [
    # Groovy 根模板：ext.kotlin_version = '1.8.22'
    ('android/build.gradle',
     r"ext\.kotlin_version\s*=\s*['\"](?P<ver>[^'\"]+)['\"]"),
    # settings.gradle(.kts)：括号可有可无，单双引号均可
    ('android/settings.gradle',
     r'id\s*\(?\s*["\']org\.jetbrains\.kotlin\.android["\']\s*\)?\s*version\s*["\'](?P<ver>[^"\']+)["\']'),
    ('android/settings.gradle.kts',
     r'id\s*\(?\s*["\']org\.jetbrains\.kotlin\.android["\']\s*\)?\s*version\s*["\'](?P<ver>[^"\']+)["\']'),
]


def vtuple(v):
    try:
        return tuple(int(x) for x in re.findall(r'\d+', v)[:3])
    except Exception:
        return (0, 0, 0)


def is_old(v):
    return vtuple(v) < MIN


changed = 0
hits = 0

for path, pattern in PATTERNS:
    p = pathlib.Path(path)
    if not p.exists():
        continue
    s = p.read_text(encoding='utf-8')
    ms = list(re.finditer(pattern, s))
    if not ms:
        continue
    hits += len(ms)
    out = s
    for m in reversed(ms):
        old = m.group('ver')
        if not is_old(old):
            print('OK  %s: 已是 %s (>= %s)，跳过，不降级' % (path, old, TARGET))
            continue
        start, end = m.span('ver')
        out = out[:start] + TARGET + out[end:]
        changed += 1
        print('OK  %s: %s -> %s' % (path, old, TARGET))
    if out != s:
        p.write_text(out, encoding='utf-8')

print('\n--- 改后实际 Kotlin 版本声明 ---')
final_versions = []
for path, pattern in PATTERNS:
    p = pathlib.Path(path)
    if not p.exists():
        continue
    for m in re.finditer(pattern, p.read_text(encoding='utf-8')):
        v = m.group('ver')
        final_versions.append((path, v))
        print('  %s: %s' % (path, v))

if hits == 0:
    # 可能是 AGP 9 内置 Kotlin 的新模板，没有显式版本声明，属正常情况
    print('\nWARN: 未命中任何 Kotlin 版本声明（可能是 AGP 内置 Kotlin 模板）')
    print('      模板保持原样，不阻断构建')
    sys.exit(0)

bad = [(p, v) for p, v in final_versions if is_old(v)]
if bad:
    print('\nERROR: 仍有低于 %s 的 Kotlin 版本声明：' % TARGET)
    for p, v in bad:
        print('  %s: %s' % (p, v))
    print('      拒绝继续构建，避免白跑一轮后才在编译阶段失败')
    sys.exit(1)

print('\nOK  共命中 %d 处，修改 %d 处；全部 Kotlin 编译器版本 >= %s' % (hits, changed, TARGET))
