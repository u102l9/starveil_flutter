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
        if ($raw === '') {
            return self::bad('解析接口返回空内容');
        }
        // 有些解析站会在 JSON 前面带 BOM / 回显，截取第一个 { 开始的部分
        $i = strpos($raw, '{');
        if ($i !== false) {
            $raw = substr($raw, $i);
        }
        $data = json_decode($raw, true);
        if (!is_array($data)) {
            return self::bad('解析接口返回的不是 JSON');
        }
        $code = (int)($data['code'] ?? -1);
        $parsed = trim((string)($data['url'] ?? $data['data'] ?? ''));
        if ($code !== 200 || $parsed === '') {
            $msg = trim((string)($data['msg'] ?? $data['message'] ?? ''));
            return self::bad($msg === '' ? '解析失败（code=' . $code . '）' : $msg);
        }
        return ['ok' => true, 'url' => $parsed, 'msg' => '解析成功'];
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
