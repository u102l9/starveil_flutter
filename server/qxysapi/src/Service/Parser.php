<?php
/**
 * 解析播放：把原始地址送给解析接口，换回可播的 m3u8 / mp4。
 *
 * 解析接口约定（服务端转发，解析地址与 UA 都留在后端，不暴露给客户端）：
 *   成功：{"code":200,"url":"http://.../index.m3u8","msg":"解析成功"}
 *   失败：{"code":非200,"msg":"失败原因"}、非 JSON、超时、网络错误
 *
 * 接口地址支持 {url} 占位；没写占位时自动按 ?url= / &url= 追加。
 * 全部失败都返回可读 msg，绝不抛异常把播放页变成 500。
 */

declare(strict_types=1);

namespace Qxys\Api\Service;

final class Parser
{
    private const TIMEOUT = 12;

    /** @return array{ok:bool,url:string,msg:string} */
    public static function resolve(string $api, string $url, string $ua = ''): array
    {
        $api = trim($api);
        $url = trim($url);
        if ($api === '') {
            return self::bad('未配置解析接口，请在后台「播放线路」里填写');
        }
        if ($url === '') {
            return self::bad('没有可解析的原始地址');
        }

        $endpoint = strpos($api, '{url}') !== false
            ? str_replace('{url}', rawurlencode($url), $api)
            : $api . (strpos($api, '?') === false ? '?url=' : '&url=') . rawurlencode($url);

        $raw = self::httpGet($endpoint, $ua, $err);
        if ($raw === null) {
            return self::bad('解析接口请求失败：' . $err);
        }
        $raw = trim($raw);
        // 解析站常在 JSON 前带 BOM / UTF-8 BOM / 回显文字
        $raw = preg_replace('/^\xEF\xBB\xBF/', '', $raw) ?? $raw;
        $raw = trim($raw);
        if ($raw === '') {
            return self::bad('解析接口返回空内容');
        }

        // ① 纯文本直链：很多解析接口直接回一行 m3u8 / mp4，不套 JSON。
        //    以前这里只会 json_decode，纯文本一律「返回的不是 JSON」→ 播不了。
        if (self::looksLikeUrl($raw)) {
            return ['ok' => true, 'url' => $raw, 'msg' => '解析成功'];
        }
        // 纯文本里夹着一行地址（jsonp 回显 / 多行文本）：逐行找可播地址
        foreach (preg_split('/\r?\n/', $raw) ?: [] as $line) {
            $line = trim($line, " \t\r\n,;\"'");
            if (self::looksLikeUrl($line)) {
                return ['ok' => true, 'url' => $line, 'msg' => '解析成功'];
            }
        }

        // ② JSON：有些站在 { 前带 BOM / 回显，截取第一个 { 开始的部分
        $i = strpos($raw, '{');
        if ($i !== false) {
            $raw = substr($raw, $i);
        }
        $data = json_decode($raw, true);
        if (!is_array($data)) {
            return self::bad('解析接口返回的不是 JSON');
        }
        // 兼容常见变体：code=200 / success / "200"；url 放在 url / data.url / data / m3u8 / playurl
        $codeRaw = $data['code'] ?? $data['status'] ?? null;
        $okCode = $codeRaw === null
            || in_array((string)$codeRaw, ['200', '0', '1', 'true', 'success', 'ok'], true);
        $parsed = self::pickUrl($data);
        if (!$okCode || $parsed === '') {
            $msg = trim((string)($data['msg'] ?? $data['message'] ?? $data['error'] ?? ''));
            return self::bad($msg === '' ? '解析失败（code=' . (string)$codeRaw . '）' : $msg);
        }
        return ['ok' => true, 'url' => $parsed, 'msg' => '解析成功'];
    }

    /** 从常见 JSON 结构里挑出可播地址。 */
    private static function pickUrl(array $data): string
    {
        $candidates = [$data['url'] ?? null, $data['playurl'] ?? null,
            $data['m3u8'] ?? null, $data['data'] ?? null];
        foreach ($candidates as $c) {
            if (is_array($c)) {
                $c = $c['url'] ?? $c['playurl'] ?? $c['m3u8'] ?? null;
            }
            if (is_string($c) && self::looksLikeUrl(trim($c))) {
                return trim($c);
            }
        }
        return '';
    }

    /** 可播地址：http(s) 直链 / m3u8 / mp4，或相对路径交给调用方拼。 */
    private static function looksLikeUrl(string $v): bool
    {
        $v = trim($v);
        if ($v === '' || strlen($v) > 2048 || strpbrk($v, "\r\n") !== false) {
            return false;
        }
        return (bool)preg_match('#^(https?:)?//#i', $v)
            || (bool)preg_match('#\.(m3u8|mp4|flv|ts)(\?|$)#i', $v);
    }

    /** @return array{ok:bool,url:string,msg:string} */
    private static function bad(string $msg): array
    {
        return ['ok' => false, 'url' => '', 'msg' => $msg];
    }

    /** @return string|null */
    private static function httpGet(string $url, string $ua, ?string &$err): ?string
    {
        $err = '';
        $headers = [
            'Accept: application/json,text/plain,*/*',
            'User-Agent: ' . ($ua !== '' ? $ua : 'Qixing/1.0'),
        ];
        if (function_exists('curl_init')) {
            $ch = curl_init($url);
            curl_setopt_array($ch, [
                CURLOPT_RETURNTRANSFER => true,
                CURLOPT_FOLLOWLOCATION => true,
                CURLOPT_TIMEOUT => self::TIMEOUT,
                CURLOPT_CONNECTTIMEOUT => 6,
                CURLOPT_SSL_VERIFYPEER => false,
                CURLOPT_SSL_VERIFYHOST => false,
                CURLOPT_HTTPHEADER => $headers,
            ]);
            $body = curl_exec($ch);
            if ($body === false) {
                $err = (string)curl_error($ch);
                curl_close($ch);
                return null;
            }
            curl_close($ch);
            return (string)$body;
        }
        $ctx = stream_context_create([
            'http' => [
                'method' => 'GET',
                'timeout' => self::TIMEOUT,
                'header' => implode("\r\n", $headers),
                'ignore_errors' => true,
            ],
            'ssl' => ['verify_peer' => false, 'verify_peer_name' => false],
        ]);
        $body = @file_get_contents($url, false, $ctx);
        if ($body === false) {
            $err = '网络不可达或超时';
            return null;
        }
        return (string)$body;
    }
}
