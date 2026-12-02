<?php
/**
 * 一起看 · HTTP 兼容房间。
 *
 * 与 ws/room_server.php 共用同一套消息契约，但不需要独立守护进程、
 * 不需要放行端口：只要这个插件的 PHP 文件覆盖到位就能用。
 *
 * 存储：每个房间一个 JSON 文件（系统临时目录），flock 串行化。
 * 不写数据库、不写日志、不记业务日志。
 * - **只有房主明确「关闭房间」才清空**：成员 / 锚点 / 媒体 / 事件 /
 *   聊天历史一并删除，只留一个不含任何用户数据的墓碑，30 秒后删除文件。
 * - 成员离开（包括房主退出页面）**不销毁房间**：房间与聊天历史继续保留，
 *   重新输入邀请码加入即可看到完整历史。房主身份用 owner_token 恢复。
 * - 聊天历史单独存在 history 里，不随 events 的消费指针裁剪；
 *   事件（增量投递用）仍按 cursor 裁剪，信令 / SDP-ICE 不长期留盘。
 * - 兜底：6 小时无活动的房间自动删除。
 *
 * 本类不依赖 ThinkPHP / macCMS，可单独 require 做单元测试。
 */

declare(strict_types=1);

namespace Qxys\Api\Watch;

final class RoomStore
{
    public const MAX_MEMBERS = 5;
    private const MAX_EVENTS = 200;
    /** 房间聊天历史最多保留条数；只由房主 close 清空。 */
    private const MAX_HISTORY = 200;
    private const CLOSED_TTL = 30;
    private const ROOM_TTL = 21600;
    private const CODE_ALPHABET = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';

    /** @var string */
    private $dir;
    /** @var bool */
    private $locking;

    public function __construct(?string $dir = null, bool $locking = true)
    {
        $this->dir = $dir !== null && $dir !== ''
            ? $dir
            : (function_exists('sys_get_temp_dir')
                ? sys_get_temp_dir() . '/qxys_watch'
                : '/tmp/qxys_watch');
        $this->locking = $locking;
        if (!is_dir($this->dir)) {
            @mkdir($this->dir, 0777, true);
        }
    }

    /** 浏览器自检用：能返回就说明 PHP 文件已覆盖到位。 */
    public function ping(): array
    {
        return [
            'ok' => true,
            'http_room' => true,
            'dir_writable' => is_writable($this->dir),
            'history_kept' => true,
            'history_api' => true,
            'time' => time(),
        ];
    }

    /**
     * 只读拉取完整房间信息：聊天 / 系统历史、成员、当前媒体、锚点、房主。
     *
     * v7.5：客户端「退出页面后重新加入」时除了 joined 里带的那份，还会
     * 主动调一次 v1.watch/history，确保即使 joined 字段被老网关裁掉、
     * 或客户端本地缓存清空，也能拿到**房主 close 之前**的全部房间数据。
     * 只有房主 close 写墓碑后才返回 closed=true；成员 leave 不影响本接口。
     *
     * @return array{ok:bool,closed:bool,code:string,reason:string,
     *               history:array,members:array,media:array,anchor:array,owner:string,max:int}
     */
    public function history(string $code): array
    {
        $code = strtoupper(trim($code));
        $empty = [
            'ok' => false, 'closed' => false, 'code' => $code, 'reason' => '房间不存在',
            'history' => [], 'members' => [], 'media' => [],
            'anchor' => self::anchorMsg(self::freshAnchor()),
            'owner' => '', 'max' => self::MAX_MEMBERS,
            'allow_seek' => true,
        ];
        if ($code === '' || !preg_match('/^[A-Z0-9]{4,12}$/', $code)) {
            return $empty;
        }
        $state = $this->load($code);
        if ($state === null) {
            return $empty;
        }
        if (!empty($state['closed'])) {
            $empty['ok'] = false;
            $empty['closed'] = true;
            $empty['reason'] = (string)($state['reason'] ?? '房主已关闭房间');
            return $empty;
        }
        // 有人还在看这个房间就刷新活跃时间，避免 6 小时 TTL 把正在用的房间回收。
        $state['touch'] = time();
        $this->save($code, $state);
        return [
            'ok' => true,
            'closed' => false,
            'code' => $code,
            'reason' => '',
            'history' => self::historyOf($state),
            'members' => self::membersOf($state),
            'media' => isset($state['media']) && is_array($state['media'])
                ? $state['media'] : [],
            'anchor' => self::anchorMsg(isset($state['anchor']) && is_array($state['anchor'])
                ? $state['anchor'] : self::freshAnchor()),
            'owner' => (string)($state['owner'] ?? ''),
            'max' => self::MAX_MEMBERS,
            'allow_seek' => self::allowSeekOf($state),
        ];
    }

