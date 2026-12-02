<?php
/**
 * 一起看 · HTTP 兼容房间状态机测试。
 *
 * 真实执行 PHP 代码，不需要 ThinkPHP / 数据库 / 网络：
 *   php server/qxysapi/tests/room_store_test.php
 * CI 里 Android job 每次打包前都会跑一遍（见 .github/workflows/build.yml）。
 */

declare(strict_types=1);

require __DIR__ . '/../src/Watch/RoomStore.php';

use Qxys\Api\Watch\RoomStore;

$pass = 0;
$fail = 0;

function ok(bool $cond, string $name): void
{
    global $pass, $fail;
    if ($cond) {
        $pass++;
        echo "  PASS  {$name}\n";
    } else {
        $fail++;
        echo "  FAIL  {$name}\n";
    }
}

function msgs(array $res): array
{
    $out = [];
    foreach ($res['events'] as $e) {
        $out[] = $e['msg'];
    }
    return $out;
}

function findMsg(array $res, string $type): ?array
{
    foreach (msgs($res) as $m) {
        if (($m['t'] ?? '') === $type) {
            return $m;
        }
    }
    return null;
}

/** 取本次响应里最后一条同类型帧（历史补发可能带旧帧，用这个更稳）。 */
function lastMsg(array $res, string $type): ?array
{
    $found = null;
    foreach (msgs($res) as $m) {
        if (($m['t'] ?? '') === $type) {
            $found = $m;
        }
    }
    return $found;
}

function poll(RoomStore $s, string $cid, string $code, array $msgs = [], int $since = 0): array
{
    return $s->poll($cid, $code, $msgs, $since);
}

$dir = sys_get_temp_dir() . '/qxys_watch_test_' . getmypid();
@mkdir($dir, 0777, true);
$store = new RoomStore($dir, false);

echo "== 一起看 HTTP 房间状态机 ==\n";

// 1. 自检
$p = $store->ping();
ok($p['ok'] === true && $p['http_room'] === true, 'ping 返回 ok / http_room');
ok($p['dir_writable'] === true, '房间目录可写');

// 2. 创建房间
$r = poll($store, 'owner', '', [['t' => 'create', 'name' => '房主',
    'media' => ['vod_id' => 386729, 'vod_name' => '测试片']]]);
$code = $r['code'];
$created = findMsg($r, 'created');
ok(strlen($code) === 6, '生成 6 位房间码');
ok($created !== null && $created['owner'] === true, 'created 事件带 owner');
ok($created['media']['vod_id'] === 386729, '房间媒体（影片）保存正确');
ok($created['anchor']['time'] === 0.0 && $created['anchor']['ver'] === 0,
    '初始锚点 time=0 / ver=0');
ok($created['max'] === 5, '房间上限 5 人');
ok(count($created['members']) === 1, '创建后 1 名成员');

// 3. 加入 4 人，第 6 人被拒
for ($i = 2; $i <= 5; $i++) {
    $r2 = poll($store, 'u' . $i, $code,
        [['t' => 'join', 'code' => $code, 'name' => '观众' . $i]]);
    $j = findMsg($r2, 'joined');
    ok($j !== null && count($j['members']) === $i, "第 {$i} 人加入成功");
}
$r6 = poll($store, 'u6', $code, [['t' => 'join', 'code' => $code, 'name' => '第6人']]);
$e6 = findMsg($r6, 'error');
ok($e6 !== null && strpos($e6['msg'], '已满') !== false, '第 6 人被拒绝（最多 5 人）');

// 4. 锚点提交：协议字段 t=消息类型、time=媒体时间，绝不冲突
$r = poll($store, 'owner', $code, [[
    't' => 'anchor', 'ver' => 1, 'playing' => true, 'time' => 12.5,
]], 2);
$a = findMsg($r, 'anchor');
ok($a !== null, '锚点被广播');
ok($a !== null && $a['t'] === 'anchor', '消息类型 t 仍是 anchor（没被秒数覆盖）');
ok($a !== null && $a['time'] === 12.5, '媒体时间 time=12.5 正确');
ok($a !== null && $a['playing'] === true, '播放状态正确');
ok($a !== null && $a['ver'] === 1, '版本号 ver=1');
ok($a !== null && $a['ts'] > 0, '带服务端时间戳 ts');

// 5. 旧版本被忽略、sync_request 补发
$r = poll($store, 'owner', $code,
    [['t' => 'anchor', 'ver' => 0, 'playing' => false, 'time' => 99],
     ['t' => 'sync_request']], 3);
