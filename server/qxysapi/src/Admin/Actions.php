<?php
/**
 * 后台路由：`?a=` 交给哪个页面类，POST 交给它自己的写操作。
 *
 * 只剩分发。页面实现在 `Page/`，控件在 `Ui/`，样式与脚本在 `assets/`。
 * 首页装修（HomePage / FeaturedPage）与推送页（PushPage）形状早就是页面类的样子，
 * 直接按页面键转过去。
 */

declare(strict_types=1);

namespace Qxys\Api\Admin;

use Qxys\Api\Admin\Page\BasePage;
use Qxys\Api\Admin\Page\CardsPage;
use Qxys\Api\Admin\Page\DashboardPage;
use Qxys\Api\Admin\Page\FilterConfigPage;
use Qxys\Api\Admin\Page\AnnouncementPage;
use Qxys\Api\Admin\Page\LivePage;
use Qxys\Api\Admin\Page\PlaySourcesPage;
use Qxys\Api\Admin\Page\OrdersPage;
use Qxys\Api\Admin\Page\PayPage;
use Qxys\Api\Admin\Page\SettingsPage;
use Qxys\Api\Admin\Page\TopicsPage;
use Qxys\Api\Admin\Page\UsersPage;
use Qxys\Api\Admin\Page\VersionPage;
use Qxys\Api\Admin\Page\WithdrawPage;

final class Actions
{
    private bool $isCli;
    private string $csrf;

    public function __construct(bool $isCli = false, string $csrf = '')
    {
        $this->isCli = $isCli;
        $this->csrf = $csrf;
    }


    /** @return array{title:string,html:string} */
    public function handle(string $page, array $post): array
    {
        $isPost = $this->isCli ? ($post !== []) : (($_SERVER['REQUEST_METHOD'] ?? 'GET') === 'POST');
        if ($isPost) {
            $this->mutate($page, $post);
        }
        if (HomePage::supports($page)) {
            return (new HomePage($this->csrf, $this->isCli))->render($page);
        }
        return $this->page($page)->render();
    }

    private function mutate(string $page, array $post): void
    {
        if (HomePage::supports($page)) {
            (new HomePage($this->csrf, $this->isCli))->mutate($page, $post);
            return;
        }
        $this->page($page)->mutate($post);
    }

    /**
     * 卡密导出：GET 直出 CSV，不经过 layout（否则正文外会多包一层 HTML）。
     * admin.php 的 `?export=1` 与 CLI `cards export` 都调这里。
     */
    public function exportCards(): void
    {
        (new CardsPage($this->csrf, $this->isCli))->exportCards();
    }

    /** 页面键 → 页面实例；未知键落到概览（与拆分前的 default 分支一致）。 */
    private function page(string $page): BasePage
    {
        switch ($page) {
            case 'settings':
                return new SettingsPage($this->csrf, $this->isCli);
            case 'cards':
                return new CardsPage($this->csrf, $this->isCli);
            case 'topics':
                return new TopicsPage($this->csrf, $this->isCli);
            case 'live':
                return new LivePage($this->csrf, $this->isCli);
            case 'play_sources':
                return new PlaySourcesPage($this->csrf, $this->isCli);
            case 'filter_config':
                return new FilterConfigPage($this->csrf, $this->isCli);
            case 'announcement':
                return new AnnouncementPage($this->csrf, $this->isCli);
            case 'push':
                return new PushPage($this->csrf, $this->isCli);
            case 'version':
                return new VersionPage($this->csrf, $this->isCli);
            case 'pay':
                return new PayPage($this->csrf, $this->isCli);
            case 'withdraw':
                return new WithdrawPage($this->csrf, $this->isCli);
            case 'orders':
                return new OrdersPage($this->csrf, $this->isCli);
            case 'users':
                return new UsersPage($this->csrf, $this->isCli);
            default:
                return new DashboardPage($this->csrf, $this->isCli);
        }
    }
}
