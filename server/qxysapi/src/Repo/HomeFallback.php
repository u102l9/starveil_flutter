<?php
/**
 * 首页运营位「未配置」时的兜底数据源。
 *
 * 背景：v1.main/banner、featured、hot、guess、category 这五个接口读的是插件
 * 自建的运营表（cuican_banner / cuican_block / cuican_block_vod）。刚装完插件
 * 这几张表是空的，后台「首页装修」还没选片，于是五个接口全部返回空列表，
 * 客户端首页就显示「暂无数据」——但 macCMS 的 mac_vod 里其实有几百部片。
 *
 * 这里直接在「运营表为空」时读 macCMS 真实影片，按位置给一组不同口径的片子：
 *   - featured  最新上架（vod_time desc）
 *   - hot       总热度（vod_hits desc）
 *   - guess     近期热度（vod_hits_month desc）
 *   - banner    最新上架的几部，用横版图
 *   - category  按分类各取几部，扁平列表
 *
 * 优先级不变：运营只要配了任何一条，仍走原表数据，fallback 完全不触发。
 * 全部字段走 Vods::toDto()，与 v1.vod/* 系列完全一致，客户端不用改模型。
 *
 * 兼容 PHP 7.4：不用联合类型、readonly、match、构造属性提升、尾逗号、str_*。
 */

declare(strict_types=1);

namespace Qxys\Api\Repo;

use think\Db;

final class HomeFallback
{
    /** 与 Vods::LIST_FIELDS 一致，toDto() 需要这些列。 */
    private const LIST_FIELDS = 'vod_id,vod_name,vod_pic,vod_pic_thumb,vod_pic_slide,'
        . 'vod_remarks,vod_year,vod_area,vod_score,vod_blurb,type_id,vod_hits,'
        . 'vod_hits_month,vod_time';

    /** 单个区块最多给几部，别把首页撑爆。 */
    private const DEFAULT_LIMIT = 6;

    private Vods $vods;

    public function __construct(Vods $vods = null)
    {
        $this->vods = $vods ?? new Vods();
    }

    /**
     * 给 featured / hot / guess 一组影片。
     *
     * @return array<int,array<string,mixed>>  VodDto 列表
     */
    public function vods(string $position, int $typeId = 0, int $limit = self::DEFAULT_LIMIT): array
    {
        $limit = min(max($limit, 1), 20);
        $query = Db::name('vod')->where('vod_status', 1);
        if ($typeId > 0) {
            $query->whereIn('type_id', $this->typeIdsWithChildren($typeId));
        }
        $rows = $query
            ->field(self::LIST_FIELDS)
            ->order($this->orderOf($position))
            ->limit($limit)
            ->select();
        return $this->toDtos($rows);
    }

    /**
     * 给轮播一组条目，结构与 Banner::list() 的返回逐字一致。
     *
     * @return array<int,array{id:int,title:string,subtitle:string,pic:string,vod_id:int,url:string,style:string}>
     */
    public function banners(int $limit = 6): array
    {
        $limit = min(max($limit, 1), 10);
        $rows = Db::name('vod')
            ->where('vod_status', 1)
            ->field(self::LIST_FIELDS)
            ->order('vod_time desc,vod_id desc')
            ->limit($limit)
            ->select();

        $out = [];
        foreach ($rows as $row) {
            $vodId = (int)$row['vod_id'];
            $out[] = [
                'id' => $vodId,
                'title' => (string)$row['vod_name'],
                'subtitle' => (string)($row['vod_remarks'] ?? ''),
                // 轮播是 16:9，竖版 vod_pic 会被裁掉一大截，优先缩略图 / 幻灯图
                'pic' => self::widePic($row),
                'vod_id' => $vodId,
                'url' => '',
                'style' => '',
            ];
        }
        return $out;
    }

    /**
     * 首页专区未配置时给一批「按分类各取几部」的影片。
     *
     * 故意返回**扁平影片列表**而不是 block 结构：当前已打包的客户端对
     * v1.main/category 的 data.list 直接当影片解析，若返回 block 会被当成
     * 一条没有片名、点击还会 404 的假卡片。扁平列表两边都能正确渲染。
     *
     * @return array<int,array<string,mixed>>  VodDto 列表
     */
    public function categoryVods(int $typeId = 0, int $perType = 3): array
    {
        $perType = min(max($perType, 1), 6);
        $typesQuery = Db::name('type')
            ->field('type_id,type_name')
            ->where('type_status', 1)
            ->where('type_mid', 1)
            ->where('type_name', '<>', '')
            ->order('type_sort asc,type_id asc')
            ->limit(8);
        if ($typeId > 0) {
            $typesQuery->where('type_id', $typeId);
        }
        $types = $typesQuery->select();

        $out = [];
        foreach ($types as $type) {
            $tid = (int)$type['type_id'];
            $rows = Db::name('vod')
                ->where('vod_status', 1)
                ->whereIn('type_id', $this->typeIdsWithChildren($tid))
                ->field(self::LIST_FIELDS)
                ->order('vod_hits desc,vod_id desc')
                ->limit($perType)
                ->select();
            $map = [$tid => (string)$type['type_name']];
            foreach ($rows as $row) {
                $out[] = $this->vods->toDto($row, $map);
            }
        }
        return $out;
    }

    /** 位置 → 排序，全部字段都在 mac_vod 里，白名单写死不接受外部输入。 */
    private function orderOf(string $position): string
    {
        if ($position === Featured::POSITION_HOT) {
            return 'vod_hits desc,vod_id desc';
        }
        if ($position === Featured::POSITION_GUESS) {
            return 'vod_hits_month desc,vod_id desc';
        }
        // featured / 未知位置：最新上架
        return 'vod_time desc,vod_id desc';
    }

    /** 一个分类 + 直属子分类，与 Vods::typeIdsWithChildren 同口径。 */
    private function typeIdsWithChildren(int $typeId): array
    {
        $children = Db::name('type')->where('type_pid', $typeId)->column('type_id');
        $ids = [$typeId];
        foreach (($children ?: []) as $child) {
            $ids[] = (int)$child;
        }
        return array_values(array_unique($ids));
    }

    /** 一次性取分类名，避免逐行查库。 */
    private function toDtos(array $rows): array
    {
        if ($rows === []) {
            return [];
        }
        $ids = [];
        foreach ($rows as $row) {
            $id = (int)($row['type_id'] ?? 0);
            if ($id > 0) {
                $ids[$id] = true;
            }
        }
        $map = [];
        if ($ids !== []) {
            $found = Db::name('type')
                ->whereIn('type_id', array_keys($ids))
                ->column('type_name', 'type_id');
            foreach (($found ?: []) as $id => $name) {
                $map[(int)$id] = (string)$name;
            }
        }
        // 不能用 static fn：static 闭包不绑定 $this，而这里要调 $this->vods。
        return array_map(
            function (array $row) use ($map): array {
                return $this->vods->toDto($row, $map);
            },
            $rows
        );
    }

    /** 取最「横」的一张图；后台空值常存成字符串 "0"，要一起判掉。 */
    private static function widePic(array $vod): string
    {
        foreach (['vod_pic_thumb', 'vod_pic_slide', 'vod_pic'] as $field) {
            $value = trim((string)($vod[$field] ?? ''));
            if ($value !== '' && $value !== '0') {
                return $value;
            }
        }
        return '';
    }
}
