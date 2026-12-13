#!/usr/bin/env python3
"""服务器解析链路真实回归：本地起一个假解析接口，用真实 PHP Parser::resolve 去调。

复现用户口径：解析接口返回
    {"code": 200, "url": "http://.../index.m3u8", "msg": "解析成功"}
url 就是直链，服务器解析完只把直链返回给客户端；解析不出来直接判失败、
不回退原始地址。

用例：
  1. 标准 JSON → 拿到直链，且请求确实带上了原始地址
  2. {url} 占位拼法 → 原样送达原始地址
  3. 纯文本一行直链 → 拿到直链
  4. code!=200 → 失败，msg 带接口原因
  5. 空内容 / 非 JSON → 失败，msg 可读
  6. 接口不通 → 失败，debug 含请求明细（写服务器日志用）

另做静态断言：服务器单权威解析、客户端不下发 mode、任何一端不回退直链。
"""
import sys as _sys
try:
    _sys.stdout.reconfigure(encoding='utf-8', errors='replace')
    _sys.stderr.reconfigure(encoding='utf-8', errors='replace')
except Exception:
    pass

import json
import pathlib
import shutil
import subprocess
import sys
import threading
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import urlparse, parse_qs

ROOT = pathlib.Path(__file__).resolve().parents[1]
PARSER = ROOT / 'server' / 'qxysapi' / 'src' / 'Service' / 'Parser.php'
ORIGIN = 'https://vod.example.com/2026/abc/index.m3u8'
DIRECT = 'http://127.0.0.1/示例/index.m3u8'
# 真实接口返回的直链常是无扩展名路径：code=200 且有 url 即成功，
# 不再要求 http / m3u8 / mp4 扩展名。
PLAIN_DIRECT = 'http://cdn.example.com/play/2026/abc'
SEEN = []
DIRTY_DIRECT = 'https://valipl.cdn.example.com/play/abc.m3u8?ccode=0502&expire=18000'
PASS = FAIL = 0


def ok(cond, name):
    global PASS, FAIL
    if cond:
        PASS += 1
        print(f'  PASS  {name}')
    else:
        FAIL += 1
        print(f'  FAIL  {name}')


