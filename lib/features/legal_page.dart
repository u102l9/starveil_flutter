import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';
import '../shared/widgets.dart';
import '../state/app_state.dart';
import '../theme.dart';
import '../shared/ui/kit.dart';

/// 用户协议 / 隐私政策。
///
/// 内容内置在 App 里，装完就有，不依赖后端；后台若在 startup 里配了
/// agreement_url / privacy_url，下方多一个「查看站点完整版本」按钮，
/// 按钮只写文案、不把地址当文字回显出来。
class LegalPage extends StatelessWidget {
  LegalPage({super.key, required this.type});
  final String type; // agreement | privacy

  bool get _isPrivacy => type == 'privacy';

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final String online = _isPrivacy
        ? state.privacyUrl
        : state.agreementUrl;
    final String title = _isPrivacy ? '隐私政策' : '用户协议';
    return Scaffold(
      appBar: BrandTopBar(title: title, subtitle: 'LEGAL', showBack: true),
      body: AmbientBackdrop(child: ListView(
        padding: EdgeInsets.fromLTRB(24, 24, 24, 36),
        children: <Widget>[
          SoftCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(title,
                    style: TextStyle(
                        fontSize: UiTokens.t17,
                        fontWeight: FontWeight.w500,
                        color: Brand.text)),
                SizedBox(height: 8),
                Text('最近更新：2026 年 12 月',
                    style: TextStyle(fontSize: UiTokens.t11, color: Brand.faint)),
                SizedBox(height: 24),
                ..._paragraphs.map((String p) => Padding(
                      padding: EdgeInsets.only(bottom: 16),
                      child: Text(p,
                          style: TextStyle(
                              fontSize: UiTokens.t12, color: Brand.sub, height: 1.8)),
                    )),
              ],
            ),
          ),
          if (online.isNotEmpty) ...<Widget>[
            SizedBox(height: 16),
            SoftButton(
              label: '查看站点完整版本',
              icon: Icons.open_in_new_rounded,
              expand: true,
              onTap: () async {
                final uri = Uri.tryParse(online);
                if (uri == null) return;
                try {
                  await launchUrl(uri, mode: LaunchMode.externalApplication);
                } catch (_) {}
              },
            ),
          ],
        ],
      )),
    );
  }

  List<String> get _paragraphs => _isPrivacy
      ? <String>[
          '一、我们收集什么\n旗星影视不在自己的服务器上保存你的账号资料、观影记录或设备信息。搜索历史、公告已读状态、协议同意状态只保存在你本机，卸载应用即清除。',
          '二、登录与 Cookie\n只有你主动登录时，应用才会在本机保存站点会话 Cookie，用于同步收藏与播放进度。退出登录会清除本机会话；不会向第三方共享。',
          '三、内容与第三方资源\n影片信息、海报与播放地址由站点提供的公开引用资源给出，应用只做展示与播放，不提供资源上传、存储或转存服务。打开外部链接时会离开本应用，第三方页面的行为不在本政策范围内。',
          '四、权限\n应用仅申请网络访问用于加载内容与图片；桌面端不使用投屏、短信、广告等系统能力。我们不会读取通讯录、位置、相册或通话记录。',
          '五、儿童与联系人\n本应用不面向未满 14 周岁儿童提供服务。如对隐私有疑问，可通过「关于」页的联系方式与我们沟通。',
          '六、变更\n政策更新会在应用内提示。继续使用即视为接受更新后的内容。',
        ]
      : <String>[
          '一、服务说明\n旗星影视是一个影视信息浏览与播放客户端，内容由运营方维护的站点提供。应用本身不提供、不存储、不上传任何影片文件。',
          '二、使用规范\n你承诺不利用本应用进行反向工程、批量抓取、盗链分发或任何侵犯内容权利人合法权益的行为，也不得干扰站点正常运行。',
          '三、账号\n账号由站点注册与管理。请妥善保管密码；因个人保管不当造成的损失，由你自行承担。退出登录只清除本机会话。',
          '四、会员与付费\n若站点开启会员或付费内容，相关权益、价格与退款以站点公示为准，应用内只做展示与跳转。',
          '五、免责\n因网络、运营商、设备兼容性或站点维护导致的内容不可用，我们会在能力范围内修复，但不承担由此产生的间接损失。内容版权归属原权利人。',
          '六、协议变更\n本协议更新后会在应用内提示；继续使用即视为接受。若不同意，请停止使用并卸载应用。',
        ];
}
