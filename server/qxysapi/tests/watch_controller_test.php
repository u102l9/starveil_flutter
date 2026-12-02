<?php
/**
 * 一起看 · 控制器层集成测试。
 *
 * 用最小 stub 替代 ThinkPHP / Session / Setting，真实 require
 * WatchController.php 并调用 getConfig / getPing / postRoom，
 * 验证「客户端发来的表单 -> 房间状态机 -> JSON 响应」整条链路。
 * 不需要数据库、不需要 Web 服务器、不需要 PHP 扩展。
 *
 *   php server/qxysapi/tests/watch_controller_test.php
 */

declare(strict_types=1);

namespace Qxys\Api\Http {
    final class Input {
        private array $data;
        public function __construct(array $data) { $this->data = $data; }
        public function str(string $k): string {
            return isset($this->data[$k]) ? (string)$this->data[$k] : '';
        }
        public function int(string $k, int $default = 0): int {
            return isset($this->data[$k]) ? (int)$this->data[$k] : $default;
        }
    }
    final class Json {
        public static array $last = [];
        public static function ok($data = null, string $msg = 'success'): void {
            self::$last = ['code' => 200, 'msg' => $msg, 'data' => $data];
        }
        public static function fail(int $code, string $msg, int $http = 400): void {
            self::$last = ['code' => $code, 'msg' => $msg, 'data' => null];
        }
    }
}

namespace Qxys\Api\Support {
    final class Setting {
        public static string $dir = '';
        public static function get(string $k, string $default = ''): string {
            if ($k === 'watch_room_dir') { return self::$dir; }
            return $default;
        }
        public static function int(string $k, int $default = 0): int { return $default; }
    }
}

namespace Qxys\Api\Auth {
    final class Session {
        public function user(): ?array { return null; }
        public function id(): int { return 0; }
    }
}

namespace Qxys\Api\Controller {
    use Qxys\Api\Http\Input;
    use Qxys\Api\Auth\Session;
    abstract class BaseController {
        protected Input $input;
        protected Session $session;
        public function __construct(Input $input, Session $session) {
            $this->input = $input;
            $this->session = $session;
        }
    }
}

namespace {
    require __DIR__ . '/../src/Watch/RoomStore.php';
    require __DIR__ . '/../src/Controller/WatchController.php';

    use Qxys\Api\Http\Input;
    use Qxys\Api\Http\Json;
    use Qxys\Api\Auth\Session;
    use Qxys\Api\Support\Setting;
    use Qxys\Api\Controller\WatchController;

    $pass = 0; $fail = 0;
    function ok(bool $c, string $n): void {
        global $pass, $fail;
        if ($c) { $pass++; echo "  PASS  {$n}\n"; }
        else { $fail++; echo "  FAIL  {$n}\n"; }
    }
    function req(array $data): array {
        $c = new WatchController(new Input($data), new Session());
        return ['obj' => $c];
    }
    function callGet(string $method, array $data = []): array {
        $c = new WatchController(new Input($data), new Session());
        $c->{$method}();
        return Json::$last;
    }
    function callPost(array $data): array {
        $c = new WatchController(new Input($data), new Session());
        $c->postRoom();
        return Json::$last;
    }
    function msgs(array $res): array {
        $out = [];
        foreach (($res['data']['events'] ?? []) as $e) { $out[] = $e['msg']; }
        return $out;
    }
    function find(array $res, string $t): ?array {
        foreach (msgs($res) as $m) { if (($m['t'] ?? '') === $t) { return $m; } }
        return null;
    }

    $dir = sys_get_temp_dir() . '/qxys_watch_ctrl_' . getmypid();
    @mkdir($dir, 0777, true);
    Setting::$dir = $dir;
    $_SERVER['HTTP_HOST'] = 'ys.qist.top:81';

    echo "== 一起看 控制器层集成测试 ==\n";

    // 1. config
    $cfg = callGet('getConfig');
    $d = $cfg['data'] ?? [];
    ok(($d['http_room'] ?? false) === true, 'config 声明兼容通道可用');
    ok(($d['deployed'] ?? false) === true, 'config 声明后端已部署');
    ok(strpos((string)($d['ws_url'] ?? ''), 'ws://') === 0, 'config 下发合法 ws 地址');
    ok(is_bool($d['ws_available'] ?? null), 'config 下发 ws_available 探测结果');
    ok(($d['max_members'] ?? 0) === 5, 'config 下发 5 人上限');

    // 2. ping（浏览器自检端点）
    $p = callGet('getPing');
    ok(($p['data']['ok'] ?? false) === true, 'ping 返回 ok:true');

