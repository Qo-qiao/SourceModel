import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../core/constants.dart';
import '../../core/i18n.dart';

/// 筛选项定义（PLAN §4.9）：当前源的原生筛选项 + 排序；
/// 参数透传（§4.5），应用后原地刷新并回顶。
/// 由浏览页以侧边抽屉（参考抖音侧边栏样式）承载。

/// 筛选面板顶部的类别划分（参考 HF 模型页侧栏：Main / Tasks / Libraries …）
enum FilterSection { main, task, library, language, license, other }

extension FilterSectionLabel on FilterSection {
  String get label => switch (this) {
        FilterSection.main => tr('主要', 'Main'),
        FilterSection.task => tr('任务', 'Tasks'),
        FilterSection.library => tr('格式', 'Formats'),
        FilterSection.language => tr('语种', 'Languages'),
        FilterSection.license => tr('协议', 'Licenses'),
        FilterSection.other => tr('其他', 'Other'),
      };
}

/// 字段 → 类别（未显式指定时按 key 推断）
FilterSection sectionOfKey(String key) => switch (key) {
      'org' => FilterSection.main,
      'task' || 'pipeline_tag' => FilterSection.task,
      'library' => FilterSection.library,
      'language' => FilterSection.language,
      'license' => FilterSection.license,
      _ => FilterSection.other,
    };

/// 当前源下的筛选项（底部面板与侧边抽屉共用）
List<FilterField> buildFilterFields({
  required Source source,
  List<String> hotSearches = const [],
}) {
  final fields = _buildFilterFieldsZh(source: source, hotSearches: hotSearches);
  if (!isEn) return fields;
  return fields.map(_translateField).toList();
}

/// 英文界面：字段名 / 分组名 / 选项文案 / 说明统一经词典翻译，取值 key 不变
FilterField _translateField(FilterField f) {
  String x(String zh) => _enFilterLabels[zh] ?? zh;
  final groups = f.groups
      .map((g) => (x(g.$1), g.$2.map((o) => (o.$1, x(o.$2))).toList()))
      .toList();
  final options = f.options.map((o) => (o.$1, x(o.$2))).toList();
  final note = f.note.isEmpty ? '' : x(f.note);
  final label = x(f.label);
  final hint = f.hint.isEmpty ? '' : x(f.hint);
  if (f.isSelect) {
    return FilterField.select(f.key, label, options,
        note: note, section: f.section);
  }
  if (f.isMulti) {
    return FilterField.multi(f.key, label, options,
        note: note, section: f.section);
  }
  if (f.isGrouped) {
    return FilterField.grouped(f.key, label, groups,
        note: note, section: f.section);
  }
  return FilterField.text(f.key, label, hint, note: note, section: f.section);
}

