<?php
/**
 * 后台「内容 → 分类筛选」：四个大类各自配置小分类 / 地区 / 语言 / 年份 / 排序。
 *
 * 每行用逗号分隔；**留空保存 = 前端不再显示这一行筛选项**。
 * 排序行写法是 key:显示名，例如 time:最新,hits:最热；key 必须在
 * Vods::ORDER_FIELDS 白名单里，写错会被后端回落到默认排序。
 */

declare(strict_types=1);

namespace Qxys\Api\Admin\Page;

use Qxys\Api\Support\FilterConfig;

final class FilterConfigPage extends BasePage
{
    /** @return array{title:string,html:string} */
    public function render(): array
    {
        $all = FilterConfig::all();
        $html = '<div class="sv-card">'
            . '<h2 class="sv-page-title">分类筛选</h2>'
            . '<p class="sv-desc">按大类分别配置分类页的筛选行，每行用英文逗号分隔。'
            . '<strong>某一行留空保存后，App 就不再显示这一行</strong>；'
            . '比如体育只填五个小分类，其它行留空就只剩小分类那一行。'
            . '「全部」用于没匹配到具体大类的情况。</p>'
            . '<form method="post">' . $this->csrfField()
            . '<input type="hidden" name="op" value="save_filters">';

        foreach (FilterConfig::GROUPS as $group) {
            $rows = $all[$group];
            $html .= '<div class="sv-card" style="margin:14px 0;padding:16px;">'
                . '<h3 class="sv-page-title" style="font-size:15px;margin:0 0 12px;">'
                . self::e($group) . '</h3><div class="sv-grid">';
            foreach (FilterConfig::ROWS as $row) {
                $value = implode(',', $rows[$row]);
                $hint = $row === 'sort'
                    ? '格式 key:名称，如 time:最新,hits:最热'
                    : '留空则前端隐藏这一行';
                $html .= '<label class="sv-field" style="grid-column:1/-1;"><span>'
                    . self::e(FilterConfig::ROW_LABELS[$row]) . '</span>'
                    . '<textarea name="f[' . self::e($group) . '][' . self::e($row) . ']"'
                    . ' rows="2" placeholder="' . self::e($hint) . '">'
                    . self::e($value) . '</textarea>'
                    . '<small>' . self::e($hint) . '</small></label>';
            }
            $html .= '</div></div>';
        }

        $html .= '<div class="sv-actions">'
            . '<button class="sv-btn primary" type="submit">保存筛选配置</button>'
            . '</form>'
            . '<form method="post" style="display:inline;margin-left:10px;">'
            . $this->csrfField()
            . '<input type="hidden" name="op" value="reset_filters">'
            . '<button class="sv-btn" type="submit" '
            . 'onclick="return confirm(\'恢复内置默认分类？当前自定义配置会被覆盖\')">'
            . '恢复默认</button></form></div></div>';

        return ['title' => '分类筛选', 'html' => $html];
    }

    public function mutate(array $post): void
    {
        $op = (string)($post['op'] ?? '');
        if ($op === 'reset_filters') {
            FilterConfig::reset();
            return;
        }
        if ($op === 'save_filters') {
            FilterConfig::saveFromPost($post);
        }
    }
}