    // 3. create
    $r = callPost([
        'cid' => 'owner', 'code' => '', 'since' => 0,
        'msgs' => json_encode([['t' => 'create', 'name' => '房主',
            'media' => ['vod_id' => 386729, 'gi' => 0, 'ei' => 2]]]),
    ]);
    ok(($r['code'] ?? 0) === 200, 'postRoom 返回 code=200');
    $code = (string)($r['data']['code'] ?? '');
    $created = find($r, 'created');
    ok(strlen($code) === 6, 'create 生成 6 位房间码');
    ok($created !== null && ($created['media']['ei'] ?? null) === 2, 'created 带影片/线路/集数');
    ok(($r['data']['cid'] ?? '') === 'owner', 'postRoom 回传成员 cid');

    // 4. join
    $r2 = callPost([
        'cid' => 'guest', 'code' => $code, 'since' => 0,
        'msgs' => json_encode([['t' => 'join', 'code' => $code, 'name' => '好友']]),
    ]);
    ok(find($r2, 'joined') !== null, '第二个成员加入成功');

    // 5. anchor：控制器读表单 -> 状态机 -> 事件
    callPost([
        'cid' => 'owner', 'code' => $code, 'since' => 2,
        'msgs' => json_encode([['t' => 'anchor', 'ver' => 1,
            'playing' => true, 'time' => 33.25]]),
    ]);
    $r3 = callPost([
        'cid' => 'guest', 'code' => $code, 'since' => 2, 'msgs' => '[]',
    ]);
    $a = find($r3, 'anchor');
    ok($a !== null && $a['t'] === 'anchor', '锚点消息类型正确（未被秒数覆盖）');
    ok($a !== null && $a['time'] === 33.25, '锚点媒体时间 33.25 正确送达');
    ok($a !== null && $a['ver'] === 1 && $a['ts'] > 0, '锚点带版本号与服务器时间戳');

    // 6. 5 人上限
    for ($i = 3; $i <= 5; $i++) {
        callPost(['cid' => 'u' . $i, 'code' => $code, 'since' => 0,
            'msgs' => json_encode([['t' => 'join', 'code' => $code]])]);
    }
    $r6 = callPost(['cid' => 'u6', 'code' => $code, 'since' => 0,
        'msgs' => json_encode([['t' => 'join', 'code' => $code]])]);
    $e = find($r6, 'error');
    ok($e !== null && strpos($e['msg'], '已满') !== false, '第 6 人被拒绝');

    // 6b. 退出页面后重新加入：独立历史接口拉回完整房间信息
    callPost(['cid' => 'guest', 'code' => $code, 'since' => 5,
        'msgs' => json_encode([['t' => 'chat', 'text' => '明天继续看']])]);
    $hist = callGet('getHistory', ['code' => $code]);
    $hd = $hist['data'] ?? [];
    ok(($hd['ok'] ?? false) === true, 'getHistory 返回 ok:true');
    ok(count($hd['history'] ?? []) >= 1, 'getHistory 带完整聊天历史');
    ok(count($hd['members'] ?? []) >= 2, 'getHistory 带完整成员列表');
    ok(($hd['anchor']['time'] ?? 0) == 33.25, 'getHistory 带当前播放锚点');
    ok(($hd['media']['vod_id'] ?? 0) === 386729, 'getHistory 带当前影片信息');
    ok(($hd['owner'] ?? '') === 'owner', 'getHistory 带房主标识');

    // 7. close -> 数据清空
    $rc = callPost(['cid' => 'owner', 'code' => $code, 'since' => 9,
        'msgs' => json_encode([['t' => 'close']])]);
    ok(find($rc, 'closed') !== null, '房主关闭收到 closed');
    $raw = @file_get_contents($dir . '/room_' . $code . '.json');
    $state = json_decode((string)$raw, true);
    ok(is_array($state) && !empty($state['closed'])
        && !isset($state['members']) && !isset($state['anchor'])
        && !isset($state['media']) && !isset($state['events']),
        '关闭瞬间成员/锚点/媒体/事件全部清除');
    $rg = callPost(['cid' => 'guest', 'code' => $code, 'since' => 9, 'msgs' => '[]']);
    ok(find($rg, 'closed') !== null, '其他成员仍能取到 closed');
    $histClosed = callGet('getHistory', ['code' => $code]);
    ok(($histClosed['data']['closed'] ?? false) === true,
        '房主关闭后 getHistory 明确返回 closed（客户端据此清缓存）');

    // 8. Kernel 路由白名单（静态确认）
    $kernel = file_get_contents(__DIR__ . '/../src/Kernel.php');
    ok(strpos($kernel, "'getPing', 'getHistory', 'postRoom'") !== false,
        'Kernel 白名单已放行 getPing / getHistory / postRoom');

    foreach (glob($dir . '/*') as $f) { @unlink($f); }
    @rmdir($dir);
    echo "\n结果: {$pass} 通过 / {$fail} 失败\n";
    exit($fail === 0 ? 0 : 1);
}