List<FilterField> _buildFilterFieldsZh({
  required Source source,
  List<String> hotSearches = const [],
}) {
  FilterField select(String key, String label, List<(String, String)> options,
          {String note = ''}) =>
      FilterField.select(key, label, options, note: note);
  FilterField grouped(String key, String label,
          List<(String, List<(String, String)>)> groups,
          {String note = ''}) =>
      FilterField.grouped(key, label, groups, note: note);
  // 多选字段：不选 = 全部，因此不需要「全部」选项
  FilterField multi(String key, String label, List<(String, String)> options,
          {String note = ''}) =>
      FilterField.multi(key, label, options, note: note);

  /// 发布方：只显示企业 / 组织账号发布的模型（个人发布不显示）
  final orgField = select('org', '发布方', const [
    ('', '全部'), ('org', '仅企业 / 组织'),
  ], note: '选「仅企业 / 组织」后，只显示企业或组织账号发布的模型，个人发布的不显示');

  if (source == Source.hf) {
    return [
      // 任务分类：按模态分组，取值即 HF 官方 pipeline_tag（52 个，一个不漏）
      grouped('pipeline_tag', '任务分类', [
        ('多模态', const [
          ('', '全部'),
          ('image-text-to-text', '图文对话'),
          ('image-text-to-image', '图文生图'),
          ('image-text-to-video', '图文生视频'),
          ('audio-text-to-text', '语音文本对话'),
          ('visual-question-answering', '视觉问答'),
          ('document-question-answering', '文档问答'),
          ('video-text-to-text', '视频文本对话'),
          ('visual-document-retrieval', '视觉文档检索'),
          ('any-to-any', '任意转换'),
        ]),
        ('计算机视觉', const [
          ('image-classification', '图像分类'),
          ('object-detection', '目标检测'),
          ('image-segmentation', '图像分割'),
          ('depth-estimation', '深度估计'),
          ('text-to-image', '文生图'),
          ('image-to-text', '图生文'),
          ('image-to-image', '图生图'),
          ('image-to-video', '图生视频'),
          ('video-to-video', '视频转视频'),
          ('unconditional-image-generation', '无条件图像生成'),
          ('video-classification', '视频分类'),
          ('text-to-video', '视频生成'),
          ('zero-shot-image-classification', '零样本图像分类'),
          ('mask-generation', '掩码生成'),
          ('zero-shot-object-detection', '零样本目标检测'),
          ('text-to-3d', '文生 3D'),
          ('image-to-3d', '图生 3D'),
          ('image-feature-extraction', '图像特征提取'),
          ('keypoint-detection', '关键点检测'),
        ]),
        ('自然语言处理', const [
          ('text-generation', '文本生成'),
          ('text-classification', '文本分类'),
          ('token-classification', '序列标注'),
          ('question-answering', '问答'),
          ('table-question-answering', '表格问答'),
          ('zero-shot-classification', '零样本分类'),
          ('translation', '翻译'),
          ('summarization', '摘要'),
          ('feature-extraction', '特征提取'),
          ('fill-mask', '完形填空'),
          ('sentence-similarity', '句子相似度'),
          ('text-ranking', '文本排序'),
        ]),
        ('语音', const [
          ('text-to-speech', '语音合成'),
          ('text-to-audio', '文生音频'),
          ('automatic-speech-recognition', '语音识别'),
          ('audio-classification', '音频分类'),
          ('audio-to-audio', '音频转换'),
          ('voice-activity-detection', '语音端点检测'),
        ]),
        ('表格 / 强化学习', const [
          ('tabular-classification', '表格分类'),
          ('tabular-regression', '表格回归'),
          ('reinforcement-learning', '强化学习'),
          ('robotics', '机器人'),
        ]),
        ('其他', const [
          ('time-series-forecasting', '时序预测'),
          ('graph-ml', '图机器学习'),
        ]),
      ]),
      // 模型格式 / 框架：HF 官方 library 标签（可多选，命中任一即保留）
      multi('library', '模型格式 / 框架', const [
        ('pytorch', 'PyTorch'), ('tf', 'TensorFlow'), ('jax', 'JAX'),
        ('safetensors', 'Safetensors'), ('transformers', 'Transformers'),
        ('peft', 'PEFT'), ('gguf', 'GGUF'), ('tensorboard', 'TensorBoard'),
        ('diffusers', 'Diffusers'), ('onnx', 'ONNX'), ('mlx', 'MLX'),
        ('stable-baselines3', 'stable-baselines3'),
        ('sentence-transformers', 'sentence-transformers'), ('keras', 'Keras'),
        ('openvino', 'OpenVINO'), ('timm', 'timm'), ('coreml', 'Core ML'),
        ('spacy', 'spaCy'), ('fasttext', 'fastText'),
        ('paddlepaddle', 'PaddlePaddle'), ('fairseq', 'Fairseq'),
        ('asteroid', 'Asteroid'), ('espnet', 'ESPnet'),
        ('transformers.js', 'Transformers.js'),
        ('adapter-transformers', 'Adapters'), ('sklearn', 'Scikit-learn'),
        ('flair', 'Flair'), ('fastai', 'fastai'),
      ]),
      // 开源协议：HF 官方 license 标签（可多选）
      multi('license', '开源协议', const [
        ('apache-2.0', 'apache-2.0'), ('mit', 'mit'),
        ('other', 'other'), ('openrail', 'openrail'),
        ('creativeml-openrail-m', 'creativeml-openrail-m'),
        ('cc-by-nc-4.0', 'cc-by-nc-4.0'), ('openrail++', 'openrail++'),
        ('cc-by-4.0', 'cc-by-4.0'), ('gemma', 'gemma'), ('llama2', 'llama2'),
        ('llama3', 'llama3'), ('llama3.1', 'llama3.1'),
        ('llama3.2', 'llama3.2'), ('llama3.3', 'llama3.3'),
        ('cc-by-nc-sa-4.0', 'cc-by-nc-sa-4.0'),
        ('bsd-3-clause', 'bsd-3-clause'), ('cc-by-sa-4.0', 'cc-by-sa-4.0'),
        ('afl-3.0', 'afl-3.0'), ('gpl-3.0', 'gpl-3.0'),
        ('agpl-3.0', 'agpl-3.0'),
      ]),
      // 其他特性：HF 官方 other 类标签（可多选）
      multi('other', '其他特性', const [
        ('moe', 'MoE 混合专家'), ('merge', '合并模型'),
        ('4-bit', '4-bit 量化'), ('8-bit', '8-bit 量化'),
        ('custom_code', '自定义代码'), ('eval-results', '评测结果'),
        ('co2_eq_emissions', '碳排放数据'), ('decision-model', '决策模型'),
      ]),
      // 语种：HF 官方 language 标签（全量 5000+，此处取常用；可多选）
      multi('language', '语种', const [
        ('zh', '中文'), ('en', '英文'), ('ja', '日语'),
        ('ko', '韩语'), ('ru', '俄语'), ('de', '德语'), ('fr', '法语'),
        ('es', '西班牙语'), ('pt', '葡萄牙语'), ('it', '意大利语'),
        ('ar', '阿拉伯语'), ('hi', '印地语'), ('th', '泰语'),
        ('vi', '越南语'), ('pl', '波兰语'), ('nl', '荷兰语'),
        ('id', '印尼语'), ('tr', '土耳其语'), ('uk', '乌克兰语'),
        ('multilingual', '多语言'),
      ]),
      orgField,
    ];
  }

  // 魔搭：任务/格式/协议/结构/语种服务端均不支持（dolphin 接口忽略这些参数），
  // 由列表页客户端过滤（§4.5 参数透传语义不变）。
  // 选项值一律取魔搭官网筛选项的真实取值（GET /openapi/v1/models/options 与
  // Tasks[].Name / Libraries / License / ModelType / Language 对齐）。
  return [
    grouped('task', '任务分类', const [
      ('多模态', [
        ('', '全部'),
        ('image-text-to-text', '视觉多模态理解'),
        ('text-to-image-synthesis', '文本生成图片'),
        ('image-captioning', '图像描述'),
        ('text-to-video-synthesis', '文本生成视频'),
        ('text-to-audio-synthesis', '文本生成音频'),
        ('video-captioning', '视频描述'),
        ('visual-grounding', '视觉定位'),
        ('multi-modal-embedding', '多模态表征'),
        ('visual-question-answering', '视觉问答'),
        ('video-question-answering', '视频问答'),
        ('image-text-retrieval', '图文检索'),
        ('visual-entailment', '视觉蕴含'),
        ('generative-multi-modal-embedding', '生成式多模态表征'),
        ('multi-modal-similarity', '多模态相似度'),
        ('document-understanding', '文档理解'),
        ('video-temporal-grounding', '视频时序定位'),
        ('efficient-diffusion-tuning', '生成模型调优'),
        ('multimodal-dialogue', '多模态对话'),
        ('image-to-video', '图片生成视频'),
        ('any-to-any', '统一多模态'),
        ('image-to-image', '图片生成图片'),
      ]),
      ('自然语言处理', [
        ('text-generation', '文本生成'),
        ('text-classification', '文本分类'),
        ('word-segmentation', '分词'),
        ('named-entity-recognition', '命名实体识别'),
        ('translation', '翻译'),
        ('text-summarization', '文本摘要'),
        ('sentence-similarity', '句子相似度'),
        ('fill-mask', '预训练'),
        ('nli', '自然语言推理'),
        ('text-error-correction', '文本纠错'),
        ('sentence-embedding', '文本向量'),
        ('feature-extraction', '特征抽取'),
        ('sentiment-classification', '情感分析'),
        ('relation-extraction', '关系抽取'),
        ('zero-shot-classification', '零样本分类'),
        ('table-question-answering', '表格问答'),
        ('question-answering', '问答'),
        ('part-of-speech', '词性标注'),
        ('entity-typing', '实体分类'),
        ('token-classification', '序列标注'),
        ('task-oriented-conversation', '任务型对话'),
      ]),
      ('语音', [
        ('auto-speech-recognition', '语音识别'),
        ('text-to-speech', '语音合成'),
        ('keyword-spotting', '语音唤醒'),
        ('acoustic-noise-suppression', '语音降噪'),
        ('acoustic-echo-cancellation', '回声消除'),
        ('speech-separation', '语音分离'),
        ('audio-classification', '音频分类'),
        ('audio-generation', '音频生成'),
        ('speaker-verification', '说话人确认'),
        ('speaker-diarization', '说话人日志'),
        ('punctuation', '标点预测'),
        ('timestamp-prediction', '时间戳预测'),
        ('voice-activity-detection', '语音端点检测'),
        ('language-score-prediction', '困惑度计算'),
        ('speech-language-recognition', '语音语种识别'),
        ('audio-codec', '音频量化编码'),
        ('audio-visual-speech-recognition', '音视频语音识别'),
        ('emotion-recognition', '情绪识别'),
        ('inverse-text-processing', '逆文本正则化'),
      ]),
      ('计算机视觉', [
        ('vision-detection-tracking', '视觉检测跟踪'),
        ('ocr', '光学字符识别'),
        ('human-face-body', '人脸人体'),
        ('vision-classification', '视觉分类'),
        ('vision-editing', '视觉编辑'),
        ('vision-segmentation', '视觉分割'),
        ('vision-generation', '视觉生成'),
        ('vision-representation', '视觉表征'),
        ('vision-assessment', '视觉评价'),
        ('low-level-vision', '底层视觉'),
        ('3d-vision', '三维视觉'),
        ('foundation-model-application', '基础模型应用'),
      ]),
      ('科学计算', [
        ('protein-structure', '蛋白质结构生成'),
        ('Protein Function Annotation', '蛋白质功能预测'),
      ]),
    ]),
    multi('library', '模型格式 / 框架', const [
      ('gguf', 'GGUF'), ('safetensors', 'Safetensors'),
      ('lora', 'LoRA'), ('diffusers', 'Diffusers'), ('pytorch', 'PyTorch'),
      ('transformers', 'Transformers'), ('onnx', 'ONNX'),
      ('tensorflow', 'TensorFlow'), ('mlx', 'MLX'), ('openvino', 'OpenVINO'),
      ('llamafile', 'Llamafile'), ('xinference', 'XInference'),
      ('sentence-transformers', 'sentence-transformers'),
    ]),
    multi('license', '开源协议', const [
      ('apache-2.0', 'Apache License 2.0'), ('gpl-2.0', 'GPL-2.0'),
      ('lgpl-3.0', 'LGPL-3.0'), ('mit', 'MIT License'),
      ('lgpl-2.1', 'LGPL-2.1'), ('gpl-3.0', 'GPL-3.0'),
      ('afl-3.0', 'AFL-3.0'), ('ecl-2.0', 'ECL-2.0'),
      ('cc-by-4.0', 'CC-BY-4.0'),
      ('creativeml-openrail-m', 'creativeml-openrail-m'),
      ('cc-by-nc-nd', 'CC-BY-NC-ND'), ('agpl-3.0', 'agpl-3.0'),
      ('cc-by-nc-4.0', 'CC-BY-NC-4.0'), ('cc-by-nc-sa-4.0', 'CC-BY-NC-SA-4.0'),
      ('odc-by-1.0', 'ODC-BY-1.0'), ('cc-by-sa-4.0', 'CC-BY-SA-4.0'),
      ('cc0-1.0', 'CC0-1.0'), ('bsd-3-clause', 'BSD-3-Clause'),
      ('other', 'other'),
    ]),
    multi('architecture', '结构', const [
      ('qwen3', 'qwen3'), ('qwen2', 'qwen2'),
      ('qwen2_5_vl', 'qwen2_5_vl'), ('qwen2_vl', 'qwen2_vl'),
      ('qwen', 'qwen'), ('llama', 'llama'), ('deepseek_v3', 'deepseek_v3'),
      ('deepseek_v2', 'deepseek_v2'), ('chatglm', 'chatglm'),
      ('mistral', 'mistral'), ('internlm2', 'internlm2'),
      ('baichuan', 'baichuan'), ('bert', 'bert'), ('roberta', 'roberta'),
      ('t5', 't5'), ('whisper', 'whisper'), ('wav2vec2', 'wav2vec2'),
      ('vits', 'vits'),
    ]),
    multi('language', '语种', const [
      ('zh', '中文'), ('en', '英文'), ('ja', '日语'),
      ('ko', '韩语'), ('ru', '俄语'), ('de', '德语'), ('fr', '法语'),
      ('es', '西班牙语'), ('it', '意大利语'), ('pt', '葡萄牙语'),
      ('ar', '阿拉伯语'), ('hi', '印地语'), ('multilingual', '多语言'),
      ('code', '代码'),
    ]),
    orgField,
  ];
}

