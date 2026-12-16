import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import '../core/config/app_prefs.dart';
import '../core/network/api_paths.dart';
import '../state/app_state.dart';
import '../shared/ui/adaptive.dart';
import '../shared/ui/kit.dart';
import '../theme.dart';
import 'generic_page.dart';

/// 搜索入口：热词 / 历史 -> 进统一的分页浏览页。
class SearchPage extends StatefulWidget {
  const SearchPage({super.key});
  @override
  State<SearchPage> createState() => _SearchPageState();
}

class _SearchPageState extends State<SearchPage> {
  final TextEditingController _ctrl = TextEditingController();
  List<String> _history = <String>[];

  static const List<String> _fallbackHot = <String>[
    '热门推荐', '最新上架', '短剧', '动作', '悬疑', '喜剧',
  ];

  @override
  void initState() {
    super.initState();
    _loadHistory();
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  Future<void> _loadHistory() async {
    final List<String> h = await AppPrefs.searchHistory();
    if (mounted) setState(() => _history = h);
  }

  void _search(String wd) {
    final String q = wd.trim();
    if (q.isEmpty) return;
    FocusScope.of(context).unfocus();
    _ctrl.text = q;
    AppPrefs.addSearch(q).then((_) => _loadHistory());
    context.push('/generic', extra: GenericConfig(
      title: '搜索 · $q',
      path: ApiPaths.vodList,
      query: <String, dynamic>{'wd': q},
    ));
  }

  @override
  Widget build(BuildContext context) {
    final AppState state = context.read<AppState>();
    final List<String> hot = state.searchHot.isEmpty
        ? _fallbackHot
        : state.searchHot.take(10).toList();
    final double pad = Adaptive.gutter(MediaQuery.of(context).size.width);

    return Scaffold(
      appBar: AppBar(title: const Text('找片子')),
      body: AmbientBackdrop(
        child: Column(
          children: <Widget>[
            Padding(
              padding: EdgeInsets.fromLTRB(pad, UiTokens.s3, pad, UiTokens.s2),
              child: Row(
                children: <Widget>[
                  Expanded(
                    child: TextField(
                      controller: _ctrl,
                      // 进页面自动聚焦
                      autofocus: true,
                      textInputAction: TextInputAction.search,
                      onSubmitted: _search,
                      decoration: const InputDecoration(
                        hintText: '片名 / 演员 / 关键词',
                        prefixIcon: Icon(Icons.search_rounded, size: 20),
                      ),
                    ),
                  ),
                  const SizedBox(width: UiTokens.s2),
                  FilledButton(
                    onPressed: () => _search(_ctrl.text),
                    child: const Text('搜索'),
                  ),
                ],
              ),
            ),
            Expanded(
              child: ListView(
                key: const PageStorageKey<String>('search_entry'),
                padding: EdgeInsets.fromLTRB(
                    pad, UiTokens.s3, pad, UiTokens.s8),
                children: <Widget>[
                  // 态① 搜索历史
                  if (_history.isNotEmpty) ...<Widget>[
                    _StateHeader(
                      title: '搜索历史',
                      action: '清除',
                      onAction: () async {
                        await AppPrefs.clearSearch();
                        await _loadHistory();
                      },
                    ),
                    _Chips(words: _history, onTap: _search),
                    const SizedBox(height: UiTokens.s6),
                  ],
                  // 态② 热搜（朴素文字行，不做彩色标签云）
                  _StateHeader(title: '大家都在搜'),
                  _Chips(words: hot, onTap: _search),
                  // 态③ 联想结果：项目没有该数据源，按约定跳过，不硬造。
                  // 态④ 结果页由 /generic 承载，用横向小海报行呈现。
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _StateHeader extends StatelessWidget {
  const _StateHeader({required this.title, this.action, this.onAction});
  final String title;
  final String? action;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: UiTokens.s2),
        child: Row(
          children: <Widget>[
            Expanded(
              child: Text(title,
                  style: TextStyle(
                      fontSize: UiTokens.t16,
                      fontWeight: FontWeight.w600,
                      color: Theme.of(context).colorScheme.onSurface)),
            ),
            if (action != null && onAction != null)
              TextButton(onPressed: onAction, child: Text(action!)),
          ],
        ),
      );
}
/// 历史 / 热搜：朴素文字行，每行 44 高，无标签云、无彩色 chip。
class _Chips extends StatelessWidget {
  const _Chips({required this.words, required this.onTap});
  final List<String> words;
  final void Function(String) onTap;

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        for (final String w in words)
          InkWell(
            onTap: () => onTap(w),
            child: SizedBox(
              height: 44,
              child: Row(
                children: <Widget>[
                  Icon(Icons.history_toggle_off_rounded,
                      size: 20, color: scheme.onSurfaceVariant),
                  const SizedBox(width: UiTokens.s3),
                  Expanded(
                    child: Text(w,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            fontSize: UiTokens.t14,
                            color: scheme.onSurface)),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}
