<?php
/**
 * 片库筛选项元数据。
 *
 * macCMS 的 type_extend 经常是空的（站长没填扩展分类），只靠它会出现
 * 「分类页连年份、地区、语言都没有」。这里做两层兜底：
 *   1. 先汇总所有 type.type_extend 里的 year/area/lang/class；
 *   2. 再从片库 mac_vod 里 DISTINCT 实际值补齐并去重。
 * 任何一列查不动都只影响那一列，不让接口整包 500。
 */

declare(strict_types=1);

namespace Qxys\Api\Repo;

use think\Db;

final class Filters
{
    private const MAX_PER_KEY = 60;

    /** @return array{year:array,area:array,lang:array,class:array,sort:array} */
    public static function payload(): array
    {
        $seed = [
            'year' => self::fromTypeExtend('year'),
            'area' => self::fromTypeExtend('area'),
            'lang' => self::fromTypeExtend('lang'),
            'class' => self::fromTypeExtend('class'),
        ];
        $columns = [
            'year' => 'vod_year',
            'area' => 'vod_area',
            'lang' => 'vod_lang',
            'class' => 'vod_class',
        ];
        $out = [];
        foreach ($columns as $key => $column) {
            $values = array_merge($seed[$key], self::distinct($column));
            $values = array_values(array_unique(array_filter($values, static function ($v) {
                return is_string($v) && trim($v) !== '';
            })));
            // 年份倒序更像真实筛选器；其余保持片库出现顺序
            if ($key === 'year') {
                rsort($values, SORT_STRING);
            }
            $out[$key] = array_slice($values, 0, self::MAX_PER_KEY);
        }
        $out['sort'] = [
            ['key' => 'time', 'label' => '最新', 'order' => 'desc'],
            ['key' => 'hits', 'label' => '最热', 'order' => 'desc'],
            ['key' => 'score', 'label' => '评分', 'order' => 'desc'],
            ['key' => 'up', 'label' => '最近更新', 'order' => 'desc'],
        ];
        return $out;
    }

    /** @return array<int,string> */
    private static function fromTypeExtend(string $key): array
    {
        $out = [];
        try {
            $rows = Db::name('type')
                ->where('type_status', 1)
                ->field('type_extend')
                ->select();
            foreach ($rows as $row) {
                $raw = $row['type_extend'] ?? '';
                $decoded = is_array($raw) ? $raw : json_decode((string)$raw, true);
                if (!is_array($decoded) || !array_key_exists($key, $decoded)) {
                    continue;
                }
                $value = $decoded[$key];
                $tokens = is_array($value) ? $value : explode(',', (string)$value);
                foreach ($tokens as $t) {
                    $t = trim((string)$t);
                    if ($t !== '') {
                        $out[] = $t;
                    }
                }
            }
        } catch (\Throwable $e) {
            // 列不存在或 JSON 坏掉：交给片库 DISTINCT 兜底
        }
        return $out;
    }

    /** @return array<int,string> */
    private static function distinct(string $column): array
    {
        try {
            $rows = Db::name('vod')
                ->where('vod_status', 1)
                ->distinct(true)
                ->field($column)
                ->limit(self::MAX_PER_KEY * 3)
                ->select();
            $out = [];
            foreach ($rows as $row) {
                $v = trim((string)($row[$column] ?? ''));
                if ($v !== '') {
                    $out[] = $v;
                }
            }
            return $out;
        } catch (\Throwable $e) {
            // 站点没有 vod_lang / vod_class 列时静默跳过
            error_log('[qxys] 筛选项列 ' . $column . ' 不可用: ' . $e->getMessage());
            return [];
        }
    }
}