$a2 = findMsg($r, 'anchor');
ok($a2 !== null && $a2['time'] === 12.5 && $a2['ver'] === 1,
    '低版本锚点被忽略，sync_request 返回当前锚点');

// 6. 成员收到锚点（模拟 u2 的轮询）
$r = poll($store, 'u2', $code, [], 2);
$a3 = findMsg($r, 'anchor');
ok($a3 !== null && $a3['time'] === 12.5, '其他成员能拉到广播锚点');

// 7. 换片 / 换集：重置锚点并升版本
$r = poll($store, 'owner', $code,
    [['t' => 'media', 'media' => ['vod_id' => 1, 'gi' => 0, 'ei' => 3]]], 3);
$mc = findMsg($r, 'media_changed');
ok($mc !== null && $mc['media']['ei'] === 3, '房主换集广播 media_changed');
ok($mc !== null && $mc['anchor']['ver'] === 2 && $mc['anchor']['time'] === 0.0,
    '换集后锚点重置并升版本');

// 8. 非房主不能换片 / 不能关闭
// 先让 u2 追平历史事件，避免把「之前房主换集的补发」误判成本次越权生效
poll($store, 'u2', $code, [], 999);
$r = poll($store, 'u2', $code,
    [['t' => 'media', 'media' => ['ei' => 999]]], 999);
$mc2 = findMsg($r, 'media_changed');
ok($mc2 === null, '非房主换片不产生新广播');
$raw8 = @file_get_contents($dir . '/room_' . $code . '.json');
$state8 = json_decode((string)$raw8, true);
ok(is_array($state8) && ($state8['media']['ei'] ?? null) === 3,
    '房间媒体未被非房主改动');
$r = poll($store, 'u2', $code, [['t' => 'close']], 999);
$r = poll($store, 'u2', $code, [['t' => 'close']], 3);
$err = findMsg($r, 'error');
ok($err !== null && strpos($err['msg'], '只有房主') !== false, '非房主关闭被拒绝');

// 9. SDP/ICE 定向转发 + 文字广播
$r = poll($store, 'owner', $code,
    [['t' => 'signal', 'to' => 'u2', 'kind' => 'offer', 'sdp' => 'v=0']], 4);
ok(findMsg($r, 'signal') === null, '定向信令不给发送者回环');
$r = poll($store, 'u2', $code, [], 3);
$sig = findMsg($r, 'signal');
ok($sig !== null && $sig['kind'] === 'offer' && $sig['from'] === 'owner',
    '目标成员收到 SDP（带 from）');
$r = poll($store, 'u3', $code, [], 3);
ok(findMsg($r, 'signal') === null, '定向信令不广播给无关成员');
$r = poll($store, 'owner', $code, [['t' => 'chat', 'text' => '一起看']], 4);
$r = poll($store, 'u3', $code, [], 3);
$chat = findMsg($r, 'chat');
ok($chat !== null && $chat['text'] === '一起看' && $chat['fromName'] === '房主',
    '房间文字广播带昵称');

// 10. 全员消费后事件从磁盘裁掉（消息不留存）
$raw = @file_get_contents($dir . '/room_' . $code . '.json');
$state = json_decode((string)$raw, true);
ok(is_array($state) && count($state['events']) < 20,
    '事件被成员消费后自动裁剪，不长期留存');

// 11. 加入不存在的房间
$r = poll($store, 'u9', 'ZZZZZZ', [['t' => 'join', 'code' => 'ZZZZZZ']]);
$e9 = findMsg($r, 'error');
ok($e9 !== null && strpos($e9['msg'], '不存在') !== false, '加入不存在房间返回明确错误');

// 12. 房主关闭：数据立刻清空，其他成员仍能收到 closed
$r = poll($store, 'owner', $code, [['t' => 'close']], 5);
ok(findMsg($r, 'closed') !== null, '房主收到 closed');
$raw = @file_get_contents($dir . '/room_' . $code . '.json');
$state = json_decode((string)$raw, true);
ok(is_array($state) && !empty($state['closed']), '关闭后写入墓碑');
ok(is_array($state) && !isset($state['members']) && !isset($state['anchor'])
    && !isset($state['media']) && !isset($state['events']),
    '关闭瞬间成员/锚点/媒体/事件全部删除');
$r = poll($store, 'u2', $code, [], 6);
ok(findMsg($r, 'closed') !== null, '未轮询的成员仍能收到 closed');

