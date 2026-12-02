<?php
/**
 * 后台「首页公告」：内容、标题、是否强制弹窗。
 *
 * 强制 = 每次打开 App 都弹，忽略客户端「不再提示」；
 * 非强制 = 用户可勾不再提示，客户端按 id:updated_at 记住。
 * 每次保存都刷新 updated_at，所以改内容或改成强制后，客户端旧抑制记录自动失效。
 */

declare(strict_types=1);

namespace Qxys\Api\Admin\Page;

use Qxys\Api\Support\Setting;

final class AnnouncementPage extends BasePage
{
    private const KEY = 'announcement';

    /** @return array{title:string,html:string} */
    public function render(): array
    {
        $cfg = Setting::json(self::KEY, []);
        $title = (string)($cfg['title'] ?? '');
        $content = (string)($cfg['content'] ?? '');
        $force = (string)($cfg['force'] ?? '0') === '1' ? '1' : '0';
        $updated = (int)($cfg['updated_at'] ?? 0);
        $stamp = $updated > 0 ? date('Y-m-d H:i:s', $updated) : '尚未发布';

        $html = '<div class="sv-card">'
            . '<h2 class="sv-page-title">首页公告</h2>'
            . '<p class="sv-desc">当前版本：' . self::e($stamp)
            . '。客户端按「公告 id + 版本时间」记住不再提示；这里每次保存都会生成新版本，'
            . '因此改成强制弹窗或改了内容之后，所有客户端都会重新看到。</p>'
            . '<form method="post">' . $this->csrfField()
            . '<input type="hidden" name="op" value="save">'
            . '<div class="sv-grid sv-grid-set">'
            . '<label class="sv-field"><span>公告标题</span>'
            . '<input name="title" value="' . self::e($title) . '" placeholder="例如：五一片单更新"></label>'
            . '<label class="sv-field"><span>弹窗方式</span><select name="force">'
            . '<option value="0"' . ($force === '0' ? ' selected' : '') . '>普通（可不再提示）</option>'
            . '<option value="1"' . ($force === '1' ? ' selected' : '') . '>强制（每次启动都弹）</option>'
            . '</select></label></div>'
            . '<label class="sv-field sv-full"><span>公告内容</span>'
            . '<textarea name="content" rows="8">' . self::e($content) . '</textarea>'
            . '<small>支持换行。留空并保存等于撤下公告，客户端不再弹窗。</small></label>'
            . '<div class="sv-actions"><button class="sv-btn primary" type="submit">保存并发布</button></div>'
            . '</form></div>';

        $html .= '<div class="sv-card">'
            . '<h2 class="sv-page-title">客户端行为</h2>'
            . '<table class="sv-table"><tbody>'
            . '<tr><td>强制弹窗</td><td>每次打开 App 都弹，忽略本机任何「不再提示」记录。</td></tr>'
            . '<tr><td>普通弹窗</td><td>弹窗里可勾「不再提示」，前端按当前版本记住。</td></tr>'
            . '<tr><td>改成强制</td><td>即使之前点过不再提示，也会重新弹。</td></tr>'
            . '<tr><td>设置里恢复</td><td>用户可在「关于 → 重新显示已隐藏的公告」里清掉本机记录。</td></tr>'
            . '</tbody></table></div>';

        return ['title' => '首页公告', 'html' => $html];
    }

    public function mutate(array $post): void
    {
        if ((string)($post['op'] ?? '') !== 'save') {
            return;
        }
        $cfg = Setting::json(self::KEY, []);
        $payload = [
            'id' => (int)($cfg['id'] ?? 1) > 0 ? (int)($cfg['id'] ?? 1) : 1,
            'title' => trim((string)($post['title'] ?? '')),
            'content' => trim((string)($post['content'] ?? '')),
            'force' => (string)($post['force'] ?? '0') === '1' ? 1 : 0,
            // 每次保存都刷新，客户端签名随之变化
            'updated_at' => time(),
        ];
        Setting::set(self::KEY, json_encode($payload, JSON_UNESCAPED_UNICODE | JSON_UNESCAPED_SLASHES));
    }
}
