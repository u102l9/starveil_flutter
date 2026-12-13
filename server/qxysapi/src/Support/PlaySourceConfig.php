<?php
/**
 * 播放线路配置：把 macCMS 的 vod_play_from（如 qxyun / bfzy）映射成中文线路名，
 * 并给每条线路配「播放模式 / 自定义 UA / 解析接口 / 显示排序」。
 *
 * 排序（sort）解决后台把线路命名为「线路1、2、3…」后，前端却按片库原始
 * `vod_play_from` 顺序显示成 2、1、3、5、4 的问题：每条线路单独填一个数字，
 * 详情接口与 App 都按它升序排列，不填的排在最后、同级按原 sid 稳定排序。
 *
 * 存 cuican_setting 的一行 JSON，不建表、不改迁移、不碰 CMS 核心。
 * 后台「播放线路」页可以直接编辑；站点没配过时，自动从片库里
 * 收集实际出现过的 from 值，生成一份 name=key / direct 的清单，
 * 运营只要改名字和模式即可，不用手敲线路标识。
 */

declare(strict_types=1);

namespace Qxys\Api\Support;

use think\Db;

final class PlaySourceConfig
{
    private const KEY = 'play_sources';

    /** @return array<string,array{key:string,name:string,mode:string,ua:string,parse_api:string,sort:int}> */
    public static function all(): array
    {
        $raw = Setting::json(self::KEY, []);
        $out = [];
        foreach ($raw as $key => $row) {
            if (!is_string($key) || $key === '' || !is_array($row)) {
                continue;
            }
            $out[$key] = self::normalize($key, $row);
        }
        if ($out === []) {
            // 没有任何配置：把片库里真实存在的线路列出来，后台一打开就能改名；
            // 默认按发现顺序给 10、20、30… 方便运营在中间插队。
            $i = 0;
            foreach (self::discover() as $key) {
                $i++;
                $out[$key] = self::normalize($key, ['sort' => $i * 10]);
            }
        }
        // 全程按排序值升序；同级按 key 稳定排序，保证后台与 App 看到同一顺序。
        uasort($out, static function (array $a, array $b): int {
            $sa = (int)$a['sort'];
            $sb = (int)$b['sort'];
            if ($sa !== $sb) {
                return $sa < $sb ? -1 : 1;
            }
            return strcmp((string)$a['key'], (string)$b['key']);
        });
        return $out;
    }

    /** 单条线路，永远返回完整字段；没配过时 name 用 key 兜底。 */
    public static function of(string $key): array
    {
        $key = trim($key);
        $all = self::all();
        if ($key !== '' && isset($all[$key])) {
            return $all[$key];
        }
        return self::normalize($key === '' ? 'default' : $key, []);
    }

    /**
     * 解析入口用的线路匹配：客户端传的 source 可能为空、中文名或旧 key，
     * 这时按 vod_id + sid 从片库 vod_play_from 反查真实 key，保证服务器
     * 永远按「后台播放线路」里的最新配置决定 direct / parse 与解析接口。
     * sid 与 vod_play_from 的下标一致（见 Repo\Vods::playGroups）。
     *
     * @return array{key:string,name:string,mode:string,ua:string,parse_api:string,sort:int}
     */
    public static function resolveSource(string $source, int $sid = 0, int $vodId = 0): array
    {
        $source = trim($source);
        $all = self::all();
        if ($source !== '' && isset($all[$source])) {
            return $all[$source];
        }
        if ($source !== '') {
            foreach ($all as $row) {
                if ($row['name'] === $source || strcasecmp($row['key'], $source) === 0) {
                    return $row;
                }
            }
        }
        if ($sid > 0 && $vodId > 0) {
            try {
                $field = (string)(Db::name('vod')->where('vod_id', $vodId)->value('vod_play_from') ?? '');
                $froms = array_values(array_filter(explode('$$$', $field)));
                $key = trim((string)($froms[$sid - 1] ?? ''));
                if ($key !== '') {
                    return isset($all[$key]) ? $all[$key] : self::normalize($key, []);
                }
            } catch (\Throwable $e) {
                error_log('[qxys] 按 sid 反查播放线路失败: ' . $e->getMessage());
            }
        }
        return self::of($source);
    }

    /**
     * 给客户端 startup / v1.vod/sources 下发的线路表。
     *
     * **解析接口一律不下发**：是否解析、用哪个接口只在服务器 `v1.vod/parse`
     * 里按 [resolveSource] 决定，客户端拿到手的永远只是解析后的直链。
     * `all()` / `of()` / `resolveSource()` 才是后端内部用的完整配置。
     */
    public static function payload(): array
    {
        $out = [];
        foreach (self::all() as $key => $row) {
            $out[$key] = [
                'key' => $key,
                'name' => $row['name'],
                'mode' => $row['mode'],
                'ua' => $row['ua'],
                'sort' => (int)$row['sort'],
            ];
        }
        return $out;
    }

