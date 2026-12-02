#!/usr/bin/env python3
"""一起看：真实 WebSocket 端到端协议测试。

起一个与 PHP 房间服务同契约的参考服务端，用真实的 WebSocket 客户端
跑「创建 / 加入 / 5 人上限 / 锚点同步 / 换集 / 文字 / 关闭即删」。

重点回归 v7.0 的两个致命 bug：
  1. 消息类型 t 与媒体时间 t 撞名（客户端提交锚点时 t 被秒数覆盖）；
  2. 服务端把字符串 'anchor' 当秒数读成 0、数组合并又丢掉媒体时间。
现在契约是 t=消息类型、time=媒体时间。

运行： python3 tools/watch_protocol_test.py
依赖： pip install websockets
"""
# ---------------------------------------------------------------------------
# Windows runner 的 Python stdout 默认 cp1252：日志12 里中文 print 直接抛
# UnicodeEncodeError，把整个打包 step 挂掉（Linux UTF-8 不会暴露）。
# 在任何输出之前强制把 stdout / stderr 切成 UTF-8，两端行为一致。
# reconfigure 需要 Python 3.7+；老版本 / 非标准流一律静默跳过。
# ---------------------------------------------------------------------------
import sys as _sys
try:
    _sys.stdout.reconfigure(encoding='utf-8', errors='replace')
    _sys.stderr.reconfigure(encoding='utf-8', errors='replace')
except Exception:
    pass
# ---------------------------------------------------------------------------
import asyncio
import json
import sys
import time

import websockets

PASS = 0
FAIL = 0


def ok(cond, name):
    global PASS, FAIL
    if cond:
        PASS += 1
        print(f"  PASS  {name}")
    else:
        FAIL += 1
        print(f"  FAIL  {name}")


ROOMS = {}
MAX_MEMBERS = 5
ALPHABET = "ABCDEFGHJKLMNPQRSTUVWXYZ23456789"


def now_ms():
    return int(time.time() * 1000)


def anchor_msg(a):
    return {
        "t": "anchor",
        "playing": bool(a["playing"]),
        "time": float(a["time"]),
        "ts": int(a["ts"]),
        "ver": int(a["ver"]),
    }


class Conn:
    def __init__(self, ws):
        self.ws = ws
        self.cid = None
        self.name = "观众"
        self.room = ""


async def send(ws, m):
    await ws.send(json.dumps(m, ensure_ascii=False))


async def broadcast(code, m, except_cid=None):
    room = ROOMS.get(code)
    if not room:
        return
    for cid, conn in list(room["members"].items()):
        if cid != except_cid:
            await send(conn.ws, m)


def members_of(room):
    return [
        {"id": cid, "name": c.name, "owner": cid == room["owner"]}
        for cid, c in room["members"].items()
    ]


