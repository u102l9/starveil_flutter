<?php
/**
 * 旗星后端插件 · 站点根入口。
 *
 * 文件名固定为 icciu_api.php：客户端写死请求 /icciu_api.php/v1.*，
 * 改文件名等于让所有已装 App 立刻 404，所以只改引导目标，不改名。
 *
 * 新目录 addons/qxysapi 优先；站点还没换插件目录时回退 addons/starveilapi，
 * 保证「先传入口 / 后换目录」或反过来都不会出现接口 500。
 */

// 宿主框架缺 __() 时，后台启用插件会报
// Call to undefined function think\addons\__()。
// 优先加载新插件里的兼容层；还没换目录时回退旧目录那份。
foreach (array('qxysapi', 'starveilapi') as $__addon) {
    $__compat = __DIR__ . '/addons/' . $__addon . '/src/global_compat.php';
    if (is_file($__compat)) { require_once $__compat; break; }
}

header('Content-Type: application/json; charset=utf-8');
header('X-Content-Type-Options: nosniff');

$bootstraps = array(
    __DIR__ . '/addons/qxysapi/src/entry.php',
    __DIR__ . '/addons/starveilapi/src/entry.php',
);
$bootstrap = null;
foreach ($bootstraps as $candidate) {
    if (is_file($candidate)) { $bootstrap = $candidate; break; }
}

if ($bootstrap === null) {
    http_response_code(500);
    echo json_encode(array(
        'code' => 500,
        'msg' => '旗星后端插件未安装：addons/qxysapi 或 addons/starveilapi 都不存在',
    ), JSON_UNESCAPED_UNICODE);
    exit;
}

require $bootstrap;
