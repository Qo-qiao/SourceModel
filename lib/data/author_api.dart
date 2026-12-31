import 'dart:convert';

import 'package:dio/dio.dart';

import '../core/constants.dart';
import '../core/format.dart';
import '../core/i18n.dart';

/// 作者（用户/组织）主页数据层。
///
/// · HF：`/api/models?author=`、`/api/datasets?author=`、`/api/collections?owner=`；
///   官方线路不可达自动切 hf-mirror（同一接口，仅换 baseURL）。
/// · 魔搭：模型走旧版 `PUT /api/v1/models` 的 `Path` 参数（服务端按命名空间过滤，
///   实测 2026-11 可返回该组织全部模型与 TotalCount；dolphin 的 `Name` 搜索只按
///   模型名模糊匹配，会把组织主页的 25 个模型缩成 3 个）；
///   数据集 `GET /api/v1/datasets?Owner=`；
///   合集 `PUT /api/v1/dolphin/collections` 的 `Query` 关键词后按 Owner 本地过滤。
///
/// 关注动作两边都无公开免登录接口：统一引导原站（App 已移除账号登录）。
class AuthorCounts {
  int models = 0;
  int datasets = 0;
  int collections = 0; // 魔搭 / HF 均支持
}

class AuthorCollection {
  final String slug; // HF：owner/xxx-slug；魔搭：Path 或 Name
  final String title;
  final String? description;
  final int itemCount;
  final String link;

  AuthorCollection(this.slug, this.title, this.description, this.itemCount,
      this.link);
}

class AuthorModelItem {
  final String path; // owner（规范化大小写）
  final String name;
  final String title; // 显示名（中文优先）
  final String? downloads;
  final String? likes;
  final String sizeText; // 体积，如 14.2 GB（无则空串）
  final String paramsText; // 参数量，如 7B（无则空串）

  // 排序用的原始值（展示文本是「1.2万」这类格式化串，不能直接比较大小）
  final num downloadsCount;
  final num likesCount;
  final DateTime? updatedAt;

  AuthorModelItem(this.path, this.name, this.title, this.downloads, this.likes,
      {this.sizeText = '',
      this.paramsText = '',
      this.downloadsCount = 0,
      this.likesCount = 0,
      this.updatedAt});
}

class AuthorDatasetItem {
  final String namespace;
  final String name;
  final String title;

  AuthorDatasetItem(this.namespace, this.name, this.title);
}

/// 一次加载的结果：数量 + 三类条目 + 组织信息（魔搭）
class AuthorBundle {
  final AuthorCounts counts;
  final List<AuthorModelItem> models;
  final List<AuthorDatasetItem> datasets;
  final List<AuthorCollection> collections;
  final Map<String, dynamic>? org;

  AuthorBundle({
    required this.counts,
    this.models = const [],
    this.datasets = const [],
    this.collections = const [],
    this.org,
  });
}

class AuthorApi {
  AuthorApi(this._hfDio, this._msDio);

  final Dio _hfDio;
  final Dio _msDio;

  // ---------- HF ----------

  /// HF 通用 GET：失败时按网络类错误切备用线路。
  /// 注意返回类型必须是 dynamic —— 这些接口有的返回 List（列表）有的返回 Map，
  /// 之前固定成 `Map<String, dynamic>` 会在列表响应上直接抛
  /// `type 'List<dynamic>' is not a subtype of type 'FutureOr<Map<String, dynamic>>?'`。
  Future<dynamic> _hfGet(String path, [Map<String, dynamic>? query]) async {
    Future<dynamic> call(String base) async {
      final resp = await _hfDio.get('$base$path',
          queryParameters: query,
          options: Options(responseType: ResponseType.json));
      return resp.data;
    }

    try {
      return await call(Api.hfBase);
    } on DioException catch (e) {
      if (Api.hfMirrorPreferred) rethrow;
      if (e.type == DioExceptionType.connectionError ||
          e.type == DioExceptionType.connectionTimeout ||
          e.type == DioExceptionType.receiveTimeout) {
        final data = await call(Api.hfMirror);
        Api.hfAutoMirror = true;
        return data;
      }
      rethrow;
    }
  }

  /// HF 作者信息（fullname/avatar）：从合集 owner 对象取，没有则 null
  Future<Map<String, String>?> hfOwnerInfo(String owner) async {
    try {
      final j = await _hfGet('/api/collections', {'owner': owner, 'limit': 5});
      if (j is List && j.isNotEmpty) {
        for (final c in j) {
          final o = (c is Map) ? c['owner'] : null;
          if (o is Map) {
            return {
              'name': o['name']?.toString() ?? owner,
              'fullname': o['fullname']?.toString() ?? '',
              'avatar': o['avatarUrl']?.toString() ?? '',
            };
          }
        }
      }
    } catch (_) {/* 信息获取失败不阻塞主页 */}
    return null;
  }