class Handler(BaseHTTPRequestHandler):
    def do_GET(self):
        u = urlparse(self.path)
        SEEN.append(self.path)
        q = parse_qs(u.query)
        if u.path == '/api/':
            # 主用接口形态：...?key=xxx&url=<原始地址>，返回无扩展名直链
            body = json.dumps({'code': 200, 'url': PLAIN_DIRECT, 'msg': '解析成功'},
                              ensure_ascii=False).encode('utf-8')
        elif u.path == '/ok' or u.path.startswith('/placeholder/'):
            body = json.dumps({'code': 200, 'url': DIRECT, 'msg': '解析成功'},
                              ensure_ascii=False).encode('utf-8')
        elif u.path == '/bad_with_url':
            body = json.dumps({'code': 500, 'url': DIRECT, 'msg': '付费key已过期'},
                              ensure_ascii=False).encode('utf-8')
        elif u.path == '/bad':
            body = json.dumps({'code': 500, 'msg': '接口维护中'},
                              ensure_ascii=False).encode('utf-8')
        elif u.path == '/empty':
            body = b''
        elif u.path == '/html':
            body = b'<html>error</html>'
        elif u.path == '/text':
            body = (DIRECT + '\n').encode('utf-8')
        elif u.path == '/halfjson':
            # 抓包里真实踩到的形态：不是合法 JSON，而是一行带键名前缀的
            # 地址。旧版 looksLikeUrl 会把 `url": "` 一起当直链下发。
            body = ('url": "' + DIRTY_DIRECT + '",\n').encode('utf-8')
        else:
            self.send_response(404)
            self.end_headers()
            return
        self.send_response(200)
        self.send_header('Content-Type', 'application/json; charset=utf-8')
        self.send_header('Content-Length', str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def log_message(self, *args):
        pass


def resolve(api, url=ORIGIN, ua=''):
    src = ("require %s; echo json_encode("
           "\\Qxys\\Api\\Service\\Parser::resolve(%s, %s, %s),"
           " JSON_UNESCAPED_UNICODE | JSON_UNESCAPED_SLASHES);"
           % (json.dumps(str(PARSER)), json.dumps(api), json.dumps(url),
              json.dumps(ua)))
    r = subprocess.run(['php', '-r', src], capture_output=True, timeout=60)
    out = (r.stdout or b'').decode('utf-8', 'replace').strip()
    err = (r.stderr or b'').decode('utf-8', 'replace').strip()
    if not out:
        print('  php stderr:', err[:300])
        return {}
    try:
        return json.loads(out)
    except Exception:
        print('  php 输出非 JSON:', out[:300], err[:300])
        return {}


def static_checks():
    vc = (ROOT / 'server/qxysapi/src/Controller/VodController.php').read_text(encoding='utf-8')
    psc = (ROOT / 'server/qxysapi/src/Support/PlaySourceConfig.php').read_text(encoding='utf-8')
    ac = (ROOT / 'lib/core/network/api_client.dart').read_text(encoding='utf-8')
    rp = (ROOT / 'lib/features/watch_together/room_player.dart').read_text(encoding='utf-8')
    mp = (ROOT / 'lib/shared/media_detail.dart').read_text(encoding='utf-8')
    pp = (ROOT / 'lib/features/player_page.dart').read_text(encoding='utf-8')
    vp = (ROOT / 'lib/shared/video_preload.dart').read_text(encoding='utf-8')
    ok('$requested' not in vc and 'PlaySourceConfig::resolveSource' in vc,
       '后端不再让客户端 mode 覆盖线路配置，且按 sid 反查线路')
    ok("Json::fail(502, '解析失败：' . $result['msg'])" in vc
       and "'url' => $result['url']" in vc,
       '后端解析失败直接判失败、成功只回解析出的直链')
    ok('function resolveSource(' in psc and 'vod_play_from' in psc,
       '线路匹配支持按 sid 从片库反查')
    ok("'mode': mode" not in ac and "'mode':" not in ac.split('Future<ApiEnvelope> parsePlay')[1].split(';')[0],
       '客户端 parsePlay 不再下发 mode')
    ok('api.playUrl' not in rp and "m['url']" not in rp.split('String url =')[1].split('_openMedia')[0],
       '一起看房间解析失败不再回退 playUrl / 房间原始地址')
    parser = PARSER.read_text(encoding='utf-8')
    ok("preg_match('/[?&]url=$/i'" in parser and 'twoWays' in parser,
       '接口模板已识别留好的 url= 位，且原样拼接优先')
    ok('MAX_TOTAL' in parser and 'microtime(true)' in parser,
       '服务端解析有总时长预算')
    ok('receiveTimeout: const Duration(seconds: 60)' in ac,
       '客户端给解析接口单独放宽超时')
    ok('extractUrl' in parser and
       "preg_match('#^(https?:)?//#i'" in parser,
       '解析响应没做干净 URL 抽取 / 纯文本判定仍模糊命中中间 .m3u8')
    vc = (ROOT / 'server/qxysapi/src/Controller/VodController.php').read_text(encoding='utf-8')
    ok("'global_parse_api'" not in vc and 'viewProgress(' in vc,
       '起播接口仍下发解析接口 / 没合并观看进度')
    ok("'source_parse_api'" not in
       (ROOT / 'server/qxysapi/src/Repo/Vods.php').read_text(encoding='utf-8'),
       '影片详情仍下发解析接口')
    for name, src in (('播放页', pp), ('选集面板', mp)):
        calls = src.split('api.parsePlay(')[1:]
        clean = all('mode:' not in c.split(');')[0] for c in calls) and \
            (name == '选集面板' or bool(calls))
        ok(clean, f'{name}的 parsePlay 调用不再下发 mode')


def main():
    print('== 服务器解析链路回归 ==')
    static_checks()
    if shutil.which('php') is None:
        print('  SKIP  真实 PHP 用例（环境无 php）')
        print(f'\n结果: {PASS} 通过 / {FAIL} 失败')
        return 0 if FAIL == 0 else 1

    srv = ThreadingHTTPServer(('127.0.0.1', 0), Handler)
    threading.Thread(target=srv.serve_forever, daemon=True).start()
    base = 'http://127.0.0.1:%d' % srv.server_address[1]
    try:
        r = resolve(base + '/ok')
        ok(r.get('ok') is True and r.get('url') == DIRECT,
           '标准 {code:200,url,msg} → 服务器拿到直链')
        ok(any('url=' in p and ('vod.example.com' in p or 'https%3A' in p)
               for p in SEEN),
           '请求解析接口时确实带上了原始地址')
        ok('api=' in (r.get('debug') or ''), '成功也留请求明细供排障')

        SEEN.clear()
        r = resolve(base + '/placeholder/{url}')
        ok(r.get('ok') is True and r.get('url') == DIRECT,
           '{url} 占位拼法 → 拿到直链')
        ok(any('placeholder/https://vod.example.com' in p for p in SEEN),
           '{url} 占位原样替换，不做 urlencode')

        # 用户主用形态：接口自带 &url= ，后面直接跟需要解析的链接
        SEEN.clear()
        r = resolve(base + '/api/?key=1d25f973fc6edd7805fd4&url=')
        ok(r.get('ok') is True and r.get('url') == PLAIN_DIRECT,
           '真实接口模板 + code=200 且 url 非空（无扩展名直链）→ 解析成功')
        ok(any('&url=' + ORIGIN in p and p.count('url=') == 1 for p in SEEN),
           '已留 url= 位时原样拼接，不再补成 url=&url=xxx')

        r = resolve(base + '/text')
        ok(r.get('ok') is True and r.get('url') == DIRECT,
           '纯文本一行直链 → 拿到直链')

        r = resolve(base + '/halfjson')
        ok(r.get('ok') is True and r.get('url') == DIRTY_DIRECT,
           '半 JSON 键值行 → 抽干净直链，不带 url": " 脏前缀')

        r = resolve(base + '/bad')
        ok(r.get('ok') is False and '接口维护中' in (r.get('msg') or ''),
           'code!=200 → 直接判解析失败并带接口原因')
        r = resolve(base + '/bad_with_url')
        ok(r.get('ok') is False and '付费key已过期' in (r.get('msg') or ''),
           'code!=200 即使带 url 也不算解析成功')
        r = resolve(base + '/empty')
        ok(r.get('ok') is False and '空内容' in (r.get('msg') or ''),
           '空内容 → 可读的解析失败原因')
        r = resolve(base + '/html')
        ok(r.get('ok') is False and '不是 JSON' in (r.get('msg') or ''),
           '非 JSON → 可读的解析失败原因')
        r = resolve('http://127.0.0.1:1/none')
        ok(r.get('ok') is False and 'api=' in (r.get('debug') or ''),
           '接口不通 → 失败且 debug 含请求明细')
    finally:
        srv.shutdown()

    print(f'\n结果: {PASS} 通过 / {FAIL} 失败')
    return 0 if FAIL == 0 else 1


if __name__ == '__main__':
    sys.exit(main())
