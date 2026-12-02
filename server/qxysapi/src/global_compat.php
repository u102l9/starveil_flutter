<?php
/**
 * 宿主框架函数兼容层：解决 `Call to undefined function think\addons\__()`。
 *
 * 根因：macCMS 自带的 addons 框架（think\addons 命名空间）在读取插件信息、
 * 翻译 title/配置标签时会调用未限定的 `__()`。FastAdmin 由
 * application/common.php 提供这个全局 helper，macCMS 精简版没带上，
 * 于是后台启用/配置插件直接致命错误。
 *
 * 插件自身代码一个 `__()` 都不用（已全量核查），所以这里只补宿主缺的，
 * 不改 CMS 核心、不覆盖 application/common.php。
 *
 * PHP 对**函数**有命名空间回退：先找当前命名空间，再回退全局。
 * 但为保险，三个命名空间都各定义一份（仅在尚不存在时），
 * 全部转调同一个全局实现，避免宿主某些版本不回退或报错信息误导。
 *
 * 用多 namespace 块，本文件所有代码都在块内；declare 保持第一条语句。
 */

declare(strict_types=1);

namespace {
    if (!function_exists('__')) {
        /**
         * 与 FastAdmin `__()` 同签名：有语言包就翻译，没有就原样返回；
         * 带参数且占位符数量匹配时才做 vsprintf，避免中文标题里
         * 出现一个孤立的 % 导致 ValueError / Warning。
         *
         * @param mixed $msg
         * @param mixed ...$vars
         * @return string
         */
        function __($msg, ...$vars)
        {
            $text = (string)$msg;
            // 宿主提供了 Lang 就顺手翻译，取不到就保持原文（中文站点最常见）
            if (class_exists('\think\Lang')) {
                try {
                    $translated = \think\Lang::get($text);
                    if (is_string($translated) && $translated !== '') {
                        $text = $translated;
                    }
                } catch (\Throwable $e) {
                    // 语言包没加载 / Lang 实现不同：原样返回即可
                }
            }
            if ($vars !== []) {
                $slots = preg_match_all('/%[bcdeEfFgGosuxX]/', $text);
                if ($slots === count($vars)) {
                    return vsprintf($text, $vars);
                }
            }
            return $text;
        }
    }
}

namespace think {
    if (!function_exists('think\__')) {
        /** @return string */
        function __($msg, ...$vars)
        {
            return \__($msg, ...$vars);
        }
    }
}

namespace think\addons {
    if (!function_exists('think\addons\__')) {
        /** @return string */
        function __($msg, ...$vars)
        {
            return \__($msg, ...$vars);
        }
    }
}
