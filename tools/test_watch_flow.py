#!/usr/bin/env python3
"""一起看房间回归：用用户抓包里的**真实** config / room 响应驱动创建流程，
再断言 v7.5 的几项修复没被改回去：

  1) 语音采集整体移除（真机首次权限会 native crash）；
  2) 退出页面后重新加入能加载完整房间信息（房主 close 才清）；
  3) 签到任务、返回键、播放器显隐 / 双击 / 后台恢复 / 观看进度；
  4) 后端播放源名称映射按排序值下发。
"""
import json
import pathlib
import re
import sys

try:
    sys.stdout.reconfigure(encoding='utf-8', errors='replace')
    sys.stderr.reconfigure(encoding='utf-8', errors='replace')
except Exception:
    pass

ROOT = pathlib.Path(__file__).resolve().parents[1]
FIX = ROOT / 'tools/fixtures/watch_real_responses.json'
PASS = FAIL = 0


def ok(cond, name):
    global PASS, FAIL
    if cond:
        PASS += 1
        print(f'  PASS  {name}')
    else:
        FAIL += 1
        print(f'  FAIL  {name}')


def strip_comments(src):
    """去掉 // 行注释：源码里解释根因的注释会提到 getUserMedia，
    断言必须只针对真实代码，不能把注释文字算成一次原生调用。"""
    return '\n'.join(re.sub(r'//.*$', '', ln) for ln in src.splitlines())


def method_body(src, signature_start):
    """截取一个 Dart 方法体（按花括号配对），用于精确断言而不误伤别处。"""
    i = src.find(signature_start)
    if i < 0:
        return ''
    b = src.find('{', i)
    if b < 0:
        return ''
    d = 0
    for j in range(b, len(src)):
        if src[j] == '{':
            d += 1
        elif src[j] == '}':
            d -= 1
            if d == 0:
                return src[b:j + 1]
    return ''