/// 筛选标题统一样式：字段名与分组小标题同为「主题色 + 半粗」，
/// 只靠字号/缩进区分层级（此前字段名是灰色，和其他分组标题不一致）
TextStyle filterSectionStyle(BuildContext context, {bool group = false}) {
  final th = Theme.of(context);
  return th.textTheme.bodySmall!.copyWith(
    color: th.colorScheme.primary,
    fontWeight: FontWeight.w600,
    fontSize: group ? 12 : 13,
    letterSpacing: 0.2,
  );
}

/// 紧凑筛选标签：缩小默认高度（shrinkWrap + 紧凑密度）
Widget compactChip(BuildContext context,
        {required Widget label,
        required bool selected,
        required ValueChanged<bool> onSelected,
        bool isFilter = false}) =>
    isFilter
        ? FilterChip(
            label: label,
            selected: selected,
            visualDensity: const VisualDensity(horizontal: -4, vertical: -4),
            materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
            onSelected: onSelected,
          )
        : ChoiceChip(
            label: label,
            selected: selected,
            visualDensity: const VisualDensity(horizontal: -4, vertical: -4),
            materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
            onSelected: onSelected,
          );

/// 筛选项渲染（分组 chips / 单选 chips / 多选 chips / 文本输入），面板与抽屉共用
class FilterFieldsView extends StatelessWidget {
  const FilterFieldsView({
    super.key,
    required this.fields,
    required this.values,
    required this.onChanged,
  });

