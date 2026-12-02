#!/bin/bash
# 旗星影视「一起看」房间服务守护启动
# 用法：bash start.sh [端口]   默认 9501
cd "$(dirname "$0")" || exit 1
PORT="${1:-9501}"
PHP_BIN="$(command -v php || echo /www/server/php/74/bin/php)"
nohup "$PHP_BIN" room_server.php "$PORT" > /dev/null 2>&1 &
echo "已启动，端口 $PORT；验证： curl http://127.0.0.1:$PORT/health"
