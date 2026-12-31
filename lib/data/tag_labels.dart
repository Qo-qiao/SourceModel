/// 标签中文化：把接口返回的任务 / 特性 slug 映射成中文，
/// 让卡片上的标签与筛选面板里的中文选项对得上（同一条目在不同位置不再
/// 一会儿英文、一会儿中文）。找不到映射时原样返回。
library;

import '../core/i18n.dart';

const Map<String, String> _taskLabels = {
  // ---- 通用 / 多模态 ----
  'text-to-image': '文生图',
  'text-to-image-synthesis': '文本生成图片',
  'image-text-to-text': '视觉多模态理解',
  'image-to-text': '图生文',
  'image-to-image': '图片生成图片',
  'image-to-video': '图片生成视频',
  'text-to-video': '文本生成视频',
  'text-to-video-synthesis': '文本生成视频',
  'video-to-video': '视频转视频',
  'text-to-audio': '文本生成音频',
  'text-to-audio-synthesis': '文本生成音频',
  'image-captioning': '图像描述',
  'video-captioning': '视频描述',
  'visual-question-answering': '视觉问答',
  'video-question-answering': '视频问答',
  'document-question-answering': '文档问答',
  'visual-grounding': '视觉定位',
  'multi-modal-embedding': '多模态表征',
  'multi-modal-similarity': '多模态相似度',
  'image-text-retrieval': '图文检索',
  'visual-entailment': '视觉蕴含',
  'generative-multi-modal-embedding': '生成式多模态表征',
  'document-understanding': '文档理解',
  'video-temporal-grounding': '视频时序定位',
  'efficient-diffusion-tuning': '生成模型调优',
  'multimodal-dialogue': '多模态对话',
  'any-to-any': '统一多模态',
  'visual-document-retrieval': '视觉文档检索',
  'audio-text-to-text': '语音文本对话',
  'video-text-to-text': '视频文本对话',
  // ---- NLP ----
  'text-generation': '文本生成',
  'text-classification': '文本分类',
  'token-classification': '序列标注',
  'question-answering': '问答',
  'table-question-answering': '表格问答',
  'zero-shot-classification': '零样本分类',
  'translation': '翻译',
  'summarization': '文本摘要',
  'text-summarization': '文本摘要',
  'feature-extraction': '特征抽取',
  'fill-mask': '预训练',
  'sentence-similarity': '句子相似度',
  'text-ranking': '文本排序',
  'sentence-embedding': '文本向量',
  'word-segmentation': '分词',
  'named-entity-recognition': '命名实体识别',
  'nli': '自然语言推理',
  'text-error-correction': '文本纠错',
  'sentiment-classification': '情感分析',
  'relation-extraction': '关系抽取',
  'part-of-speech': '词性标注',
  'entity-typing': '实体分类',
  'task-oriented-conversation': '任务型对话',
  // ---- 语音 ----
  'text-to-speech': '语音合成',
  'automatic-speech-recognition': '语音识别',
  'auto-speech-recognition': '语音识别',
  'audio-classification': '音频分类',
  'audio-to-audio': '音频转换',
  'voice-activity-detection': '语音端点检测',
  'keyword-spotting': '语音唤醒',
  'acoustic-noise-suppression': '语音降噪',
  'acoustic-echo-cancellation': '回声消除',
  'speech-separation': '语音分离',
  'audio-generation': '音频生成',
  'speaker-verification': '说话人确认',
  'speaker-diarization': '说话人日志',
  'punctuation': '标点预测',
  'timestamp-prediction': '时间戳预测',
  'language-score-prediction': '困惑度计算',
  'speech-language-recognition': '语音语种识别',
  'audio-codec': '音频量化编码',
  'audio-visual-speech-recognition': '音视频语音识别',
  'emotion-recognition': '情绪识别',
  'inverse-text-processing': '逆文本正则化',
  // ---- CV ----
  'image-classification': '图像分类',
  'object-detection': '目标检测',
  'image-segmentation': '图像分割',
  'depth-estimation': '深度估计',
  'video-classification': '视频分类',
  'zero-shot-image-classification': '零样本图像分类',
  'mask-generation': '掩码生成',
  'zero-shot-object-detection': '零样本目标检测',
  'text-to-3d': '文生 3D',
  'image-to-3d': '图生 3D',
  'image-feature-extraction': '图像特征提取',
  'keypoint-detection': '关键点检测',
  'unconditional-image-generation': '无条件图像生成',
  'ocr': '光学字符识别',
  'vision-detection-tracking': '视觉检测跟踪',
  'human-face-body': '人脸人体',
  'vision-classification': '视觉分类',
  'vision-editing': '视觉编辑',
  'vision-segmentation': '视觉分割',
  'vision-generation': '视觉生成',
  'vision-representation': '视觉表征',
  'vision-assessment': '视觉评价',
  'low-level-vision': '底层视觉',
  '3d-vision': '三维视觉',
  'foundation-model-application': '基础模型应用',
  // ---- 表格 / 强化 / 其他 ----
  'tabular-classification': '表格分类',
  'tabular-regression': '表格回归',
  'reinforcement-learning': '强化学习',
  'robotics': '机器人',
  'time-series-forecasting': '时序预测',
  'graph-ml': '图机器学习',
  'protein-structure': '蛋白质结构生成',
  'protein-function-annotation': '蛋白质功能预测',
  // ---- 常见自定义标签 ----
  'lora': 'LoRA',
  'moe': 'MoE 混合专家',
  'merge': '合并模型',
  '4-bit': '4-bit 量化',
  '8-bit': '8-bit 量化',
  'gguf': 'GGUF',
  'diffusers': 'Diffusers',
  'safetensors': 'Safetensors',
  'pytorch': 'PyTorch',
  'transformers': 'Transformers',
  'onnx': 'ONNX',
  'mlx': 'MLX',
  'text2image': '文生图',
  'image2image': '图生图',
  'text2video': '文生视频',
};

