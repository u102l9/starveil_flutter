import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../core/config/play_source.dart';
import '../core/network/api_client.dart';
import '../core/network/api_response.dart';
import '../models/entities.dart';
import '../state/app_state.dart';
import '../theme.dart';

/// 播放页里选中的影片 / 线路 / 剧集。选集、换线路、
/// 看简介与猜你喜欢都收进播放页底部这块面板，功能不丢。
class MediaPick {
  MediaPick({
    required this.vodId,
    required this.title,
    required this.sid,
    required this.nid,
    this.sourceKey = '',
    this.sourceName = '',
    this.epName = '',
    this.ua = '',
    this.pic = '',
  });
  final int vodId;
  final String title;
  final int sid;
  final int nid;
  final String sourceKey;
  final String sourceName;
  final String epName;
  final String ua;
  final String pic;
}

/// 打开「选集 / 线路」面板；返回用户选择，取消返回 null。
Future<MediaPick?> showMediaPicker(
  BuildContext context, {
  required QixingApi api,
  required int vodId,
  required int sid,
  required int nid,
}) =>
    showModalBottomSheet<MediaPick>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _MediaPickerSheet(
        api: api,
        vodId: vodId,
        sid: sid,
        nid: nid,
      ),
    );

class _MediaPickerSheet extends StatefulWidget {
  const _MediaPickerSheet({
    required this.api,
    required this.vodId,
    required this.sid,
    required this.nid,
  });
  final QixingApi api;
  final int vodId;
  final int sid;
  final int nid;

  @override
  State<_MediaPickerSheet> createState() => _MediaPickerSheetState();
}

