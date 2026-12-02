<?php
/**
 * 产品级启动数据：品牌信息 / 搜索热词 / 首启公告 / 今日更新。
 *
 * 这些字段让独立版 App 具备「一个完整软件」该有的首屏与运营能力，
 * 但全部是**可选增强**：任何一条查询失败都降级成空值，绝不让
 * v1.main/startup 整包 500（历史坑：一个可选字段抛错 → 客户端回落全部默认值，
 * 连后台配好的底部菜单都一起丢）。
 *
 * 另外三条硬约束：
 * - ThinkPHP 5.0 的 Query 不可 clone 复用：count() 与 select() 各建一次对象；
 * - PHP 7.4：不用 8.x 语法，不用 static 箭头函数访问 $this；
 * - 只读，不写库、不建表、不改任何后台设置项（避开多选字段登记那类坑）。
 */

declare(strict_types=1);

namespace Qxys\Api\Service;

use Qxys\Api\Installer;
use Qxys\Api\Support\Setting;
use think\Db;

final class AppMeta
{
    /** 客户端内置的品牌兜底值；站点想覆盖就在后台填下面这些键。 */
    private const DEFAULT_NAME = '旗星影视';
    private const DEFAULT_SLOGAN = '好片，随时开场';

    /** 热词最多几个；片名太长时截到这个长度，chip 才不会撑破布局。 */
    private const HOT_LIMIT = 8;
    private const HOT_NAME_MAX = 16;

    /** @return array{app_name:string,app_slogan:string,contact_email:string,support_url:string} */
    public function brand(): array
    {
        return [
            'app_name' => trim((string)Setting::get('app_name', '')) ?: self::DEFAULT_NAME,
            'app_slogan' => trim((string)Setting::get('app_slogan', '')) ?: self::DEFAULT_SLOGAN,
            // 关于页的「联系我们」：后台不填就不显示入口，不编造邮箱
            'contact_email' => trim((string)Setting::get('contact_email', '')),
            'support_url' => trim((string)Setting::get('support_url', '')),
        ];
    }

    /**
     * 搜索热词：后台「搜索热词」优先；没配时自动取片库热度最高的片名。
     *
     * 为什么要有兜底：站点首页就有「热搜榜」，但 startup.search_hot 一直是空数组，
     * App 搜索页只能写死几个词。这里直接从 mac_vod 取，装好插件就有真实热词，
     * 运营后面想手动控词，在后台填一行即可覆盖。
     *
     * @return array<int,string>
     */
    public function searchHot(): array
    {
        $configured = Setting::json('search_hot', []);
        if (is_array($configured) && $configured !== []) {
            return $this->cleanHot($configured);
        }
        try {
            $rows = Db::name('vod')
                ->where('vod_status', 1)
                ->field('vod_name')
                ->order('vod_hits desc,vod_id desc')
                ->limit(self::HOT_LIMIT)
                ->select();
            $names = [];
            foreach ($rows as $row) {
                $names[] = (string)($row['vod_name'] ?? '');
            }
            return $this->cleanHot($names);
        } catch (\Throwable $e) {
            $this->log('search_hot', $e);
            return [];
        }
    }

    /** 今日更新影片数（按 vod_time 当天）。查不到就给 0，不猜。 */
    public function todayUpdates(): int
    {
        try {
            $today = strtotime('today');
            return (int)Db::name('vod')
                ->where('vod_status', 1)
                ->where('vod_time', '>=', $today)
                ->count();
        } catch (\Throwable $e) {
            $this->log('today_updates', $e);
            return 0;
        }
    }

    /**
     * 首启公告：取最新一条「公告」类消息，没有公告就退回最新推送。
     *
     * 只选 cuican_message 的基础列：v2.6.5 才加 kind/template/pinned，
     * 老站点没跑迁移时多查一列就是整包 500，所以按「最少列」查，
     * 拿不到模板/跳转就给客户端能直接用的默认值。
     *
     * @return array{id:int,title:string,content:string,template:string}|null
     */
    /**
     * 首启公告。后台「公告」页维护一条 cuican_setting 里的 JSON：
     *   {id, title, content, force, updated_at}
     *
     * force=1 时客户端每次打开 App 都弹；force=0 时用户可勾「不再提示」，
     * 客户端按 id:updated_at 签名记住。后台每次保存都会刷新 updated_at，
     * 所以「把同一条公告改成强制」或改了内容之后，客户端的旧抑制记录自动失效。
     *
     * 没用新配置时回退到 cuican_message 的最新一条（force=0），老站点不会开天窗。
     *
     * @return array{id:int,title:string,content:string,template:string,force:int,updated_at:int}|null
     */
    public function announcement(): ?array
    {
        $cfg = Setting::json('announcement', []);
        if (is_array($cfg) && $cfg !== []) {
            $content = trim((string)($cfg['content'] ?? ''));
            if ($content !== '') {
                return [
                    'id' => (int)($cfg['id'] ?? 1),
                    'title' => trim((string)($cfg['title'] ?? '')) ?: '旗星影视公告',
                    'content' => $content,
                    'template' => 'notice',
                    'force' => ((string)($cfg['force'] ?? '0') === '1' ||
                                (string)($cfg['force'] ?? '') === 'true') ? 1 : 0,
                    'updated_at' => (int)($cfg['updated_at'] ?? 0),
                ];
            }
        }
        try {
            $table = Installer::prefix() . 'cuican_message';
            $row = Db::table($table)
                ->where('user_id', 0)
                ->field('msg_id,title,content')
                ->order('msg_id desc')
                ->find();
            if (!$row) {
                return null;
            }
            $content = trim((string)($row['content'] ?? ''));
            if ($content === '') {
                return null;
            }
            return [
                'id' => (int)$row['msg_id'],
                'title' => trim((string)($row['title'] ?? '')) ?: '旗星影视公告',
                'content' => $content,
                'template' => 'notice',
                'force' => 0,
                'updated_at' => (int)$row['msg_id'],
            ];
        } catch (\Throwable $e) {
            $this->log('announcement', $e);
            return null;
        }
    }

    /** @param array<int,mixed> $raw @return array<int,string> */
    private function cleanHot(array $raw): array
    {
        $out = [];
        foreach ($raw as $item) {
            if (!is_scalar($item)) {
                continue;
            }
            $name = trim((string)$item);
            if ($name === '') {
                continue;
            }
            if (function_exists('mb_substr')) {
                $name = mb_substr($name, 0, self::HOT_NAME_MAX, 'UTF-8');
            } else {
                $name = substr($name, 0, self::HOT_NAME_MAX * 3);
            }
            if (!in_array($name, $out, true)) {
                $out[] = $name;
            }
            if (count($out) >= self::HOT_LIMIT) {
                break;
            }
        }
        return $out;
    }

    private function log(string $field, \Throwable $e): void
    {
        error_log('[qxys] startup 可选字段降级 ' . $field . ': ' . $e->getMessage());
    }
}