def main():
    print('== 日志14 一起看创建流程回归（真实 HAR 响应） ==')
    ok(FIX.exists(), f'真实抓包夹具存在 ({FIX.stat().st_size} bytes)')
    if not FIX.exists():
        print('\n结果: %d 通过 / %d 失败' % (PASS, FAIL))
        return 1
    raw = json.loads(FIX.read_text(encoding='utf-8'))

    # ---------- ① config：必须正确识别「无 WS 守护进程 → 走 HTTP 兼容通道」 ----------
    cfg = raw['config']['data']
    ok(raw['config']['code'] == 200, 'config 返回 code=200')
    skip_ws = cfg.get('ws_available') is False
    http_room = cfg.get('http_room') is True
    ok(skip_ws, 'ws_available=false → 跳过 WebSocket 探测（零等待）')
    ok(http_room, 'http_room=true → 启用 HTTP 兼容房间')
    ok(cfg.get('ws_url', '').startswith('ws://'), 'config 带 ws_url')
    ok(cfg.get('max_members') == 5, '最多 5 人')
    ok(cfg.get('deployed') is True, '后端已部署')

    # ---------- ② room：复刻客户端 _handle(created) 解析 ----------
    room = raw['room']['data']
    ok(raw['room']['code'] == 200, '创建房间返回 code=200（后端没问题）')
    cid = str(room.get('cid') or '')
    ok(len(cid) > 0, f'下发 cid={cid}')
    code = str(room.get('code') or '')
    ok(len(code) == 6, f'下发 6 位邀请码={code}')

    # 客户端状态机复刻
    state = {
        'inRoom': False, 'code': '', 'self': '', 'isOwner': False,
        'members': [], 'media': {}, 'anchor': None, 'since': 0, 'cid': cid,
    }
    errors = []
    for ev in room.get('events', []):
        try:
            seq = int(ev.get('seq') or 0)
            state['since'] = max(state['since'], seq)
            msg = ev.get('msg') or {}
            t = str(msg.get('t') or '')
            if t in ('created', 'joined'):
                state['inRoom'] = True
                state['code'] = str(msg.get('code') or '')
                state['self'] = str(msg.get('self') or msg.get('cid') or '')
                state['isOwner'] = msg.get('owner') is True
                state['media'] = dict(msg.get('media') or {})
                a = msg.get('anchor') or {}
                # WatchAnchor.fromJson：媒体时间读 time，t 只作消息类型兼容
                tv = a.get('time')
                tv = float(tv) if isinstance(tv, (int, float)) else 0.0
                state['anchor'] = {
                    'playing': a.get('playing') is True,
                    'time': tv,
                    'ts': int(a.get('ts') or 0),
                    'ver': int(a.get('ver') or 0),
                }
                state['members'] = [
                    {'id': str(m.get('id') or ''),
                     'name': str(m.get('name') or '观众'),
                     'owner': m.get('owner') is True}
                    for m in (msg.get('members') or [])
                ]
            elif t == 'members':
                state['members'] = [
                    {'id': str(m.get('id') or ''),
                     'name': str(m.get('name') or '观众'),
                     'owner': m.get('owner') is True}
                    for m in (msg.get('members') or [])
                ]
        except Exception as e:                     # 解析不许抛
            errors.append(f'{type(e).__name__}: {e}')

    ok(not errors, f'真实响应解析零异常（{errors[:2]}）')
    ok(state['inRoom'] is True, 'created 后进入 inRoom 状态')
    ok(state['code'] == code == 'YQ2FYR', '邀请码与响应一致')
    ok(state['isOwner'] is True, '创建者是房主')
    ok(len(state['members']) == 1 and state['members'][0]['owner'],
       '成员列表含房主')
    ok(state['members'][0]['name'] == '我', '中文昵称正常（无乱码残留）')
    ok(state['since'] == 2, 'seq 推进到 2（members 事件已消费）')

    media = state['media']
    ok(int(media.get('vod_id') or 0) == 387548, 'media.vod_id 正确')
    ok(media.get('vod_name') == '熊出没之神奇宝物2', 'media 中文标题正确')
    ok(str(media.get('url') or '').endswith('.m3u8'), 'media 带可播直链')
    ok(media.get('mode') == 'direct', 'media 播放模式为直链')
    for k in ('source_key', 'sid', 'nid', 'gi', 'ei', 'ep_name'):
        ok(k in media, f'media 含 {k}')

    a = state['anchor']
    ok(a is not None, 'created 带 anchor')
    ok(a['time'] == 0.0, 'anchor.time=0（媒体时间不占用 t）')
    ok(a['ver'] == 0, 'anchor.ver=0')
    ok(a['ts'] > 1_000_000_000_000, f'anchor.ts 是毫秒时间戳 ({a["ts"]})')
    ok(a['playing'] is False, '初始暂停')

    # ---------- ③ 语音整体移除（进房不再碰任何原生音频 API） ----------
    pub = (ROOT / 'pubspec.yaml').read_text(encoding='utf-8')
    ok('flutter_webrtc' not in pub, 'pubspec 仍残留 flutter_webrtc')
    for gone in ('lib/features/watch_together/voice.dart',
                 'lib/features/watch_together/voice_webrtc.dart',
                 'ci/patch_webrtc.py', 'tools/voice_toggle.py',
                 'optional/voice_webrtc.dart'):
        ok(not (ROOT / gone).exists(), f'语音残留文件没删：{gone}')
    wf = (ROOT / '.github/workflows/build.yml').read_text(encoding='utf-8')
    ok('patch_webrtc' not in wf and 'voice_toggle' not in wf,
       'CI 仍编译 / 降级 WebRTC 原生库')
    rp_src = (ROOT / 'lib/features/watch_together/watch_room_page.dart').read_text(encoding='utf-8')
    ok('getUserMedia' not in rp_src and 'RECORD_AUDIO' not in rp_src,
       '房间页仍请求麦克风')

    # ---------- ④ 重新加入加载完整房间信息（房主关闭才清） ----------
    cl = (ROOT / 'lib/features/watch_together/room_client.dart').read_text(encoding='utf-8')
    ok('_loadRemoteHistory()' in cl, '进房没主动拉完整房间信息')
    ok('api.watchHistory(c)' in cl, '没调 v1.watch/history')
    ok('_restoreLocalNotes(' in cl and '_persistNotes()' in cl,
       '缺本地消息缓存兜底')
    ok('if (v is! List || v.isEmpty) return;' in cl,
       '旧后端下发空 history 会把本地缓存冲掉')
    ok("if (t == 'left' && status != WatchStatus.inRoom) return;" in cl,
       'left 回执又清了房间消息')
    ok('AppPrefs.clearRoomNotes(c)' in cl, '房主 close 没清本地消息缓存')
    prefs = (ROOT / 'lib/core/config/app_prefs.dart').read_text(encoding='utf-8')
    ok('roomNotes' in prefs and 'saveRoomNotes' in prefs,
       'AppPrefs 缺按房间码的本地缓存')
    store = (ROOT / 'server/qxysapi/src/Watch/RoomStore.php').read_text(encoding='utf-8')
    ok('public function history(' in store, 'RoomStore 缺只读 history()')
    ok("'history' => self::historyOf($state)" in store,
       'history() 没下发完整聊天')
    wc = (ROOT / 'server/qxysapi/src/Controller/WatchController.php').read_text(encoding='utf-8')
    ok('public function getHistory()' in wc, 'WatchController 缺 getHistory')
    ok("'getHistory'" in (ROOT / 'server/qxysapi/src/Kernel.php').read_text(encoding='utf-8'),
       'Kernel 没注册 getHistory 路由')
    hub_src = (ROOT / 'lib/features/watch_together/watch_hub_page.dart').read_text(encoding='utf-8')
    ok('if (!mounted || _navigated || _busy) return;' in hub_src,
       '_onSession 创建中不抢跳')
    ok('addPostFrameCallback' in hub_src, '导航移出 notifyListeners 同步栈')
    ok(hub_src.count("if (!_navigated) {") >= 2,
       '_create / _join 都做了重复 push 保护')
    ok('_codeCtrl.text = last' in hub_src, '入口已回填上次房间码')

    # ---------- ⑤ 签到 / 返回 / 播放器 ----------
    ok('class TaskPage' in (ROOT / 'lib/features/task_page.dart').read_text(encoding='utf-8'),
       '签到任务页已落地')
    app_src = (ROOT / 'lib/app.dart').read_text(encoding='utf-8')
    ok("path: '/task'" in app_src, '已注册 /task 路由')
    ok('LogicalKeyboardKey.escape' in app_src, 'EXE 支持 Escape 返回')
    ok('Navigator.of(context).maybePop()' in
       (ROOT / 'lib/features/settings_page.dart').read_text(encoding='utf-8'),
       '设置页有可见返回键')
    dpp = (ROOT / 'lib/features/detail_page.dart').read_text(encoding='utf-8')
    ok('onDoubleTap: _togglePlay' in dpp, '详情页已接双击播放/暂停')
    ok('_toggleControls' in dpp and '_resetHideTimer' in dpp,
       '详情页已接单击显隐 + 自动隐藏')
    ok('didChangeAppLifecycleState' in dpp and 'ValueKey<int>(_surfaceEpoch)' in dpp,
       '后台回来会重建视频纹理')
    ok('_reportProgress()' in dpp and "'position': pos" in dpp,
       '观看进度写的是影片内真实位置')
    ppp = (ROOT / 'lib/features/player_page.dart').read_text(encoding='utf-8')
    ok('_reportProgress()' in ppp and 'didChangeAppLifecycleState' in ppp,
       '独立播放页有进度上报 / 后台恢复')

    # ---------- ⑥ 后端播放源名称映射排序 ----------
    cfg = (ROOT / 'server/qxysapi/src/Support/PlaySourceConfig.php').read_text(encoding='utf-8')
    ok('uasort($out' in cfg and 'guessSortFromName' in cfg,
       '已按名称数字推断排序')
    ok('public static function autoSort()' in cfg, '已提供一键自动排序')
    ok("'auto_sort'" in (ROOT / 'server/qxysapi/src/Admin/Page/PlaySourcesPage.php').read_text(encoding='utf-8'),
       '后台已有自动排序入口')
    vd = (ROOT / 'server/qxysapi/src/Repo/Vods.php').read_text(encoding='utf-8')
    ok("'source_sort'" in vd and 'usort($sources' in vd,
       '详情接口按排序值下发线路')

    print(f'\n结果: {PASS} 通过 / {FAIL} 失败')
    return 0 if FAIL == 0 else 1


if __name__ == '__main__':
    sys.exit(main())
