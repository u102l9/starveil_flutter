<?php
/**
 * 解析播放：**只在服务器上**把原始地址送给解析接口，换回可播直链。
 *
 * 解析接口约定（接口地址与 UA 都留在后端，不下发客户端）：
 *   成功：{"code":200,"url":"http://.../index.m3u8","msg":"解析成功"}
 *   失败：{"code":非200,"msg":"失败原因"}、非 JSON、空内容、超时、网络错误
 * url 就是直链；解析不出来就是解析失败，绝不回退原始地址给客户端。
 *
 * 接口地址支持 {url} 占位；没写占位时自动按 ?url= / &url= 追加。
 * 有些解析站要求原样地址、有些要求 urlencode，同一个接口两种拼法都试，
 * 仍失败就带着可读原因返回，不抛异常把播放页变成 500。
 *
 * resolve 返回的 debug 只写服务器日志与失败 msg 的简要原因，不把解析
 * 接口地址发给客户端；排障时看服务器 error_log 里的 [qxys] 行即可。
 */

declare(strict_types=1);

namespace Qxys\Api\Service;

final class Parser
{
    private const TIMEOUT = 20;
    private const CONNECT_TIMEOUT = 8;

    /** 默认用常见浏览器 UA：解析站常拒绝 Qixing/1.0 这类非浏览器 UA。 */
    private const BROWSER_UA = 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
        . '(KHTML, like Gecko) Chrome/122.0.0.0 Safari/537.36';

    /** @return array{ok:bool,url:string,msg:string,debug:string} */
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

        $uas = [];
        $uas[] = $ua !== '' ? $ua : self::BROWSER_UA;
        if ($ua !== '' && $ua !== self::BROWSER_UA) {
            $uas[] = self::BROWSER_UA;
        }

