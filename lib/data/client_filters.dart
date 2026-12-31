import 'unified_card.dart';

/// 客户端筛选（§4.5 参数透传语义不变）：
/// 魔搭的任务 / 格式 / 协议 / 结构 / 语种，以及 HF 的格式，官方列表接口都不接受
/// 这些参数（实测 dolphin 接口会忽略 Tasks 等字段，TotalCount 不变），
/// 只能拿到当前页数据后本地过滤。
///
/// 取值一律对齐各源官方筛选项的真实字段：
/// - task（任务分类）：魔搭 `Tasks[].Name`、HF `pipeline_tag` / tags；
/// - library（格式）：魔搭 `Libraries`、HF `library_name` / `library:` tags / 模型名；
/// - license（开源协议）：魔搭 `License`（官网同时存在 "Apache License 2.0" 与
///   "apache-2.0" 两种写法）、HF `cardData.license`；
/// - architecture（结构）：魔搭 `ModelType`、HF `config.model_type`；
/// - language（语种）：魔搭 `Language`、HF `cardData.language`。
///
/// 空值表示不启用该维度。
///
/// [orgByAuthor]：HF 侧「是否组织账号」的判定结果（由 OrgDirectory 预解析后传入）。
/// 未收录的命名空间视为「未知」——不会被当成个人，避免把组织模型误杀。
///
/// 多选字段（格式 / 协议 / 结构 / 语种 / 其他特性）的值以英文逗号拼接，
/// 同一字段内是「满足任一」（OR），不同字段之间是「同时满足」（AND）。
bool matchCardFilters(Map<String, String> filters, UnifiedCard card,
    {Map<String, bool> orgByAuthor = const {}}) {
  final task = _vals(filters['task']);
  final fmt = _vals(filters['library']);
  final lic = _vals(filters['license']);
  final arch = _vals(filters['architecture']);
  final lang = _vals(filters['language']);
  final other = _vals(filters['other']);
  final orgOnly = (filters['org'] ?? '').trim() == 'org';
  if (task.isEmpty &&
      fmt.isEmpty &&
      lic.isEmpty &&
      arch.isEmpty &&
      lang.isEmpty &&
      other.isEmpty &&
      !orgOnly) {
    return true;
  }
  final Map raw = card.raw;

  if (task.isNotEmpty && !task.any((v) => _hitTask(raw, v))) return false;
  if (fmt.isNotEmpty && !fmt.any((v) => _hitLibrary(raw, v))) return false;
  if (lic.isNotEmpty && !lic.any((v) => _hitLicense(raw, v))) return false;
  if (arch.isNotEmpty && !arch.any((v) => _hitArchitecture(raw, v))) {
    return false;
  }
  if (lang.isNotEmpty && !lang.any((v) => _hitLanguage(raw, v))) return false;
  if (other.isNotEmpty && !other.any((v) => _hitOther(raw, v))) return false;
  // 发布方：只排除「已确认是个人」的条目
  if (orgOnly && _orgVerdict(card, orgByAuthor) == false) return false;
  return true;
}

/// 字段取值 → 非空选项列表（多选字段为逗号拼接，单选 / 分组字段只有一项）
List<String> _vals(String? v) => (v ?? '')
    .split(',')
    .map((s) => s.trim())
    .where((s) => s.isNotEmpty)
    .toList();

/// 发布方归属：true=企业/组织，false=个人，null=未知（保留，不误杀）
bool? _orgVerdict(UnifiedCard card, Map<String, bool> orgByAuthor) {
  final raw = card.raw;
  // 魔搭：条目自带 Organization（个人账号是空壳：Id=0、Name 为空）
  if (raw.containsKey('Organization')) {
    final o = raw['Organization'];
    if (o is! Map) return false;
    final id = o['Id'];
    final name = (o['Name'] ?? '').toString();
    return (id is num && id > 0) && name.isNotEmpty;
  }
  // HF：查 OrgDirectory 预解析结果
  return orgByAuthor[card.author];
}

/// 其他特性（HF other 类标签：moe / merge / 4-bit / custom_code …）
bool _hitOther(Map raw, String want) =>
    _pool(raw, const ['Tags', 'tags']).any((c) => _eq(c, want));


// ---------- 归一化 ----------

/// 归一化键：小写 → 去掉「license」措辞 → 只保留字母数字点与汉字。
/// 于是 "Apache License 2.0" 与 "apache-2.0" 归一到同一个键（apache2.0）。
String _key(String s) => s
    .toLowerCase()
    .replaceAll('license', '')
    .replaceAll(RegExp(r'[^a-z0-9.\u4e00-\u9fa5]'), '');

/// 严格相等（归一化后）
bool _eq(String a, String b) {
  final x = _key(a), y = _key(b);
  return x.isNotEmpty && y.isNotEmpty && x == y;
}

