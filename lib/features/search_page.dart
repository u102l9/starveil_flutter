import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import '../core/config/app_prefs.dart';
import '../core/network/api_paths.dart';
import '../state/app_state.dart';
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

    return Scaffold(
      appBar: AppBar(title: const Text('找片子')),
      body: AmbientBackdrop(
        child: Column(
          children: <Widget>[
          Padding(
            padding: const EdgeInsets.fromLTRB(Spacing.lg, Spacing.md, Spacing.lg, Spacing.sm),
            child: Row(
              children: <Widget>[
                Expanded(
                  child: TextField(
                    controller: _ctrl,
                    textInputAction: TextInputAction.search,
                    onSubmitted: _search,
                    decoration: const InputDecoration(
                      hintText: '片名 / 演员 / 关键词',
                      prefixIcon: Icon(Icons.search_rounded),
                    ),
                  ),
                ),
                const SizedBox(width: Spacing.sm),
                FilledButton(
                  onPressed: () => _search(_ctrl.text),
                  child: const Text('搜索'),
                ),
              ],
            ),
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(Spacing.lg, Spacing.md, Spacing.lg, Spacing.xl),
              children: <Widget>[
                if (_history.isNotEmpty) ...<Widget>[
                  Row(
                    children: <Widget>[
                      Expanded(
                        child: Text('搜索历史', style: Theme.of(context).textTheme.titleSmall),
                      ),
                      TextButton(
                        onPressed: () async {
                          await AppPrefs.clearSearch();
                          await _loadHistory();
                        },
                        child: const Text('清除'),
                      ),
                    ],
                  ),
                  const SizedBox(height: Spacing.sm),
                  _Chips(words: _history, onTap: _search),
                  const SizedBox(height: Spacing.xl),
                ],
                Text('大家都在搜', style: Theme.of(context).textTheme.titleSmall),
                const SizedBox(height: Spacing.sm),
                _Chips(words: hot, onTap: _search),
              ],
            ),
          ),
        ],
      ),
      ),
    );
  }
}

class _Chips extends StatelessWidget {
  const _Chips({required this.words, required this.onTap});
  final List<String> words;
  final void Function(String) onTap;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: <Widget>[
        for (final String w in words)
          ActionChip(label: Text(w), onPressed: () => onTap(w)),
      ],
    );
  }
}
