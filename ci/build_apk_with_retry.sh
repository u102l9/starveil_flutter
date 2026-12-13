#!/usr/bin/env bash
# 日志0_1 回归：Maven Central 对 runner 共享出口 IP 返回 429 Too Many Requests，
# Gradle 解析 dev.flutter.flutter-plugin-loader 的 Kotlin 依赖时整包挂掉。
# Flutter 自带的「Retrying Gradle Build: #1, wait time: 100ms」间隔太短，
# 对限流完全无效（第二次仍是 429）。这里在外层做真正的退避重试。
#
# 只对「网络限流 / 依赖下载失败」重试；编译错误等其它失败立刻退出，
# 保留现场供定位，避免把真实错误藏进 5 次重试里。
#
# 测试可用环境变量缩短节奏：QXYS_MAX_TRIES / QXYS_RETRY_WAIT / QXYS_BASE_WAIT。
set +e

MAX_TRIES="${QXYS_MAX_TRIES:-8}"
BASE_WAIT="${QXYS_BASE_WAIT:-45}"
LOG="$(mktemp)"
trap 'rm -f "$LOG"' EXIT

is_rate_limited() {
    # 除了明确的 429，镜像 / GitHub releases 偶发的下载失败也值得退避再试；
    # 编译错误、dart analyze 错误等不含这些关键词，仍会立刻退出保留现场。
    grep -qE '429|Too Many Requests|Gradle threw an error while downloading artifacts|Could not GET |Could not resolve |Read timed out|Connection reset' "$LOG"
}

for i in $(seq 1 "$MAX_TRIES"); do
    echo "::group::flutter build apk --release --split-per-abi（第 ${i}/${MAX_TRIES} 次）"
    flutter build apk --release --split-per-abi 2>&1 | tee "$LOG"
    rc=${PIPESTATUS[0]}
    echo "::endgroup::"
    if [ "$rc" -eq 0 ]; then
        echo "Gradle 构建成功（第 ${i} 次尝试）"
        exit 0
    fi
    if ! is_rate_limited; then
        echo "::error::非网络限流失败（rc=${rc}），停止重试，保留现场供定位"
        exit "$rc"
    fi
    if [ "$i" -ge "$MAX_TRIES" ]; then
        echo "::error::Gradle 依赖被 Maven 限流，重试 ${MAX_TRIES} 次仍失败"
        grep -E '429|Too Many Requests' "$LOG" | tail -n 5
        exit 1
    fi
    wait=$((BASE_WAIT * i))
    wait="${QXYS_RETRY_WAIT:-$wait}"
    echo "::warning::Gradle 依赖下载被限流（429），${wait}s 后第 $((i + 1)) 次重试"
    sleep "$wait"
done

exit 1
