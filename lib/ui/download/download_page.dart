import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app.dart';
import '../../core/i18n.dart';
import '../../core/theme.dart';
import '../../data/downloader.dart';

/// 模型文件批量下载页：逐个顺序下载，展示每个文件的进度/状态，
/// 完成后保存到系统「下载」目录并写入下载记录（「收藏 → 下载记录」可见）。
class DownloadPage extends ConsumerStatefulWidget {
  const DownloadPage({super.key, required this.tasks});
  final List<DownloadTask> tasks;

  @override
  ConsumerState<DownloadPage> createState() => _DownloadPageState();
}

class _DownloadPageState extends ConsumerState<DownloadPage> {
  late final ModelDownloader _downloader;
  bool _running = false;
  bool _cancelled = false;

  @override
  void initState() {
    super.initState();
    _downloader = ModelDownloader(ref.read(servicesProvider).mainDio);
    _start();
  }

  Future<void> _start() async {
    setState(() => _running = true);
    await _downloader.downloadAll(widget.tasks, onProgress: () {
      if (mounted) setState(() {});
    });
    if (!mounted) return;
    setState(() => _running = false);
    final done = widget.tasks.where((t) => t.state == '已完成').length;
    final failed = widget.tasks.where((t) => t.state == '失败').length;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(failed == 0
            ? tr('全部完成：$done 个文件已保存到系统「下载」目录',
                'All done: $done files saved to the system Downloads folder')
            : tr('完成 $done 个，失败 $failed 个（可点重试）',
                '$done completed, $failed failed (tap to retry)'))));
  }

  @override
  void dispose() {
    _downloader.cancel();
    super.dispose();
  }

  int get _doneCount => widget.tasks.where((t) => t.state == '已完成').length;
  int get _failCount => widget.tasks.where((t) => t.state == '失败').length;
  bool get _allSettled => !_running;

  @override
  Widget build(BuildContext context) {
    I18nScope.watch(context);
    final th = Theme.of(context);
    final busy = _running && !_cancelled;
    return Scaffold(
      appBar: AppBar(
          title: Text(tr('下载（${widget.tasks.length} 个文件）',
              'Download (${widget.tasks.length} files)'))),
      body: Column(
        children: [
          // 总进度条
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
            child: Column(children: [
              Row(children: [
                Expanded(
                  child: Text(
                    busy
                        ? tr('正在下载 ${widget.tasks.indexWhere((t) => t.state == '下载中') + 1}/${widget.tasks.length}…',
                            'Downloading ${widget.tasks.indexWhere((t) => t.state == '下载中') + 1}/${widget.tasks.length}…')
                        : '${tr('完成', 'Completed')} $_doneCount / ${widget.tasks.length}'
                          '${_failCount > 0 ? tr('，失败 $_failCount', ', $_failCount failed') : ''}',
                    style: th.textTheme.bodySmall,
                  ),
                ),
                if (busy)
                  TextButton(
                    onPressed: () {
                      setState(() => _cancelled = true);
                      _downloader.cancel();
                    },
                    child: Text(tr('取消', 'Cancel')),
                  ),
              ]),
              const SizedBox(height: 6),
              LinearProgressIndicator(
                value: widget.tasks.isEmpty
                    ? null
                    : (_doneCount + _failCount) / widget.tasks.length,
                minHeight: 4,
              ),
            ]),
          ),
          const Divider(height: 16),
          Expanded(
            child: ListView.builder(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              itemCount: widget.tasks.length,
              itemBuilder: (_, i) => _tile(th, widget.tasks[i]),
            ),
          ),
          // 底部操作：失败重试 / 完成
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: !_allSettled
                      ? null
                      : _failCount > 0
                          ? _retryFailed
                          : () => Navigator.pop(context),
                  child: Text(!_allSettled
                      ? tr('下载中…', 'Downloading…')
                      : _failCount > 0
                          ? tr('重试失败的 $_failCount 个', 'Retry $_failCount failed')
                          : tr('完成', 'Done')),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _tile(ThemeData th, DownloadTask t) {
    final p = t.progress;
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [
              Icon(
                t.state == '已完成'
                    ? Icons.check_circle
                    : t.state == '失败'
                        ? Icons.error_outline
                        : t.state == '下载中'
                            ? Icons.downloading
                            : Icons.schedule,
                size: 18,
                color: t.state == '已完成'
                    ? AppTheme.paletteOf(context).success
                    : t.state == '失败'
                        ? th.colorScheme.error
                        : th.colorScheme.onSurfaceVariant,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(t.fileName,
                    maxLines: 1, overflow: TextOverflow.ellipsis,
                    style: th.textTheme.bodyMedium),
              ),
              const SizedBox(width: 8),
              Text(_sizeText(t),
                  style: th.textTheme.bodySmall
                      ?.copyWith(color: th.colorScheme.onSurfaceVariant)),
            ]),
            const SizedBox(height: 8),
            if (t.state == '下载中') ...[
              LinearProgressIndicator(
                value: p,
                minHeight: 3,
              ),
              const SizedBox(height: 6),
            ],
            if (t.state == '已完成' && t.savedLocation != null)
              Text(tr('已保存：${t.savedLocation}', 'Saved: ${t.savedLocation}'),
                  style: th.textTheme.bodySmall
                      ?.copyWith(color: th.colorScheme.onSurfaceVariant)),
            if (t.state == '失败' && t.error != null)
              Text(t.error!,
                  style: th.textTheme.bodySmall
                      ?.copyWith(color: th.colorScheme.error)),
            if (t.state == '等待中')
              Text(tr('排队等待中…', 'Queued…'),
                  style: th.textTheme.bodySmall
                      ?.copyWith(color: th.colorScheme.onSurfaceVariant)),
          ],
        ),
      ),
    );
  }

  String _sizeText(DownloadTask t) {
    if (t.state == '下载中') {
      final total = t.total ?? t.sizeBytes;
      if (total != null && total > 0) {
        return '${_fmt(t.received)} / ${_fmt(total)}';
      }
      return _fmt(t.received);
    }
    final total = t.total ?? t.sizeBytes;
    return total != null ? _fmt(total) : '';
  }

  String _fmt(int b) {
    if (b >= 1 << 30) return '${(b / (1 << 30)).toStringAsFixed(1)} GB';
    if (b >= 1 << 20) return '${(b / (1 << 20)).toStringAsFixed(1)} MB';
    if (b >= 1 << 10) return '${(b / (1 << 10)).toStringAsFixed(0)} KB';
    return '$b B';
  }

  /// 重试失败项：复位状态后重新顺序下载
  void _retryFailed() {
    for (final t in widget.tasks) {
      if (t.state == '失败') {
        t.state = '等待中';
        t.error = null;
        t.received = 0;
      }
    }
    setState(() => _cancelled = false);
    _start();
  }
}