/// 去掉 `task:` / `library:` / `license:` 等前缀
String _strip(String s) =>
    s.replaceFirst(RegExp(r'^(task|library|license|language|dataset):'), '');

/// 标签中文化：`text-to-image-synthesis` → `文本生成图片`；
/// 未收录的标签原样返回（不硬翻，避免专业名词走样）。
/// 英文界面：还原为可读的英文标签（`text-to-image` → `Text-to-Image`）。
String localizeTag(String raw) {
  final t = _strip(raw.trim());
  if (t.isEmpty) return t;
  if (isEn) return _englishTag(t);
  final hit = _taskLabels[t.toLowerCase()];
  if (hit != null) return hit;
  return t;
}

/// 英文标签常见缩写保留大写 / 品牌写法
const Map<String, String> _acronyms = {
  '3d': '3D', '2d': '2D', 'moe': 'MoE', 'lora': 'LoRA', 'gguf': 'GGUF',
  'onnx': 'ONNX', 'mlx': 'MLX', 'ocr': 'OCR', 'nli': 'NLI', 'llm': 'LLM',
  'nlp': 'NLP', 'asr': 'ASR', 'vlm': 'VLM', 'ai': 'AI', 'api': 'API',
  'pytorch': 'PyTorch', 'safetensors': 'Safetensors',
  'transformers': 'Transformers', 'diffusers': 'Diffusers',
};

/// slug → 英文展示名：按 - / _ 拆词并首字母大写；已含中文的标签原样保留
String _englishTag(String t) {
  if (RegExp(r'[\u4e00-\u9fff]').hasMatch(t)) return t;
  final parts = t.split(RegExp(r'[-_\s]+')).where((e) => e.isNotEmpty).toList();
  if (parts.isEmpty) return t;
  const minor = {'to', 'of', 'for', 'and', 'or', 'in', 'on', 'with', 'via', 'a', 'an', 'the'};
  final out = <String>[];
  for (var i = 0; i < parts.length; i++) {
    final w = parts[i];
    final low = w.toLowerCase();
    final acr = _acronyms[low];
    if (acr != null) {
      out.add(acr);
    } else if (RegExp(r'^\d+$').hasMatch(w)) {
      out.add(w);
    } else if (i > 0 && minor.contains(low)) {
      out.add(low);
    } else {
      out.add(w[0].toUpperCase() + w.substring(1));
    }
  }
  return out.join(' ');
}

/// 该标签是否有中文名（用于决定卡片标签顺序）
bool hasLocalizedTag(String raw) {
  final t = _strip(raw.trim()).toLowerCase();
  if (isEn) {
    // 英文下「已中文化」的标签 = 能还原为英文词的原生 slug（非中文自定义标签）
    return _taskLabels.containsKey(t);
  }
  return _taskLabels.containsKey(t);
}