  final List<FilterField> fields;
  final Map<String, String> values;
  final void Function(String key, String value) onChanged;

  @override
  Widget build(BuildContext context) {
    I18nScope.watch(context);
    return Column(
      children: [
        for (final f in fields) ...[
          Align(
            alignment: Alignment.centerLeft,
            child: Text(f.label, style: filterSectionStyle(context)),
          ),
          const SizedBox(height: 6),
          if (f.isGrouped)
            // 分组 chips：每组带小标题（HF 任务类型按模态划分）
            for (final (gName, opts) in f.groups) ...[
              if (gName.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 4, bottom: 2),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Text(gName,
                        style: filterSectionStyle(context, group: true)),
                  ),
                ),
              Wrap(
                spacing: 8, runSpacing: 6,
                children: opts.map((o) {
                  final active = (values[f.key] ?? '') == o.$1;
                  return compactChip(context,
                      label: Text(o.$2, style: const TextStyle(fontSize: 13)),
                      selected: active,
                      onSelected: (_) => onChanged(f.key, o.$1));
                }).toList(),
              ),
              const SizedBox(height: 4),
            ]
          else if (f.isMulti)
            // 多选 chips：选中集合以逗号拼接存入 values[key]（空 = 全部），
            // 「全部」chip 用于一键清空该字段
            Wrap(
              spacing: 8, runSpacing: 6,
              children: [
                compactChip(context,
                    label: Text(tr('全部', 'All'), style: const TextStyle(fontSize: 13)),
                    selected: (values[f.key] ?? '').trim().isEmpty,
                    onSelected: (_) => onChanged(f.key, '')),
                ...f.options.map((o) {
                  final selected =
                      (values[f.key] ?? '').split(',').contains(o.$1);
                  return compactChip(
                    context,
                    isFilter: true,
                    label: Text(o.$2, style: const TextStyle(fontSize: 13)),
                    selected: selected,
                    onSelected: (on) {
                      final cur = (values[f.key] ?? '')
                          .split(',')
                          .where((s) => s.isNotEmpty)
                          .toList();
                      if (on) {
                        cur.add(o.$1);
                      } else {
                        cur.remove(o.$1);
                      }
                      onChanged(f.key, cur.join(','));
                    },
                  );
                }),
              ],
            )
          else if (f.isSelect)
            Wrap(
              spacing: 8, runSpacing: 6,
              children: f.options.map((o) {
                final active = (values[f.key] ?? '') == o.$1;
                return compactChip(context,
                    label: Text(o.$2, style: const TextStyle(fontSize: 13)),
                    selected: active,
                    onSelected: (_) => onChanged(f.key, o.$1));
              }).toList(),
            )
          else
            // 文本输入：自持有 controller 的独立 Stateful 字段，
            // 避免每次 setState 重建 controller 导致光标重置/焦点丢失
            _TextFilterField(
              initial: values[f.key] ?? '',
              hint: f.hint,
              onChanged: (v) => onChanged(f.key, v),
            ),
          // 字段补充说明（如「仅企业 / 组织」的作用范围）
          if (f.note.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(f.note,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        fontSize: 11,
                        color: Theme.of(context).colorScheme.onSurfaceVariant)),
              ),
            ),
          const SizedBox(height: 16),
        ],
      ],
    );
  }
}

