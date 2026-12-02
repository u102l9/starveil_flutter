<?php
/**
 * PHP 7.4 兼容层。
 *
 * 原插件按 PHP 8.1 写，用了 str_contains / str_starts_with / str_ends_with /
 * array_is_list 等 8.x 函数。这里统一兜住，业务代码调用点不用改。
 * 同时提供 http/https/IP/端口/反代 的地址自适应辅助函数。
 */
declare(strict_types=1);

if (!function_exists('str_contains')) {
    function str_contains(string $haystack, string $needle): bool {
        return $needle === '' || strpos($haystack, $needle) !== false;
    }
}
if (!function_exists('str_starts_with')) {
    function str_starts_with(string $haystack, string $needle): bool {
        return strncmp($haystack, $needle, strlen($needle)) === 0;
    }
}
if (!function_exists('str_ends_with')) {
    function str_ends_with(string $haystack, string $needle): bool {
        if ($needle === '') { return true; }
        $len = strlen($needle);
        return strlen($haystack) >= $len && substr($haystack, -$len) === $needle;
    }
}
if (!function_exists('array_is_list')) {
    function array_is_list(array $a): bool {
        return $a === [] || array_keys($a) === range(0, count($a) - 1);
    }
}

/** 真实 scheme：优先反代头，其次 HTTPS 变量 / 443 端口。 */
if (!function_exists('qxys_request_scheme')) {
    function qxys_request_scheme(): string {
        $proto = strtolower((string)($_SERVER['HTTP_X_FORWARDED_PROTO'] ?? ''));
        if ($proto === 'https' || $proto === 'http') { return $proto; }
        if (!empty($_SERVER['HTTPS']) && $_SERVER['HTTPS'] !== 'off') { return 'https'; }
        if ((int)($_SERVER['SERVER_PORT'] ?? 0) === 443) { return 'https'; }
        return 'http';
    }
}
/** 带端口的 Host：IP:81 / 域名:8443 都要保留。 */
if (!function_exists('qxys_request_host')) {
    function qxys_request_host(): string {
        $h = (string)($_SERVER['HTTP_X_FORWARDED_HOST'] ?? $_SERVER['HTTP_HOST'] ?? '');
        $h = trim(explode(',', $h)[0]);
        $p = (string)($_SERVER['HTTP_X_FORWARDED_PORT'] ?? '');
        if ($p !== '' && strpos($h, ':') === false && $p !== '80' && $p !== '443') {
            $h .= ':' . $p;
        }
        return $h;
    }
}
/** 站点根（scheme + host + 端口），用于支付回调 / 更新包 / 图片地址。 */
if (!function_exists('qxys_site_base')) {
    function qxys_site_base(): string {
        $h = qxys_request_host();
        return $h === '' ? '' : qxys_request_scheme() . '://' . $h;
    }
}
if (!function_exists('qxys_is_https')) {
    function qxys_is_https(): bool {
        return qxys_request_scheme() === 'https';
    }
}
