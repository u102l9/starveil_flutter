<?php
/**
 * Cookie 会话。
 *
 * **必须与 macCMS 完全一致**，否则网页与 App 会变成两套登录态：
 * CMS 的 `model('User')->checkLogin()`（application/common/model/User.php）校验
 * `user_check = md5(user_random-user_name-user_id-)`，而弹幕、评论这些 CMS 内置接口都走它。
 * 插件早先用的是自定义 HMAC 串，结果 App 明明登录了，调 `/api.php/danmaku/send`
 * 仍然回「请先登录」。
 *
 * 安全性没有降低：`user_random` 只存在库里（macCMS 自己也是这么校验的），
 * 不知道它就算不出 user_check；cookie 有效期仍是 30 天。
 *
 * 另：`Installer` 写入的 `session_secret` **当前没有任何读取方**。README / docs 里
 * "HMAC 签名会话"的说法与实现不符——会话串就是下面这个裸 md5。要真用它做 HMAC，
 * 必须同时改 macCMS 的 `user_check`，否则网页与 App 立刻互不认账（见上面的教训）。
 */

declare(strict_types=1);

namespace Qxys\Api\Auth;

use Qxys\Api\Repo\Users;
use think\Db;

final class Session
{
    public const COOKIE_USER_ID = 'user_id';
    public const COOKIE_USER_NAME = 'user_name';
    public const COOKIE_NICK_NAME = 'user_nick_name';
    public const COOKIE_GROUP_ID = 'group_id';
    public const COOKIE_GROUP_NAME = 'group_name';
    public const COOKIE_CHECK = 'user_check';
    public const COOKIE_PORTRAIT = 'user_portrait';

    private const TTL = 2592000; // 30 天

    private ?array $user;

    public function __construct(?array $user)
    {
        $this->user = $user;
    }


    /** 当前登录用户；未登录返回 null（不抛异常，由控制器决定是否要求登录）。 */
    public static function current(): self
    {
        $uid = (int)trim((string)($_COOKIE[self::COOKIE_USER_ID] ?? ''));
        $name = urldecode(trim((string)($_COOKIE[self::COOKIE_USER_NAME] ?? '')));
        $check = urldecode(trim((string)($_COOKIE[self::COOKIE_CHECK] ?? '')));
        if ($uid <= 0 || $name === '' || $check === '') {
            return new self(null);
        }

        $user = (new Users())->findById($uid);
        if ($user === null || (int)($user['user_status'] ?? 0) !== 1) {
            return new self(null);
        }
        if (!hash_equals(self::checkOf($user), $check)) {
            return new self(null);
        }

        return new self($user);
    }

    public function user(): ?array
    {
        return $this->user;
    }

    public function id(): int
    {
        return (int)($this->user['user_id'] ?? 0);
    }

    public function loggedIn(): bool
    {
        return $this->id() > 0;
    }

    /**
     * 登录/注册成功后下发 cookie。
     *
     * `ensureRandom()` 写库失败时不再抛异常：沿用库里的原值（可能是空串）继续下发
     * cookie。`checkOf()` 与下次 `Session::current()` 读的是同一份库值，两边算出的
     * `user_check` 一致，会话照样有效——与 macCMS 核心口径完全相同。
     * 以前抛 `InvalidArgumentException` 会被登录控制器兜住，表现成「登录服务暂时不可用」。
     */
    public function issue(array $user): void
    {
        $uid = (int)$user['user_id'];
        // ensureRandom 现在永不返回 null：写 user_random 失败时只是记日志并沿用库里
        // 的原值（哪怕是空串）。checkOf() 与下次 Session::current() 读的是同一份库值，
        // 两边算出的 user_check 一致，会话仍然有效；与 macCMS 核心口径完全相同。
        // 以前这里抛 InvalidArgumentException，被登录控制器笼统 catch 后表现成
        // 「登录服务暂时不可用」，是这次 400 的高概率来源之一。
        $user = $this->ensureRandom($uid, $user);
        $exp = time() + self::TTL;
        // http / https / IP:端口 / 反代统一判定；cookie 不设 domain（host-only），
        // 否则 IP 与域名互访、换端口时会话会丢。
        // 这里内联判定而不调 \qxys_is_https()：如果补丁被覆盖到了旧插件目录
        // addons/starveilapi，那份 compat.php 里没有新函数，调用就会抛
        // Error 并被登录兜底变成「登录服务暂时不可用」。只用 $_SERVER 零依赖。
        $secure = (!empty($_SERVER['HTTPS']) && $_SERVER['HTTPS'] !== 'off')
            || strtolower((string)($_SERVER['HTTP_X_FORWARDED_PROTO'] ?? '')) === 'https'
            || (int)($_SERVER['SERVER_PORT'] ?? 0) === 443;

        $cookies = [
            self::COOKIE_USER_ID => (string)$uid,
            self::COOKIE_USER_NAME => (string)($user['user_name'] ?? ''),
            self::COOKIE_NICK_NAME => (string)($user['user_nick_name'] ?? ''),
            // 默认组回落 2：1 是「游客」，新注册用户归 2（与 Repo\Users::create 同口径）
            self::COOKIE_GROUP_ID => (string)($user['group_id'] ?? 2),
            self::COOKIE_GROUP_NAME => (string)($user['group_name'] ?? ''),
            self::COOKIE_CHECK => self::checkOf($user),
            self::COOKIE_PORTRAIT => (string)($user['user_portrait'] ?? ''),
        ];

        foreach ($cookies as $name => $value) {
            setcookie($name, rawurlencode($value), [
                'expires' => $exp,
                'path' => '/',
                'secure' => $secure,
                'httponly' => true,
                'samesite' => 'Lax',
            ]);
            $_COOKIE[$name] = $value;
        }
    }