    /**
     * 房间是否允许普通成员修改观看进度。
     * 老房间文件没有这个键 → 默认开放，避免覆盖旧数据后行为突变。
     */
    private static function allowSeekOf(array $state): bool
    {
        return !array_key_exists('allow_seek', $state)
            || (bool)$state['allow_seek'];
    }

    private static function nowMs(): int
    {
        return (int)round(microtime(true) * 1000);
    }

    private function path(string $code): string
    {
        return $this->dir . '/room_' . preg_replace('/[^A-Z0-9]/', '', $code) . '.json';
    }

    private function newCode(): string
    {
        $alphabet = self::CODE_ALPHABET;
        do {
            $code = '';
            for ($i = 0; $i < 6; $i++) {
                $code .= $alphabet[random_int(0, strlen($alphabet) - 1)];
            }
        } while (is_file($this->path($code)));
        return $code;
    }

    private function load(string $code): ?array
    {
        $p = $this->path($code);
        if (!is_file($p)) {
            return null;
        }
        $raw = @file_get_contents($p);
        if ($raw === false || $raw === '') {
            return null;
        }
        $s = json_decode($raw, true);
        return is_array($s) ? $s : null;
    }

    private function save(string $code, array $state): void
    {
        @file_put_contents(
            $this->path($code),
            json_encode($state, JSON_UNESCAPED_UNICODE | JSON_UNESCAPED_SLASHES),
            $this->locking ? LOCK_EX : 0
        );
    }

    private function destroy(string $code): void
    {
        @unlink($this->path($code));
    }

    /** 成员快照（不含任何持久化口味，仅用于下发）。 */
    private static function membersOf(array $state): array
    {
        $out = [];
        foreach ($state['members'] as $cid => $name) {
            $out[] = [
                'id' => $cid,
                'name' => $name,
                'owner' => $cid === $state['owner'],
            ];
        }
        return $out;
    }

    private static function emit(array &$state, string $to, array $msg): void
    {
        $state['seq'] = (int)($state['seq'] ?? 0) + 1;
        $seq = (int)$state['seq'];
        $state['events'][] = [
            'seq' => $seq,
            'to' => $to,
            'msg' => $msg,
        ];
        // 文字交流写入房间历史（events 会被 cursor 裁掉，history 不会）。
        // 房主 close 之前一直保留，重新加入的成员能拉到完整聊天。
        if (($msg['t'] ?? '') === 'chat') {
            self::addHistory($state, [
                'seq' => $seq,
                'kind' => 'chat',
                'from' => (string)($msg['from'] ?? ''),
                'fromName' => (string)($msg['fromName'] ?? '观众'),
                'text' => (string)($msg['text'] ?? ''),
                'ts' => self::nowMs(),
            ]);
        }
        if (count($state['events']) > self::MAX_EVENTS) {
            $state['events'] = array_slice(
                $state['events'],
                -self::MAX_EVENTS
            );
        }
    }

    /** 追加一条房间历史；只由 close 清空。 */
    private static function addHistory(array &$state, array $item): void
    {
        if (!isset($state['history']) || !is_array($state['history'])) {
            $state['history'] = [];
        }
        $state['history'][] = $item;
        if (count($state['history']) > self::MAX_HISTORY) {
            $state['history'] = array_slice(
                $state['history'], -self::MAX_HISTORY
            );
        }
    }

    /** 房间历史（兼容旧文件没有该字段）。 */
    private static function historyOf(array $state): array
    {
        $h = $state['history'] ?? [];
        return is_array($h) ? array_values($h) : [];
    }

    /** 所有在线成员的消费指针都追上后，把增量事件从磁盘裁掉。
     *  注意：聊天历史在 history 里，绝不在这里删除。 */
    private static function trimEvents(array &$state): void
    {
        $cursors = [];
        foreach ($state['members'] as $cid => $_) {
            $cursors[] = (int)($state['cursors'][$cid] ?? 0);
        }
        if ($cursors === []) {
            $state['events'] = [];
            return;
        }
        $min = min($cursors);
        $state['events'] = array_values(array_filter(
            $state['events'],
            static function (array $e) use ($min): bool {
                return (int)$e['seq'] > $min;
            }
        ));
    }

    /** 不依赖 mbstring：部分站点 / WASM 运行时没装这个扩展。 */
    private static function clipName(string $raw, string $fallback): string
    {
        $name = trim($raw);
        if (function_exists('mb_substr')) {
            $name = mb_substr($name, 0, 20);
        } else {
            $name = substr($name, 0, 60);
        }
        return $name === '' ? $fallback : $name;
    }

