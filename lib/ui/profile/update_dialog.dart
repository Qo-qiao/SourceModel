import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../app.dart';
import '../../core/constants.dart';
import '../../core/i18n.dart';
import '../../data/update_service.dart';

/// 新版本弹窗：展示 Release 更新内容，并支持应用内下载 APK、调起安装器。
/// [autoStart] 为 true 时（设置中开启自动更新）打开后立即开始下载。
class UpdateDialog extends ConsumerStatefulWidget {
  const UpdateDialog({
    super.key,
    required this.release,
    this.autoStart = false,
  });

  final ReleaseInfo release;
  final bool autoStart;

  static Future<void> show(BuildContext context, ReleaseInfo release,
      {bool autoStart = false}) {
    return showDialog(
      context: context,
      barrierDismissible: false,
      builder: (_) => UpdateDialog(release: release, autoStart: autoStart),
    );
  }

  @override
  ConsumerState<UpdateDialog> createState() => _UpdateDialogState();
}

class _UpdateDialogState extends ConsumerState<UpdateDialog> {
  bool _downloading = false;
  bool _downloaded = false;
  String? _path;
  String? _error;
  double? _progress;
  CancelToken? _cancelToken;

  ReleaseInfo get _r => widget.release;

  @override
  void initState() {
    super.initState();
    if (widget.autoStart && _r.hasApk) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _startDownload());
    }
  }

  @override
  void dispose() {
    _cancelToken?.cancel();
    super.dispose();
  }

  Future<void> _startDownload() async {
    if (_downloading || _downloaded) return;
    setState(() {
      _downloading = true;
      _error = null;
      _progress = null;
    });
    try {
      final dio = ref.read(servicesProvider).mainDio;
      final dir = await getTemporaryDirectory();
      final safe = _r.tag.replaceAll(RegExp(r'[^0-9A-Za-z._-]'), '_');
      final file = File('${dir.path}${Platform.pathSeparator}SourceModel-$safe.apk');
      if (await file.exists()) {
        try {
          await file.delete();
        } catch (_) {}
      }
      if (!mounted) return;
      _cancelToken = CancelToken();
      await dio.download(
        _r.apkUrl,
        file.path,
        cancelToken: _cancelToken,
        onReceiveProgress: (count, total) {
          if (!mounted) return;
          setState(() => _progress = total > 0 ? count / total : null);
        },
      );
      if (!mounted) return;
      setState(() {
        _downloading = false;
        _downloaded = true;
        _path = file.path;
        _progress = 1;
      });
    } on DioException catch (e) {
      if (!mounted) return;
      setState(() {
        _downloading = false;
        _error = CancelToken.isCancel(e)
            ? tr('已取消下载', 'Download cancelled')
            : tr('下载失败：${_errText(e)}', 'Download failed: ${_errText(e)}');
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _downloading = false;
        _error = tr('下载失败：$e', 'Download failed: $e');
      });
    }
  }

  void _cancelDownload() {
    _cancelToken?.cancel();
    setState(() {
      _downloading = false;
      _error = tr('已取消下载', 'Download cancelled');
    });
  }

  Future<void> _install() async {
    final path = _path;
    if (path == null) return;
    if (!Platform.isAndroid) {
      await launchUrl(Uri.file(path), mode: LaunchMode.externalApplication);
      return;
    }
    try {
      await const MethodChannel('cgh/downloader')
          .invokeMethod('installApk', {'src': path, 'name': 'SourceModel.apk'});
      if (mounted) Navigator.of(context).pop();
    } on PlatformException catch (e) {
      if (!mounted) return;
      if (e.code == 'PERMISSION') {
        await showDialog(
          context: context,
          builder: (ctx) {
            I18nScope.watch(ctx);
            return AlertDialog(
              title: Text(tr('需要安装权限', 'Install permission required')),
              content: Text(tr(
                  '安装包已下载完成。请在系统设置中允许本应用'
                  '「安装未知应用」，返回后点击「立即安装」。',
                  'The APK has been downloaded. Please allow "Install unknown apps" '
                  'for this app in system settings, then come back and tap "Install now".')),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: Text(tr('稍后', 'Later')),
                ),
                FilledButton(
                  onPressed: () async {
                    Navigator.pop(ctx);
                    await _install();
                  },
                  child: Text(tr('立即安装', 'Install now')),
                ),
              ],
            );
          },
        );
      } else {
        setState(() => _error = tr('安装失败：${e.message ?? e.code}',
            'Install failed: ${e.message ?? e.code}'));
      }
    } catch (e) {
      if (mounted) setState(() => _error = tr('安装失败：$e', 'Install failed: $e'));
    }
  }

  String _errText(DioException e) {
    final code = e.response?.statusCode;
    if (code == 404) return tr('安装包不存在（HTTP 404）', 'APK not found (HTTP 404)');
    if (code != null) return 'HTTP $code';
    return tr('网络错误：${e.type.name}', 'Network error: ${e.type.name}');
  }

  List<Widget> _actions(BuildContext context) {
    if (_r.hasApk && _downloading) {
      return [
        TextButton(
          onPressed: _cancelDownload,
          child: Text(tr('取消下载', 'Cancel download')),
        ),
      ];
    }
    if (_downloaded) {
      return [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(tr('稍后', 'Later')),
        ),
        FilledButton(
          onPressed: _install,
          child: Text(tr('立即安装', 'Install now')),
        ),
      ];
    }
    if (!_r.hasApk) {
      return [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(tr('稍后', 'Later')),
        ),
        FilledButton(
          onPressed: () async {
            await launchUrl(Uri.parse(_r.pageUrl),
                mode: LaunchMode.externalApplication);
          },
          child: Text(tr('前往下载', 'Go to download')),
        ),
      ];
    }
    return [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: Text(tr('稍后', 'Later')),
      ),
      FilledButton(
        onPressed: _startDownload,
        child: Text(tr('下载更新', 'Download update')),
      ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    I18nScope.watch(context);
    final th = Theme.of(context);
    return PopScope(
      canPop: false,
      child: AlertDialog(
        title: Text(tr('发现新版本 ${_r.tag}', 'New version ${_r.tag} available')),
        content: SizedBox(
          width: double.maxFinite,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(tr('当前版本：${AppMeta.display}', 'Current version: ${AppMeta.display}')),
                if (_r.published.isNotEmpty)
                  Text(tr('发布时间：${_r.published.split('T').first}',
                      'Released: ${_r.published.split('T').first}')),
                if (_r.notes.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  Text(tr('更新内容', "What's new"),
                      style: const TextStyle(fontWeight: FontWeight.w600)),
                  const SizedBox(height: 4),
                  Text(_r.notes, style: th.textTheme.bodySmall),
                ],
                if (_downloading) ...[
                  const SizedBox(height: 14),
                  LinearProgressIndicator(value: _progress),
                  const SizedBox(height: 6),
                  Text(
                    _progress == null
                        ? tr('正在连接下载地址…', 'Connecting to download server…')
                        : tr('已下载 ${(_progress! * 100).toStringAsFixed(0)}%',
                            'Downloaded ${(_progress! * 100).toStringAsFixed(0)}%'),
                    style: th.textTheme.bodySmall,
                  ),
                ],
                if (_downloaded) ...[
                  const SizedBox(height: 14),
                  Row(children: [
                    Icon(Icons.check_circle_outline,
                        size: 16, color: th.colorScheme.primary),
                    const SizedBox(width: 6),
                    Text(tr('安装包已下载完成', 'APK downloaded'),
                        style: th.textTheme.bodySmall
                            ?.copyWith(color: th.colorScheme.primary)),
                  ]),
                ],
                if (_error != null) ...[
                  const SizedBox(height: 12),
                  Text(_error!,
                      style: th.textTheme.bodySmall
                          ?.copyWith(color: th.colorScheme.error)),
                ],
              ],
            ),
          ),
        ),
        actions: _actions(context),
      ),
    );
  }
}
