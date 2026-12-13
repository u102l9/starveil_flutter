import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

/// 进播放页的唯一入口：海报 / 历史 / 收藏 / 口令 /
/// 一起看房间里的「查看影片」全部走这里。
///
/// `/player` 只接最少的定位参数（vod_id / sid / nid / 线路标识），
/// 真正地址由服务器 `v1.vod/parse` 下发；线路与剧集切换在播放页内的
/// 「选集 / 线路」面板里完成。
class PlayerEntry {
  PlayerEntry._();

  static Map<String, dynamic> extra({
    required int vodId,
    String title = '',
    int sid = 1,
    int nid = 1,
    String sourceKey = '',
    String sourceName = '',
    String ua = '',
  }) =>
      <String, dynamic>{
        'url': '',
        'title': title,
        'vodId': vodId,
        'sid': sid,
        'nid': nid,
        'sourceKey': sourceKey,
        'sourceName': sourceName,
        'ua': ua,
        'parseApi': '',
      };

  /// 列表 / 海报点进去：保留返回栈。
  static void push(
    BuildContext context, {
    required int vodId,
    String title = '',
    int sid = 1,
    int nid = 1,
    String sourceKey = '',
    String sourceName = '',
    String ua = '',
  }) {
    if (vodId <= 0) return;
    context.push('/player',
        extra: extra(
          vodId: vodId,
          title: title,
          sid: sid,
          nid: nid,
          sourceKey: sourceKey,
          sourceName: sourceName,
          ua: ua,
        ));
  }

  /// 外部拉起 / 口令 / 换片：替换当前页，避免返回时退回开屏。
  static void replace(
    BuildContext context, {
    required int vodId,
    String title = '',
    int sid = 1,
    int nid = 1,
    String sourceKey = '',
    String sourceName = '',
    String ua = '',
  }) {
    if (vodId <= 0) return;
    context.go('/player',
        extra: extra(
          vodId: vodId,
          title: title,
          sid: sid,
          nid: nid,
          sourceKey: sourceKey,
          sourceName: sourceName,
          ua: ua,
        ));
  }
}
