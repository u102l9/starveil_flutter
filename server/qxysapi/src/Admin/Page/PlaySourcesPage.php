<?php
/**
 * 后台「播放线路」：把片库里的 vod_play_from 映射成中文线路名，
 * 并配置播放模式（直链 / 解析）、自定义 UA、该线路专用解析接口。
 *
 * 站点没配过时自动列出片库里实际出现过的线路，运营只改名字和模式即可。
 * 全部存在 cuican_setting 一行 JSON，不建表、不改迁移。
 */

declare(strict_types=1);

namespace Qxys\Api\Admin\Page;

use Qxys\Api\Support\PlaySourceConfig;
use Qxys\Api\Support\Setting;

final class PlaySourcesPage extends BasePage
{
    /** @return array{title:string,html:string} */
    public function render(): array
    {
        $rows = PlaySourceConfig::all();
        $global = PlaySourceConfig::globalParseApi();

        $html = '<div class="sv-card">'
            . '<h2 class="sv-page-title">播放线路</h2>'
            . '<p class="sv-desc">线路标识来自片库的播放来源。改「显示名称」只影响 App 里播放源那一排；'
            . '「排序」填数字（越小越靠前），决定 App 里线路1、2、3…的显示顺序，留空时自动按名称里的数字推。'
            . '名称已写成「线路1 / 线路2 / …」的话，直接点下面的「按名称自动排序」即可，不用逐行手填。'
            . '「解析播放」会把原始地址送到解析接口换回可播地址，留空解析接口时用下面的全局接口。</p>'
            . '<form method="post">' . $this->csrfField()
            . '<input type="hidden" name="op" value="save_sources">'
            . '<div class="sv-table-wrap"><table class="sv-table">'
            . '<thead><tr><th>线路标识</th><th>显示名称</th><th>排序</th><th>播放模式</th>'
            . '<th>自定义 UA</th><th>专用解析接口</th></tr></thead><tbody>';

        foreach ($rows as $key => $cfg) {
            $html .= '<tr>'
                . '<td><code>' . self::e($key) . '</code>'
                . '<input type="hidden" name="key[]" value="' . self::e($key) . '"></td>'
                . '<td><input name="name[]" value="' . self::e($cfg['name']) . '"></td>'
                . '<td><input type="number" name="sort[]" value="' . (int)$cfg['sort'] . '" style="width:72px"></td>'
                . '<td><select name="mode[]">'
                . '<option value="direct"' . ($cfg['mode'] === 'direct' ? ' selected' : '') . '>直链播放</option>'
                . '<option value="parse"' . ($cfg['mode'] === 'parse' ? ' selected' : '') . '>解析播放</option>'
                . '</select></td>'
                . '<td><input name="ua[]" value="' . self::e($cfg['ua']) . '" placeholder="留空用默认"></td>'
                . '<td><input name="parse_api[]" value="' . self::e($cfg['parse_api']) . '" placeholder="留空用全局接口"></td>'
                . '</tr>';
        }

        $html .= '<tr class="sv-add-row"><td><input name="key[]" placeholder="新线路标识" value=""></td>'
            . '<td><input name="name[]" placeholder="显示名称" value=""></td>'
            . '<td><input type="number" name="sort[]" placeholder="排序" value="" style="width:72px"></td>'
            . '<td><select name="mode[]"><option value="direct">直链播放</option>'
            . '<option value="parse">解析播放</option></select></td>'
            . '<td><input name="ua[]" placeholder="可选" value=""></td>'
            . '<td><input name="parse_api[]" placeholder="可选" value=""></td></tr>'
            . '</tbody></table></div>'
            . '<p class="sv-desc">要新增线路，在最后一行填标识与名称后一起保存；'
            . '要删掉一条，把它的「显示名称」清空再保存即可。</p>'
            . '<div class="sv-actions"><button class="sv-btn primary" type="submit">保存线路配置</button></div>'
            . '</form>'
            . '<form method="post" style="margin-top:10px">' . $this->csrfField()
            . '<input type="hidden" name="op" value="auto_sort">'
            . '<button class="sv-btn" type="submit" '
            . 'onclick="return confirm(\'按线路名称里的数字重新生成排序？当前手填的排序值会被覆盖。\')">'
            . '按名称自动排序（线路1、2、3…）</button>'
            . '</form></div>';

        $html .= '<div class="sv-card">'
            . '<h2 class="sv-page-title">全局解析接口</h2>'
            . '<p class="sv-desc">线路没单独填解析接口时使用。支持 {url} 占位，'
            . '例如 https://parse.example.com/api.php?url={url}；不写占位会自动追加 &url=。'
            . '解析接口成功须返回 {"code":200,"url":"...","msg":"解析成功"}。</p>'
            . '<form method="post">' . $this->csrfField()
            . '<input type="hidden" name="op" value="save_global">'
            . '<div class="sv-grid"><label class="sv-field"><span>解析接口地址</span>'
            . '<input name="parse2" value="' . self::e($global) . '"></label></div>'
            . '<div class="sv-actions"><button class="sv-btn primary" type="submit">保存全局接口</button></div>'
            . '</form></div>';

        return ['title' => '播放线路', 'html' => $html];
    }

    public function mutate(array $post): void
    {
        $op = (string)($post['op'] ?? '');
        if ($op === 'auto_sort') {
            // 一键把「线路1/2/3…」按名称数字排成 10、20、30…，
            // 前端详情接口与 App 都按这个值升序，不会再显示成 2、1、3、5、4。
            PlaySourceConfig::autoSort();
            return;
        }
        if ($op === 'save_global') {
            $info = Setting::playerInfo();
            $info['parse2'] = trim((string)($post['parse2'] ?? ''));
            Setting::set('player_info', json_encode($info, JSON_UNESCAPED_UNICODE | JSON_UNESCAPED_SLASHES));
            return;
        }
        if ($op !== 'save_sources') {
            return;
        }
        $keys = $post['key'] ?? [];
        if (!is_array($keys)) {
            return;
        }
        $rows = [];
        foreach ($keys as $i => $key) {
            $key = trim((string)$key);
            if ($key === '') {
                continue;
            }
            $name = trim((string)($post['name'][$i] ?? ''));
            // 名称清空 = 删除这条线路配置
            if ($name === '') {
                continue;
            }
            $rows[] = [
                'key' => $key,
                'name' => $name,
                'mode' => (string)($post['mode'][$i] ?? 'direct'),
                'ua' => (string)($post['ua'][$i] ?? ''),
                'parse_api' => (string)($post['parse_api'][$i] ?? ''),
                'sort' => (string)($post['sort'][$i] ?? ''),
            ];
        }
        PlaySourceConfig::save($rows);
    }
}
