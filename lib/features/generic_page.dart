import 'package:flutter/material.dart';
import '../core/network/api_paths.dart';
import 'browse_page.dart';

/// 兼容旧调用点：我的页等地方仍用 GenericConfig 描述一个列表页。
///
/// 所有列表页现在统一走 BrowsePage（分页 + 筛选），不再是一次取 20 条就结束。
class GenericConfig {
  GenericConfig({
    required this.title,
    required this.path,
    this.query,
    this.method = 'GET',
    this.subtitle,
    this.showFilters,
    this.cacheKey,
  });

  final String title;
  final String path;
  final Map<String, dynamic>? query;
  final String method;
  final String? subtitle;
  final bool? showFilters;
  /// 该页数据缓存 key；为空表示不缓存（「我的」相关列表页）。
  final String? cacheKey;

  static const List<String> _vodPaths = <String>[
    ApiPaths.vodList,
    ApiPaths.vodRank,
    ApiPaths.topicList,
    ApiPaths.liveList,
    ApiPaths.favs,
    ApiPaths.videoProgressList,
  ];

  BrowseConfig toBrowse() {
    final bool isTypes = path == ApiPaths.vodTypes;
    final bool isRankAll = path == ApiPaths.vodRankAll;
    final bool isVod = _vodPaths.contains(path);
    return BrowseConfig(
      title: title,
      path: path,
      query: query,
      method: method,
      showFilters: showFilters ?? (path == ApiPaths.vodList),
      cacheKey: cacheKey,
      mode: isTypes
          ? BrowseMode.types
          : isRankAll
              ? BrowseMode.grouped
              : isVod
                  ? BrowseMode.vod
                  : BrowseMode.rows,
    );
  }
}

class GenericPage extends StatelessWidget {
  GenericPage(this.cfg, {super.key});
  final GenericConfig cfg;

  @override
  Widget build(BuildContext context) => BrowsePage(cfg.toBrowse());
}
