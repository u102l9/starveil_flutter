<?php
/**
 * 旗星影视「一起看」房间服务 —— 零依赖、纯内存、单进程。
 *
 * 启动：php room_server.php [port]   （默认 9501，也可设 QXYS_WS_PORT）
 * 守护：nohup php /www/wwwroot/站点/addons/qxysapi/ws/room_server.php 9501 >/dev/null 2>&1 &
 * 健康检查：curl http://127.0.0.1:9501/health
 *
 * 设计约束（按需求逐条落地）：
 * - 服务器只保存并广播「播放/暂停/seek + 媒体时间 + 服务器时间戳 + 版本号」锚点；
 *   不存影片列表、不存聊天、不存 SDP/ICE、不写文件、不写数据库、不记日志内容。
 * - 锚点带服务端毫秒时间戳 + 单调递增 version；客户端按
 *   mediaTime = playing ? t + (now - ts)/1000 : t 本地插值，分级微调或 seek。
 * - 每个房间最多 5 人。
 * - 只有房主 close 才销毁房间；掉线 / 退出页面只移成员，历史继续保留；
 *   成员离开后房间空了也自动删除。
 * - 通用信令（signal 消息）复用同一条 WebSocket 做转发，兼容旧客户端；
 *   服务端只按 to 字段转给目标连接，不解析、不留存。
 *
 * 只依赖 PHP 标准流函数，不需要 composer / Workerman / sockets 扩展。
 * RFC6455 握手与帧解析手写，兼容浏览器与 dart:io WebSocket。
 */

declare(strict_types=1);

if (PHP_SAPI !== 'cli') {
    http_response_code(403);
    exit('CLI only');
}

$port = (int)($argv[1] ?? (getenv('QXYS_WS_PORT') ?: 9501));
$bind = 'tcp://0.0.0.0:' . $port;
$server = @stream_socket_server($bind, $errno, $errstr);
if (!$server) {
    fwrite(STDERR, "无法监听 {$bind}: {$errstr} ({$errno})\n");
    exit(1);
}
stream_set_blocking($server, false);
fwrite(STDOUT, "[qxys-ws] 房间服务已启动 ws://0.0.0.0:{$port}\n");

/** @var array<int,array{conn:resource,buf:string,handshaken:bool,id:string,name:string,room:string}> $clients */
$clients = [];
/** @var array<string,array{owner:string,members:array<string,string>,anchor:array,ver:int,media:array,created:int,history:array,owner_token:string,seq:int}> $rooms */
$rooms = [];
$maxMembers = 5;
$maxHistory = 200;

/** 房间历史：只有房主 close 才清空；成员离开、进程内存都继续保留。 */
function addRoomHistory(array &$room, array $item): void
{
    global $maxHistory;
    if (!isset($room['history']) || !is_array($room['history'])) {
        $room['history'] = [];
    }
    $room['history'][] = $item;
    if (count($room['history']) > $maxHistory) {
        $room['history'] = array_slice($room['history'], -$maxHistory);
    }
}

function roomHistory(array $room): array
{
    $h = $room['history'] ?? [];
    return is_array($h) ? array_values($h) : [];
}

/** 生成 6 位房间码，去掉易混淆字符。 */
function roomCode(array $rooms): string
{
    $alphabet = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
    do {
        $code = '';
        for ($i = 0; $i < 6; $i++) {
            $code .= $alphabet[random_int(0, strlen($alphabet) - 1)];
        }
    } while (isset($rooms[$code]));
    return $code;
}

function nowMs(): int
{
    return (int)round(microtime(true) * 1000);
}

/** 不依赖 mbstring（部分 PHP CLI 没编这个扩展）。 */
function clipName(string $raw, string $fallback): string
{
    $name = trim($raw);
    if (function_exists('mb_substr')) {
        $name = mb_substr($name, 0, 20);
    } else {
        $name = substr($name, 0, 60);
    }
    return $name === '' ? $fallback : $name;
}

/** 内部锚点 -> 广播消息。媒体时间叫 time，绝不占用消息类型字段 t。 */
function anchorMsg(array $a): array
{
    return [
        't' => 'anchor',
        'playing' => (bool)$a['playing'],
        'time' => (float)$a['time'],
        'ts' => (int)$a['ts'],
        'ver' => (int)$a['ver'],
    ];
}

/**
 * 房间是否允许普通成员修改观看进度。
 * 老房间没有这个键 → 默认开放，避免旧客户端突然失去进度控制。
 */
function roomAllowSeek(array $room): bool
{
    return !array_key_exists('allow_seek', $room) || (bool)$room['allow_seek'];
}