    /** 某条线路的排序值；没配置的排最后（9999），绝不打乱已有顺序。 */
    public static function sortOf(string $key): int
    {
        $key = trim($key);
        $all = self::all();
        if ($key !== '' && isset($all[$key])) {
            return (int)$all[$key]['sort'];
        }
        return 9999;
    }

    /** 全局解析接口：复用后台「播放器设置」里的 parse2，线路没单独配时用它。 */
    public static function globalParseApi(): string
    {
        $info = Setting::playerInfo();
        return trim((string)($info['parse2'] ?? ''));
    }

    /**
     * 保存后台表单。rows 形如：
     * [ ['key'=>'qxyun','name'=>'线路1','mode'=>'parse','ua'=>'','parse_api'=>'','sort'=>10], ... ]
     */
    public static function save(array $rows): void
    {
        $out = [];
        foreach ($rows as $row) {
            if (!is_array($row)) {
                continue;
            }
            $key = trim((string)($row['key'] ?? ''));
            if ($key === '' || !preg_match('/^[A-Za-z0-9_\-]{1,40}$/', $key)) {
                continue;
            }
            $out[$key] = self::normalize($key, $row);
        }
        Setting::set(self::KEY, json_encode($out, JSON_UNESCAPED_UNICODE | JSON_UNESCAPED_SLASHES));
    }

    /**
     * 名称里的数字 → 排序值。例：线路1→10、线路12→120、高清 3→30。
     * 没有数字时返回 9999（排最后，交给 sid 稳定兜底）。
     */
    private static function guessSortFromName(string $name): int
    {
        if (preg_match('/(\d+)/u', $name, $m)) {
            $n = (int)$m[1];
            if ($n > 0 && $n <= 999) {
                return $n * 10;
            }
        }
        return 9999;
    }

    /**
     * 后台「按名称自动排序」：忽略已填的排序值，按每条线路显示名称里的
     * 数字重排并写回 10、20、30…；没数字的按原顺序排在后面。
     * 只改 cuican_setting 那一行 JSON，不动片库、不动 sid。
     */
    public static function autoSort(): int
    {
        $all = self::all();
        $rows = [];
        $i = 0;
        foreach ($all as $row) {
            $i++;
            $rows[] = [
                'key' => $row['key'],
                'name' => $row['name'],
                'mode' => $row['mode'],
                'ua' => $row['ua'],
                'parse_api' => $row['parse_api'],
                'sort' => $i * 10,
            ];
        }
        // 先按名称数字排，再写连续序号；这样「线路2」会排在「线路1」后面，
        // 而不是按片库里的原始出现顺序。
        usort($rows, static function (array $a, array $b): int {
            $na = self::guessSortFromName((string)$a['name']);
            $nb = self::guessSortFromName((string)$b['name']);
            if ($na !== $nb) {
                return $na < $nb ? -1 : 1;
            }
            return strcmp((string)$a['key'], (string)$b['key']);
        });
        $i = 0;
        foreach ($rows as &$row) {
            $i++;
            $row['sort'] = (string)($i * 10);
        }
        unset($row);
        self::save($rows);
        return count($rows);
    }

    /** 从片库收集实际用过的播放来源，最多 40 个。 */
    public static function discover(): array
    {
        $keys = [];
        try {
            $rows = Db::name('vod')
                ->where('vod_status', 1)
                ->where('vod_play_from', 'neq', '')
                ->field('vod_play_from')
                ->limit(300)
                ->select();
            foreach ($rows as $row) {
                $field = (string)($row['vod_play_from'] ?? '');
                foreach (explode('$$$', $field) as $one) {
                    $key = trim($one);
                    if ($key === '' || isset($keys[$key])) {
                        continue;
                    }
                    $keys[$key] = true;
                    if (count($keys) >= 40) {
                        break 2;
                    }
                }
            }
        } catch (\Throwable $e) {
            error_log('[qxys] 收集播放线路失败（用空清单）: ' . $e->getMessage());
        }
        return array_keys($keys);
    }

    /** @return array{key:string,name:string,mode:string,ua:string,parse_api:string,sort:int} */
    private static function normalize(string $key, array $row): array
    {
        $mode = strtolower(trim((string)($row['mode'] ?? 'direct')));
        if ($mode !== 'parse' && $mode !== 'direct') {
            $mode = 'direct';
        }
        $name = trim((string)($row['name'] ?? ''));
        $sortRaw = $row['sort'] ?? '';
        if (is_numeric($sortRaw) && trim((string)$sortRaw) !== '') {
            $sort = (int)$sortRaw;
        } else {
            // v7.5：后台把线路命名成「线路1 / 线路2 / …」却没填排序时，
            // 从名称里抽第一个数字当排序值（线路12 → 120），避免前端按片库
            // 原始 vod_play_from 顺序显示成 2、1、3、5、4。
            $sort = self::guessSortFromName($name !== '' ? $name : $key);
        }
        return [
            'key' => $key,
            'name' => $name === '' ? $key : $name,
            'mode' => $mode,
            'ua' => trim((string)($row['ua'] ?? '')),
            'parse_api' => trim((string)($row['parse_api'] ?? '')),
            'sort' => $sort,
        ];
    }
}
