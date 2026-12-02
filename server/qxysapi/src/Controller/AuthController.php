<?php
/** 账号：登录 / 注册 / 验证码 / 找回密码。 */

declare(strict_types=1);

namespace Qxys\Api\Controller;

use Qxys\Api\Auth\Session;
use Qxys\Api\Http\Json;
use Qxys\Api\Service\Account;

final class AuthController extends BaseController
{
    public function postLogin(): void
    {
        try {
            $result = (new Account())->login($this->input->str('user_name'), $this->input->str('user_pwd'));
            if ($result['code'] !== 200) {
                Json::fail((int)$result['code'], $result['msg']);
                return;
            }
            $user = $result['user'] ?? [];
            (new Session(null))->issue($user);
            // data 只回提示串：客户端 `ApiEnvelopeDto<String>` 按字符串解析，
            // 若塞整个 profile 数组，反序列化会失败 -> 表现成"登录不了"。
            // 真正的资料由 `v1.user/detail` 取。
            Json::ok($result['msg'], $result['msg']);
        } catch (\InvalidArgumentException $e) {
            // 参数 / 会话类错误直接回它自己的话，别被下面的兜底吞成通用提示。
            Json::fail(400, $e->getMessage() . self::diagnose($e));
        } catch (\Throwable $e) {
            // 任何底层异常都降级成明确的业务提示，绝不再让 App 跳成 500。
            // 同时把脱敏摘要放进 data：抓一次包就能定位，不用翻服务器日志。
            error_log('[qxys] postLogin 异常 ' . get_class($e) . ': ' . $e->getMessage()
                . ' @ ' . $e->getFile() . ':' . $e->getLine());
            Json::fail(400, '登录服务暂时不可用，请稍后重试' . self::diagnose($e));
        }
    }
    public function postRegister(): void
    {
        try {
            $result = (new Account())->register(
                $this->input->str('user_name'),
                $this->input->str('user_pwd'),
                $this->input->str('user_pwd2'),
                $this->input->str('uid'),
                $this->input->str('code')
            );
            if ($result['code'] !== 200) {
                Json::fail((int)$result['code'], $result['msg']);
                return;
            }
            $user = $result['user'] ?? [];
            // 待审核（user_status != 1）的账号没有 user，只回提示串、不下发会话；
            // 否则进 "{}" 会给 user_id=0 发一份 cookie。
            if ($user !== []) {
                (new Session(null))->issue($user);
            }
            // 同上：注册的 data 也只回提示串
            Json::ok($result['msg'], $result['msg']);
        } catch (\Throwable $e) {
            error_log('[qxys] postRegister 异常 ' . get_class($e) . ': ' . $e->getMessage()
                . ' @ ' . $e->getFile() . ':' . $e->getLine());
            Json::fail(400, '注册服务暂时不可用，请稍后重试' . self::diagnose($e));
        }
    }

    /**
     * 设备账号登录 `v1.auth/deviceLogin`。
     *
     * 不区分"登录"与"注册"：客户端第一次带随机 token 来就建号，之后同一 token 就是登录。
     * 第三个参数 `recovery` 是设备指纹（SSAID）原文，服务端做 HMAC 后只当找回索引，
     * 详情见 `Service\Account::deviceLogin`。
     */
    public function postDevicelogin(): void
    {
        try {
            $result = (new Account())->deviceLogin(
                $this->input->str('device_token'),
                $this->input->str('device_name'),
                $this->input->str('recovery')
            );
            if ($result['code'] !== 200) {
                Json::fail((int)$result['code'], $result['msg']);
                return;
            }
            (new Session(null))->issue($result['user'] ?? []);
            // token 回给客户端落盘：恢复场景下服务端没有客户端那份明文，只能以返回值为准
            Json::ok(['token' => (string)($result['token'] ?? '')], $result['msg']);
        } catch (\Throwable $e) {
            error_log('[qxys] postDevicelogin 异常 ' . get_class($e) . ': ' . $e->getMessage()
                . ' @ ' . $e->getFile() . ':' . $e->getLine());
            Json::fail(400, '登录服务暂时不可用，请稍后重试' . self::diagnose($e));
        }
    }

    public function getRegisterSms(): void
    {
        $this->sendCode('register');
    }

    public function getFindpassSms(): void
    {
        $this->sendCode('reset');
    }

    public function getFindpass(): void
    {
        $result = (new Account())->resetPassword(
            $this->input->str('to'),
            $this->input->str('user_pwd'),
            $this->input->str('user_pwd2'),
            $this->input->str('code'),
        );
        $result['code'] === 200
            ? Json::ok(null, $result['msg'])
            : Json::fail((int)$result['code'], $result['msg']);
    }

    private function sendCode(string $purpose): void
    {
        $phone = $this->input->str('to', $this->input->str('phone'));
        $result = (new Account())->sendCode($phone, $purpose);
        $result['code'] === 200
            ? Json::ok(null, $result['msg'])
            : Json::fail((int)$result['code'], $result['msg']);
    }

    /** 只回客户端会用的字段，不回密码哈希、注册 IP 等内部列。 */
    private function profile(array $user): array
    {
        return [
            'user_id' => (int)($user['user_id'] ?? 0),
            'user_name' => (string)($user['user_name'] ?? ''),
            'user_nick_name' => (string)($user['user_nick_name'] ?? ''),
            'user_portrait' => (string)($user['user_portrait'] ?? ''),
            'group_id' => (int)($user['group_id'] ?? 2),
            'group_name' => (string)($user['group_name'] ?? ''),
            'user_end_time' => (int)($user['user_end_time'] ?? 0),
        ];
    }

    /**
     * 排查期诊断：把异常类名、消息、文件:行号拼进 msg 括号里。
     *
     * 故意不依赖任何新增类 / 新方法 / 新文件 —— 上次 400 的高概率原因就是
     * 新增的 LoginThrottle.php 没随补丁一起上传。这里只用 PHP 自带的
     * get_class / basename / Json::fail（原方法），所以只要覆盖本文件就能生效。
     * 不含绝对路径、堆栈、SQL 参数。定位完成后把下面调用处的
     * ` . self::diagnose($e)` 删掉即可恢复纯友好文案。
     */
    private static function diagnose(\Throwable $e): string
    {
        $msg = preg_replace('/\s+/', ' ', $e->getMessage());
        $msg = function_exists('mb_substr')
            ? mb_substr((string)$msg, 0, 120)
            : substr((string)$msg, 0, 120);
        // 目录名能一次确认补丁到底传到了 addons/qxysapi 还是 addons/starveilapi
        $addon = basename(dirname(__DIR__, 2));
        return '（' . get_class($e) . ': ' . $msg
            . ' @ ' . basename($e->getFile()) . ':' . $e->getLine()
            . ' [' . $addon . '] PHP ' . PHP_VERSION . '）';
    }
}