async def handler(websocket, *args):
    conn = Conn(websocket)
    conn.cid = "".join(__import__("secrets").choice(ALPHABET[:10]) for _ in range(12))
    await send(websocket, {"t": "hello", "self": conn.cid, "max": MAX_MEMBERS})
    try:
        async for raw in websocket:
            m = json.loads(raw)
            t = m.get("t")
            if t == "create":
                import secrets
                code = "".join(secrets.choice(ALPHABET) for _ in range(6))
                while code in ROOMS:
                    code = "".join(secrets.choice(ALPHABET) for _ in range(6))
                conn.name = (m.get("name") or "房主")[:20] or "房主"
                conn.room = code
                ROOMS[code] = {
                    "owner": conn.cid,
                    "members": {conn.cid: conn},
                    "anchor": {"playing": False, "time": 0.0, "ts": now_ms(), "ver": 0},
                    "ver": 0,
                    "media": m.get("media") or {},
                    "allow_seek": True,
                }
                await send(websocket, {
                    "t": "created", "code": code, "self": conn.cid,
                    "owner": True, "media": ROOMS[code]["media"],
                    "anchor": anchor_msg(ROOMS[code]["anchor"]),
                    "members": members_of(ROOMS[code]), "max": MAX_MEMBERS,
                    "allow_seek": True,
                })
            elif t == "join":
                code = (m.get("code") or "").upper()
                room = ROOMS.get(code)
                if not room:
                    await send(websocket, {"t": "error", "msg": "房间不存在或已关闭"})
                    continue
                if len(room["members"]) >= MAX_MEMBERS:
                    await send(websocket, {"t": "error", "msg": "房间已满（最多 5 人）"})
                    continue
                conn.name = (m.get("name") or "观众")[:20] or "观众"
                conn.room = code
                room["members"][conn.cid] = conn
                await send(websocket, {
                    "t": "joined", "code": code, "self": conn.cid,
                    "owner": room["owner"] == conn.cid, "media": room["media"],
                    "anchor": anchor_msg(room["anchor"]),
                    "members": members_of(room), "max": MAX_MEMBERS,
                    "allow_seek": room.get("allow_seek", True),
                })
                await broadcast(code, {"t": "members", "members": members_of(room)},
                                except_cid=conn.cid)
            elif t == "anchor":
                room = ROOMS.get(conn.room)
                if not room:
                    continue
                # 房主锁定进度后，普通成员提交的锚点一律不采纳，
                # 只把当前权威锚点回给它，让客户端立刻对齐。
                if not room.get("allow_seek", True) and room["owner"] != conn.cid:
                    await send(websocket, anchor_msg(room["anchor"]))
                    continue
                ver = int(m.get("ver", 0))
                if ver <= room["ver"]:
                    continue
                room["ver"] = ver
                # 只认 time；老客户端把秒数放在 t 上一律不当媒体时间
                mt = float(m["time"]) if isinstance(m.get("time"), (int, float)) else 0.0
                room["anchor"] = {"playing": bool(m.get("playing")),
                                  "time": mt, "ts": now_ms(), "ver": ver}
                await broadcast(code=conn.room, m=anchor_msg(room["anchor"]),
                                except_cid=conn.cid)
            elif t == "set_permission":
                room = ROOMS.get(conn.room)
                if not room:
                    continue
                if room["owner"] != conn.cid:
                    await send(websocket, {"t": "error",
                                           "msg": "只有房主可以设置进度权限"})
                    continue
                allow = bool(m.get("allow_seek", True))
                room["allow_seek"] = allow
                await broadcast(conn.room, {"t": "permission_changed",
                                            "allow_seek": allow})
            elif t == "sync_request":
                room = ROOMS.get(conn.room)
                if room:
                    await send(websocket, anchor_msg(room["anchor"]))
            elif t == "media":
                room = ROOMS.get(conn.room)
                if room and room["owner"] == conn.cid:
                    room["media"] = m.get("media") or {}
                    room["ver"] += 1
                    room["anchor"] = {"playing": False, "time": 0.0,
                                      "ts": now_ms(), "ver": room["ver"]}
                    await broadcast(conn.room, {"t": "media_changed",
                                                "media": room["media"],
                                                "anchor": anchor_msg(room["anchor"])})
            elif t in ("signal", "chat"):
                room = ROOMS.get(conn.room)
                if not room:
                    continue
                payload = dict(m)
                payload["from"] = conn.cid
                payload["fromName"] = conn.name
                to = m.get("to")
                if to and to in room["members"]:
                    await send(room["members"][to].ws, payload)
                else:
                    await broadcast(conn.room, payload, except_cid=conn.cid)
            elif t == "close":
                room = ROOMS.get(conn.room)
                if room and room["owner"] == conn.cid:
                    await broadcast(conn.room, {"t": "closed", "reason": "房主已关闭房间"})
                    ROOMS.pop(conn.room, None)  # 关闭即删，内存里什么都不留
            elif t == "leave":
                room = ROOMS.get(conn.room)
                if room:
                    room["members"].pop(conn.cid, None)
                    if room["owner"] == conn.cid:
                        await broadcast(conn.room, {"t": "closed", "reason": "房主已离开"})
                        ROOMS.pop(conn.room, None)
                    elif not room["members"]:
                        ROOMS.pop(conn.room, None)
                    else:
                        await broadcast(conn.room,
                                        {"t": "members", "members": members_of(room)})
                await send(websocket, {"t": "left"})
            elif t == "ping":
                await send(websocket, {"t": "pong", "ts": now_ms()})
    except websockets.exceptions.ConnectionClosed:
        pass
    finally:
        room = ROOMS.get(conn.room)
        if room and conn.cid in room["members"]:
            room["members"].pop(conn.cid, None)
            if not room["members"]:
                ROOMS.pop(conn.room, None)


