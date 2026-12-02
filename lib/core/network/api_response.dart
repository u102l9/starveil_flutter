import 'dart:convert';
import 'package:dio/dio.dart';

class ApiException implements Exception {
  ApiException(this.code, this.message);
  final int code;
  final String message;
  @override
  String toString() => '[$code] $message';
}

/// 后端外壳：插件接口成功码 code==200；CMS 原生（弹幕）成功码 code==1。
class ApiEnvelope {
  ApiEnvelope(this.raw, this.successCode);
  final Map<String, dynamic> raw;
  final int successCode;

  int get code {
    final v = raw['code'];
    if (v is int) return v;
    return int.tryParse('$v') ?? -1;
  }

  String get msg => (raw['msg'] ?? raw['message'] ?? '').toString();
  bool get ok => code == successCode;

  dynamic get payload =>
      (raw.containsKey('data') && raw['data'] != null) ? raw['data'] : raw;

  List<dynamic> get list {
    final d = payload;
    if (d is List) return d;
    if (d is Map && d['list'] is List) return d['list'] as List<dynamic>;
    if (raw['list'] is List) return raw['list'] as List<dynamic>;
    return <dynamic>[];
  }

  int get total {
    final d = payload;
    if (d is Map) return _i(d['total'] ?? d['count']);
    return _i(raw['total'] ?? raw['count']);
  }

  static int _i(dynamic v) => v is int ? v : int.tryParse('$v') ?? 0;

  void ensureOk() {
    if (!ok) throw ApiException(code, msg.isEmpty ? '请求失败' : msg);
  }
}

Map<String, dynamic> asMap(dynamic v) {
  if (v is Map<String, dynamic>) return v;
  if (v is Map) return v.map((k, val) => MapEntry('$k', val));
  return <String, dynamic>{};
}

/// 后端三种常见外壳都吃：
/// - 裸数组
/// - {list: [...]}         榜单 / 轮播 / 专区
/// - {title, vods: [...]}  featured / hot / guess（旧版只读 list 会漏掉整组）
/// - {vod_list: [...]}     v1.vod/vodPhbAll 的分组
List<Map<String, dynamic>> asMapList(dynamic v) {
  if (v is List) return v.map(asMap).toList();
  if (v is Map) {
    if (v['list'] is List) return (v['list'] as List).map(asMap).toList();
    if (v['vods'] is List) return (v['vods'] as List).map(asMap).toList();
    if (v['vod_list'] is List) return (v['vod_list'] as List).map(asMap).toList();
  }
  return <Map<String, dynamic>>[];
}

Future<ApiEnvelope> requestEnvelope(
  Dio dio,
  Uri uri, {
  required String method,
  dynamic data,
  required int successCode,
  Options? options,
}) async {
  final res = await dio.requestUri(
    uri,
    data: data,
    options: (options ?? Options()).copyWith(method: method),
  );
  var body = res.data;
  if (body is String) {
    final s = body.trim();
    final i = s.indexOf('{');
    if (i < 0) throw ApiException(-2, '响应不是 JSON');
    try {
      body = jsonDecode(s.substring(i));
    } catch (_) {
      throw ApiException(-3, '响应解析失败');
    }
  }
  return ApiEnvelope(asMap(body), successCode);
}
