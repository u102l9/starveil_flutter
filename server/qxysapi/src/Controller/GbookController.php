<?php
/**
 * 留言反馈 + 催更。
 *
 * 两者共用 cuican_gbook 表：新加 kind / vod_id / vod_name 三列（幂等补列，
 * 不跑迁移、不重装插件）。老数据 kind 为空一律按 feedback 处理。
 * 列表公开，发送需登录，60 秒冷却。
 */

declare(strict_types=1);

namespace Qxys\Api\Controller;

use Qxys\Api\Http\Json;
use Qxys\Api\Installer;
use think\Db;

final class GbookController extends BaseController
{
    private const MAX_CONTENT = 300;
    private const COOLDOWN = 60;

    /** 幂等补列：老站点的 cuican_gbook 只有 5 列，缺列时 ALTER，不建表不迁移。 */
    private static function ensureColumns(): void
    {
        $table = Installer::prefix() . 'cuican_gbook';
        try {
            $cols = Db::query('SHOW COLUMNS FROM `' . $table . '`');
            $have = [];
            foreach ($cols as $c) {
                $have[] = (string)($c['Field'] ?? $c['field'] ?? '');
            }
            if (!in_array('kind', $have, true)) {
                Db::execute('ALTER TABLE `' . $table
                    . "` ADD COLUMN `kind` VARCHAR(16) NOT NULL DEFAULT 'feedback'");
            }
            if (!in_array('vod_id', $have, true)) {
                Db::execute('ALTER TABLE `' . $table
                    . '` ADD COLUMN `vod_id` INT(10) UNSIGNED NOT NULL DEFAULT 0');
            }
            if (!in_array('vod_name', $have, true)) {
                Db::execute('ALTER TABLE `' . $table
                    . '` ADD COLUMN `vod_name` VARCHAR(255) NOT NULL DEFAULT \'\'');
            }
        } catch (\Throwable $e) {
            // 没 ALTER 权限时仍能读旧列、写 feedback
        }
    }

    public function getIndex(): void
    {
        self::ensureColumns();
        $page = max(1, $this->input->int('page', 1));
        $limit = min(max(1, $this->input->int('limit', 20)), 60);
        $table = Installer::prefix() . 'cuican_gbook';

        // ensureColumns 给新列带了 DEFAULT 'feedback'，历史行自动是 feedback，
        // 所以直接按 kind 查即可，不用 whereRaw / 闭包，兼容 TP5.0.24。
        $total = (int)Db::table($table)->where('status', 1)
            ->where('kind', 'feedback')->count();
        $rows = Db::table($table)
            ->where('status', 1)
            ->where('kind', 'feedback')
            ->order('gbook_id desc')
            ->page($page, $limit)
            ->select();

        $list = [];
        foreach ($rows as $row) {
            $nick = Db::name('user')->where('user_id', (int)$row['user_id'])
                ->value('user_nick_name');
            $list[] = [
                'gbook_id' => (int)$row['gbook_id'],
                'content' => (string)$row['content'],
                'user_nick_name' => (string)($nick ?: '游客'),
                'created_at' => (int)$row['created_at'],
            ];
        }
        Json::ok(['total' => $total, 'page' => $page, 'limit' => $limit, 'list' => $list]);
    }

    public function postIndex(): void
    {
        self::ensureColumns();
        $user = $this->requireLogin();
        $content = mb_substr(trim($this->input->str('content')), 0, self::MAX_CONTENT);
        if ($content === '') {
            Json::fail(400, '请输入留言内容');
            return;
        }
        $table = Installer::prefix() . 'cuican_gbook';
        $this->cooldown($table, (int)$user['user_id']);
        try {
            Db::table($table)->insert([
                'user_id' => (int)$user['user_id'],
                'content' => $content,
                'kind' => 'feedback',
                'status' => 1,
                'created_at' => time(),
            ]);
        } catch (\Throwable $e) {
            // 极老的站点补列没成功：退回只写原始 5 列
            Db::table($table)->insert([
                'user_id' => (int)$user['user_id'],
                'content' => $content,
                'status' => 1,
                'created_at' => time(),
            ]);
        }
        Json::ok(null, '留言已提交');
    }

    /** POST v1.gbook/urge —— 催更（可带影片，也可纯文本）。 */
    public function postUrge(): void
    {
        self::ensureColumns();
        $user = $this->requireLogin();
        $content = mb_substr(trim($this->input->str('content')), 0, self::MAX_CONTENT);
        $vodId = $this->input->int('vod_id');
        $vodName = mb_substr(trim($this->input->str('vod_name')), 0, 100);
        if ($content === '' && $vodId <= 0) {
            Json::fail(400, '请填写催更内容或选择影片');
            return;
        }
        if ($content === '') {
            $content = '催更《' . ($vodName !== '' ? $vodName : '#' . $vodId) . '》';
        }
        $table = Installer::prefix() . 'cuican_gbook';
        $this->cooldown($table, (int)$user['user_id']);
        try {
            Db::table($table)->insert([
                'user_id' => (int)$user['user_id'],
                'content' => $content,
                'kind' => 'urge',
                'vod_id' => $vodId,
                'vod_name' => $vodName,
                'status' => 1,
                'created_at' => time(),
            ]);
        } catch (\Throwable $e) {
            // 没补列成功也要让催更落地：片名拼进正文，不丢用户诉求
            Db::table($table)->insert([
                'user_id' => (int)$user['user_id'],
                'content' => '[催更]' . ($vodName !== '' ? '《' . $vodName . '》' : '')
                    . $content,
                'status' => 1,
                'created_at' => time(),
            ]);
        }
        Json::ok(null, '催更已提交，我们会尽快更新');
    }

    /** GET v1.gbook/urge —— 最近催更（公开，给"我的"页看进度用）。 */
    public function getUrge(): void
    {
        self::ensureColumns();
        $page = max(1, $this->input->int('page', 1));
        $limit = min(max(1, $this->input->int('limit', 20)), 60);
        $table = Installer::prefix() . 'cuican_gbook';
        try {
            $rows = Db::table($table)->where('status', 1)
                ->where('kind', 'urge')
                ->order('gbook_id desc')->page($page, $limit)->select();
        } catch (\Throwable $e) {
            $rows = [];
        }
        $list = [];
        foreach ($rows as $row) {
            $list[] = [
                'gbook_id' => (int)$row['gbook_id'],
                'content' => (string)$row['content'],
                'vod_id' => (int)($row['vod_id'] ?? 0),
                'vod_name' => (string)($row['vod_name'] ?? ''),
                'created_at' => (int)$row['created_at'],
            ];
        }
        Json::ok(['total' => count($list), 'page' => $page,
            'limit' => $limit, 'list' => $list]);
    }

    private function cooldown(string $table, int $userId): void
    {
        if (Db::table($table)->where('user_id', $userId)
            ->where('created_at', '>', time() - self::COOLDOWN)->find()) {
            Json::fail(429, '提交太频繁，请稍后再试');
            exit;
        }
    }
}
