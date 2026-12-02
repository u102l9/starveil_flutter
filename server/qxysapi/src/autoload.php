<?php
/**
 * 极简自动加载：插件自带命名空间，不依赖 composer，也不注册到全局。
 *
 * 约定：`Qxys\Api\Foo\Bar` → `<插件目录>/src/Foo/Bar.php`
 */

declare(strict_types=1);

require_once __DIR__ . '/global_compat.php';
require_once __DIR__ . '/compat.php';

// 主前缀 Qxys\Api；同时兼容旧前缀 Starveil\Api，
// 站点上还没换过来的旧调用点仍能解析到同一份源码，不会白页。
spl_autoload_register(static function (string $class): void {
    foreach (array('Qxys\\Api\\', 'Starveil\\Api\\') as $prefix) {
        if (strpos($class, $prefix) !== 0) {
            continue;
        }
        $relative = substr($class, strlen($prefix));
        $file = __DIR__ . '/' . str_replace('\\', '/', $relative) . '.php';
        if (is_file($file)) {
            require $file;
        }
        return;
    }
});
