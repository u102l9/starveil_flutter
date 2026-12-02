#!/usr/bin/env python3
"""Dart 集合字面量语法门禁（纯标准库，CI 两端都能跑，零新依赖）。

日志11 的打包失败根因：detail_page.dart 里把
    if (_error.isNotEmpty) Center(...)
    else ...<Widget>[...]
改成两个独立的 collection-if 时，第二个 if 前既没有 `else` 也没有 `,`，
Dart analyzer 报 `Expected 'else' or comma`，两端 flutter build 根本没开始。

check_dart.py 只查括号 / 构造参数 / 常量引用，查不出这种「if 链断裂」。
本脚本用一个带括号深度的扫描器，检查每个 `[ ... ]` 列表里相邻的顶层
collection-if 之间必须有 `,` 或 `else`；函数体里的 if 因为深度不同不会误报。

若环境里装了 tree_sitter + tree_sitter_dart，会额外做一次真实语法解析，
把任何 ERROR / MISSING 节点也报出来（本地开发用；CI 没装也不影响）。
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

ROOT = pathlib.Path(__file__).resolve().parents[1]
LIB = ROOT / 'lib'


def mask_source(src: str):
    """把字符串 / 注释内容替换成空格，返回 (遮罩后文本, 每个字符的括号深度)。

    深度按 `(` `[` `{` 计；`[` 之后的字符深度比 `[` 前大 1。
    """
    n = len(src)
    out = list(src)
    depth = [0] * n
    d = 0
    i = 0
    while i < n:
        c = src[i]
        # 注释
        if c == '/' and i + 1 < n and src[i + 1] == '/':
            j = src.find('\n', i)
            if j < 0:
                j = n
            for k in range(i, j):
                out[k] = ' '
            i = j
            continue
        if c == '/' and i + 1 < n and src[i + 1] == '*':
            j = src.find('*/', i + 2)
            j = n if j < 0 else j + 2
            for k in range(i, j):
                if out[k] != '\n':
                    out[k] = ' '
            i = j
            continue
        # 字符串（含三引号）
        if c in ("'", '"'):
            q = c
            triple = i + 2 < n and src[i + 1] == q and src[i + 2] == q
            j = i + (3 if triple else 1)
            while j < n:
                if src[j] == '\\':
                    j += 2
                    continue
                if triple and src.startswith(q * 3, j):
                    j += 3
                    break
                if not triple and src[j] == q:
                    j += 1
                    break
                j += 1
            for k in range(i, min(j, n)):
                if out[k] != '\n':
                    out[k] = ' '
            i = j
            continue
        # 括号深度（先记录当前字符深度，再更新）
        depth[i] = d
        if c in '([{':
            d += 1
        elif c in ')]}':
            d = max(0, d - 1)
        i += 1
    return ''.join(out), depth


def is_word_char(ch: str) -> bool:
    return ch.isalnum() or ch == '_' or ch == '$'


def find_top_ifs(m: str, depth, start: int, end: int, level: int):
    """在 [start,end) 区间里找深度 == level 的独立 `if` 关键字。"""
    res = []
    i = start
    while i < end:
        if (m.startswith('if', i) and depth[i] == level
                and (i == 0 or not is_word_char(m[i - 1]))
                and (i + 2 >= len(m) or not is_word_char(m[i + 2]))):
            res.append(i)
            i += 2
        else:
            i += 1
    return res


def list_pairs(m: str, depth):
    """返回所有 `[` ... `]` 配对（按括号栈匹配）。"""
    stack = []
    pairs = []
    for i, c in enumerate(m):
        if c == '[':
            stack.append(i)
        elif c == ']' and stack:
            j = stack.pop()
            pairs.append((j, i))
    return pairs


def check_file(path: pathlib.Path, src: str):
    """返回该文件里的 (行, 列, 说明) 列表。"""
    m, depth = mask_source(src)
    problems = []
    for a, b in list_pairs(m, depth):
        # 列表内的直接元素层：`[` 之后的深度
        level = depth[a] + 1
        ifs = find_top_ifs(m, depth, a + 1, b, level)
        for x, y in zip(ifs, ifs[1:]):
            seg = m[x:y]
            seg_depth = depth[x:y]
            # 两个顶层 if 之间若有顶层 `,` 或 `else`，说明是合法的两个元素
            has_sep = False
            for k, c in enumerate(seg):
                if seg_depth[k] != level:
                    continue
                if c == ',':
                    has_sep = True
                    break
                if (seg.startswith('else', k)
                        and (k == 0 or not is_word_char(seg[k - 1]))
                        and (k + 4 >= len(seg) or not is_word_char(seg[k + 4]))):
                    has_sep = True
                    break
            if not has_sep:
                line = src.count('\n', 0, y) + 1
                line_start = src.rfind('\n', 0, y) + 1
                col = y - line_start + 1
                problems.append((line, col,
                                 '集合字面量里两个 if 元素之间缺少逗号或 else '
                                 '(Dart 会报 Expected \'else\' or comma)'))
    return problems


def optional_tree_sitter(files):
    """装了解析器就做真实语法解析；没装 / 版本不匹配就跳过（CI 零依赖、绝不致命）。"""
    try:
        import tree_sitter as ts
        import tree_sitter_dart as tsd
        lang = ts.Language(tsd.language())
        parser = ts.Parser(lang)
    except Exception:
        return [], False
    problems = []
    try:
        for f, src in files:
            tree = parser.parse(src.encode('utf-8'))

            def walk(node):
                if node.type == 'ERROR' or node.is_missing:
                    problems.append((f, node.start_point[0] + 1,
                                     node.start_point[1] + 1,
                                     'tree-sitter 语法节点: ' + node.type))
                for ch in node.children:
                    walk(ch)
            walk(tree.root_node)
    except Exception:
        return [], False  # 解析器版本差异一律降级，不影响门禁结论
    return problems, True


def main() -> int:
    files = []
    for f in sorted(LIB.rglob('*.dart')):
        files.append((str(f.relative_to(ROOT)), f.read_text(encoding='utf-8')))

    problems = []
    for name, src in files:
        for line, col, msg in check_file(ROOT / name, src):
            problems.append((name, line, col, msg))

    ts_problems, ts_on = optional_tree_sitter(files)
    problems.extend(ts_problems)

    print(f'Dart 语法门禁｜扫描 {len(files)} 文件｜'
          f'真实解析 {"开启" if ts_on else "跳过(未装 tree-sitter)"}｜'
          f'问题 {len(problems)}')
    for name, line, col, msg in problems[:30]:
        print(f'  FAIL  {name}:{line}:{col} - {msg}')
    if problems:
        return 1
    print('  PASS  集合 if 链 / 括号结构 / 语法节点 全部通过')
    return 0


if __name__ == '__main__':
    sys.exit(main())
