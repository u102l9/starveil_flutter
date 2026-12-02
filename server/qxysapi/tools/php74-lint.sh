#!/usr/bin/env bash
# PHP 7.4 语法闸门。部署前在**网站实际运行的 PHP 版本**下跑。
#
# 用法：
#   bash php74-lint.sh
#   PHP_BIN=/www/server/php/74/bin/php bash php74-lint.sh   # 多版本共存时显式指定
#
# 为什么强制校验版本：服务器常同时装 7.4 / 8.1，`php` 命令可能指向 8.x。
# 用 8.x 去 lint 会放过 bool|array、match、readonly 等 8.x 语法 → 假绿，
# 而站点 FPM 跑 7.4 时一加载就 Parse error。
set -euo pipefail

PHP_BIN="${PHP_BIN:-php}"
if ! command -v "$PHP_BIN" >/dev/null 2>&1; then
  echo "❌ 找不到 PHP 二进制：$PHP_BIN（用 PHP_BIN=/path/to/php 指定）"
  exit 2
fi

VER="$("$PHP_BIN" -r 'echo PHP_MAJOR_VERSION.".".PHP_MINOR_VERSION;' 2>/dev/null || echo '?')"
MAJOR="$("$PHP_BIN" -r 'echo PHP_MAJOR_VERSION;' 2>/dev/null || echo 0)"
MINOR="$("$PHP_BIN" -r 'echo PHP_MINOR_VERSION;' 2>/dev/null || echo 0)"
echo "PHP CLI 版本: $("$PHP_BIN" -v | head -1)"

if [ "$MAJOR" -ne 7 ] || [ "$MINOR" -ne 4 ]; then
  echo "❌ 当前是 PHP $VER，不是 7.4 —— 这次 lint 结果无效（会假绿）。"
  echo "   请显式指定 7.4 二进制，例如："
  echo "   PHP_BIN=/www/server/php/74/bin/php bash php74-lint.sh"
  echo "   宝塔常见路径：/www/server/php/74/bin/php"
  echo "   lnmp 常见路径：/usr/local/php7.4/bin/php"
  exit 3
fi

BASE="$(cd "$(dirname "$0")/.." && pwd)"
COUNT=0
FAIL=0
while IFS= read -r f; do
  COUNT=$((COUNT + 1))
  if ! "$PHP_BIN" -l "$f" >/dev/null 2>&1; then
    echo "❌ PHP 7.4 语法错误: $f"
    "$PHP_BIN" -l "$f" || true
    FAIL=1
  fi
done < <(find "$BASE" -name '*.php' -type f | sort)

echo "扫描 PHP 文件: $COUNT 个"
if [ "$FAIL" -ne 0 ]; then
  echo "❌ 存在语法错误，不要上线"
  exit 1
fi
echo "✅ PHP $VER 全绿：$COUNT 个文件语法通过"