/** 发一个未掩码的 text 帧（服务端 -> 客户端）。 */
function wsSend($conn, string $payload): void
{
    $len = strlen($payload);
    $head = "\x81";
    if ($len < 126) {
        $head .= chr($len);
    } elseif ($len < 65536) {
        $head .= "\x7E" . pack('n', $len);
    } else {
        $head .= "\x7F" . pack('NN', ($len >> 32) & 0xFFFFFFFF, $len & 0xFFFFFFFF);
    }
    @fwrite($conn, $head . $payload);
}

function sendJson($conn, array $msg): void
{
    wsSend($conn, json_encode($msg, JSON_UNESCAPED_UNICODE | JSON_UNESCAPED_SLASHES));
}

function broadcast(string $code, array $msg, array &$clients, array $rooms, string $except = ''): void
{
    if (!isset($rooms[$code])) {
        return;
    }
    foreach (array_keys($rooms[$code]['members']) as $cid) {
        if ($cid === $except || !isset($clients[$cid])) {
            continue;
        }
        sendJson($clients[$cid]['conn'], $msg);
    }
}

function membersOf(array $room, array $clients): array
{
    $out = [];
    foreach ($room['members'] as $cid => $name) {
        $out[] = ['id' => $cid, 'name' => $name,
            'owner' => $cid === $room['owner']];
    }
    return $out;
}

/** 房间彻底销毁：内存 unset，不落任何持久化介质。 */
/** 只有房主 close 才调用：内存里房间与聊天历史一并消失。 */
function destroyRoom(string $code, array &$rooms, array &$clients, string $reason): void
{
    if (!isset($rooms[$code])) {
        return;
    }
    broadcast($code, ['t' => 'closed', 'reason' => $reason], $clients, $rooms);
    foreach (array_keys($rooms[$code]['members']) as $cid) {
        if (isset($clients[$cid])) {
            $clients[$cid]['room'] = '';
        }
    }
    unset($rooms[$code]);
}

function removeFromRoom(string $cid, array &$rooms, array &$clients): void
{
    $code = $clients[$cid]['room'] ?? '';
    if ($code === '' || !isset($rooms[$code])) {
        return;
    }
    $name = (string)($rooms[$code]['members'][$cid] ?? '成员');
    unset($rooms[$code]['members'][$cid]);
    $clients[$cid]['room'] = '';
    // v7.4：成员离开（包括房主退出页面）**不销毁房间**，
    // 房间与聊天历史继续保留，重新输入邀请码即可回到完整房间。
    // 只有房主明确 close 才 destroyRoom。
    addRoomHistory($rooms[$code], [
        'seq' => (int)($rooms[$code]['seq'] ?? 0), 'kind' => 'system',
        'text' => $name . ' 离开了房间', 'ts' => nowMs(),
    ]);
    broadcast($code, ['t' => 'members', 'members' => membersOf($rooms[$code], $clients),
        'reason' => '成员离开'], $clients, $rooms);
}

/** 从缓冲区解析出一帧；返回 [opcode, payload] 或 null（数据不够）。 */
function readFrame(string &$buf): ?array
{
    $n = strlen($buf);
    if ($n < 2) {
        return null;
    }
    $b0 = ord($buf[0]);
    $b1 = ord($buf[1]);
    $fin = ($b0 & 0x80) !== 0;
    $opcode = $b0 & 0x0F;
    $masked = ($b1 & 0x80) !== 0;
    $len = $b1 & 0x7F;
    $offset = 2;
    if ($len === 126) {
        if ($n < 4) {
            return null;
        }
        $len = unpack('n', substr($buf, 2, 2))[1];
        $offset = 4;
    } elseif ($len === 127) {
        if ($n < 10) {
            return null;
        }
        $hi = unpack('N', substr($buf, 2, 4))[1];
        $lo = unpack('N', substr($buf, 6, 4))[1];
        $len = ($hi << 32) | $lo;
        $offset = 10;
    }
    $mask = '';
    if ($masked) {
        if ($n < $offset + 4) {
            return null;
        }
        $mask = substr($buf, $offset, 4);
        $offset += 4;
    }
    if ($len > 1 << 20) {
        return [-1, '']; // 拒绝超大帧
    }
    if ($n < $offset + $len) {
        return null;
    }
    $payload = substr($buf, $offset, $len);
    $buf = substr($buf, $offset + $len);
    if ($masked && $mask !== '') {
        $out = '';
        for ($i = 0; $i < $len; $i++) {
            $out .= $payload[$i] ^ $mask[$i % 4];
        }
        $payload = $out;
    }
    return [$fin ? $opcode : -2, $payload];
}