        $endpoints = self::endpoints($api, $url);
        $notes = [];
        $best = '';
        foreach ($endpoints as $endpoint) {
            foreach ($uas as $oneUa) {
                $http = self::httpGet($endpoint, $oneUa);
                $notes[] = self::note($endpoint, $oneUa, $http);
                if ($http['body'] === null) {
                    $best = $best !== '' ? $best : '解析接口请求失败：' . $http['err'];
                    continue;
                }
                $r = self::parseBody($http['body']);
                if ($r['ok']) {
                    return [
                        'ok' => true,
                        'url' => $r['url'],
                        'msg' => '解析成功',
                        'debug' => implode(' | ', $notes),
                    ];
                }
                // 记住更接近真相的原因：响应内容问题 > 网络问题
                $best = $r['msg'];
            }
        }
        return self::bad($best !== '' ? $best : '解析接口无响应', implode(' | ', $notes));
    }

    /**
     * 拼解析接口请求地址：{url} 占位优先原样替换（很多解析站要求完整原地址），
     * 无占位时自动追加 url 参数；两种编码各给一次机会，都是同一个解析接口，
     * 不涉及「回退原始播放地址」。
     *
     * @return array<int,string>
     */
    private static function endpoints(string $api, string $url): array
    {
        $out = [];
        if (strpos($api, '{url}') !== false) {
            $out[] = str_replace('{url}', $url, $api);
            $encoded = str_replace('{url}', rawurlencode($url), $api);
            if ($encoded !== $out[0]) {
                $out[] = $encoded;
            }
            return $out;
        }
        $join = strpos($api, '?') === false ? '?url=' : '&url=';
        $out[] = $api . $join . rawurlencode($url);
        $plain = $api . $join . $url;
        if ($plain !== $out[0]) {
            $out[] = $plain;
        }
        return $out;
    }

    /**
     * 解析接口响应：url 就是直链。
     * 兼容纯文本一行直链 / 多行里夹一行地址 / 常见 JSON 变体。
     *
     * @return array{ok:bool,url:string,msg:string}
     */
    private static function parseBody(string $body): array
    {
        $raw = preg_replace('/^\xEF\xBB\xBF/', '', trim($body)) ?? trim($body);
        $raw = trim($raw);
        if ($raw === '') {
            return self::bad('解析接口返回空内容');
        }
        if (self::looksLikeUrl($raw)) {
            return ['ok' => true, 'url' => $raw, 'msg' => '解析成功'];
        }
        foreach (preg_split('/\r?\n/', $raw) ?: [] as $line) {
            $line = trim($line, " \t\r\n,;\"'");
            if (self::looksLikeUrl($line)) {
                return ['ok' => true, 'url' => $line, 'msg' => '解析成功'];
            }
        }

        $i = strpos($raw, '{');
        if ($i !== false) {
            $raw = substr($raw, $i);
        }
        $data = json_decode($raw, true);
        if (!is_array($data)) {
            return self::bad('解析接口返回的不是 JSON（' . self::snippet($raw) . '）');
        }
        $codeRaw = $data['code'] ?? $data['status'] ?? null;
        $okCode = $codeRaw === null
            || in_array((string)$codeRaw, ['200', '0', '1', 'true', 'success', 'ok'], true);
        $parsed = self::pickUrl($data);
        if (!$okCode || $parsed === '') {
            $msg = trim((string)($data['msg'] ?? $data['message'] ?? $data['error'] ?? ''));
            if ($msg === '') {
                $msg = '解析接口未返回直链（code=' . (string)$codeRaw . '）';
            }
            return self::bad('解析接口：' . $msg . '（' . self::snippet($raw) . '）');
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

    private static function snippet(string $v): string
    {
        $s = preg_replace('/\s+/', ' ', trim($v)) ?? '';
        // 只用于日志/错误原因，按字节截即可；mbstring 不一定装了。
        return substr($s, 0, 160) . (strlen($s) > 160 ? '…' : '');
    }

    /** @return array{ok:false,url:string,msg:string,debug:string} */
    private static function bad(string $msg, string $debug = ''): array
    {
        return ['ok' => false, 'url' => '', 'msg' => $msg, 'debug' => $debug];
    }

    /** 服务器日志排障行：含接口地址 / UA / HTTP 状态 / 响应片段，不下发客户端。 */
    private static function note(string $endpoint, string $ua, array $http): string
    {
        return 'api=' . $endpoint . ' ua=' . substr($ua, 0, 60)
            . ' http=' . (int)$http['status'] . ' err=' . $http['err']
            . ' body=' . self::snippet((string)($http['body'] ?? ''));
    }

    /** @return array{body:string|null,status:int,err:string} */
    private static function httpGet(string $url, string $ua): array
    {
        $headers = [
            'Accept: application/json,text/plain,*/*',
            'User-Agent: ' . $ua,
        ];
        if (function_exists('curl_init')) {
            $ch = curl_init($url);
            curl_setopt_array($ch, [
                CURLOPT_RETURNTRANSFER => true,
                CURLOPT_FOLLOWLOCATION => true,
                CURLOPT_TIMEOUT => self::TIMEOUT,
                CURLOPT_CONNECTTIMEOUT => self::CONNECT_TIMEOUT,
                CURLOPT_SSL_VERIFYPEER => false,
                CURLOPT_SSL_VERIFYHOST => false,
                CURLOPT_HTTPHEADER => $headers,
            ]);
            $body = curl_exec($ch);
            $status = (int)curl_getinfo($ch, CURLINFO_HTTP_CODE);
            $err = $body === false ? (string)curl_error($ch) : '';
            curl_close($ch);
            if ($body === false) {
                return ['body' => null, 'status' => $status, 'err' => $err];
            }
            return ['body' => (string)$body, 'status' => $status, 'err' => ''];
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
            return ['body' => null, 'status' => 0, 'err' => '网络不可达或超时'];
        }
        return ['body' => (string)$body, 'status' => 0, 'err' => ''];
    }
}