/// 筛选文本输入（独立 Stateful）：controller 只在 init 创建一次；
/// 外部值变化（重置）且未持有焦点时才同步，输入过程不丢失焦点。
class _TextFilterField extends StatefulWidget {
  const _TextFilterField({
    required this.initial,
    required this.hint,
    required this.onChanged,
  });
  final String initial;
  final String hint;
  final void Function(String) onChanged;

  @override
  State<_TextFilterField> createState() => _TextFilterFieldState();
}

class _TextFilterFieldState extends State<_TextFilterField> {
  late final TextEditingController _ctl =
      TextEditingController(text: widget.initial);
  final _focus = FocusNode();

  @override
  void didUpdateWidget(_TextFilterField old) {
    super.didUpdateWidget(old);
    // 外部重置（如「重置」按钮清空）时同步文本，输入中不打扰
    if (!_focus.hasFocus && widget.initial != _ctl.text) {
      _ctl.text = widget.initial;
    }
  }

  @override
  void dispose() {
    _ctl.dispose();
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: _ctl,
      focusNode: _focus,
      decoration: InputDecoration(
        hintText: widget.hint,
        isDense: true,
        border: const OutlineInputBorder(),
      ),
      onChanged: widget.onChanged,
    );
  }
}

/// 侧边抽屉筛选（参考抖音侧边栏样式）：从左侧滑入、通栏高度、
/// 顶部标题栏 + 可滚动筛选项 + 底部「重置 / 应用」操作区。
class FilterDrawer extends StatefulWidget {
  const FilterDrawer({
    super.key,
    required this.source,
    required this.initial,
    required this.onApply,
    this.hotSearches = const [],
  });

  final Source source;
  final Map<String, String> initial;
  final void Function(Map<String, String>) onApply;

  /// 高频搜索词（按搜索频率动态调整，点选即作为搜索词应用）
  final List<String> hotSearches;

  @override
  State<FilterDrawer> createState() => _FilterDrawerState();
}

class _FilterDrawerState extends State<FilterDrawer> {
  late final Map<String, String> _f = Map.of(widget.initial);

  /// 当前类别标签（默认「主要」）
  FilterSection _tab = FilterSection.main;

  @override
  void didUpdateWidget(covariant FilterDrawer oldWidget) {
    super.didUpdateWidget(oldWidget);
    // 外部改了筛选（切换源会清空、重置后应用等）时同步面板状态，
    // 否则抽屉 State 会一直保留旧 chips —— 看起来「筛选条件和结果对不上」
    if (oldWidget.source != widget.source ||
        !mapEquals(oldWidget.initial, widget.initial)) {
      _f
        ..clear()
        ..addAll(widget.initial);
      _tab = FilterSection.main;
    }
  }

  /// 该类别下已选条件数量（用于标签上的小圆点）
  int _activeCount(FilterSection sec, List<FilterField> fields) {
    var n = 0;
    for (final f in fields.where((e) => e.section == sec)) {
      if ((_f[f.key] ?? '').trim().isNotEmpty) n++;
    }
    return n;
  }

