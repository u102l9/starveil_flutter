<?php
/**
 * 一起看：
 *  - getConfig  下发 WebSocket 地址与常量；
 *  - postRoom   HTTP 兼容房间（零额外部署，客户端连不上 WS 时自动降级）；
 *  - getPing    浏览器可直接打开的自检端点。
 *
 * 房间数据不落库、不写日志：见 Watch\RoomStore。
 */

declare(strict_types=1);

namespace Qxys\Api\Controller;

use Qxys\Api\Http\Json;
use Qxys\Api\Support\Setting;
use Qxys\Api\Watch\RoomStore;

final class WatchController extends BaseController
{
    /** 房间数据目录（可测试注入，默认系统临时目录）。 */
    private static function store(): RoomStore
    {
        $dir = trim(Setting::get('watch_room_dir'));
        return new RoomStore($dir !== '' ? $dir : null);
    }

    public function getConfig(): void
    {
        $configured = trim(Setting::get('watch_ws_url'));
        if ($configured !== '') {
            $ws = $configured;
        } else {
            $host = (string)($_SERVER['HTTP_HOST'] ?? '');
            if ($host === '') {
                $host = (string)($_SERVER['SERVER_NAME'] ?? '127.0.0.1');
            }
            $host = preg_replace('/:\d+$/', '', $host);
            $scheme = (string)Setting::get('watch_ws_secure') === '1' ? 'wss' : 'ws';
            $ws = $scheme . '://' . $host . ':9501';
        }
        Json::ok([
            'ws_url' => $ws,
            'max_members' => 5,
            'stun' => 'stun:stun.l.google.com:19302',
            'heartbeat_ms' => 15000,
            // 客户端据此决定：WS 连不上时是否自动降级到 HTTP 兼容房间
            'http_room' => true,
            'deployed' => true,
            // 只在使用自动推导地址时探测本机守护进程；管理员手填了远程
            // 地址就一律让客户端去试，不因为本机没跑而误判。
            'ws_available' => $configured !== '' ? true : self::wsProbe(9501),
        ]);
    }

    /** 本机 9501 有没有 ws 守护进程在听；200ms 超时，不拖慢接口。 */
    private static function wsProbe(int $port): bool
    {
        try {
            $sock = @stream_socket_client(
                'tcp://127.0.0.1:' . $port, $errno, $errstr, 0.2
            );
            if ($sock) {
                fclose($sock);
                return true;
            }
        } catch (\Throwable $e) {
        }
        return false;
    }

    /** GET v1.watch/ping —— 覆盖 PHP 后浏览器打开，看到 ok:true 就说明后端就绪。 */
    public function getPing(): void
    {
        Json::ok(self::store()->ping());
    }

    /**
     * GET v1.watch/history?code=XXXXXX —— 重新加入房间时拉取完整房间信息。
     * 只读：不改成员、不改锚点、不写聊天；房主 close 之前一直能拉到。
     */
    public function getHistory(): void
    {
        $code = strtoupper(trim($this->input->str('code')));
        try {
            $res = self::store()->history($code);
        } catch (\Throwable $e) {
            Json::fail(500, '房间服务暂时不可用');
            return;
        }
        if (!$res['ok']) {
            // 房间不存在 / 已被房主关闭：回 200 + 明确标记，客户端据此清本地缓存，
            // 不当成网络错误反复重试。
            Json::ok($res, $res['closed'] ? '房间已关闭' : '房间不存在');
            return;
        }
        Json::ok($res);
    }

    /**
     * POST v1.watch/room —— 兼容通道：一次请求同时「提交消息 + 拉取事件」。
     *
     * 表单字段：cid（成员 id，首次留空）、code、since、msgs（JSON 数组）。
     * 客户端每 800ms 轮询一次，锚点 / 成员 / SDP-ICE / 文字都走这条通道。
     */
    public function postRoom(): void
    {
        $cid = trim($this->input->str('cid'));
        $code = strtoupper(trim($this->input->str('code')));
        $since = $this->input->int('since');
        $raw = $this->input->str('msgs');
        $msgs = [];
        if ($raw !== '') {
            $decoded = json_decode($raw, true);
            if (is_array($decoded)) {
                $msgs = $decoded;
            }
        }
        try {
            $res = self::store()->poll($cid, $code, $msgs, $since);
            Json::ok($res);
        } catch (\Throwable $e) {
            // 不把异常细节回给客户端，也不写日志（房间数据不留存）
            Json::fail(500, '房间服务暂时不可用');
        }
    }
}
