<?php
/** 控制器基类：持有输入与会话，统一"必须登录"的闸门。 */

declare(strict_types=1);

namespace Qxys\Api\Controller;

use Qxys\Api\Auth\Session;
use Qxys\Api\Http\Input;
use Qxys\Api\Http\Json;

abstract class BaseController
{
    protected Input $input;
    protected Session $session;

    public function __construct(Input $input, Session $session)
    {
        $this->input = $input;
        $this->session = $session;
    }


    /** 需要登录的接口调用它；未登录直接 401 并终止。 */
    protected function requireLogin(): array
    {
        $user = $this->session->user();
        if ($user === null) {
            Json::fail(401, '请先登录', 401);
            exit;
        }
        return $user;
    }

    protected function userId(): int
    {
        return $this->session->id();
    }
}