  @override
  Widget build(BuildContext context) {
    I18nScope.watch(context);
    final th = Theme.of(context);
    final fields = buildFilterFields(source: widget.source);
    final hot = widget.hotSearches;
    final visible = fields.where((f) => f.section == _tab).toList();
    return Drawer(
      backgroundColor: th.colorScheme.surface,
      child: SafeArea(
        bottom: false,
        child: Column(
          children: [
            // 顶部标题栏
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 4, 4, 0),
              child: Row(
                children: [
                  const SizedBox(width: 48),
                  Expanded(
                    child: Center(
                      child: Text(tr('筛选与排序', 'Filters & Sort'),
                          style: th.textTheme.titleMedium),
                    ),
                  ),
                  SizedBox(
                    width: 48, height: 48,
                    child: IconButton(
                      icon: const Icon(Icons.close),
                      onPressed: () => Navigator.pop(context),
                    ),
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            // 顶部类别标签：主要 / 任务 / 格式 / 语种 / 协议 / 其他
            // （参考 HF 模型页侧栏的分类方式，避免一屏纵向堆几十行 chips）
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
              child: Row(
                children: [
                  for (final sec in FilterSection.values)
                    Expanded(
                      child: _sectionTab(sec, _activeCount(sec, fields)),
                    ),
                ],
              ),
            ),
            const Divider(height: 1),
            // 筛选项滚动区（只渲染当前类别）
            Expanded(
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  // 已生效条件摘要（只在「主要」页）：一眼看清当前筛了什么，
                  // 点 chip 可直接取消该条件
                  if (_tab == FilterSection.main) ...[
                    if (_activeChips(fields).isNotEmpty) ...[
                      Row(
                        children: [
                          Expanded(
                            child: Text(tr('已生效的筛选', 'Active filters'),
                                style: filterSectionStyle(context)),
                          ),
                          TextButton(
                            style: TextButton.styleFrom(
                                visualDensity: VisualDensity.compact),
                            onPressed: () => setState(() {
                              for (final f in fields) {
                                _f[f.key] = '';
                              }
                            }),
                            child: Text(tr('清空', 'Clear')),
                          ),
                        ],
                      ),
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        children: _activeChips(fields),
                      ),
                      const SizedBox(height: 16),
                    ] else ...[
                      Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: Text(tr('当前没有筛选条件，点「应用」查看全部模型',
                                'No active filters. Tap "Apply" to see all models'),
                            style: th.textTheme.bodySmall?.copyWith(
                                color: th.colorScheme.onSurfaceVariant)),
                      ),
                    ],
                  ],
                  // 搜索热词：只在「主要」页展示
                  if (_tab == FilterSection.main && hot.isNotEmpty) ...[
                    Align(
                      alignment: Alignment.centerLeft,
                      child: Text(tr('搜索热词（按你的搜索频率排序）',
                              'Popular searches (ranked by your search frequency)'),
                          style: th.textTheme.bodySmall),
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 8, runSpacing: 6,
                      children: hot.map((t) {
                        final active = _f['_search'] == t;
                        return compactChip(
                          context,
                          isFilter: true,
                          label: Text(t, style: const TextStyle(fontSize: 13)),
                          selected: active,
                          onSelected: (on) =>
                              setState(() => on ? _f['_search'] = t : _f.remove('_search')),
                        );
                      }).toList(),
                    ),
                    const SizedBox(height: 16),
                  ],
                  if (visible.isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 24),
                      child: Center(
                        child: Text(tr('该类别下暂无筛选项', 'No filter options in this category'),
                            style: th.textTheme.bodySmall?.copyWith(
                                color: th.colorScheme.onSurfaceVariant)),
                      ),
                    )
                  else
                    FilterFieldsView(
                      fields: visible,
                      values: _f,
                      onChanged: (k, v) => setState(() => _f[k] = v),
                    ),
                ],
              ),
            ),
            const Divider(height: 1),
            // 底部操作区：重置 / 应用
            SafeArea(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () {
                          setState(() => _f.clear());
                          widget.onApply(_f);
                          Navigator.pop(context);
                        },
                        child: Text(tr('重置', 'Reset')),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: FilledButton(
                        onPressed: () {
                          widget.onApply(_f);
                          Navigator.pop(context);
                        },
                        child: Text(tr('应用', 'Apply')),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// 已生效条件摘要 chips（点击取消该条件；多选字段逐项单独取消）
  List<Widget> _activeChips(List<FilterField> fields) {
    final out = <Widget>[];
    for (final f in fields) {
      final v = (_f[f.key] ?? '').trim();
      if (v.isEmpty) continue;
      if (f.isMulti) {
        for (final value in _split(v)) {
          out.add(compactChip(
            context,
            isFilter: true,
            label: Text('${f.label}${tr('：', ': ')}${_labelOf(f, value)}',
                style: const TextStyle(fontSize: 12)),
            selected: true,
            onSelected: (_) => setState(() {
              final rest = _split(v)..remove(value);
              _f[f.key] = rest.join(',');
            }),
          ));
        }
        continue;
      }
      out.add(compactChip(
        context,
        isFilter: true,
        label: Text('${f.label}${tr('：', ': ')}${_labelOf(f, v)}',
            style: const TextStyle(fontSize: 12)),
        selected: true,
        onSelected: (_) => setState(() => _f[f.key] = ''),
      ));
    }
    return out;
  }

  /// 多选值的英文逗号拼接串 → 去空列表
  static List<String> _split(String v) =>
      v.split(',').where((s) => s.trim().isNotEmpty).toList();

  /// 取值 → 显示名（分组 / 单选 / 多选都从选项里找，找不到就用原值）
  String _labelOf(FilterField f, String value) {
    if (f.isGrouped) {
      for (final g in f.groups) {
        for (final o in g.$2) {
          if (o.$1 == value) return o.$2;
        }
      }
    } else {
      for (final o in f.options) {
        if (o.$1 == value) return o.$2;
      }
    }
    return value;
  }

  /// 顶部类别标签：选中为主题色胶囊，未选为普通文字；
  /// 有生效条件的类别带小圆点，切换标签不会丢失已选条件。
  Widget _sectionTab(FilterSection sec, int active) {
    final th = Theme.of(context);
    final selected = _tab == sec;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 2),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => setState(() => _tab = sec),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          alignment: Alignment.center,
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 7),
          decoration: BoxDecoration(
            color: selected ? th.colorScheme.primary : Colors.transparent,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: selected
                  ? th.colorScheme.primary
                  : th.colorScheme.outlineVariant,
            ),
          ),
          child: Stack(
            clipBehavior: Clip.none,
            alignment: Alignment.center,
            children: [
              Text(
                sec.label,
                style: th.textTheme.bodyMedium?.copyWith(
                  fontSize: 13.5,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w400,
                  color: selected
                      ? th.colorScheme.onPrimary
                      : th.colorScheme.onSurfaceVariant,
                ),
              ),
              // 已选条件的小圆点：叠在右上角，不占文字宽度
              if (active > 0)
                Positioned(
                  right: -6,
                  top: -2,
                  child: Container(
                    width: 6,
                    height: 6,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: selected
                          ? th.colorScheme.onPrimary
                          : th.colorScheme.primary,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class FilterField {
  FilterField.select(this.key, this.label, this.options,
      {this.note = '', FilterSection? section})
      : isSelect = true,
        isGrouped = false,
        isMulti = false,
        groups = const [],
        hint = '',
        section = section ?? sectionOfKey(key);
  FilterField.text(this.key, this.label, this.hint,
      {this.note = '', FilterSection? section})
      : isSelect = false,
        isGrouped = false,
        isMulti = false,
        groups = const [],
        options = const [],
        section = section ?? sectionOfKey(key);
  FilterField.grouped(this.key, this.label,
          this.groups,
          {this.note = '', FilterSection? section})
      : isSelect = false,
        isGrouped = true,
        isMulti = false,
        hint = '',
        options = const [],
        section = section ?? sectionOfKey(key);
  /// 多选 chips：值以英文逗号拼接存储
  FilterField.multi(this.key, this.label, this.options,
      {this.note = '', FilterSection? section})
      : isSelect = false,
        isGrouped = false,
        isMulti = true,
        groups = const [],
        hint = '',
        section = section ?? sectionOfKey(key);

  final String key;
  final String label;

  /// 所属类别（决定显示在顶部哪个标签页下）
  final FilterSection section;

  /// 字段下方的补充说明（可空）
  final String note;
  final bool isSelect;
  final bool isGrouped;
  final bool isMulti;
  final String hint;
  final List<(String, String)> options;

  /// 分组选项：[(组名, [(值, 显示名), ...]), ...]（组名为空时不渲染组标题）
  final List<(String, List<(String, String)>)> groups;
}

/// 筛选面板中文文案 → 英文（英文界面按此词典翻译；取值 key 不变）
const Map<String, String> _enFilterLabels = {
  '主要': 'Main',
  '任务': 'Tasks',
  '格式': 'Formats',
  '语种': 'Languages',
  '协议': 'Licenses',
  '其他': 'Other',
  '发布方': 'Publisher',
  '全部': 'All',
  '仅企业 / 组织': 'Organizations only',
  '选「仅企业 / 组织」后，只显示企业或组织账号发布的模型，个人发布的不显示': 'With "Organizations only", only models published by company / organization accounts are shown; personal accounts are hidden',
  '任务分类': 'Task',
  '多模态': 'Multimodal',
  '图文对话': 'Image-Text Chat',
  '图文生图': 'Image-Text to Image',
  '图文生视频': 'Image-Text to Video',
  '语音文本对话': 'Audio-Text Chat',
  '视觉问答': 'Visual QA',
  '文档问答': 'Document QA',
  '视频文本对话': 'Video-Text Chat',
  '视觉文档检索': 'Visual Document Retrieval',
  '任意转换': 'Any-to-Any',
  '计算机视觉': 'Computer Vision',
  '图像分类': 'Image Classification',
  '目标检测': 'Object Detection',
  '图像分割': 'Image Segmentation',
  '深度估计': 'Depth Estimation',
  '文生图': 'Text-to-Image',
  '图生文': 'Image-to-Text',
  '图生图': 'Image-to-Image',
  '图生视频': 'Image-to-Video',
  '视频转视频': 'Video-to-Video',
  '无条件图像生成': 'Unconditional Image Generation',
  '视频分类': 'Video Classification',
  '视频生成': 'Text-to-Video',
  '零样本图像分类': 'Zero-Shot Image Classification',
  '掩码生成': 'Mask Generation',
  '零样本目标检测': 'Zero-Shot Object Detection',
  '文生 3D': 'Text-to-3D',
  '图生 3D': 'Image-to-3D',
  '图像特征提取': 'Image Feature Extraction',
  '关键点检测': 'Keypoint Detection',
  '自然语言处理': 'Natural Language Processing',
  '文本生成': 'Text Generation',
  '文本分类': 'Text Classification',
  '序列标注': 'Token Classification',
  '问答': 'Question Answering',
  '表格问答': 'Table QA',
  '零样本分类': 'Zero-Shot Classification',
  '翻译': 'Translation',
  '摘要': 'Summarization',
  '特征提取': 'Feature Extraction',
  '完形填空': 'Fill-Mask',
  '句子相似度': 'Sentence Similarity',
  '文本排序': 'Text Ranking',
  '语音': 'Audio',
  '语音合成': 'Text-to-Speech',
  '文生音频': 'Text-to-Audio',
  '语音识别': 'Speech Recognition',
  '音频分类': 'Audio Classification',
  '音频转换': 'Audio-to-Audio',
  '语音端点检测': 'Voice Activity Detection',
  '表格 / 强化学习': 'Tabular / Reinforcement Learning',
  '表格分类': 'Tabular Classification',
  '表格回归': 'Tabular Regression',
  '强化学习': 'Reinforcement Learning',
  '机器人': 'Robotics',
  '时序预测': 'Time Series Forecasting',
  '图机器学习': 'Graph Machine Learning',
  '模型格式 / 框架': 'Model Format / Framework',
  '开源协议': 'License',
  '其他特性': 'Other Features',
  'MoE 混合专家': 'MoE',
  '合并模型': 'Merge',
  '4-bit 量化': '4-bit Quantized',
  '8-bit 量化': '8-bit Quantized',
  '自定义代码': 'Custom Code',
  '评测结果': 'Eval Results',
  '碳排放数据': 'CO2 Emissions',
  '决策模型': 'Decision Model',
  '中文': 'Chinese',
  '英文': 'English',
  '日语': 'Japanese',
  '韩语': 'Korean',
  '俄语': 'Russian',
  '德语': 'German',
  '法语': 'French',
  '西班牙语': 'Spanish',
  '葡萄牙语': 'Portuguese',
  '意大利语': 'Italian',
  '阿拉伯语': 'Arabic',
  '印地语': 'Hindi',
  '泰语': 'Thai',
  '越南语': 'Vietnamese',
  '波兰语': 'Polish',
  '荷兰语': 'Dutch',
  '印尼语': 'Indonesian',
  '土耳其语': 'Turkish',
  '乌克兰语': 'Ukrainian',
  '多语言': 'Multilingual',
  '视觉多模态理解': 'Vision-Language Understanding',
  '文本生成图片': 'Text-to-Image',
  '图像描述': 'Image Captioning',
  '文本生成视频': 'Text-to-Video',
  '文本生成音频': 'Text-to-Audio',
  '视频描述': 'Video Captioning',
  '视觉定位': 'Visual Grounding',
  '多模态表征': 'Multimodal Embedding',
  '视频问答': 'Video QA',
  '图文检索': 'Image-Text Retrieval',
  '视觉蕴含': 'Visual Entailment',
  '生成式多模态表征': 'Generative Multimodal Embedding',
  '多模态相似度': 'Multimodal Similarity',
  '文档理解': 'Document Understanding',
  '视频时序定位': 'Video Temporal Grounding',
  '生成模型调优': 'Diffusion Tuning',
  '多模态对话': 'Multimodal Dialogue',
  '图片生成视频': 'Image-to-Video',
  '统一多模态': 'Any-to-Any',
  '图片生成图片': 'Image-to-Image',
  '分词': 'Word Segmentation',
  '命名实体识别': 'Named Entity Recognition',
  '文本摘要': 'Summarization',
  '预训练': 'Fill-Mask',
  '自然语言推理': 'Natural Language Inference',
  '文本纠错': 'Text Correction',
  '文本向量': 'Text Embedding',
  '情感分析': 'Sentiment Analysis',
  '关系抽取': 'Relation Extraction',
  '词性标注': 'POS Tagging',
  '实体分类': 'Entity Typing',
  '任务型对话': 'Task-Oriented Dialogue',
  '语音唤醒': 'Keyword Spotting',
  '语音降噪': 'Noise Suppression',
  '回声消除': 'Echo Cancellation',
  '语音分离': 'Speech Separation',
  '音频生成': 'Audio Generation',
  '说话人确认': 'Speaker Verification',
  '说话人日志': 'Speaker Diarization',
  '标点预测': 'Punctuation Prediction',
  '时间戳预测': 'Timestamp Prediction',
  '困惑度计算': 'Perplexity',
  '语音语种识别': 'Language Identification',
  '音频量化编码': 'Audio Codec',
  '音视频语音识别': 'Audio-Visual Speech Recognition',
  '情绪识别': 'Emotion Recognition',
  '逆文本正则化': 'Inverse Text Normalization',
  '视觉检测跟踪': 'Visual Detection & Tracking',
  '光学字符识别': 'OCR',
  '人脸人体': 'Face & Body',
  '视觉分类': 'Vision Classification',
  '视觉编辑': 'Vision Editing',
  '视觉分割': 'Vision Segmentation',
  '视觉生成': 'Vision Generation',
  '视觉表征': 'Vision Representation',
  '视觉评价': 'Vision Assessment',
  '底层视觉': 'Low-Level Vision',
  '三维视觉': '3D Vision',
  '基础模型应用': 'Foundation Model Applications',
  '科学计算': 'Scientific Computing',
  '蛋白质结构生成': 'Protein Structure Generation',
  '蛋白质功能预测': 'Protein Function Prediction',
  '结构': 'Architecture',
  '代码': 'Code',
  '筛选与排序': 'Filters & Sort',
  '已生效的筛选': 'Active filters',
  '清空': 'Clear',
  '当前没有筛选条件，点「应用」查看全部模型': 'No active filters. Tap "Apply" to see all models',
  '搜索热词（按你的搜索频率排序）': 'Popular searches (ranked by your search frequency)',
  '该类别下暂无筛选项': 'No filter options in this category',
  '重置': 'Reset',
  '应用': 'Apply',
};
