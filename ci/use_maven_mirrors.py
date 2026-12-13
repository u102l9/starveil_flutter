#!/usr/bin/env python3
"""把 flutter create 生成的 Android Gradle 仓库切成「镜像优先 + 原仓库兜底」。

背景：GitHub runner 共享出口 IP 经常被 repo.maven.apache.org 返回 429，
而 `actions/cache` 默认只在 job 成功时存档——构建失败 → 缓存没存 → 下次
又从零下载 → 又 429，形成死循环。重试 5 次全撞限流就是这个循环。

这里不删原仓库，只在前面插入几个不同域名的镜像：
  - 阿里云 google / public / gradle-plugin（国内 CDN，对 runner 出口友好）
  - Google Cloud 的 Maven Central 只读镜像（域名 googleapis.com，绕开限流）
  - 原 google() / mavenCentral() / gradlePluginPortal() 留作最后兜底
Gradle 在一个仓库取不到/报错时会依次尝试后面的仓库，镜像缺包也不会卡死。

只改 flutter create 生成的两个模板文件，不动任何业务代码；块内没有嵌套
花括号，用非贪婪正则替换整块即可。命中不到就明确报错，避免静默回到限流。
"""
import sys as _sys
try:
    _sys.stdout.reconfigure(encoding='utf-8', errors='replace')
    _sys.stderr.reconfigure(encoding='utf-8', errors='replace')
except Exception:
    pass

import pathlib
import re

FILES = ('android/settings.gradle.kts', 'android/build.gradle.kts')
MIRRORS = (
    'maven { url = uri("https://maven.aliyun.com/repository/google") }',
    'maven { url = uri("https://maven.aliyun.com/repository/public") }',
    'maven { url = uri("https://maven.aliyun.com/repository/gradle-plugin") }',
    'maven { url = uri("https://maven-central.storage-download.googleapis.com/maven2/") }',
)
ORIGINALS = ('google()', 'mavenCentral()', 'gradlePluginPortal()')
MARK = 'maven.aliyun.com/repository/public'


def replace_block(text, has_portal):
    pat = re.compile(r'(?m)^([ \t]*)repositories\s*\{\s*\n(.*?)^\1\}', re.S)

    def repl(m):
        indent, body = m.group(1), m.group(2)
        if 'mavenCentral()' not in body and 'google()' not in body:
            return m.group(0)
        if MARK in body:
            return m.group(0)
        inner = indent + '    '
        lines = ['// 镜像优先：绕开 repo.maven.apache.org 对 runner 共享出口 IP 的 429 限流']
        lines += MIRRORS
        lines += ['// 原仓库兜底：镜像缺 artifact 时仍可解析']
        lines += ['google()', 'mavenCentral()']
        if has_portal:
            lines += ['gradlePluginPortal()']
        return (indent + 'repositories {\n'
                + '\n'.join(inner + line for line in lines)
                + '\n' + indent + '}')

    return pat.sub(repl, text, count=0)


def main():
    changed = 0
    for rel in FILES:
        p = pathlib.Path(rel)
        if not p.exists():
            print('WARN: %s 不存在，跳过' % rel)
            continue
        s = p.read_text(encoding='utf-8')
        out = replace_block(s, has_portal=(rel.endswith('settings.gradle.kts')))
        if out == s:
            print('INFO: %s 已切过镜像或不含目标仓库块' % rel)
            if MARK in s:
                changed += 1
            continue
        p.write_text(out, encoding='utf-8')
        changed += 1
        print('%s 已切换为镜像优先 + 原仓库兜底' % rel)
    if changed < 2:
        print('::error::Maven 镜像未覆盖 settings.gradle.kts 与 build.gradle.kts'
              '（模板可能已变化），请检查 flutter create 输出')
        return 1
    return 0


if __name__ == '__main__':
    raise SystemExit(main())
