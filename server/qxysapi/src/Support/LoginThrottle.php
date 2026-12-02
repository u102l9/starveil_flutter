<?php
/**
 * 登录失败计数（不依赖 ThinkPHP 的 cache() 助手）。
 *
 * 为什么换掉 cache()：线上出现过「第一次登录回『账号或密码错误』、隔一会儿再试
 * 变成 500 服务器错误」。Kernel 把所有 Throwable 统一吞成 code=500，而登录链路上
 * 唯一会在「第二次请求」产生状态差异的就是失败计数的缓存读写：
 * cache($key) 读取 / cache($key, $n, 900) 写入都依赖站点当前的缓存驱动配置，
 * 驱动没配好、runtime/cache 不可写或读到上次的半成品时，异常会被 Kernel 变成 500，
 * 用户看到的就是「密码错误 → 服务器错误」这种跳变。
 *
 * 这里改成 self-contained 的文件计数：只用 file_get_contents / file_put_contents，
 * 任何一步失败都降级成「不计数」（宁可不限流，也绝不让登录接口 500），
 * 并把降级原因写进 PHP 错误日志，方便事后排查。
 *
 * 不新建数据库表、不写任何后台配置项、不改 macCMS 核心。
 */

declare(strict_types=1);

namespace Qxys\Api\Support;

final class LoginThrottle
{
    /** 连续失败几次后锁定；计数窗口与锁定时长一致。 */
    private const MAX_FAIL = 5;
    private const WINDOW = 900;

    /** 已锁定：调用方应回业务码 429，而不是继续查库。 */
    public static function locked(string $key): bool
    {
        return self::read($key) >= self::MAX_FAIL;
    }

    /** 记一次失败。写不进去就静默放过，不抛异常。 */
    public static function hit(string $key): void
    {
        self::write($key, self::read($key) + 1);
    }

    /** 登录成功后清零。 */
    public static function reset(string $key): void
    {
        try {
            $file = self::file($key);
            if (is_file($file)) {
                @unlink($file);
            }
        } catch (\Throwable $e) {
            self::log('reset', $e);
        }
    }

    /** @return int 当前有效失败次数；读失败或已过期一律 0。 */
    private static function read(string $key): int
    {
        try {
            $file = self::file($key);
            if (!is_file($file)) {
                return 0;
            }
            $raw = @file_get_contents($file);
            if ($raw === false || $raw === '') {
                return 0;
            }
            $data = json_decode($raw, true);
            if (!is_array($data)) {
                // 上次写了一半的坏文件：删掉重来，别让它一直把账号锁住
                @unlink($file);
                return 0;
            }
            $until = (int)($data['until'] ?? 0);
            if ($until > 0 && $until < time()) {
                @unlink($file);
                return 0;
            }
            return max(0, (int)($data['count'] ?? 0));
        } catch (\Throwable $e) {
            self::log('read', $e);
            return 0;
        }
    }

    private static function write(string $key, int $count): void
    {
        try {
            $file = self::file($key);
            $dir = dirname($file);
            if (!is_dir($dir)) {
                @mkdir($dir, 0755, true);
            }
            $payload = json_encode(array(
                'count' => $count,
                'until' => time() + self::WINDOW,
            ));
            @file_put_contents($file, $payload, LOCK_EX);
        } catch (\Throwable $e) {
            self::log('write', $e);
        }
    }

    /** 站点 runtime 下单独一个目录；ROOT_PATH 未定义时退回系统临时目录。 */
    private static function file(string $key): string
    {
        $root = defined('ROOT_PATH')
            ? (string)ROOT_PATH
            : (sys_get_temp_dir() . DIRECTORY_SEPARATOR);
        return rtrim($root, '/\\') . DIRECTORY_SEPARATOR . 'runtime'
            . DIRECTORY_SEPARATOR . 'qxys_login'
            . DIRECTORY_SEPARATOR . md5($key) . '.json';
    }

    private static function log(string $op, \Throwable $e): void
    {
        error_log('[qxys] LoginThrottle ' . $op . ' 降级（不影响登录）: ' . $e->getMessage());
    }
}