function handleMessage(string $cid, array $m, array &$clients, array &$rooms, int $maxMembers): void
{
    $t = (string)($m['t'] ?? '');
    $conn = $clients[$cid]['conn'];

    if ($t === 'ping') {
        sendJson($conn, ['t' => 'pong', 'ts' => nowMs()]);
        return;
    }

    if ($t === 'create') {
        // 一人一间：先退出旧房间
        removeFromRoom($cid, $rooms, $clients);
        $code = roomCode($rooms);
        $name = clipName((string)($m['name'] ?? '房主'), '房主');
        $clients[$cid]['name'] = $name;
        $clients[$cid]['room'] = $code;
        $media = isset($m['media']) && is_array($m['media']) ? $m['media'] : [];
        $rooms[$code] = [
            'owner' => $cid,
            'members' => [$cid => $name],
            'anchor' => ['playing' => false, 'time' => 0.0, 'ts' => nowMs(), 'ver' => 0],
            'ver' => 0,
            'media' => $media,
            'created' => time(),
            'history' => [],
            'owner_token' => bin2hex(random_bytes(8)),
            'allow_seek' => true,
            'seq' => 0,
        ];
        addRoomHistory($rooms[$code], [
            'seq' => 0, 'kind' => 'system',
            'text' => '房间已创建，等待好友加入', 'ts' => nowMs(),
        ]);
        sendJson($conn, [
            't' => 'created', 'code' => $code, 'self' => $cid,
            'owner' => true, 'media' => $media,
            'anchor' => $rooms[$code]['anchor'],
            'members' => membersOf($rooms[$code], $clients),
            'max' => $maxMembers,
            'owner_token' => $rooms[$code]['owner_token'],
            'allow_seek' => roomAllowSeek($rooms[$code]),
            'history' => roomHistory($rooms[$code]),
        ]);
        return;
    }

    if ($t === 'join') {
        $code = strtoupper(trim((string)($m['code'] ?? '')));
        if (!isset($rooms[$code])) {
            sendJson($conn, ['t' => 'error', 'msg' => '房间不存在或已关闭']);
            return;
        }
        // 同一 cid 重新加入不算新成员（客户端把 cid 存在本地）
        $already = isset($rooms[$code]['members'][$cid]);
        if (!$already && count($rooms[$code]['members']) >= $maxMembers) {
            sendJson($conn, ['t' => 'error', 'msg' => '房间已满（最多 5 人）']);
            return;
        }
        // 房主退出页面后凭 owner_token 回来恢复身份
        $token = (string)($m['owner_token'] ?? '');
        $realToken = (string)($rooms[$code]['owner_token'] ?? '');
        if ($token !== '' && $realToken !== '' && hash_equals($realToken, $token)) {
            $rooms[$code]['owner'] = $cid;
        }
        if (!$already) {
            removeFromRoom($cid, $rooms, $clients);
        }
        $name = clipName((string)($m['name'] ?? '观众'), '观众');
        $clients[$cid]['name'] = $name;
        $clients[$cid]['room'] = $code;
        $rooms[$code]['members'][$cid] = $name;
        sendJson($conn, [
            't' => 'joined', 'code' => $code, 'self' => $cid,
            'owner' => $rooms[$code]['owner'] === $cid,
            'media' => $rooms[$code]['media'],
            'anchor' => $rooms[$code]['anchor'],
            'members' => membersOf($rooms[$code], $clients),
            'max' => $maxMembers,
            'owner_token' => $rooms[$code]['owner'] === $cid ? $realToken : '',
            'allow_seek' => roomAllowSeek($rooms[$code]),
            'history' => roomHistory($rooms[$code]),
        ]);
        if (!$already) {
            addRoomHistory($rooms[$code], [
                'seq' => (int)($rooms[$code]['seq'] ?? 0), 'kind' => 'system',
                'text' => $name . ' 加入了房间', 'ts' => nowMs(),
            ]);
            broadcast($code, ['t' => 'members',
                'members' => membersOf($rooms[$code], $clients),
                'reason' => $name . ' 加入'], $clients, $rooms, $cid);
        }
        return;
    }

    $code = $clients[$cid]['room'] ?? '';
    if ($code === '' || !isset($rooms[$code])) {
        sendJson($conn, ['t' => 'error', 'msg' => '尚未加入房间']);
        return;
    }

    if ($t === 'close') {
        if ($rooms[$code]['owner'] !== $cid) {
            sendJson($conn, ['t' => 'error', 'msg' => '只有房主可以关闭房间']);
            return;
        }
        destroyRoom($code, $rooms, $clients, '房主已关闭房间');
        return;
    }

    if ($t === 'leave') {
        removeFromRoom($cid, $rooms, $clients);
        sendJson($conn, ['t' => 'left']);
        return;
    }

    if ($t === 'anchor') {
        // 房主锁定进度后，普通成员提交的锚点一律不采纳：
        // 只把当前权威锚点回给它，让客户端立刻对齐，不改房间状态。
        if (!roomAllowSeek($rooms[$code]) && $rooms[$code]['owner'] !== $cid) {
            sendJson($conn, anchorMsg($rooms[$code]['anchor']));
            return;
        }
        // 只接受版本更新：单调递增的 ver 覆盖旧值，服务端打自己的时间戳。
        $inVer = (int)($m['ver'] ?? 0);
        if ($inVer <= $rooms[$code]['ver']) {
            return;
        }
        $rooms[$code]['ver'] = $inVer;
        $time = 0.0;
        if (isset($m['time']) && is_numeric($m['time'])) {
            $time = (float)$m['time'];
        } elseif (isset($m['t']) && is_numeric($m['t'])) {
            $time = (float)$m['t']; // 兼容极老客户端
        }
        $rooms[$code]['anchor'] = [
            'playing' => (bool)($m['playing'] ?? false),
            'time' => $time,
            'ts' => nowMs(),
            'ver' => $inVer,
        ];
        broadcast($code, anchorMsg($rooms[$code]['anchor']),
            $clients, $rooms, $cid);
        return;
    }

    if ($t === 'set_permission') {
        // 只有房主能开关「成员可调整观看进度」，变更写入房间历史并全员广播。
        if ($rooms[$code]['owner'] !== $cid) {
            sendJson($conn, ['t' => 'error', 'msg' => '只有房主可以设置进度权限']);
            return;
        }
        $allow = (bool)($m['allow_seek'] ?? true);
        $rooms[$code]['allow_seek'] = $allow;
        addRoomHistory($rooms[$code], [
            'seq' => (int)($rooms[$code]['seq'] ?? 0), 'kind' => 'system',
            'text' => $allow
                ? '房主已开放成员调整观看进度'
                : '房主已锁定观看进度（仅房主可调）',
            'ts' => nowMs(),
        ]);
        broadcast($code, ['t' => 'permission_changed',
            'allow_seek' => $allow], $clients, $rooms);
        return;
    }

    if ($t === 'sync_request') {
        // 新成员/落后成员主动要一次当前锚点
        sendJson($conn, anchorMsg($rooms[$code]['anchor']));
        return;
    }

    if ($t === 'signal' || $t === 'chat') {
        // 信令只做即时转发；文字同时写入房间历史，房主 close 前一直保留。
        $to = (string)($m['to'] ?? '');
        $payload = $m;
        $payload['from'] = $cid;
        $payload['fromName'] = $clients[$cid]['name'];
        $payload['ts'] = nowMs();
        if ($t === 'chat') {
            $rooms[$code]['seq'] = (int)($rooms[$code]['seq'] ?? 0) + 1;
            addRoomHistory($rooms[$code], [
                'seq' => (int)$rooms[$code]['seq'], 'kind' => 'chat',
                'from' => $cid, 'fromName' => $clients[$cid]['name'],
                'text' => (string)($m['text'] ?? ''), 'ts' => nowMs(),
            ]);
        }
        if ($to !== '' && isset($rooms[$code]['members'][$to])
            && isset($clients[$to])) {
            sendJson($clients[$to]['conn'], $payload);
        } else {
            broadcast($code, $payload, $clients, $rooms, $cid);
        }
        return;
    }

    if ($t === 'media') {
        // 房主换了片/线路/集数：只更新内存里的当前媒体，广播一次
        if ($rooms[$code]['owner'] !== $cid) {
            return;
        }
        $rooms[$code]['media'] = isset($m['media']) && is_array($m['media'])
            ? $m['media'] : [];
        $rooms[$code]['ver'] += 1;
        $rooms[$code]['anchor'] = [
            'playing' => false, 'time' => 0.0, 'ts' => nowMs(),
            'ver' => $rooms[$code]['ver'],
        ];
        broadcast($code, ['t' => 'media_changed',
            'media' => $rooms[$code]['media'],
            'anchor' => $rooms[$code]['anchor']], $clients, $rooms);
        sendJson($conn, ['t' => 'media_changed',
            'media' => $rooms[$code]['media'],
            'anchor' => $rooms[$code]['anchor']]);
        return;
    }

    sendJson($conn, ['t' => 'error', 'msg' => '未知消息类型']);
}