/// 宽松相等：额外容忍 transformers / transformer 这类单复数差异
bool _eqLoose(String a, String b) {
  final x = _key(a), y = _key(b);
  if (x.isEmpty || y.isEmpty) return false;
  return x == y || x.startsWith(y) || y.startsWith(x);
}

/// 去掉 tags 里的维度前缀（task: / library: / license: / language:）
String _stripPrefix(String s) =>
    s.replaceFirst(RegExp(r'^(task|library|license|language|dataset):'), '');

/// 递归摊平某个字段的取值：支持 string / list / map（取常见键名），
/// 兼容魔搭 PascalCase 与 HF snake_case 两种命名。
void _add(dynamic v, List<String> out) {
  if (v == null) return;
  if (v is List) {
    for (final e in v) {
      _add(e, out);
    }
    return;
  }
  if (v is Map) {
    for (final k in const [
      'Name', 'name', 'ChineseName', 'chinese_name',
      'model_type', 'architectures', 'Tags', 'tags',
      'license', 'License', 'language', 'languages', 'pipeline_tag',
    ]) {
      if (v.containsKey(k)) _add(v[k], out);
    }
    return;
  }
  final s = v.toString().trim();
  if (s.isNotEmpty) out.add(_stripPrefix(s));
}

/// 取若干字段的候选值集合
List<String> _pool(Map raw, List<String> keys) {
  final out = <String>[];
  for (final k in keys) {
    if (raw.containsKey(k)) _add(raw[k], out);
  }
  return out;
}

// ---------- 各维度判定 ----------

bool _hitTask(Map raw, String want) => _pool(
      raw,
      const ['Tasks', 'tasks', 'pipeline_tag', 'Tags', 'tags'],
    ).any((c) => _eq(c, want));

/// 格式 / 框架：只认结构化字段（Libraries / library_name / library: 标签），
/// 不再按模型名做子串匹配 —— 之前 `name.contains('lora')` 会把名字里带 lora
/// 的普通模型也算作 LoRA，是「筛选结果与实际不符」的主要来源之一。
bool _hitLibrary(Map raw, String want) {
  return _pool(
    raw,
    const ['Libraries', 'libraries', 'library_name', 'LibraryName',
        'Frameworks', 'frameworks', 'Tags', 'tags'],
  ).any((c) => _eqLoose(c, want));
}

/// 协议用宽松比较：官网同一协议存在 cc-by-nc-nd / cc-by-nc-nd-4.0 等写法
bool _hitLicense(Map raw, String want) => _pool(
      raw,
      const ['License', 'license', 'LicenseName', 'license_name', 'Tags', 'tags'],
    ).any((c) => _eqLoose(c, want));

bool _hitArchitecture(Map raw, String want) => _pool(
      raw,
      const ['ModelType', 'model_type', 'Architectures', 'architectures', 'config'],
    ).any((c) => _eq(c, want));

/// 语种别名：官网同一语言存在 zh / cn / chinese 等不同写法
const Map<String, List<String>> _languageAlias = {
  'zh': ['zh', 'cn', 'zho', 'chinese', '中文', '中文简体'],
  'en': ['en', 'eng', 'english', '英文'],
  'ja': ['ja', 'jp', 'jpn', 'japanese', '日语', '日文'],
  'ko': ['ko', 'kr', 'kor', 'korean', '韩语', '韩文'],
  'ru': ['ru', 'rus', 'russian', '俄语'],
  'de': ['de', 'deu', 'ger', 'german', '德语'],
  'fr': ['fr', 'fra', 'fre', 'french', '法语'],
  'es': ['es', 'spa', 'spanish', '西班牙语'],
  'it': ['it', 'ita', 'italian', '意大利语'],
  'pt': ['pt', 'por', 'portuguese', '葡萄牙语'],
  'ar': ['ar', 'ara', 'arabic', '阿拉伯语'],
  'hi': ['hi', 'hin', 'hindi', '印地语'],
  'multilingual': ['multilingual', 'multilingualism', 'multi-language', '多语言'],
  'code': ['code', '代码'],
};

bool _hitLanguage(Map raw, String want) {
  final w = want.toLowerCase();
  final allowed = <String>{w, ...?_languageAlias[w]};
  // HF 的 `full=false` 响应里没有 language 字段，语种只体现在 tags（如 zh / en）；
  // 之前只查 Language 字段，选语种后 HF 结果会被全部过滤掉 —— 这也是
  // 「筛选结果与实际不符」的一个来源。
  final cands = _pool(
    raw,
    const [
      'Language', 'language', 'languages', 'Languages',
      'Tags', 'tags', 'cardData',
    ],
  );
  for (final c in cands) {
    final k = c.toLowerCase().trim();
    if (allowed.contains(k)) return true;
    // zh-CN / en_US 这类带地区的写法，按主语言判定
    final base = k.split(RegExp(r'[-_]')).first;
    if (base != k && allowed.contains(base)) return true;
  }
  return false;
}
