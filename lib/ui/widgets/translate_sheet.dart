import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/i18n.dart';
import '../../data/translator.dart';

/// 选中文本的「翻译」弹层：英文选区译成中文、中文选区译成英文，
/// 原文与译文都可自由选择复制；[translate] 仅测试注入替身用。
Future<void> showSelectionTranslation(
  BuildContext context,
  String text, {
  Future<String> Function(String text)? translate,
}) {
  final src = text.trim();
  if (src.isEmpty) return Future.value();
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => _SelectionTranslationSheet(text: src, translate: translate),
  );
}

class _SelectionTranslationSheet extends StatefulWidget {
  const _SelectionTranslationSheet({required this.text, this.translate});

  final String text;
  final Future<String> Function(String text)? translate;

  @override
  State<_SelectionTranslationSheet> createState() =>
      _SelectionTranslationSheetState();
}

class _SelectionTranslationSheetState
    extends State<_SelectionTranslationSheet> {
  late Future<String> _future;
  bool _copied = false;

  @override
  void initState() {
    super.initState();
    _future = _run();
  }

  Future<String> _run() {
    final custom = widget.translate;
    if (custom != null) return custom(widget.text);
    // 中文选区反向译成英文，其余按英文 → 中文翻译
    return Translator.mostlyChinese(widget.text)
        ? Translator.I.toEn(widget.text)
        : Translator.I.toZh(widget.text);
  }

  void _retry() {
    setState(() {
      _copied = false;
      _future = _run();
    });
  }

  Future<void> _copy(String value) async {
    await Clipboard.setData(ClipboardData(text: value));
    if (!mounted) return;
    setState(() => _copied = true);
  }

  Widget _result(BuildContext context, AsyncSnapshot<String> snap) {
    final th = Theme.of(context);
    if (snap.connectionState != ConnectionState.done) {
      return Row(
        children: [
          const SizedBox(
            width: 18,
            height: 18,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
          const SizedBox(width: 12),
          Text(tr('翻译中…', 'Translating…'),
              style: th.textTheme.bodyMedium
                  ?.copyWith(color: th.colorScheme.onSurfaceVariant)),
        ],
      );
    }
    if (snap.hasError) {
      final raw = snap.error.toString().replaceFirst('Exception: ', '');
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            raw.isEmpty
                ? tr('翻译失败，请检查网络后重试',
                    'Translation failed. Check your network and try again.')
                : raw,
            style: th.textTheme.bodyMedium
                ?.copyWith(color: th.colorScheme.error),
          ),
          const SizedBox(height: 8),
          TextButton.icon(
            onPressed: _retry,
            icon: const Icon(Icons.refresh, size: 18),
            label: Text(tr('重试', 'Retry')),
          ),
        ],
      );
    }
    final result = (snap.data ?? '').trim();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SelectableText(
          result.isEmpty ? widget.text : result,
          style: th.textTheme.bodyLarge?.copyWith(height: 1.5),
        ),
        const SizedBox(height: 12),
        Align(
          alignment: AlignmentDirectional.centerEnd,
          child: OutlinedButton.icon(
            onPressed: result.isEmpty ? null : () => _copy(result),
            icon: Icon(_copied ? Icons.check : Icons.copy_rounded, size: 18),
            label: Text(_copied ? tr('已复制', 'Copied') : tr('复制译文', 'Copy')),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final th = Theme.of(context);
    final maxHeight = MediaQuery.sizeOf(context).height * 0.72;
    return SafeArea(
      top: false,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: maxHeight),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      tr('翻译', 'Translate'),
                      style: th.textTheme.titleMedium
                          ?.copyWith(fontWeight: FontWeight.w600),
                    ),
                  ),
                  IconButton(
                    tooltip: tr('关闭', 'Close'),
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Flexible(
                child: SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        tr('原文', 'Original'),
                        style: th.textTheme.labelMedium
                            ?.copyWith(color: th.colorScheme.onSurfaceVariant),
                      ),
                      const SizedBox(height: 6),
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: th.colorScheme.surfaceContainerHighest,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: SelectableText(
                          widget.text,
                          style: th.textTheme.bodyMedium?.copyWith(
                            color: th.colorScheme.onSurfaceVariant,
                            height: 1.45,
                          ),
                        ),
                      ),
                      const SizedBox(height: 14),
                      Text(
                        tr('译文', 'Translation'),
                        style: th.textTheme.labelMedium
                            ?.copyWith(color: th.colorScheme.onSurfaceVariant),
                      ),
                      const SizedBox(height: 6),
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: th.colorScheme.primaryContainer
                              .withValues(alpha: 0.45),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: FutureBuilder<String>(
                          future: _future,
                          builder: _result,
                        ),
                      ),
                    ],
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