  Future<List<AuthorModelItem>> hfModels(String owner,
      {int limit = 1000}) async {
    final j = await _hfGet('/api/models',
        {'author': owner, 'limit': limit, 'sort': 'downloads', 'direction': '-1'});
    if (j is! List) return const [];
    return j.whereType<Map>().map<AuthorModelItem>((m) {
      final id = (m['modelId'] ?? m['id'] ?? '').toString();
      final name = id.contains('/') ? id.split('/').last : id;
      final dl = m['downloads'];
      final lk = m['likes'];
      return AuthorModelItem(
        id.contains('/') ? id.split('/').first : owner,
        name,
        name,
        dl is num ? fmtCount(dl) : null,
        lk is num ? fmtCount(lk) : null,
        paramsText: paramsFromName(name) ?? '',
        downloadsCount: dl is num ? dl : 0,
        likesCount: lk is num ? lk : 0,
        updatedAt: parseTime(m['lastModified']),
      );
    }).toList();
  }

  Future<List<AuthorDatasetItem>> hfDatasets(String owner,
      {int limit = 1000}) async {
    final j = await _hfGet('/api/datasets', {'author': owner, 'limit': limit});
    if (j is! List) return const [];
    return j.whereType<Map>().map<AuthorDatasetItem>((m) {
      final id = (m['id'] ?? '').toString();
      final name = id.contains('/') ? id.split('/').last : id;
      return AuthorDatasetItem(
        id.contains('/') ? id.split('/').first : owner,
        name,
        name,
      );
    }).toList();
  }

  Future<List<AuthorCollection>> hfCollections(String owner,
      {int limit = 1000}) async {
    final j = await _hfGet(
        '/api/collections', {'owner': owner, 'limit': limit, 'full': 'true'});
    if (j is! List) return const [];
    final out = <AuthorCollection>[];
    for (final c in j.whereType<Map>()) {
      final slug = (c['slug'] ?? '').toString();
      final items = c['items'];
      out.add(AuthorCollection(
        slug,
        (c['title'] ?? '').toString(),
        (c['description'] ?? '').toString(),
        items is List ? items.length : 0,
        '${Api.hfPrimary}/collections/$slug',
      ));
    }
    return out;
  }

  // ---------- 魔搭 ----------

  /// 组织/用户名下的全部模型（服务端按 Path 过滤，带 TotalCount）
  Future<(List<Map<String, dynamic>>, int)> _msModelsOfPage(String owner,
      {int pageSize = 100, int pageNumber = 1}) async {
    final resp = await _msDio.put('${Api.modelscope}/api/v1/models',
        data: {
          'PageSize': pageSize,
          'PageNumber': pageNumber,
          'SortBy': 'Default',
          'Path': owner,
        });
    final d = resp.data is Map ? resp.data['Data'] : null;
    final list = (d is Map) ? d['Models'] : null;
    final total = (d is Map && d['TotalCount'] is num)
        ? (d['TotalCount'] as num).toInt()
        : 0;
    final items = list is List
        ? list
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            // Path 过滤分页溢出时接口会返回 [null]/空对象，过滤掉避免出现空白行
            .where((e) => (e['Name'] ?? '').toString().isNotEmpty)
            .toList()
        : <Map<String, dynamic>>[];
    return (items, total);
  }

  /// 兜底：旧接口 Path 过滤失效时用 dolphin 的 Name 搜索 + 客户端按 Path 过滤
  Future<(List<Map<String, dynamic>>, int)> _msModelsByName(String owner) async {
    final resp = await _msDio.put('${Api.modelscope}/api/v1/dolphin/models',
        data: {
          'Column': 'Model',
          'PageSize': 100,
          'PageNumber': 1,
          'SortBy': 'GmtModified',
          'Name': owner,
        });
    final d = resp.data is Map ? resp.data['Data'] : null;
    final m = (d is Map) ? d['Model'] : null;
    final list = (m is Map) ? m['Models'] : null;
    final low = owner.toLowerCase();
    final items = list is List
        ? list
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .where((e) => (e['Path'] ?? '').toString().toLowerCase() == low)
            .toList()
        : <Map<String, dynamic>>[];
    return (items, items.length);
  }

  Future<List<AuthorDatasetItem>> msDatasets(String owner,
      {int limit = 100}) async {
    final resp = await _msDio.get('${Api.modelscope}/api/v1/datasets',
        queryParameters: {
          'Owner': owner,
          'PageSize': limit,
          'PageNumber': 1,
        });
    final list = (resp.data is Map) ? resp.data['Data'] : null;
    if (list is! List) return const [];
    return list.whereType<Map>().map<AuthorDatasetItem>((x) {
      final cn = (x['ChineseName'] ?? '').toString();
      final name = (x['Name'] ?? '').toString();
      return AuthorDatasetItem(
        (x['Namespace'] ?? owner).toString(),
        name,
        cn.isNotEmpty ? cn : name,
      );
    }).toList();
  }

