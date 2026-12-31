import 'package:dio/dio.dart';

import '../core/constants.dart';
import '../core/format.dart';
import '../core/i18n.dart';
import '../core/net/rate_limit.dart';
import 'tag_labels.dart';
import 'unified_card.dart';

/// Hugging Face：GET /api/models，参数透传（PLAN §9）
/// hf-mirror 为纯后端备用线路：连续 2 次失败自动切 baseURL，官方连续 5 次成功自动回切；
/// 路径与参数不变，前端不显示（PLAN §4.8）。
class HfApi {
  HfApi(this._dio) : failover = HfFailover();

  final Dio _dio;
  final HfFailover failover;

  /// 当前生效的 baseURL（官方或备用）
  String get baseUrl => Api.hfBase;

  Future<List<UnifiedCard>> fetchModels({
    String search = '',
    String pipelineTag = '',
    List<String> filters = const [],
    String sort = 'trendingScore',
    String direction = '-1',
    String author = '',
    int limit = 30,
    int skip = 0,
  }) async {
    final params = <String, dynamic>{
      'limit': limit,
      'skip': skip,
      'sort': sort,
      'direction': direction,
      'full': 'false',
    };
    if (search.isNotEmpty) params['search'] = search; // 原样透传（§4.5）
    if (author.isNotEmpty) params['author'] = author;
    if (pipelineTag.isNotEmpty) params['pipeline_tag'] = pipelineTag;
    // 格式 / 协议 / 语种 / 其他特性：HF 官方 filter 标签，可叠加（AND 语义）
    if (filters.isNotEmpty) params['filter'] = filters;

    if (!Api.hfMirrorPreferred && !failover.onMirror) {
      try {
        final list = await _fetch(Api.hfPrimary, params);
        failover.recordOfficialSuccess();
        return list;
      } on DioException catch (e) {
        // 线路问题才切备用：连接失败 / 超时 / 未知网络错误（含代理 502）/ 5xx；
        // 4xx 是参数或权限问题，换线路也没用，直接抛给 UI。
        final code = e.response?.statusCode;
        final networkIssue = e.type == DioExceptionType.connectionError ||
            e.type == DioExceptionType.connectionTimeout ||
            e.type == DioExceptionType.receiveTimeout ||
            e.type == DioExceptionType.sendTimeout ||
            e.type == DioExceptionType.unknown ||
            (code != null && code >= 500);
        if (!networkIssue) rethrow;
        failover.recordOfficialFailure();
      }
    }
    // 备用线路：同路径同参数，仅换 baseURL（§9）
    final list = await _fetch(Api.hfMirror, params);
    Api.hfAutoMirror = true; // 官方不通、镜像可达：其它模块也不用再等官方超时
    return list;
  }

  Future<List<UnifiedCard>> _fetch(String base, Map<String, dynamic> params) async {
    final resp = await _dio.get('$base/api/models', queryParameters: params);
    final items = (resp.data as List).cast<Map<String, dynamic>>();
    return items.map(_toCard).toList();
  }

  UnifiedCard _toCard(Map<String, dynamic> m) {
    final id = (m['modelId'] ?? m['_id'] ?? m['id'] ?? '').toString();
    final owner = id.contains('/') ? id.split('/').first : '';
    final name = id.contains('/') ? id.split('/').last : id;
    final tags = <String>[];
    if (m['pipeline_tag'] != null) {
      // 英文界面存原始英文 slug（展示层按当前语言本地化）；中文沿用中文化标签
      tags.add(isEn
          ? m['pipeline_tag'].toString()
          : localizeTag(m['pipeline_tag'].toString()));
    }
    final lib = m['library_name'];
    if (lib != null) tags.add(lib);
    final timeText = fmtDate(m['lastModified']);
    // 体积 / 参数量：列表接口通常不给，能拿到（full 响应或详情接口）就用真值，
    // 否则退回按模型名解析参数量（7B / 32B …），体积留空不猜。
    num? weightBytes;
    num? paramCount;
    final st = m['safetensors'];
    if (st is Map) {
      final total = st['total'];
      if (total is num) weightBytes = total;
      final params = st['parameters'];
      if (params is Map) {
        num sum = 0;
        for (final v in params.values) {
          if (v is num) sum += v;
        }
        if (sum > 0) paramCount = sum;
      }
    }
    final used = m['usedStorage'];
    final sizeText =
        fmtBytes(weightBytes ?? (used is num ? used : null));
    final paramsText = paramCount != null
        ? fmtParamCount(paramCount)
        : (paramsFromName(name) ?? '');
    return UnifiedCard(
      source: 'HF',
      itemId: id,
      title: name, // 模型名
      subtitle: id, // 全名（owner/name）灰字副行
      author: owner,
      timeText: timeText,
      imageUrl: '${Api.hfBase}/front/thumbnails?q=${Uri.encodeComponent(id)}',
      tags: tags,
      metrics: [
        ('download', fmtCount(m['downloads'])),
        ('star', fmtCount(m['likes'])),
        ('time', timeText),
      ],
      sizeText: sizeText,
      paramsText: paramsText,
      summary: null,
      link: '${Api.hfPrimary}/$id',
      raw: m,
    );
  }
}