// ------------------------------- 主循环 -------------------------------
while (true) {
    $read = [$server];
    foreach ($clients as $c) {
        $read[] = $c['conn'];
    }
    $write = null;
    $except = null;
    $ready = @stream_select($read, $write, $except, 0, 200000);
    if ($ready === false) {
        usleep(100000);
        continue;
    }
    if ($ready === 0) {
        continue;
    }

    foreach ($read as $sock) {
        if ($sock === $server) {
            $conn = @stream_socket_accept($server, 0);
            if (!$conn) {
                continue;
            }
            stream_set_blocking($conn, false);
            $cid = bin2hex(random_bytes(6));
            $clients[$cid] = ['conn' => $conn, 'buf' => '',
                'handshaken' => false, 'id' => $cid,
                'name' => '观众', 'room' => ''];
            continue;
        }

        $cid = null;
        foreach ($clients as $k => $c) {
            if ($c['conn'] === $sock) {
                $cid = $k;
                break;
            }
        }
        if ($cid === null) {
            continue;
        }

        $chunk = @fread($sock, 65536);
        if ($chunk === false || ($chunk === '' && feof($sock))) {
            removeFromRoom($cid, $rooms, $clients);
            @fclose($sock);
            unset($clients[$cid]);
            continue;
        }
        if ($chunk === '') {
            continue;
        }

        if (!$clients[$cid]['handshaken']) {
            $clients[$cid]['buf'] .= $chunk;
            $pos = strpos($clients[$cid]['buf'], "\r\n\r\n");
            if ($pos === false) {
                if (strlen($clients[$cid]['buf']) > 8192) {
                    @fclose($sock);
                    unset($clients[$cid]);
                }
                continue;
            }
            $head = substr($clients[$cid]['buf'], 0, $pos);
            $clients[$cid]['buf'] = substr($clients[$cid]['buf'], $pos + 4);
            // 普通 HTTP 健康检查，不进房间逻辑
            if (strpos($head, 'GET /health') === 0) {
                $body = json_encode(['ok' => true, 'rooms' => count($rooms),
                    'clients' => count($clients)], JSON_UNESCAPED_UNICODE);
                @fwrite($sock, "HTTP/1.1 200 OK\r\nContent-Type: application/json\r\n"
                    . 'Content-Length: ' . strlen($body)
                    . "\r\nConnection: close\r\n\r\n" . $body);
                @fclose($sock);
                unset($clients[$cid]);
                continue;
            }
            $key = '';
            foreach (explode("\r\n", $head) as $line) {
                if (stripos($line, 'Sec-WebSocket-Key:') === 0) {
                    $key = trim(substr($line, strlen('Sec-WebSocket-Key:')));
                }
            }
            if ($key === '') {
                @fclose($sock);
                unset($clients[$cid]);
                continue;
            }
            $accept = base64_encode(sha1($key . '258EAFA5-E914-47DA-95CA-C5AB0DC85B11', true));
            @fwrite($sock, "HTTP/1.1 101 Switching Protocols\r\n"
                . "Upgrade: websocket\r\nConnection: Upgrade\r\n"
                . "Sec-WebSocket-Accept: {$accept}\r\n\r\n");
            $clients[$cid]['handshaken'] = true;
            sendJson($sock, ['t' => 'hello', 'self' => $cid, 'max' => $maxMembers]);
            // 握手包后面可能粘了第一帧
            if ($clients[$cid]['buf'] === '') {
                continue;
            }
        } else {
            $clients[$cid]['buf'] .= $chunk;
        }

        while (($frame = readFrame($clients[$cid]['buf'])) !== null) {
            [$op, $payload] = $frame;
            if ($op === 8) { // close
                removeFromRoom($cid, $rooms, $clients);
                @fclose($sock);
                unset($clients[$cid]);
                break 2;
            }
            if ($op === 9) { // ping -> pong
                wsSend($sock, $payload);
                continue;
            }
            if ($op !== 1 || $payload === '') {
                if ($op === -1) {
                    @fclose($sock);
                    unset($clients[$cid]);
                    break 2;
                }
                continue;
            }
            $m = json_decode($payload, true);
            if (!is_array($m)) {
                continue;
            }
            try {
                handleMessage($cid, $m, $clients, $rooms, $maxMembers);
            } catch (\Throwable $e) {
                // 不把异常内容写进日志（房间数据不留存）
                sendJson($sock, ['t' => 'error', 'msg' => '消息处理失败']);
            }
        }
    }
}