    private static function anchorMsg(array $a): array
    {
        return [
            't' => 'anchor',
            'playing' => (bool)$a['playing'],
            // 媒体时间叫 time，绝不占用消息类型字段 t
            'time' => (float)$a['time'],
            'ts' => (int)$a['ts'],
            'ver' => (int)$a['ver'],
        ];
    }

    private static function freshAnchor(): array
    {
        return [
            'playing' => false,
            'time' => 0.0,
            'ts' => self::nowMs(),
            'ver' => 0,
        ];
    }

    /**
     * 一次轮询：带上待发消息，取回自己该收的事件。
     *
     * @return array{cid:string,code:string,events:array,max:int}
     */
    public function poll(string $cid, string $code, array $msgs, int $since): array
    {
        if ($cid === '' || strlen($cid) > 40) {
            $cid = bin2hex(random_bytes(6));
        }
        $cid = preg_replace('/[^A-Za-z0-9_-]/', '', $cid);
        if ($cid === '') {
            $cid = bin2hex(random_bytes(6));
        }
        $code = strtoupper(trim($code));
        $out = [];

        // 找当前房间：优先用请求里的 code，其次从 create 消息开新房间。
        $state = $code !== '' ? $this->load($code) : null;
        if ($state !== null && !empty($state['closed'])) {
            // 墓碑：只回一条 closed，不含任何房间数据
            $out[] = [
                'seq' => max($since + 1, (int)($state['seq'] ?? 1)),
                'to' => $cid,
                'msg' => [
                    't' => 'closed',
                    'reason' => (string)($state['reason'] ?? '房主已关闭房间'),
                ],
            ];
            if (time() - (int)($state['ts'] ?? 0) > self::CLOSED_TTL) {
                $this->destroy($code);
            }
            return [
                'cid' => $cid, 'code' => $code,
                'events' => $out, 'max' => self::MAX_MEMBERS,
            ];
        }
        if ($state !== null && time() - (int)($state['touch'] ?? 0) > self::ROOM_TTL) {
            $this->destroy($code);
            $state = null;
        }

        foreach ($msgs as $m) {
            if (!is_array($m)) {
                continue;
            }
            $t = (string)($m['t'] ?? '');
            if ($t === 'create') {
                // 一人一间：先退出旧房间
                if ($state !== null && $code !== '') {
                    $this->leave($state, $code, $cid);
                    $state = null;
                }
                $code = $this->newCode();
                $name = self::clipName((string)($m['name'] ?? '房主'), '房主');
                $state = [
                    'owner' => $cid,
                    'members' => [$cid => $name],
                    'anchor' => self::freshAnchor(),
                    'ver' => 0,
                    'media' => isset($m['media']) && is_array($m['media'])
                        ? $m['media'] : [],
                    'events' => [],
                    'history' => [],
                    'owner_token' => bin2hex(random_bytes(8)),
                    'allow_seek' => true,
                    'seq' => 0,
                    'cursors' => [],
                    'touch' => time(),
                    'created' => time(),
                ];
                self::addHistory($state, [
                    'seq' => (int)$state['seq'], 'kind' => 'system',
                    'text' => '房间已创建，等待好友加入',
                    'ts' => self::nowMs(),
                ]);
                self::emit($state, $cid, [
                    't' => 'created',
                    'code' => $code,
                    'self' => $cid,
                    'cid' => $cid,
                    'owner' => true,
                    'media' => $state['media'],
                    'anchor' => self::anchorMsg($state['anchor']),
                    'members' => self::membersOf($state),
                    'max' => self::MAX_MEMBERS,
                    'owner_token' => $state['owner_token'],
                    'allow_seek' => self::allowSeekOf($state),
                    'history' => self::historyOf($state),
                ]);
                self::emit($state, '*', [
                    't' => 'members',
                    'members' => self::membersOf($state),
                ]);
                continue;
            }
            if ($t === 'join') {
                $want = strtoupper(trim((string)($m['code'] ?? $code)));
                if ($want !== '' && $want !== $code) {
                    $code = $want;
                    $state = $this->load($code);
                }
                if ($state === null || !empty($state['closed'])) {
                    $out[] = ['seq' => $since + 1, 'to' => $cid,
                        'msg' => ['t' => 'error', 'msg' => '房间不存在或已关闭']];
                    $state = null;
                    continue;
                }
                // 客户端把 cid 存在本地：退出页面再进来用同一个 cid 加入，
                // 不能因为「重新加入」把 5 人名额占满。
                $already = isset($state['members'][$cid]);
                if (!$already && count($state['members']) >= self::MAX_MEMBERS) {
                    $out[] = ['seq' => $since + 1, 'to' => $cid,
                        'msg' => ['t' => 'error', 'msg' => '房间已满（最多 5 人）']];
                    continue;
                }
                $name = self::clipName((string)($m['name'] ?? '观众'), '观众');
                // 房主退出页面后重新加入：凭创建时下发的 owner_token 恢复身份，
                // 否则房间会永远没人能关闭（不符合「只有房主关闭才删除」）。
                $token = (string)($m['owner_token'] ?? '');
                $realToken = (string)($state['owner_token'] ?? '');
                if ($token !== '' && $realToken !== '' && hash_equals($realToken, $token)) {
                    $state['owner'] = $cid;
                }
                $state['members'][$cid] = $name;
                self::emit($state, $cid, [
                    't' => 'joined',
                    'code' => $code,
                    'self' => $cid,
                    'cid' => $cid,
                    'owner' => $state['owner'] === $cid,
                    'media' => $state['media'],
                    'anchor' => self::anchorMsg($state['anchor']),
                    'members' => self::membersOf($state),
                    'max' => self::MAX_MEMBERS,
                    'owner_token' => $state['owner'] === $cid ? $realToken : '',
                    'allow_seek' => self::allowSeekOf($state),
                    // 完整房间信息：加入时直接带上房主没关闭之前的全部聊天/系统消息。
                    // 放在 joined 里而不是单独发一条事件，避免推高 seq 让客户端漏收后续消息。
                    'history' => self::historyOf($state),
                ]);
                if (!$already) {
                    self::addHistory($state, [
                        'seq' => (int)$state['seq'], 'kind' => 'system',
                        'text' => $name . ' 加入了房间',
                        'ts' => self::nowMs(),
                    ]);
                    self::emit($state, '*', [
                        't' => 'members',
                        'members' => self::membersOf($state),
                        'reason' => $name . ' 加入',
                    ]);
                }
                continue;
            }
            if ($state === null) {
                $out[] = ['seq' => $since + 1, 'to' => $cid,
                    'msg' => ['t' => 'error', 'msg' => '尚未加入房间']];
                continue;
            }
            if (!isset($state['members'][$cid])) {
                $out[] = ['seq' => $since + 1, 'to' => $cid,
                    'msg' => ['t' => 'error', 'msg' => '已不在该房间']];
                continue;
            }

            if ($t === 'ping') {
                self::emit($state, $cid, ['t' => 'pong', 'ts' => self::nowMs()]);
            } elseif ($t === 'anchor') {
                // 房主锁定进度后，普通成员提交的锚点一律不采纳：
                // 只把当前权威锚点回给它，让客户端立刻对齐，不改房间状态。
                if (!self::allowSeekOf($state) && $state['owner'] !== $cid) {
                    self::emit($state, $cid, self::anchorMsg($state['anchor']));
                } else {
                    $ver = (int)($m['ver'] ?? 0);
                    if ($ver > (int)$state['ver']) {
                        $time = 0.0;
                        if (isset($m['time']) && is_numeric($m['time'])) {
                            $time = (float)$m['time'];
                        } elseif (isset($m['t']) && is_numeric($m['t'])) {
                            $time = (float)$m['t']; // 兼容老客户端
                        }
                        $state['ver'] = $ver;
                        $state['anchor'] = [
                            'playing' => (bool)($m['playing'] ?? false),
                            'time' => $time,
                            'ts' => self::nowMs(),
                            'ver' => $ver,
                        ];
                        self::emit($state, '*', self::anchorMsg($state['anchor']));
                    }
                }
            } elseif ($t === 'set_permission') {
                if ($state['owner'] !== $cid) {
                    self::emit($state, $cid, [
                        't' => 'error', 'msg' => '只有房主可以设置进度权限',
                    ]);
                } else {
                    $allow = (bool)($m['allow_seek'] ?? true);
                    $state['allow_seek'] = $allow;
                    self::addHistory($state, [
                        'seq' => (int)$state['seq'], 'kind' => 'system',
                        'text' => $allow
                            ? '房主已开放成员调整观看进度'
                            : '房主已锁定观看进度（仅房主可调）',
                        'ts' => self::nowMs(),
                    ]);
                    self::emit($state, '*', [
                        't' => 'permission_changed',
                        'allow_seek' => $allow,
                    ]);
                }
            } elseif ($t === 'sync_request') {
                self::emit($state, $cid, self::anchorMsg($state['anchor']));
            } elseif ($t === 'media') {
                if ($state['owner'] === $cid) {
                    $state['media'] = isset($m['media']) && is_array($m['media'])
                        ? $m['media'] : [];
                    $state['ver'] = (int)$state['ver'] + 1;
                    $state['anchor'] = [
                        'playing' => false, 'time' => 0.0,
                        'ts' => self::nowMs(), 'ver' => $state['ver'],
                    ];
                    self::emit($state, '*', [
                        't' => 'media_changed',
                        'media' => $state['media'],
                        'anchor' => self::anchorMsg($state['anchor']),
                    ]);
                }
            } elseif ($t === 'signal' || $t === 'chat') {
                $to = (string)($m['to'] ?? '');
                $payload = $m;
                $payload['from'] = $cid;
                $payload['fromName'] = (string)($state['members'][$cid] ?? '观众');
                // 带上时间戳：客户端用 from|text|ts 去重，history 与实时广播不会重复显示
                $payload['ts'] = self::nowMs();
                if ($to !== '' && isset($state['members'][$to])) {
                    self::emit($state, $to, $payload);
                } else {
                    self::emit($state, '*', $payload);
                }
            } elseif ($t === 'close') {
                if ($state['owner'] !== $cid) {
                    self::emit($state, $cid,
                        ['t' => 'error', 'msg' => '只有房主可以关闭房间']);
                } else {
                    // 只有房主 close 才清空：成员 / 锚点 / 媒体 / 事件 /
                    // 聊天历史全部删除，只写墓碑
                    self::emit($state, '*',
                        ['t' => 'closed', 'reason' => '房主已关闭房间']);
                    $out = array_merge($out, array_values(array_filter(
                        $state['events'],
                        static function (array $e) use ($cid, $since): bool {
                            return (int)$e['seq'] > $since
                                && ($e['to'] === '*' || $e['to'] === $cid);
                        }
                    )));
                    $state = [
                        'closed' => true,
                        'reason' => '房主已关闭房间',
                        'seq' => (int)$state['seq'],
                        'ts' => time(),
                    ];
                    $this->save($code, $state);
                    return [
                        'cid' => $cid, 'code' => $code,
                        'events' => $out, 'max' => self::MAX_MEMBERS,
                    ];
                }
            } elseif ($t === 'leave') {
                $this->leave($state, $code, $cid);
                // leave() 可能已把房间销毁或换成墓碑；无论哪种，当前
                // 调用者都只拿一条 left，不再往已销毁的状态里写事件。
                $out[] = [
                    'seq' => $since + 1,
                    'to' => $cid,
                    'msg' => ['t' => 'left'],
                ];
                if ($state === null || !empty($state['closed'])) {
                    return [
                        'cid' => $cid, 'code' => $code,
                        'events' => $out, 'max' => self::MAX_MEMBERS,
                    ];
                }
                // leave() 内部已广播 members 并落盘，这里不再重复。
            }
        }

        if ($state !== null && !empty($state['closed'])) {
            return [
                'cid' => $cid, 'code' => $code,
                'events' => $out, 'max' => self::MAX_MEMBERS,
            ];
        }

        if ($state !== null) {
            $state['cursors'][$cid] = $since;
            $state['touch'] = time();
            self::trimEvents($state);
            $this->save($code, $state);
            foreach ($state['events'] as $e) {
                if ((int)$e['seq'] > $since
                    && ($e['to'] === '*' || $e['to'] === $cid)) {
                    $out[] = $e;
                }
            }
        }

        return [
            'cid' => $cid,
            'code' => $code,
            'events' => $out,
            'max' => self::MAX_MEMBERS,
        ];
    }

    /**
     * 成员离开：**不销毁房间**（包括房主退出页面）。
     * 用户要求「房主关闭一起看后才删除遗留缓存」——离开只是退出页面，
     * 房间与聊天历史继续保留，重新输入邀请码即可回到完整房间。
     * 房主身份仍记在 state['owner']，凭 owner_token 回来即可恢复。
     */
    private function leave(?array &$state, string $code, string $cid): void
    {
        if ($state === null || !isset($state['members'][$cid])) {
            return;
        }
        $name = (string)$state['members'][$cid];
        unset($state['members'][$cid], $state['cursors'][$cid]);
        self::addHistory($state, [
            'seq' => (int)($state['seq'] ?? 0), 'kind' => 'system',
            'text' => $name . ' 离开了房间',
            'ts' => self::nowMs(),
        ]);
        // 房间空了也保留（等房主 close 或 6 小时 TTL），不让数据凭空消失。
        self::emit($state, '*', [
            't' => 'members', 'members' => self::membersOf($state),
        ]);
        $this->save($code, $state);
    }
}
