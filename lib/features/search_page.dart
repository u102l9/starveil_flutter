import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import '../core/config/app_prefs.dart';
import '../core/network/api_paths.dart';
import '../shared/widgets.dart';
import '../state/app_state.dart';
import '../theme.dart';
import 'generic_page.dart';
import '../shared/ui/kit.dart';

/// 搜索入口：热词 / 历史 -> 进统一的分页浏览页。
/// 结果页带分页与年份、地区、语言筛选，不再是一次取默认条数就截断。
class SearchPage extends StatefulWidget {
  SearchPage({super.key});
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

    return Scaffold(
      appBar: BrandTopBar(title: '找片子', showBack: true),
      body: AmbientBackdrop(child: Column(
        children: <Widget>[
          Padding(
            padding: EdgeInsets.fromLTRB(16, 14, 16, 8),
            child: Container(
              decoration: BoxDecoration(
                color: Brand.surfaceContainerHigh,
                borderRadius: BorderRadius.circular(UiTokens.rLg),
              ),
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: Row(
                children: <Widget>[
                  Icon(Icons.search_rounded,
                      size: 21, color: Brand.onSurfaceVariant),
                  SizedBox(width: 10),
                  Expanded(
                    child: TextField(
                      controller: _ctrl,
                      style: TextStyle(fontSize: 14, color: Brand.text),
                      decoration: InputDecoration(
                        hintText: '片名 / 演员 / 关键词',
                        border: InputBorder.none,
                        enabledBorder: InputBorder.none,
                        focusedBorder: InputBorder.none,
                        filled: false,
                      ),
                      textInputAction: TextInputAction.search,
                      onSubmitted: _search,
                    ),
                  ),
                  GestureDetector(
                    onTap: () => _search(_ctrl.text),
                    child: Container(
                      padding: EdgeInsets.symmetric(
                          horizontal: 14, vertical: 9),
                      decoration: BoxDecoration(
                        color: Brand.secondaryContainer,
                        borderRadius: BorderRadius.circular(UiTokens.rMd),
                      ),
                      child: Text('搜索',
                          style: TextStyle(
                              fontSize: UiTokens.t12,
                              fontWeight: FontWeight.w600,
                              color: Brand.onSecondaryContainer)),
                    ),
                  ),
                ],
              ),
            ),
          ),
          Expanded(
            child: ListView(
              padding: EdgeInsets.fromLTRB(18, 14, 18, 24),
              children: <Widget>[
                if (_history.isNotEmpty) ...<Widget>[
                  Row(
                    children: <Widget>[
                      Expanded(
                        child: Text('搜索历史',
                            style: TextStyle(
                                fontSize: 13, color: Brand.sub)),
                      ),
                      GestureDetector(
                        onTap: () async {
                          await AppPrefs.clearSearch();
                          await _loadHistory();
                        },
                        child: Text('清除',
                            style: TextStyle(
                                fontSize: 11.5, color: Brand.faint)),
                      ),
                    ],
                  ),
                  SizedBox(height: 12),
                  _Chips(words: _history, onTap: _search),
                  SizedBox(height: 24),
                ],
                Text('大家都在搜',
                    style: TextStyle(fontSize: 13, color: Brand.sub)),
                SizedBox(height: 12),
                _Chips(words: hot, onTap: _search, accent: true),
              ],
            ),
          ),
        ],
      )),
    );
  }
}

class _Chips extends StatelessWidget {
  _Chips({required this.words, required this.onTap, this.accent = false});
  final List<String> words;
  final void Function(String) onTap;
  final bool accent;

  @override
  Widget build(BuildContext context) => Wrap(
        spacing: 8,
        runSpacing: 8,
        children: <Widget>[
          for (final String w in words)
            GestureDetector(
              onTap: () => onTap(w),
              child: Container(
                padding:
                    EdgeInsets.symmetric(horizontal: 13, vertical: 8),
                decoration: BoxDecoration(
                  color: accent ? Brand.accentSoft : Brand.surfaceHigh,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                      color: accent ? Brand.accent : Brand.line),
                ),
                child: Text(w,
                    style: TextStyle(
                        fontSize: 12,
                        color: accent ? Brand.accent : Brand.text)),
              ),
            ),
        ],
      );
}