// 13. 墓碑过期自动删除
if (is_array($state)) {
    $state['ts'] = time() - 31;
    @file_put_contents($dir . '/room_' . $code . '.json',
        json_encode($state), LOCK_EX);
}
poll($store, 'u3', $code, [], 7);
ok(!is_file($dir . '/room_' . $code . '.json'), '墓碑过期后文件被删除');

// 14. 房主「离开页面」≠ 关闭房间（v7.4 需求：只有房主 close 才删除）
$r = poll($store, 'owner2', '', [['t' => 'create', 'name' => '房主2']]);
$code2 = $r['code'];
$created2 = findMsg($r, 'created');
$token2 = (string)($created2['owner_token'] ?? '');
ok($token2 !== '', '创建房间下发 owner_token（用于房主退出再回来恢复身份）');
poll($store, 'v2', $code2, [['t' => 'join', 'code' => $code2, 'name' => '观众2']]);
poll($store, 'owner2', $code2, [['t' => 'chat', 'text' => '第一条消息']], 1);
$r = poll($store, 'owner2', $code2, [['t' => 'leave']], 2);
ok(findMsg($r, 'left') !== null, '离开者收到 left');
$r = poll($store, 'v2', $code2, [], 1);
ok(findMsg($r, 'closed') === null, '房主离开后房间仍存在，其他成员不会收到 closed');

// 15. 新成员加入能拿到「房主没关闭之前」的完整聊天历史
$r = poll($store, 'v3', $code2, [['t' => 'join', 'code' => $code2, 'name' => '新观众']]);
$j = findMsg($r, 'joined');
$hist = ($j !== null && is_array($j['history'] ?? null)) ? $j['history'] : [];
ok(count($hist) >= 2, 'joined 带完整房间历史（创建 + 加入 + 聊天）');
$hasChat = false;
foreach ($hist as $h) {
    if (($h['kind'] ?? '') === 'chat' && ($h['text'] ?? '') === '第一条消息') {
        $hasChat = true;
    }
}
ok($hasChat, '退出页面前发的消息，重新加入后仍能看到');

// 16. 同一个 cid 重新加入不会把 5 人名额占满
$r = poll($store, 'v3', $code2, [['t' => 'join', 'code' => $code2, 'name' => '新观众']]);
$jAgain = findMsg($r, 'joined');
ok($jAgain !== null && count($jAgain['members']) <= 5,
    '同一 cid 重复加入不新增成员');

// 17. 房主凭 owner_token 回来恢复身份，只有 close 才清空历史
$r = poll($store, 'ownerBack', $code2,
    [['t' => 'join', 'code' => $code2, 'name' => '房主2', 'owner_token' => $token2]]);
$j2 = findMsg($r, 'joined');
ok($j2 !== null && $j2['owner'] === true, '房主退出再回来凭 owner_token 恢复房主身份');
$rawH = @file_get_contents($dir . '/room_' . $code2 . '.json');
$stateH = json_decode((string)$rawH, true);
ok(is_array($stateH) && count($stateH['history'] ?? []) >= 2,
    '房主没关闭之前，聊天历史一直留在房间里');
$r = poll($store, 'ownerBack', $code2, [['t' => 'close']], 1);
ok(findMsg($r, 'closed') !== null, '房主 close 立刻关闭房间');
$rawH = @file_get_contents($dir . '/room_' . $code2 . '.json');
$stateH = json_decode((string)$rawH, true);
ok(is_array($stateH) && !isset($stateH['history']),
    '房主关闭后聊天历史一并删除（不留任何缓存）');

// 18. history() 只读完整房间信息：房主 close 之前一直能拉到
$hStore = new RoomStore($dir, false);
$hr = poll($hStore, 'hOwner', '', [['t' => 'create', 'name' => '房主']]);
$hCreated = findMsg($hr, 'created');
$hCode = (string)($hCreated['code'] ?? '');
poll($hStore, 'hOwner', $hCode,
    [['t' => 'chat', 'text' => '这条要留着']]);
$h = $hStore->history($hCode);
ok($h['ok'] === true && $h['code'] === $hCode, 'history() 返回房间完整信息');
ok(count($h['history']) >= 2, 'history() 含创建提示与聊天记录');
ok(count($h['members']) === 1 && $h['owner'] === 'hOwner',
    'history() 含成员与房主');
ok(is_array($h['media']) && isset($h['anchor']['ver']),
    'history() 含媒体与锚点');