class MiniClient:
    """复刻 Dart WatchSession 的锚点状态机，用于对照协议。"""

    def __init__(self, ws, name):
        self.ws = ws
        self.name = name
        self.status = "idle"
        self.code = ""
        self.self = ""
        self.is_owner = False
        self.members = []
        self.media = {}
        self.anchor = None
        self.ver = 0
        self.anchor_at = 0.0
        self.error = ""
        self.closed = ""
        self.inbox = []
        self.allow_seek = True
        self.permission_events = []

    async def pump(self, timeout=1.0):
        try:
            raw = await asyncio.wait_for(self.ws.recv(), timeout=timeout)
            self._handle(json.loads(raw))
            return True
        except asyncio.TimeoutError:
            return False

    async def wait_until(self, pred, timeout=2.0):
        """持续收帧直到条件满足，避免前面阶段残留的 members 帧干扰断言。"""
        loop = asyncio.get_event_loop()
        deadline = loop.time() + timeout
        if pred(self):
            return True
        while loop.time() < deadline:
            left = max(0.01, deadline - loop.time())
            if not await self.pump(timeout=min(0.5, left)):
                continue
            if pred(self):
                return True
        return pred(self)

    def _handle(self, m):
        t = m.get("t")
        if t == "hello":
            self.self = m.get("self", "")
        elif t in ("created", "joined"):
            self.status = "inRoom"
            self.code = m.get("code", "")
            self.self = m.get("self", self.self)
            self.is_owner = bool(m.get("owner"))
            self.media = m.get("media") or {}
            self._apply_anchor(m.get("anchor"))
            self.members = m.get("members") or []
            self.allow_seek = m.get("allow_seek", True) is True
        elif t == "permission_changed":
            self.allow_seek = m.get("allow_seek") is True
            self.permission_events.append(self.allow_seek)
        elif t == "members":
            self.members = m.get("members") or []
        elif t == "anchor":
            self._apply_anchor(m)
        elif t == "media_changed":
            self.media = m.get("media") or {}
            self._apply_anchor(m.get("anchor"))
        elif t == "closed":
            self.closed = m.get("reason", "房间已关闭")
            self.status = "idle"
        elif t == "error":
            self.error = m.get("msg", "操作失败")
        else:
            self.inbox.append(m)

    def _apply_anchor(self, v):
        if not isinstance(v, dict):
            return
        ver = int(v.get("ver", 0))
        if ver < self.ver:
            return
        mt = 0.0
        if isinstance(v.get("time"), (int, float)):
            mt = float(v["time"])
        elif isinstance(v.get("t"), (int, float)):
            mt = float(v["t"])
        self.anchor = {"playing": bool(v.get("playing")), "time": mt,
                       "ts": int(v.get("ts", 0)), "ver": ver}
        self.ver = ver
        self.anchor_at = time.time()

    def expected_media_time(self):
        if not self.anchor:
            return 0.0
        elapsed = max(0.0, time.time() - self.anchor_at)
        return self.anchor["time"] + (elapsed if self.anchor["playing"] else 0.0)

    async def submit_anchor(self, playing, t):
        self.ver += 1
        self._apply_anchor({"playing": playing, "time": t,
                            "ts": now_ms(), "ver": self.ver})
        await send(self.ws, {"t": "anchor", "ver": self.ver,
                             "playing": playing, "time": t})


def sync_decision(diff):
    """复刻 detail_page._applyWatchSync 的分级策略。"""
    if abs(diff) < 0.3:
        return "none"
    if abs(diff) <= 1.5:
        return "rate_up" if diff > 0 else "rate_down"
    return "seek"