class _MediaPickerSheetState extends State<_MediaPickerSheet> {
  List<PlayGroup> _groups = <PlayGroup>[];
  List<VodItem> _guess = <VodItem>[];
  String _title = '';
  String _pic = '';
  String _content = '';
  int _gi = 0;
  int _ei = 0;
  bool _loading = true;
  String _error = '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final ApiEnvelope env = await widget.api.vodDetail(widget.vodId);
      if (!mounted) return;
      final Map<String, dynamic> d = asMap(env.payload);
      _title = (d['vod_name'] ?? '').toString();
      _pic = (d['vod_pic'] ?? '').toString();
      _content = (d['vod_content'] ?? '').toString();
      final List<PlayGroup> groups = PlayGroup.fromApi(d['vod_play_list']);
      final AppState state = context.read<AppState>();
      _groups = groups.map((PlayGroup e) {
        final String key = e.sourceKey.isNotEmpty ? e.sourceKey : e.from;
        final PlaySource cfg = state.sourceOf(key);
        return PlayGroup(e.from, e.episodes,
            sid: e.sid,
            sourceKey: key,
            displayName: e.displayName.trim().isNotEmpty
                ? e.displayName
                : cfg.label,
            mode: e.mode == 'parse' ? 'parse' : cfg.mode,
            ua: e.ua.isNotEmpty ? e.ua : cfg.ua,
            parseApi: e.parseApi.isNotEmpty ? e.parseApi : cfg.parseApi);
      }).toList();
      for (int i = 0; i < _groups.length; i++) {
        final PlayGroup g = _groups[i];
        if (g.sid == widget.sid) {
          _gi = i;
          for (int j = 0; j < g.episodes.length; j++) {
            if (g.episodes[j].nid == widget.nid) {
              _ei = j;
              break;
            }
          }
          break;
        }
      }
    } catch (_) {
      _error = '影片信息加载失败，可稍后重试';
    }
    try {
      final ApiEnvelope g = await widget.api.guess();
      if (mounted) _guess = g.list.map((dynamic e) => VodItem.fromJson(asMap(e))).toList();
    } catch (_) {}
    if (mounted) setState(() => _loading = false);
  }

  void _pickEpisode(int gi, int ei) {
    final PlayGroup g = _groups[gi];
    final PlayEpisode e = g.episodes[ei];
    Navigator.of(context).pop(MediaPick(
      vodId: widget.vodId,
      title: _title.trim().isEmpty ? '' : _title.trim(),
      sid: g.sid > 0 ? g.sid : gi + 1,
      nid: e.nid > 0 ? e.nid : ei + 1,
      sourceKey: g.sourceKey.isNotEmpty ? g.sourceKey : g.from,
      sourceName: g.label,
      epName: e.name,
      ua: g.ua,
      pic: _pic,
    ));
  }

  void _pickOther(VodItem v) {
    if (v.id <= 0 || v.id == widget.vodId) return;
    Navigator.of(context).pop(MediaPick(
      vodId: v.id,
      title: v.name,
      sid: 1,
      nid: 1,
      pic: v.pic,
    ));
  }

  @override
  Widget build(BuildContext context) {
    final double h = MediaQuery.of(context).size.height * 0.72;
    return Container(
      height: h,
      decoration: BoxDecoration(
        color: Brand.surface,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(22)),
      ),
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Center(
            child: Container(
              width: 38,
              height: 4,
              decoration: BoxDecoration(
                  color: Brand.line, borderRadius: BorderRadius.circular(2)),
            ),
          ),
          const SizedBox(height: 12),
          Text('选集 / 线路',
              style: TextStyle(
                  fontSize: 16, fontWeight: FontWeight.w600, color: Brand.text)),
          const SizedBox(height: 10),
          if (_loading)
            const Expanded(
                child: Center(child: CircularProgressIndicator()))
          else if (_error.isNotEmpty)
            Expanded(
                child: Center(
                    child: Text(_error,
                        style: TextStyle(fontSize: 13, color: Brand.sub))))
          else
            Expanded(
              child: ListView(
                padding: EdgeInsets.zero,
                children: <Widget>[
                  if (_title.trim().isNotEmpty) ...<Widget>[
                    Text(_title.trim(),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                            color: Brand.text)),
                    const SizedBox(height: 6),
                  ],
                  if (_content.trim().isNotEmpty) ...<Widget>[
                    Text(
                      _content.trim().length > 90
                          ? '${_content.trim().substring(0, 90)}…'
                          : _content.trim(),
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                          fontSize: 12, height: 1.6, color: Brand.sub),
                    ),
                    const SizedBox(height: 12),
                  ],
                  if (_groups.isEmpty)
                    Text('暂无播放源',
                        style: TextStyle(fontSize: 13, color: Brand.sub))
                  else ...<Widget>[
                    Text('播放源',
                        style: TextStyle(fontSize: 12, color: Brand.faint)),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: <Widget>[
                        for (int i = 0; i < _groups.length; i++)
                          ChoiceChip(
                            label: Text(_groups[i].label,
                                style: const TextStyle(fontSize: 12)),
                            selected: _gi == i,
                            selectedColor: Brand.accent,
                            onSelected: (_) => setState(() {
                              _gi = i;
                              _ei = 0;
                            }),
                          ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    Text('剧集 · ${_groups[_gi].episodes.length} 集',
                        style: TextStyle(fontSize: 12, color: Brand.faint)),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: <Widget>[
                        for (int j = 0;
                            j < _groups[_gi].episodes.length;
                            j++)
                          SizedBox(
                            width: 62,
                            child: ChoiceChip(
                              label: Text(
                                _groups[_gi].episodes[j].name.length > 6
                                    ? '${_groups[_gi].episodes[j].name.substring(0, 6)}…'
                                    : _groups[_gi].episodes[j].name,
                                style: const TextStyle(fontSize: 11),
                              ),
                              selected: _ei == j,
                              selectedColor: Brand.accent,
                              onSelected: (_) => setState(() => _ei = j),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 18),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton.icon(
                        onPressed: () => _pickEpisode(_gi, _ei),
                        icon: const Icon(Icons.play_arrow_rounded, size: 18),
                        label: const Text('播放所选剧集'),
                      ),
                    ),
                  ],
                  if (_guess.isNotEmpty) ...<Widget>[
                    const SizedBox(height: 20),
                    Text('猜你喜欢',
                        style: TextStyle(fontSize: 12, color: Brand.faint)),
                    const SizedBox(height: 8),
                    SizedBox(
                      height: 44,
                      child: ListView.separated(
                        scrollDirection: Axis.horizontal,
                        itemCount: _guess.length > 12 ? 12 : _guess.length,
                        separatorBuilder: (_, __) => const SizedBox(width: 8),
                        itemBuilder: (_, int k) => ActionChip(
                          label: Text(
                            _guess[k].name.length > 8
                                ? '${_guess[k].name.substring(0, 8)}…'
                                : _guess[k].name,
                            style: const TextStyle(fontSize: 11),
                          ),
                          onPressed: () => _pickOther(_guess[k]),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
        ],
      ),
    );
  }
}