ok($hStore->history('ZZZZZZ')['ok'] === false,
    '不存在的房间 history() 明确回 ok:false');
poll($hStore, 'hOwner', $hCode, [['t' => 'close']]);
$hAfter = $hStore->history($hCode);
ok($hAfter['closed'] === true && $hAfter['history'] === [],
    '房主关闭后 history() 不再返回任何遗留数据');

// 19. 房主进度权限：锁定期间普通成员无法篡改房间锚点（v7.6）
$pStore = new RoomStore($dir, false);
$pr = poll($pStore, 'pOwner', '', [['t' => 'create', 'name' => '房主',
    'media' => ['vod_id' => 1]]]);
$pCreated = findMsg($pr, 'created');
$pCode = (string)($pCreated['code'] ?? '');
ok(($pCreated['allow_seek'] ?? null) === true,
    'created 默认开放成员调整观看进度');
poll($pStore, 'pGuest', $pCode,
    [['t' => 'join', 'code' => $pCode, 'name' => '观众']]);

$r = poll($pStore, 'pOwner', $pCode,
    [['t' => 'set_permission', 'allow_seek' => false]], 0);
$pc = lastMsg($r, 'permission_changed');
ok($pc !== null && $pc['allow_seek'] === false,
    '房主锁定进度后全员广播 permission_changed');
$h = $pStore->history($pCode);
ok(($h['allow_seek'] ?? null) === false, 'history() 反映当前进度权限');

$r = poll($pStore, 'pGuest', $pCode,
    [['t' => 'anchor', 'ver' => 9, 'playing' => true, 'time' => 999]], 0);
$back = lastMsg($r, 'anchor');
ok($back !== null && ($back['ver'] ?? -1) === 0 && ($back['time'] ?? -1) === 0.0,
    '锁定期间成员收到的是权威锚点，不是自己的 seek');
$h = $pStore->history($pCode);
ok(($h['anchor']['ver'] ?? -1) === 0,
    '锁定期间房间锚点版本未被成员推高');

$r = poll($pStore, 'pOwner', $pCode,
    [['t' => 'anchor', 'ver' => 1, 'playing' => true, 'time' => 30]], 0);
ok(lastMsg($r, 'anchor') !== null, '锁定期间房主仍可提交锚点');
$h = $pStore->history($pCode);
ok(($h['anchor']['time'] ?? -1) == 30.0, '房主锚点写入房间状态');

$r = poll($pStore, 'pGuest', $pCode,
    [['t' => 'set_permission', 'allow_seek' => true]], 0);
$err = lastMsg($r, 'error');
ok($err !== null && strpos((string)($err['msg'] ?? ''), '只有房主') !== false,
    '普通成员不能修改进度权限');

$r = poll($pStore, 'pOwner', $pCode,
    [['t' => 'set_permission', 'allow_seek' => true]], 0);
ok(lastMsg($r, 'permission_changed') !== null, '房主可重新开放进度权限');
poll($pStore, 'pGuest', $pCode,
    [['t' => 'anchor', 'ver' => 2, 'playing' => false, 'time' => 55]], 0);
$h = $pStore->history($pCode);
ok(($h['anchor']['time'] ?? -1) == 55.0,
    '开放后成员提交的锚点被正常采纳');

// since=0 会把历史事件一并补发（里面可能含上一次的 joined），
// 必须用 lastMsg 取本次生成的 joined，否则会读到旧帧里的旧权限。
$r = poll($pStore, 'pNew', $pCode,
    [['t' => 'join', 'code' => $pCode, 'name' => '新观众']]);
$j = lastMsg($r, 'joined');
ok(($j['allow_seek'] ?? null) === true, 'joined 下发当前进度权限');
poll($pStore, 'pOwner', $pCode,
    [['t' => 'set_permission', 'allow_seek' => false]], 0);
$r = poll($pStore, 'pNew', $pCode,
    [['t' => 'join', 'code' => $pCode, 'name' => '新观众']]);
$j = lastMsg($r, 'joined');
ok(($j['allow_seek'] ?? null) === false, '重新加入时拿到最新的锁定权限');
poll($pStore, 'pOwner', $pCode, [['t' => 'close']], 0);

// 清理
foreach (glob($dir . '/*') as $f) {
    @unlink($f);
}
@rmdir($dir);

echo "\n结果: {$pass} 通过 / {$fail} 失败\n";
exit($fail === 0 ? 0 : 1);