  /// 魔搭合集：dolphin 合集接口只支持关键词（Query），拿回后按 Owner 过滤
  Future<List<AuthorCollection>> msCollections(String owner,
      {int pageSize = 100}) async {
    final resp = await _msDio.put(
        '${Api.modelscope}/api/v1/dolphin/collections',
        data: {'PageSize': pageSize, 'PageNumber': 1, 'Query': owner});
    final d = resp.data is Map ? resp.data['Data'] : null;
    final list = (d is Map) ? d['CollectionList'] : null;
    if (list is! List) return const [];
    final low = owner.toLowerCase();
    final out = <AuthorCollection>[];
    for (final c in list.whereType<Map>()) {
      if ((c['Owner'] ?? '').toString().toLowerCase() != low) continue;
      final path = (c['Path'] ?? '').toString();
      final name = (c['Name'] ?? '').toString();
      if (name.isEmpty) continue;
      out.add(AuthorCollection(
        path.isNotEmpty ? path : name,
        name,
        (c['Description'] ?? '').toString(),
        (c['ElementCount'] is num) ? (c['ElementCount'] as num).toInt() : 0,
        '${Api.modelscope}/collections/${path.isNotEmpty ? path : name}',
      ));
    }
    return out;
  }

  /// 组织信息（全名 / 头像 / 关注者 / 成员 / 简介 / 官网）
  Future<Map<String, dynamic>?> _msOrg(String owner) async {
    try {
      final (items, _) = await _msModelsOfPage(owner, pageSize: 1);
      final org = items.isNotEmpty ? items.first['Organization'] : null;
      if (org is Map) return Map<String, dynamic>.from(org);
    } catch (_) {}
    try {
      final resp = await _msDio.get('${Api.modelscope}/api/v1/datasets',
          queryParameters: {'Owner': owner, 'PageSize': 1, 'PageNumber': 1});
      final list = (resp.data is Map) ? resp.data['Data'] : null;
      if (list is List && list.isNotEmpty && list.first is Map) {
        final org = (list.first as Map)['Organization'];
        if (org is Map) return Map<String, dynamic>.from(org);
      }
    } catch (_) {}
    return null;
  }

  // ---------- 统一入口 ----------

  /// 作者主页一次加载：数量 + 列表 + 合集（HF 三段并发、魔搭串行降风险）。
  /// 单段失败不影响其它段（返回空列表），只有「全部失败」才向上抛错。
  Future<AuthorBundle> bundle(Source source, String owner) async {
    final counts = AuthorCounts();
    if (source == Source.hf) {
      final results = await Future.wait<Object>([
        _guard(() => hfModels(owner)),
        _guard(() => hfDatasets(owner)),
        _guard(() => hfCollections(owner)),
      ]);
      final models = results[0] as List<AuthorModelItem>;
      final datasets = results[1] as List<AuthorDatasetItem>;
      final collections = results[2] as List<AuthorCollection>;
      if (models.isEmpty && datasets.isEmpty && collections.isEmpty) {
        // 三段都空：可能是网络整体不可用，交给调用方显示重试
        throw Exception(
            tr('作者信息加载失败，请检查网络后重试', 'Failed to load author info. Check your network and retry.'));
      }
      counts
        ..models = models.length
        ..datasets = datasets.length
        ..collections = collections.length;
      return AuthorBundle(
        counts: counts,
        models: models,
        datasets: datasets,
        collections: collections,
      );
    }

    // 魔搭：始终用 PageSize=100 从第 1 页重新拉全，避免首次请求
    // （例如详情页作者卡片只取 1 条计数）复用到列表时只显示 1 项。
    // 同时不盲信 TotalCount：服务端分页大小被裁剪时也能继续翻页。
    const pageSize = 100;
    final modelsRaw = <Map<String, dynamic>>[];
    final seen = <String>{};
    var total = 0;
    var page = 1;
    while (page <= 30) {
      final (batch, t) =
          await _msModelsOfPage(owner, pageSize: pageSize, pageNumber: page);
      if (page == 1) total = t;
      if (batch.isEmpty) break;
      var added = 0;
      for (final m in batch) {
        final key = '${m['Path']}/${m['Name']}';
        if (seen.add(key)) {
          modelsRaw.add(m);
          added++;
        }
      }
      if (added == 0) break;
      page++;
      if (total > 0) {
        if (modelsRaw.length >= total) break;
      } else if (batch.length < pageSize) {
        break;
      }
    }
    if (modelsRaw.isEmpty) {
      final fallback = await _msModelsByName(owner);
      modelsRaw.addAll(fallback.$1);
      total = fallback.$2;
    }
    final models = modelsRaw.map<AuthorModelItem>((x) {
      final name = (x['Name'] ?? '').toString();
      final cn = (x['ChineseName'] ?? '').toString();
      final dl = x['Downloads'];
      final st = x['Stars'] ?? x['Likes'];
      final storage = x['StorageSize'];
      return AuthorModelItem(
        (x['Path'] ?? owner).toString(),
        name,
        cn.isNotEmpty ? cn : name,
        dl is num ? fmtCount(dl) : null,
        st is num ? fmtCount(st) : null,
        sizeText: storage is num ? fmtBytes(storage) : '',
        paramsText: paramsFromName(name) ?? '',
        downloadsCount: dl is num ? dl : 0,
        likesCount: st is num ? st : 0,
        updatedAt: parseTime(x['GmtModified'] ??
            x['LastUpdatedTime'] ??
            x['GmtModifiedTime'] ??
            x['CreatedTime']),
      );
    }).toList();

    final datasets = await _guard(() => msDatasets(owner));
    final collections = await _guard(() => msCollections(owner));
    counts
      ..models = total > models.length ? total : models.length
      ..datasets = datasets.length
      ..collections = collections.length;
    Map<String, dynamic>? org;
    final rawOrg = modelsRaw.isNotEmpty ? modelsRaw.first['Organization'] : null;
    if (rawOrg is Map) org = Map<String, dynamic>.from(rawOrg);
    return AuthorBundle(
      counts: counts,
      models: models,
      datasets: datasets,
      collections: collections,
      org: org ?? await _msOrg(owner),
    );
  }