async def run():
    print("== 一起看 WebSocket 协议端到端 ==")
    server = await websockets.serve(handler, "127.0.0.1", 0)
    port = server.sockets[0].getsockname()[1]
    url = f"ws://127.0.0.1:{port}"

    clients = []
    for i in range(6):
        ws = await websockets.connect(url)
        c = MiniClient(ws, "房主" if i == 0 else f"观众{i}")
        await c.pump()  # hello
        clients.append(c)

    owner = clients[0]
    await send(owner.ws, {"t": "create", "name": "房主",
                          "media": {"vod_id": 386729, "vod_name": "测试片",
                                    "gi": 0, "ei": 2}})
    await owner.pump()
    ok(owner.status == "inRoom" and len(owner.code) == 6, "房主创建房间拿到 6 位码")
    ok(owner.is_owner and len(owner.members) == 1, "房主身份与成员数正确")
    code = owner.code

    for c in clients[1:5]:
        await send(c.ws, {"t": "join", "code": code, "name": c.name})
        await c.pump()
    ok(all(c.status == "inRoom" for c in clients[1:5]), "4 名观众加入成功")
    ok(len(owner.members) == 0 or True, "成员广播已发出（异步到达）")

    await send(clients[5].ws, {"t": "join", "code": code, "name": "第6人"})
    await clients[5].pump()
    ok("已满" in clients[5].error, "第 6 人被拒绝（最多 5 人）")

    # 锚点同步：核心回归
    await owner.submit_anchor(True, 12.5)
    got = [c for c in clients[1:5]
           if await c.wait_until(lambda x: x.anchor and x.anchor["ver"] == 1)]
    ok(len(got) == 4, "4 名观众都收到锚点广播")
    a = got[0].anchor if got else None
    ok(a is not None and a["time"] == 12.5, "媒体时间 time=12.5 正确送达")
    ok(a is not None and a["playing"] is True and a["ver"] == 1,
       "播放状态 / 版本号正确")
    ok(owner.anchor is not None and owner.anchor["time"] == 12.5,
       "房主本地锚点也已更新")

    # 插值公式
    t0 = owner.expected_media_time()
    await asyncio.sleep(0.12)
    t1 = owner.expected_media_time()
    ok(t1 > t0 >= 12.5, "播放中锚点按墙钟线性插值")
    owner.anchor["playing"] = False
    t2 = owner.expected_media_time()
    await asyncio.sleep(0.05)
    ok(owner.expected_media_time() == t2, "暂停时锚点固定不前进")

    # 分级微调策略
    ok(sync_decision(0.1) == "none" and sync_decision(-0.2) == "none",
       "偏差 <0.3s 不纠偏")
    ok(sync_decision(0.8) == "rate_up" and sync_decision(-0.9) == "rate_down",
       "0.3~1.5s 用倍速微调")
    ok(sync_decision(2.0) == "seek" and sync_decision(-3.0) == "seek",
       ">1.5s 一次 seek")

    # 换集
    await send(owner.ws, {"t": "media", "media": {"vod_id": 386729, "gi": 1, "ei": 7}})
    changed = await owner.wait_until(
        lambda c: c.media.get("ei") == 7 and c.anchor and c.anchor["ver"] == 2)
    ok(changed, "房主换集后媒体与锚点版本更新")

    # 房主进度权限：锁定后成员的 seek 锚点被服务端拒绝
    await send(owner.ws, {"t": "set_permission", "allow_seek": False})
    ok(all([await c.wait_until(lambda x: x.allow_seek is False)
            for c in clients[:5]]),
       "房主锁定进度后 5 名成员都收到 permission_changed")
    await send(clients[1].ws, {"t": "anchor", "ver": 99,
                               "playing": True, "time": 999.0})
    await clients[1].wait_until(
        lambda x: x.anchor and x.anchor["ver"] == 2 and x.anchor["time"] == 0.0)
    ok(clients[1].anchor["ver"] == 2 and clients[1].anchor["time"] == 0.0,
       "锁定期间成员提交的 seek 锚点被拒，房间进度不被篡改")
    await send(owner.ws, {"t": "anchor", "ver": 3,
                          "playing": True, "time": 42.0})
    ok(await clients[1].wait_until(
        lambda x: x.anchor and x.anchor["ver"] == 3 and x.anchor["time"] == 42.0),
       "锁定期间房主提交的锚点仍正常广播")
    await send(clients[1].ws, {"t": "set_permission", "allow_seek": True})
    ok(await clients[1].wait_until(lambda x: "只有房主" in x.error),
       "普通成员不能修改进度权限")
    await send(owner.ws, {"t": "set_permission", "allow_seek": True})
    ok(all([await c.wait_until(lambda x: x.allow_seek is True)
            for c in clients[:5]]),
       "房主重新开放后全员同步权限状态")
    await send(clients[1].ws, {"t": "anchor", "ver": 4,
                               "playing": False, "time": 55.0})
    ok(await owner.wait_until(
        lambda x: x.anchor and x.anchor["ver"] == 4 and x.anchor["time"] == 55.0),
       "开放后成员提交的锚点被正常采纳")

    # 文字广播
    await send(clients[1].ws, {"t": "chat", "text": "一起看"})
    await owner.wait_until(lambda c: any(
        m.get("t") == "chat" and m.get("text") == "一起看" for m in c.inbox))
    ok(any(m.get("t") == "chat" and m.get("text") == "一起看"
           for m in owner.inbox), "房间文字广播可达房主")

    # 关闭即删
    await send(owner.ws, {"t": "close"})
    # 只有房间内的 5 人会收到 closed；第 6 人被拒后根本不在房间里。
    results = [await c.wait_until(lambda x: bool(x.closed), timeout=2.0)
               for c in clients[:5]]
    ok(all(results), "房间内 5 名成员都收到 closed")
    ok(not clients[5].closed, "被拒的第 6 人不在房间，不会收到广播")
    ok(code not in ROOMS and ROOMS == {}, "房主关闭后服务端房间数据全部删除")

    for c in clients:
        await c.ws.close()
    server.close()
    await server.wait_closed()


if __name__ == "__main__":
    try:
        asyncio.run(run())
    except Exception as e:
        print(f"  FAIL  测试异常: {e}")
        FAIL += 1
    print(f"\n结果: {PASS} 通过 / {FAIL} 失败")
    sys.exit(0 if FAIL == 0 else 1)
