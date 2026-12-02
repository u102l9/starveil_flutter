<?php
/**
 * 旗星后端插件 · macCMS 插件入口。
 *
 * 命名规则来自 FastAdmin 插件框架：目录名 = 插件名 = 类名
 * （小写目录 `qxysapi` → 类 `Qxysapi`），文件名也必须与类名一致，
 * 否则后台启用时 `get_addon_class()` 找不到类。
 *
 * 本文件自带 `__()` 兼容层（见最前面的 namespace 块）：
 * macCMS 精简版没带 FastAdmin 的 `application/common.php`，
 * 其 `think\addons` 框架代码读取插件信息时会调用 `__()`，
 * 缺少即 `Call to undefined function think\addons\__()`。
 * 内联是为了「只覆盖这一个文件」也能立刻修好后台，不用改 CMS 核心。
 *
 * 其余约束：
 * - install()/uninstall() 真正干活，不把逻辑塞进 config.php；
 * - 安装/迁移幂等，卸载才清自己的表；
 * - 数据库变更走版本迁移器，不覆盖核心 application/data/update/database.php。
 */

declare(strict_types=1);

/* ---------------- 宿主函数兼容层（内联兜底） ---------------- */
namespace {
    // 若已上传独立兼容层则优先加载，避免两份实现重复维护
    if (is_file(__DIR__ . '/src/global_compat.php')) {
        require_once __DIR__ . '/src/global_compat.php';
    }

    if (!function_exists('__')) {
        /** 与 FastAdmin `__()` 同签名：无语言包时原样返回。 */
        function __($msg, ...$vars)
        {
            $text = (string)$msg;
            if (class_exists('\think\Lang')) {
                try {
                    $translated = \think\Lang::get($text);
                    if (is_string($translated) && $translated !== '') {
                        $text = $translated;
                    }
                } catch (\Throwable $e) {
                    // 语言包未加载：保持原文
                }
            }
            if ($vars !== [] && preg_match_all('/%[bcdeEfFgGosuxX]/', $text) === count($vars)) {
                return vsprintf($text, $vars);
            }
            return $text;
        }
    }
}

namespace think {
    if (!function_exists('think\__')) {
        function __($msg, ...$vars)
        {
            return \__($msg, ...$vars);
        }
    }
}

namespace think\addons {
    if (!function_exists('think\addons\__')) {
        function __($msg, ...$vars)
        {
            return \__($msg, ...$vars);
        }
    }
}

/* ---------------- 插件主类 ---------------- */
namespace addons\qxysapi {

    use think\Addons;

    class Qxysapi extends Addons
    {
        /** 插件标识，与目录名一致。 */
        public const NAME = 'qxysapi';
        public const BRAND = '旗星后端插件';

        public function install()
        {
            $this->boot();
            return \Qxys\Api\Installer::install();
        }

        public function uninstall()
        {
            $this->boot();
            // 后台点「卸载」就是卸载：清表、摘快捷菜单、删站点根 icciu_api.php。
            // 想留数据就不要点卸载，先 mysqldump 导出。
            return \Qxys\Api\Installer::uninstall(true);
        }

        /** 插件类被加载时不一定经过 API 入口，这里自己挂自动加载。 */
        private function boot(): void
        {
            require_once __DIR__ . '/src/autoload.php';
        }
    }
}
