import 'package:url_launcher/url_launcher.dart';
import '../config/app_config.dart';
import 'api_client.dart';
import 'api_response.dart';

class UpdateInfo {
  UpdateInfo.fromJson(Map<String, dynamic> m)
      : code = _i(m['code']),
        name = '${m['name'] ?? ''}',
        url = '${m['url'] ?? ''}',
        force = m['force'] == true || m['force'] == 1,
        changelog = '${m['changelog'] ?? ''}';
  final int code;
  final String name;
  final String url;
  final bool force;
  final String changelog;
  bool get hasPackage => url.trim().isNotEmpty;
  static int _i(dynamic v) => v is int ? v : int.tryParse('$v') ?? 0;
}

/// 在线更新：v1.main/version 由后台「版本更新」页维护。
/// code <= 当前版本、没配包地址、接口失败 → 一律当作「已是最新」，不打扰用户。
class UpdateChecker {
  static Future<UpdateInfo?> check(QixingApi api) async {
    try {
      final env = await api.version();
      final info = UpdateInfo.fromJson(asMap(env.payload));
      if (info.code <= AppConfig.buildNumber || !info.hasPackage) return null;
      return info;
    } catch (_) {
      return null;
    }
  }

  static Future<bool> open(UpdateInfo info) async {
    final uri = Uri.tryParse(info.url.trim());
    if (uri == null) return false;
    try {
      return await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {
      return false;
    }
  }
}