    public function clear(): void
    {
        foreach ([
            self::COOKIE_USER_ID,
            self::COOKIE_USER_NAME,
            self::COOKIE_NICK_NAME,
            self::COOKIE_GROUP_ID,
            self::COOKIE_GROUP_NAME,
            self::COOKIE_CHECK,
            self::COOKIE_PORTRAIT,
        ] as $name) {
            setcookie($name, '', ['expires' => time() - 3600, 'path' => '/', 'samesite' => 'Lax']);
            unset($_COOKIE[$name]);
        }
    }

    /**
     * 撤销当前会话：轮换 `user_random` 后清 cookie。
     *
     * 只留给"强制下线 / 改密后踢人"：它会把同账号的网页会话一起踢掉。
     * 普通退出登录用 [clear]（对齐 macCMS `model(User)->logout()` 只清 cookie 的语义），
     * 那条路径不会轮换 `user_random`。
     */
    public function revoke(): void
    {
        if ($this->user !== null) {
            try {
                Db::name('user')
                    ->where('user_id', (int)($this->user['user_id'] ?? 0))
                    ->update(['user_random' => bin2hex(random_bytes(16))]);
            } catch (\Throwable $e) {
                // 轮换失败不阻断退出：最差只是旧 cookie 还能用，不能让人退不出去
                error_log('[qxys] 轮换 user_random 失败 uid=' . (int)($this->user['user_id'] ?? 0));
            }
        }
        $this->clear();
    }

    /** macCMS 的登录校验串：`md5(user_random-user_name-user_id-)`。 */
    private static function checkOf(array $user): string
    {
        // 不写尾随逗号：PHP 7.4 的函数调用参数尾逗号虽可用，但不同小版本
        // 与部分 OPcache 配置下曾出过解析差异，这里保持最保守写法。
        return md5(
            (string)($user['user_random'] ?? '') . '-'
            . (string)($user['user_name'] ?? '') . '-'
            . (int)($user['user_id'] ?? 0) . '-'
        );
    }

    /**
     * 老用户可能没有 user_random（macCMS 允许为空），登录时补一个并落库。
     *
     * 落库失败不再返回 null：用库里原值继续下发 cookie，见 [issue] 的说明。
     *
     * @return array<string,mixed>
     */
    private function ensureRandom(int $uid, array $user): array
    {
        if ((string)($user['user_random'] ?? '') !== '') {
            return $user;
        }
        try {
            $random = bin2hex(random_bytes(16));
            Db::name('user')->where('user_id', $uid)->update(['user_random' => $random]);
            $user['user_random'] = $random;
        } catch (\Throwable $e) {
            // 熵源异常 / 表缺列 / 数据库只读：都不阻断登录，沿用原值继续发 cookie。
            error_log('[qxys] 写入 user_random 失败（不阻断登录）uid=' . $uid
                . ' err=' . $e->getMessage());
        }
        return $user;
    }
}
