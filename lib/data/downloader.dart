import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

import '../core/i18n.dart';
import '../core/store/local_store.dart';

/// 模型文件下载引擎：
/// 1. dio 流式下载到应用临时目录（onReceiveProgress 上报进度）；
/// 2. Android 端经 MethodChannel「cgh/downloader」保存到系统「下载」目录
///    （API 29+ MediaStore.Downloads 免权限；API 26-28 写公共 Download）；
///    非 Android 平台回退到系统下载目录/应用目录；
/// 3. 成功后写入 LocalStore 下载记录（「收藏」页的「下载记录」分组可见）。
class DownloadTask {
  DownloadTask({
    required this.source,
    required this.itemId,
    required this.url,
    required this.fileName,
    this.sizeBytes,
    this.subDir = '',
  });

  final String source; // HF / 魔搭
  final String itemId; // 模型 id（owner/name）
  final String url;
  final String fileName;
  final int? sizeBytes;

  /// 保存到「下载」目录下的相对子目录（下载整个文件夹时保留原始结构，
  /// 例如 `SourceModel/Qwen_Qwen2.5/assets`）；为空时直接放 Download 根目录。
  final String subDir;

  // 运行状态
  String state = '等待中'; // 等待中 | 下载中 | 已完成 | 失败
  int received = 0;
  int? total;
  String? error;
  String? savedLocation;

  double? get progress {
    final t = total ?? sizeBytes;
    if (t == null || t <= 0) return null;
    return (received / t).clamp(0.0, 1.0);
  }
}

class ModelDownloader {
  ModelDownloader(this._dio);

  final Dio _dio;
  static const _channel = MethodChannel('cgh/downloader');

  bool _cancelled = false;
  void cancel() => _cancelled = true;

  /// 顺序批量下载，onProgress 在任一任务状态变化时回调（UI setState）
  Future<void> downloadAll(
    List<DownloadTask> tasks, {
    void Function()? onProgress,
  }) async {
    _cancelled = false;
    final tempDir = await getTemporaryDirectory();
    final workDir =
        Directory('${tempDir.path}${Platform.pathSeparator}cgh_dl');
    if (!await workDir.exists()) await workDir.create(recursive: true);

    for (final t in tasks) {
      if (_cancelled) return;
      await _downloadOne(t, workDir, onProgress);
    }
  }

  Future<void> _downloadOne(
      DownloadTask t, Directory workDir, void Function()? onProgress) async {
    void mark(void Function() fn) {
      fn();
      onProgress?.call();
    }

    mark(() {
      t.state = '下载中';
      t.error = null;
    });
    final tmpFile = File(
        '${workDir.path}${Platform.pathSeparator}${t.fileName}_part_${DateTime.now().millisecondsSinceEpoch}');
    try {
      await _dio.download(
        t.url,
        tmpFile.path,
        onReceiveProgress: (count, total) {
          if (_cancelled) return;
          mark(() {
            t.received = count;
            t.total = total > 0 ? total : t.sizeBytes;
          });
        },
      );
      if (_cancelled) {
        if (await tmpFile.exists()) await tmpFile.delete();
        return;
      }
      // 保存到系统「下载」目录
      final location =
          await _saveToDownloads(tmpFile.path, t.fileName, t.subDir);
      mark(() {
        t.state = '已完成';
        t.savedLocation = location;
        t.received = t.total ?? t.sizeBytes ?? t.received;
      });
      LocalStore.I.addDownload(DownloadRecord(
        source: t.source,
        itemId: t.itemId,
        type: 'model',
        remoteUrl: t.url,
        localUri: location,
        fileName: t.fileName,
        sizeBytes: t.total ?? t.sizeBytes,
        state: 'saved',
      ));
    } catch (e) {
      if (await tmpFile.exists()) {
        try {
          await tmpFile.delete();
        } catch (_) {}
      }
      mark(() {
        t.state = '失败';
        t.error = _errMsg(e);
      });
    }
  }

  Future<String> _saveToDownloads(String src, String name,
      [String subDir = '']) async {
    if (Platform.isAndroid) {
      try {
        final res = await _channel.invokeMethod<Map>(
            'saveDownload', {'src': src, 'name': name, 'subDir': subDir});
        return (res?['location'] ?? name).toString();
      } on PlatformException catch (e) {
        throw Exception(tr('保存到下载目录失败：${e.message}',
            'Failed to save to Downloads: ${e.message}'));
      }
    }
    // 非 Android：尽量放系统下载目录，失败放应用目录
    try {
      final dir = await getDownloadsDirectory();
      final root = dir?.path ?? (await getApplicationSupportDirectory()).path;
      final folder = subDir.isEmpty
          ? root
          : '$root${Platform.pathSeparator}${subDir.replaceAll('/', Platform.pathSeparator)}';
      await Directory(folder).create(recursive: true);
      final target = File('$folder${Platform.pathSeparator}$name');
      await File(src).copy(target.path);
      await File(src).delete();
      return target.path;
    } catch (_) {
      final support = await getApplicationSupportDirectory();
      final target = File('${support.path}${Platform.pathSeparator}$name');
      await File(src).copy(target.path);
      await File(src).delete();
      return target.path;
    }
  }

  String _errMsg(Object e) {
    if (e is DioException) {
      final code = e.response?.statusCode;
      if (code == 404) return tr('文件不存在（HTTP 404）', 'File not found (HTTP 404)');
      if (code == 403) return tr('无权访问（HTTP 403），仓库可能要求登录',
          'Access denied (HTTP 403) — the repo may require login');
      if (code != null) return 'HTTP $code';
      return tr('网络错误：${e.type.name}', 'Network error: ${e.type.name}');
    }
    return '$e';
  }
}
