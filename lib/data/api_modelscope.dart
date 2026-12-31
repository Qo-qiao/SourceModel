import 'package:dio/dio.dart';

import '../core/constants.dart';
import '../core/format.dart';
import '../core/i18n.dart';
import 'tag_labels.dart';
import 'unified_card.dart';

/// 魔搭 ModelScope（PLAN §9）：
/// 主用 PUT /api/v1/dolphin/models（Name 搜索 + 分页 + 排序，2026-11 实测），
/// 旧版 PUT /api/v1/models 作回落；任务/格式服务端不支持，由列表页客户端过滤。
class ModelScopeApi {
  ModelScopeApi(this._dio);

  final Dio _dio;

  Future<List<UnifiedCard>> fetchModels({
    String search = '',
    String task = '',
    String sortBy = 'Default',
    int pageSize = 20,
    int pageNumber = 1,
  }) async {
    // 主用：PUT /api/v1/dolphin/models（Query/Task 服务端均忽略，搜索用 Name）
    try {
      final body = <String, dynamic>{
        'Column': 'Model',
        'PageSize': pageSize,
        'PageNumber': pageNumber,
        'SortBy': sortBy,
      };
      if (search.isNotEmpty) body['Name'] = search;
      final resp = await _dio.put('${Api.modelscope}/api/v1/dolphin/models',
          data: body);
      final d = resp.data;
      final model = (d is Map<String, dynamic> ? d['Data'] : null)?['Model'];
      final list = (model is Map<String, dynamic> ? model['Models'] : null) as List?;
      if (list != null) return list.cast<Map<String, dynamic>>().map(_toCard).toList();
    } on DioException catch (e) {
      if (e.response?.statusCode != null && e.response!.statusCode! < 500 &&
          e.response!.statusCode != 404 && e.response!.statusCode != 405) {
        rethrow; // 参数错误等不回落
      }
    }
    // 回落：PUT /api/v1/models（PascalCase body）
    final body = <String, dynamic>{
      'PageSize': pageSize,
      'PageNumber': pageNumber,
      'SortBy': sortBy,
      'Query': search,
    };
    final resp = await _dio.put('${Api.modelscope}/api/v1/models', data: body);
    final data = resp.data;
    final list = _extract(data) ?? const <Map<String, dynamic>>[];
    return list.map(_toCard).toList();
  }

  List<Map<String, dynamic>>? _extract(dynamic data) {
    if (data is Map<String, dynamic>) {
      final d = data['Data'] ?? data['data'];
      if (d is Map<String, dynamic>) {
        final models = d['Models'] ?? d['models'] ?? d['Model']?['Models'];
        if (models is List) return models.cast<Map<String, dynamic>>();
      }
    }
    return null;
  }