  /// 单段失败降级为空列表，不影响整页
  Future<List<T>> _guard<T>(Future<List<T>> Function() run) async {
    try {
      return await run();
    } catch (_) {
      return <T>[];
    }
  }

  /// 只要数量（详情页作者卡片用，代价小）
  Future<AuthorCounts> counts(Source source, String owner) async {
    final c = AuthorCounts();
    if (source == Source.hf) {
      try {
        c.models = await _hfCount('/api/models', {'author': owner});
        c.datasets = await _hfCount('/api/datasets', {'author': owner});
        c.collections = await _hfCount('/api/collections', {'owner': owner});
      } catch (_) {/* 数量拿不到不影响主流程 */}
      return c;
    }
    try {
      final (_, total) = await _msModelsOfPage(owner, pageSize: 1);
      c.models = total;
      final resp = await _msDio.get('${Api.modelscope}/api/v1/datasets',
          queryParameters: {'Owner': owner, 'PageSize': 1, 'PageNumber': 1});
      final t = (resp.data is Map) ? resp.data['TotalCount'] : null;
      c.datasets = t is num ? t.toInt() : 0;
      c.collections = (await msCollections(owner)).length;
    } catch (_) {}
    return c;
  }

  /// HF 轻量计数：列表接口不返回总数，取上限 100 条统计（超过即显示 100+）
  Future<int> _hfCount(String path, Map<String, dynamic> query) async {
    final j = await _hfGet(path, {...query, 'limit': 100});
    return j is List ? j.length : 0;
  }
}

/// 魔搭组织简介是富文本编辑器 JSON，递归提取纯文本和链接文本
String parseOrgDescription(dynamic desc) {
  if (desc == null) return '';
  final raw = desc.toString().trim();
  if (raw.isEmpty) return '';
  if (!raw.startsWith('[') && !raw.startsWith('{')) return raw;
  try {
    final buf = StringBuffer();
    void walk(dynamic node) {
      if (node is List) {
        if (node.isEmpty) return;
        final tag = node[0]?.toString();
        if (tag == 'p') {
          for (final c in node.skip(2)) {
            walk(c);
          }
          buf.write('\n');
          return;
        }
        if (tag == 'a' && node.length > 1 && node[1] is Map) {
          for (final c in node.skip(2)) {
            walk(c);
          }
          return;
        }
        if (tag == 'span' && node.length > 1 && node[1] is Map) {
          final attrs = node[1] as Map;
          if (attrs['data-type'] == 'leaf' && node.length > 2) {
            buf.write(node[2]?.toString() ?? '');
          } else {
            for (final c in node.skip(2)) {
              walk(c);
            }
          }
          return;
        }
        for (final c in node.skip(1)) {
          walk(c);
        }
      }
    }

    walk(jsonDecode(raw));
    return buf.toString().replaceAll(RegExp(r'\n{2,}'), '\n').trim();
  } catch (_) {
    return raw;
  }
}
