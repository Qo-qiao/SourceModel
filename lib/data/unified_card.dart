
export 'api_hf.dart' show HfApi;
export 'api_modelscope.dart' show ModelScopeApi;

/// 统一卡片模型：仅承载展示字段，不加工内容（PLAN §4.5/§10.1）
/// 筛选与排序语义不参与归一化——各源参数原样透传。
class UnifiedCard {
  final String source; // 魔搭 / HF
  final String itemId;
  final String title;
  final String subtitle;
  final String author; // 作者/组织标识（用于筛选、头像等逻辑键）
  /// 展示用作者名：魔搭优先使用组织中文全名（Organization.FullName），
  /// 为空时回退 [author]。不能把中文名直接写进 [author]，否则会破坏
  /// 按命名空间做的组织筛选与头像查找。
  final String authorLabel;
  final String? authorAvatar; // 作者头像 URL（无则显示首字符圆形头像）
  final String timeText; // 发布/更新时间（yyyy-MM-dd）
  final String? imageUrl;
  final double? aspectRatio; // 原始宽高比（占位用，PLAN §10.1）
  final List<String> tags;
  final List<(String, String)> metrics; // (图标语义, 值)
  final String? summary;
  final String? link;
  final Map<String, dynamic> raw;

  /// 体积（如 `14.2 GB`）与参数量（如 `7B`）：用于卡片右上角与详情页。
  /// 拿不到时为空串，卡片不显示占位。
  final String sizeText;
  final String paramsText;

  UnifiedCard({
    required this.source,
    required this.itemId,
    required this.title,
    this.subtitle = '',
    this.author = '',
    this.authorLabel = '',
    this.authorAvatar,
    this.timeText = '',
    this.imageUrl,
    this.aspectRatio,
    this.tags = const [],
    this.metrics = const [],
    this.summary,
    this.link,
    this.raw = const {},
    this.sizeText = '',
    this.paramsText = '',
  });
}