  UnifiedCard _toCard(Map<String, dynamic> m) {
    // 兼容 dolphin（Path/Name + Tasks[{Name}] + Tags[string]）
    // 与旧版 /api/v1/models（PascalCase）及 OpenAPI v1（snake_case）三种形态
    var path = (m['Path'] ?? m['path'] ?? m['Namespace'] ?? '').toString();
    var name = (m['Name'] ?? m['name'] ?? '').toString();
    final v1id = (m['id'] ?? '').toString();
    if (path.isEmpty && name.isEmpty && v1id.contains('/')) {
      final parts = v1id.split('/');
      path = parts.first;
      name = parts.skip(1).join('/');
    }
    final id = path.isNotEmpty ? '$path/$name' : (v1id.isNotEmpty ? v1id : name);

    // 标签：任务优先用接口自带中文名（ChineseName），其余标签走中文化映射，
    // 保证卡片上的标签与筛选面板的中文选项一一对应
    final tags = <String>[];
    final tasks = m['Tasks'] ?? m['tasks'];
    if (tasks is List) {
      for (final t in tasks.take(2)) {
        final text = t is Map
            ? (isEn
                ? ((t['Name'] ?? t['ChineseName'] ?? '').toString().trim())
                : ((t['ChineseName'] ?? '').toString().trim().isNotEmpty
                    ? t['ChineseName'].toString().trim()
                    : localizeTag((t['Name'] ?? '').toString())))
            : (isEn ? t.toString() : localizeTag(t.toString()));
        if (text.isNotEmpty && !tags.contains(text)) tags.add(text);
      }
    }
    final rawTags = m['Tags'] ?? m['tags'];
    if (rawTags is List) {
      for (final t in rawTags.take(8)) {
        final raw = t.toString();
        if (raw.isEmpty || raw.startsWith('license:')) continue;
        final s = isEn ? raw : localizeTag(raw);
        if (s.isEmpty || tags.contains(s)) continue;
        tags.add(s);
        if (tags.length >= 4) break;
      }
    }

    final downloads = (m['Downloads'] ?? m['downloads'] ?? 0);
    final stars = (m['Stars'] ?? m['stars'] ?? m['likes'] ?? 0);
    // 时间：dolphin 只给 Unix 秒（GmtModified 为 null），旧版给 ISO 字符串，
    // 统一交给 fmtDate 处理，避免把 1795774532 直接贴到卡片上
    final timeText = fmtDate(m['GmtModified'] ??
        m['LastModifiedTime'] ??
        m['GmtModifiedTime'] ??
        m['LastUpdatedTime'] ??
        m['CreatedTime'] ??
        m['last_modified']);
    // 体积：列表自带 StorageSize（字节）；部分条目为 0 表示未统计
    final storage = m['StorageSize'] ?? m['UsedStorage'] ?? m['Size'];
    // 展示名：组织账号优先用中文全名（官网卡片显示「通义实验室」而不是 iic）
    final org = m['Organization'];
    final orgFullName = org is Map
        ? (org['FullName'] ?? '').toString().trim()
        : '';
    return UnifiedCard(
      source: '魔搭',
      itemId: id,
      title: name,
      subtitle: id, // 全名（namespace/name）灰字副行
      author: path,
      authorLabel: orgFullName.isNotEmpty ? orgFullName : path,
      authorAvatar: _avatarOf(m),
      timeText: timeText,
      tags: tags,
      metrics: [
        ('download', fmtCount(downloads)),
        ('star', fmtCount(stars)),
        ('time', timeText),
      ],
      sizeText: fmtBytes(storage is num ? storage : null),
      paramsText: paramsFromName(name) ?? '',
      summary: m['Description']?.toString(),
      link: '${Api.modelscope}/models/$id',
      raw: m,
    );
  }

  /// 发布方头像：
  /// - 组织账号优先用 `Organization.Avatar`（真实的机构 logo）；
  /// - 条目自带的 `Avatar` 在多数情况下是平台默认占位图，直接使用会让所有
  ///   卡片显示同一张图（2026-11 实测：iic / OpenDataLab 等均为同一张默认图）；
  /// - 两者都拿不到（或个人号没有自定义头像）时返回 null，由卡片回退首字符头像。
  static const _defaultAvatarMarks = [
    'O1CN01yhHrHg1Pdl3UKPhGc', // 魔搭默认头像（88x88 占位图）
    'default_avatar',
    'defaultAvatar',
  ];

  String? _avatarOf(Map<String, dynamic> m) {
    String clean(dynamic v) => (v ?? '').toString().trim();
    var url = '';
    final org = m['Organization'];
    if (org is Map) {
      final id = org['Id'];
      final name = clean(org['Name']);
      if (id is num && id > 0 && name.isNotEmpty) {
        url = clean(org['Avatar']);
      }
    }
    if (url.isEmpty) url = clean(m['Avatar'] ?? m['avatar']);
    if (url.isEmpty) return null;
    for (final mark in _defaultAvatarMarks) {
      if (url.contains(mark)) return null;
    }
    return url;
  }
}
