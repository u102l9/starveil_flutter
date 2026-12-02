#!/usr/bin/env python3
"""Dart 编译级静态自检（不需要 Flutter/Dart SDK）。

v7.1 打包挂掉的原因是 `_Item(this.title, this.icon, {this.cfg, this.route})`
改成命名参数后，还有两个调用点传了 3 个位置参数。dart analyze 能抓到，
但 workflow 里那一步是 continue-on-error，真正编译要等 3 分钟才报错。

这个脚本在几秒内扫出同类问题：
  1. 项目内定义的类，构造函数的位置参数数量 vs 所有调用点；
  2. import 路径是否存在；
  3. 括号 / 字符串是否闭合；
  4. Brand.* / ApiPaths.* / AppPrefs.* 引用是否存在；
  5. 重复类定义、非常量默认值。

CI 里作为「构建前自检」跑，失败直接终止，不让烂尾代码进编译。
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
LIB = ROOT / "lib"
errors = []


def strip_comments_strings(s):
    """把注释和字符串内容抹成等长空白，保留引号占位。"""
    out = []
    i = 0
    n = len(s)
    while i < n:
        c = s[i]
        if c == "/" and i + 1 < n and s[i + 1] == "/":
            j = s.find("\n", i)
            j = n if j < 0 else j
            out.append(" " * (j - i))
            i = j
        elif c == "/" and i + 1 < n and s[i + 1] == "*":
            j = s.find("*/", i + 2)
            j = n if j < 0 else j + 2
            out.append(" " * (j - i))
            i = j
        elif c in "'\"":
            q = c
            j = i + 1
            while j < n:
                if s[j] == "\\":
                    j += 2
                    continue
                if s[j] == q:
                    j += 1
                    break
                j += 1
            out.append(q + " " * (j - i - 2) + q if j <= n and j - i >= 2 else q)
            i = j
        else:
            out.append(c)
            i += 1
    return "".join(out)


def split_top(s):
    """按顶层逗号切分参数列表（忽略嵌套括号、尖括号、字符串）。"""
    parts, buf = [], []
    depth = 0
    angle = 0
    quote = None
    i = 0
    while i < len(s):
        c = s[i]
        if quote:
            buf.append(c)
            if c == "\\" and i + 1 < len(s):
                buf.append(s[i + 1])
                i += 2
                continue
            if c == quote:
                quote = None
            i += 1
            continue
        if c in "'\"":
            quote = c
            buf.append(c)
            i += 1
            continue
        if c in "([{":
            depth += 1
            buf.append(c)
        elif c in ")]}":
            depth -= 1
            buf.append(c)
        elif c == "<" and depth == 0:
            angle += 1
            buf.append(c)
        elif c == ">" and depth == 0 and angle > 0:
            angle -= 1
            buf.append(c)
        elif c == "," and depth == 0 and angle == 0:
            parts.append("".join(buf))
            buf = []
        else:
            buf.append(c)
        i += 1
    if "".join(buf).strip():
        parts.append("".join(buf))
    return [p.strip() for p in parts if p.strip()]


def param_spec(sig):
    """返回 (必填位置参数数, 最多位置参数数, 是否有命名参数)。

    形如： this.a, this.b, {this.c} / [this.d] / required this.x
    """
    parts = split_top(sig)
    required = 0
    maxpos = 0
    named = False
    for p in parts:
        if p.startswith("{") or p.startswith("["):
            if p.startswith("{"):
                named = True
            inner = p.strip("{}[]")
            # 可选位置参数也占位置
            if p.startswith("["):
                maxpos += len([x for x in split_top(inner) if x])
            continue
        if re.match(r"^\w+\s*:", p):  # 命名参数（不带花括号的写法）
            named = True
            continue
        required += 1
        maxpos += 1
    return required, maxpos, named


def call_positional_count(args):
    parts = split_top(args)
    n = 0
    for p in parts:
        if re.match(r"^\w+\s*:", p):
            continue
        n += 1
    return n


files = sorted(LIB.rglob("*.dart"))
texts = {f: f.read_text(encoding="utf-8") for f in files}
clean = {f: strip_comments_strings(s) for f, s in texts.items()}

# 1) 括号闭合
for f, s in clean.items():
    for o, c in [("{", "}"), ("(", ")"), ("[", "]")]:
        if s.count(o) != s.count(c):
            errors.append(f"{f.relative_to(ROOT)}: 括号 {o}{s.count(o)} / {c}{s.count(c)}")

# 2) 项目内定义的类 + 构造函数签名
#    只收集「类名(...)」紧跟在 class 声明之后的构造声明
sigs = {}
for f, s in clean.items():
    for m in re.finditer(r"\bclass\s+(\w+)[^{;]*\{", s):
        name = m.group(1)
        body_start = m.end()
        # 只在该类体内找 ConstructorName(
        tail = s[body_start:]
        # 粗略取到下一个顶层 class 之前
        nxt = re.search(r"\bclass\s+\w+[^{;]*\{", tail)
        body = tail[: nxt.start()] if nxt else tail
        cm = re.search(
            r"(?<![\w.])" + re.escape(name) + r"\s*\(([^)]*)\)", body
        )
        if cm:
            sigs[name] = (param_spec(cm.group(1)), f)

# 3) 所有调用点检查位置参数数量
for f, s in clean.items():
    for name, (spec, declfile) in sigs.items():
        req, maxpos, named = spec
        for m in re.finditer(r"(?<![\w.])" + re.escape(name) + r"\s*\(", s):
            # 跳过构造声明本身
            prefix = s[max(0, m.start() - 40) : m.start()]
            if re.search(r"\b(?:class|const|final|var)\s+$", prefix) and f == declfile:
                # 可能是声明，进一步判断后面是不是 ; 或 : ... {
                pass
            # 找到匹配的右括号
            i = m.end()
            depth = 1
            quote = None
            while i < len(s) and depth > 0:
                c = s[i]
                if quote:
                    if c == "\\":
                        i += 2
                        continue
                    if c == quote:
                        quote = None
                elif c in "'\"":
                    quote = c
                elif c == "(":
                    depth += 1
                elif c == ")":
                    depth -= 1
                i += 1
            args = s[m.end() : i - 1]
            # 声明的括号里全是 this.x / super.x / 类型注解，不是调用
            if re.search(r"\bthis\.|\bsuper\.|required\b|\w+\s+\w+\s*$", args) and f == declfile:
                # 仍可能是调用（比如传参里出现 this.field），只在完全像声明时跳过
                if all(
                    re.match(r"^(?:this|super)\.|^required\b|^\{|^\}|^\[|^\]|^\w+\??\s+\w+$", a)
                    for a in split_top(args)
                ):
                    continue
            n = call_positional_count(args)
            if n > maxpos or n < req:
                line = s[: m.start()].count("\n") + 1
                errors.append(
                    f"{f.relative_to(ROOT)}:{line}: {name}(...) 传了 {n} 个位置参数，"
                    f"声明允许 {req}~{maxpos} 个（可能忘了写命名参数名）"
                )

# 4) import 路径
for f, s in texts.items():
    for m in re.finditer(r"import\s+'([^']+)';", s):
        p = m.group(1)
        if p.startswith(("package:", "dart:")):
            continue
        if not (f.parent / p).resolve().exists():
            errors.append(f"{f.relative_to(ROOT)}: import 不存在 {p}")

# 5) 主题 / 常量引用
theme = (LIB / "theme.dart").read_text(encoding="utf-8")
paths = (LIB / "core/network/api_paths.dart").read_text(encoding="utf-8")
prefs = (LIB / "core/config/app_prefs.dart").read_text(encoding="utf-8")
for f, s in clean.items():
    for m in re.finditer(r"Brand\.(\w+)", s):
        if not re.search(r"static\s+(?:Color|LinearGradient|List<BoxShadow>|bool|Palette|void)\s+(?:get\s+)?" + m.group(1) + r"\b", theme):
            errors.append(f"{f.relative_to(ROOT)}: Brand.{m.group(1)} 未定义")
    for m in re.finditer(r"ApiPaths\.(\w+)", s):
        if not re.search(r"static const\s+" + m.group(1) + r"\s*=", paths):
            errors.append(f"{f.relative_to(ROOT)}: ApiPaths.{m.group(1)} 未定义")
    for m in re.finditer(r"AppPrefs\.(\w+)", s):
        if not re.search(r"\b" + m.group(1) + r"\s*\(", prefs):
            errors.append(f"{f.relative_to(ROOT)}: AppPrefs.{m.group(1)} 未定义")

# 6) 日志3 回归：使用 context.push / go / replace 的文件必须 import go_router。
#    tree-sitter 只做语法解析，抓不到「方法未定义」这类类型错误；
#    CI 的 dart analyze 能抓到，但那时已经耗了几分钟且 Windows / Android
#    表现不同（日志3 里 Windows 挂在 analyze、Android 连编译都没开始）。
#    这里在几秒的自检阶段直接拦住，避免再出一个「本地全绿、CI 挂」。
for f, s in clean.items():
    if re.search(r"\bcontext\.(push|go|replace)\s*\(", s):
        if "go_router/go_router.dart" not in texts[f]:
            errors.append(
                f"{f.relative_to(ROOT)}: 用了 context.push/go/replace "
                f"但没 import package:go_router/go_router.dart"
            )

# 7) 重复类 / 非常量默认值
import collections
for f, s in clean.items():
    for name, cnt in collections.Counter(re.findall(r"^class (\w+)", s, flags=re.M)).items():
        if cnt > 1:
            errors.append(f"{f.relative_to(ROOT)}: 重复类 {name}")
    for m in re.finditer(r"this\.(\w+)\s*=\s*([^,\n]+)", s):
        expr = m.group(2).strip()
        if expr.startswith(("const ", "true", "false", "null", "'", '"')) or re.fullmatch(r"-?\d+(\.\d+)?", expr):
            continue
        if re.fullmatch(r"<\w+>\[\]", expr) or re.search(r"\bBrand\.", expr) or re.search(r"\b(EdgeInsets|TextStyle|BorderRadius|LinearGradient|Color)\b", expr):
            errors.append(f"{f.relative_to(ROOT)}: 非常量默认值 {m.group(1)} = {expr}")

print(f"扫描 {len(files)} 个 Dart 文件，{len(sigs)} 个项目内构造函数")
if errors:
    for e in errors[:40]:
        print("  FAIL ", e)
    print(f"\n自检失败：{len(errors)} 个问题")
    sys.exit(1)
print("  PASS  括号 / import / 构造参数 / 常量引用 / 重复类 / 默认值 全部通过")
