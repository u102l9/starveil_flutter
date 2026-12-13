<?php
/**
 * 冷启动聚合预加载：一次返回四页缓存所需的全部数据。
 *
 * 与「单独刷新一页」的单接口分开：
 *   - 客户端冷启动发现 config 缓存过期时只打这一个接口；
 *   - 用户在某一页下拉/点刷新时仍走 v1.main/*、v1.vod/* 那些单接口。
 *
 * 返回的 data 直接按客户端缓存页 key 分组，客户端每组原样落盘：
 *   config / home / browse / rank。
 * 数据里带的是海报、头像等图片链接字符串，不返回图片二进制，客户端也不落盘图片。
 *
 * 组装用的 Repo / Service 与对应单接口同源，参数对齐各页首次进入时的默认请求，
 * 避免聚合结果和单接口刷新结果结构不一致。
 */

declare(strict_types=1);

namespace Qxys\Api\Service;

use Qxys\Api\Repo\Banner;
use Qxys\Api\Repo\Blocks;
use Qxys\Api\Repo\Featured;
use Qxys\Api\Repo\Vods;
use Qxys\Api\Support\FilterConfig;

final class Preload
{
    /** @var int 当前登录用户 id；0 表示游客。 */
    private int $userId;

    public function __construct(?int $userId = null)
    {
        $this->userId = (int)$userId;
    }

    /** @return array<string,array<string,mixed>> */
    public function payload(): array
    {
        return [
            'config' => $this->config(),
            'home' => $this->home(),
            'browse' => $this->browse(),
            'rank' => $this->rank(),
        ];
    }

    /**
     * 与单接口一致的响应壳：客户端缓存的就是这个 raw，
     * 还原时用 ApiEnvelope(raw, 200) 就能与网络结果同构。
     */
    private static function env($data): array
    {
        return ['code' => 200, 'msg' => 'success', 'data' => $data];
    }

    /** BrowsePage 首屏缓存快照（与客户端 _snapshot / _restore 同字段）。 */
    private static function snapshot(
        array $rows,
        int $total,
        $types,
        array $meta
    ): array {
        return [
            'rows' => $rows,
            'total' => $total,
            'filters' => [],
            'topId' => 0,
            'topName' => '',
            'types' => $types,
            'meta' => $meta,
        ];
    }

    /** v1.vod 单接口 getIndex() 的默认筛选参数。 */
    private static function defaultFilter(): array
    {
        return [
            'type' => 0,
            'type_ids' => [],
            'class' => '',
            'level' => 0,
            'wd' => '',
            'year' => '',
            'area' => '',
            'lang' => '',
            'by' => '',
            'order' => '',
        ];
    }

    private function config(): array
    {
        return [
            // 与 GET v1.main/startup 的 data 完全一致（含公告 / 线路 / 热词 / 协议地址）
            'startup' => self::env((new Startup($this->userId))->payload()),
            // 与 GET v1.vod/filters 无参时一致（「全部」那一组）
            'filters' => self::env(FilterConfig::payload('')),
        ];
    }

    /** 首页 _load() 的 7 个单接口，一次性在服务端组装。 */
    private function home(): array
    {
        $vods = new Vods();
        return [
            'banner' => self::env(['list' => (new Banner())->list(0)]),
            'category' => self::env(['list' => (new Blocks($vods))->list('home', true)]),
            'featured' => self::env((new Featured($vods))->payload(Featured::POSITION, 0)),
            'hot' => self::env((new Featured($vods))->payload(Featured::POSITION_HOT, 0)),
            'guess' => self::env((new Featured($vods))->payload(Featured::POSITION_GUESS, 0)),
            'rank' => self::env($vods->catalog(6)),
            'library' => self::env($vods->listFiltered(self::defaultFilter(), 1, 40)),
        ];
    }

    /** 分类页首屏：分类树 + 筛选项 + 片库第一页（page=1, limit=20）。 */
    private function browse(): array
    {
        $vods = new Vods();
        $types = ['list' => $vods->types()];
        $meta = FilterConfig::payload('');
        $page1 = $vods->listFiltered(self::defaultFilter(), 1, 20);
        return self::snapshot(
            $page1['list'],
            (int)$page1['total'],
            $types,
            $meta
        );
    }

    /** 排行榜页首屏：v1.vod/vodPhbAll 带 page=1&limit=20 时的 catalog(20)。 */
    private function rank(): array
    {
        $catalog = (new Vods())->catalog(20);
        return self::snapshot($catalog['list'], 0, [], []);
    }
}
