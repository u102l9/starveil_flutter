<?php
/**
 * 分类筛选配置：四个大类各自的小分类 / 地区 / 语言 / 年份 / 排序。
 *
 * 全部存在 cuican_setting 的 filter_config 一行 JSON，不建表、不改迁移。
 * 后台「内容 → 分类筛选」可以逐行编辑，用英文逗号分隔；
 * **某一行留空保存后，接口就下发空数组，前端不再渲染这一行筛选项**。
 *
 * 匹配：客户端传 type_name（或 type_id，由控制器查名称），按名称包含关键词
 * 归到电视 / 动漫 / 其他 / 体育；没匹配上用「全部」这一组。
 * 四个大类的小分类互相独立，体育默认只有五个（体育赛事/足球/篮球/网球/斯诺克）。
 */

declare(strict_types=1);

namespace Qxys\Api\Support;

use think\Db;

final class FilterConfig
{
    public const KEY = 'filter_config';

    /** 前端筛选行的固定顺序，也是后台表单的字段顺序。 */
    public const ROWS = ['class', 'area', 'lang', 'year', 'sort'];

    public const ROW_LABELS = [
        'class' => '小分类',
        'area' => '地区',
        'lang' => '语言',
        'year' => '年份',
        'sort' => '排序',
    ];

    /** 大类顺序；「全部」是未匹配时的兜底组，不是第五个大类。 */
    public const GROUPS = ['全部', '电视', '动漫', '其他', '体育'];

    /** @return array<string,array<string,array<int,string>>> */
    public static function defaults(): array
    {
        $yearNow = (int)date('Y');
        $years = [];
        for ($i = 0; $i < 6; $i++) {
            $years[] = (string)($yearNow - $i);
        }
        $areas = ['大陆', '香港', '台湾', '美国', '韩国', '日本', '泰国'];
        $langs = ['国语', '英语', '粤语', '闽南语', '韩语', '日语', '法语'];
        // Vods::ORDER_FIELDS 白名单里的字段才生效，别写库里不存在的列。
        $sorts = ['time:最新', 'hits:最热', 'score:最赞', 'hits_day:日榜',
            'hits_week:周榜', 'hits_month:月榜'];

        $tv = ['喜剧', '爱情', '动作', '电影', '科幻', '奇幻', '动画'];
        $anime = ['热血', '冒险', '科幻', '治愈', '恋爱', '搞笑', '推理'];
        $other = ['纪录片', '综艺', '短剧', '音乐', '教育', '生活', '资讯'];
        $sport = ['体育赛事', '足球', '篮球', '网球', '斯诺克'];

        return [
            '全部' => self::group($tv, $areas, $langs, $years, $sorts),
            '电视' => self::group($tv, $areas, $langs, $years, $sorts),
            '动漫' => self::group($anime, $areas, $langs, $years, $sorts),
            '其他' => self::group($other, $areas, $langs, $years, $sorts),
            // 体育只有这几个小分类，其余行与其它大类一致
            '体育' => self::group($sport, $areas, $langs, $years, $sorts),
        ];
    }

    /** @return array<string,array<int,string>> */
    private static function group(array $class, array $area, array $lang, array $year, array $sort): array
    {
        return ['class' => $class, 'area' => $area, 'lang' => $lang,
            'year' => $year, 'sort' => $sort];
    }

    /**
     * 读配置。已保存过的组即使某一行是空数组也保持空（这正是「留空不显示」），
     * 只有整组缺失才用默认值补齐。
     *
     * @return array<string,array<string,array<int,string>>>
     */
    public static function all(): array
    {
        $saved = Setting::json(self::KEY, []);
        $out = self::defaults();
        foreach ($out as $name => $rows) {
            if (!isset($saved[$name]) || !is_array($saved[$name])) {
                continue;
            }
            foreach (self::ROWS as $row) {
                if (array_key_exists($row, $saved[$name]) && is_array($saved[$name][$row])) {
                    $out[$name][$row] = array_values(array_map('strval', $saved[$name][$row]));
                }
            }
        }
        return $out;
    }

    /** 后台保存：每行逗号分隔，空串 → 空数组。 */
    public static function saveFromPost(array $post): void
    {
        $f = isset($post['f']) && is_array($post['f']) ? $post['f'] : [];
        $out = [];
        foreach (self::GROUPS as $name) {
            $out[$name] = [];
            foreach (self::ROWS as $row) {
                $raw = (string)($f[$name][$row] ?? '');
                $out[$name][$row] = self::split($raw);
            }
        }
        Setting::set(self::KEY, json_encode($out, JSON_UNESCAPED_UNICODE | JSON_UNESCAPED_SLASHES));
    }

    /** 恢复默认：直接删掉这一行配置，all() 会回落到内置默认值。 */
    public static function reset(): void
    {
        Setting::set(self::KEY, json_encode(self::defaults(),
            JSON_UNESCAPED_UNICODE | JSON_UNESCAPED_SLASHES));
    }

    /** @return array<int,string> */
    private static function split(string $raw): array
    {
        $parts = preg_split('/[,，\n]+/u', $raw) ?: [];
        $out = [];
        foreach ($parts as $p) {
            $p = trim((string)$p);
            if ($p !== '' && !in_array($p, $out, true)) {
                $out[] = $p;
            }
        }
        return $out;
    }

    /** 分类名 → 配置组名。先精确再包含，避免「体育频道」被归到「其他」。 */
    public static function groupOf(string $typeName): string
    {
        foreach (['电视', '动漫', '其他', '体育'] as $g) {
            if ($typeName === $g || mb_strpos($typeName, $g) !== false) {
                return $g;
            }
        }
        return '全部';
    }

    /**
     * 下发给 App 的筛选项。前端只渲染非空行；sort 转成 {key,label,order}。
     *
     * @return array{group:string,year:array,area:array,lang:array,class:array,sort:array}
     */
    public static function payload(string $typeName): array
    {
        $group = self::groupOf($typeName);
        $all = self::all();
        $rows = $all[$group] ?? $all['全部'];
        $sortOut = [];
        foreach ($rows['sort'] as $item) {
            $bits = explode(':', $item, 2);
            $key = trim($bits[0]);
            $label = isset($bits[1]) ? trim($bits[1]) : $key;
            if ($key === '') {
                continue;
            }
            $sortOut[] = ['key' => $key, 'label' => $label !== '' ? $label : $key,
                'order' => 'desc'];
        }
        return [
            'group' => $group,
            'class' => $rows['class'],
            'area' => $rows['area'],
            'lang' => $rows['lang'],
            'year' => $rows['year'],
            'sort' => $sortOut,
        ];
    }

    /** 控制器用 type_id 查分类名；查不到就返回空串让 payload 走「全部」。 */
    public static function typeNameOf(int $typeId): string
    {
        if ($typeId <= 0) {
            return '';
        }
        try {
            $row = Db::name('type')->where('type_id', $typeId)->field('type_name')->find();
            return is_array($row) ? (string)($row['type_name'] ?? '') : '';
        } catch (\Throwable $e) {
            return '';
        }
    }
}
