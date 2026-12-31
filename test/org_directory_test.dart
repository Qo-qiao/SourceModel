import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:cgh_app/data/org_directory.dart';

/// 用假适配器模拟三种响应，验证归属判定语义：
/// 200=组织、404=个人、200+error=个人、5xx=未知（不写缓存，下次重试）
class _FakeAdapter implements HttpClientAdapter {
  _FakeAdapter(this.hits);

  final List<String> hits;

  @override
  Future<ResponseBody> fetch(RequestOptions options,
      Stream<Uint8List>? requestStream, Future<void>? cancelFuture) async {
    final path = options.uri.path;
    hits.add(path);
    final json = {Headers.contentTypeHeader: [Headers.jsonContentType]};
    if (path.startsWith('/api/organizations/Qwen/')) {
      return ResponseBody.fromString('{"name":"Qwen","fullname":"Qwen"}', 200,
          headers: json);
    }
    if (path.startsWith('/api/organizations/alice/')) {
      return ResponseBody.fromString('{"error":"not found"}', 404,
          headers: json);
    }
    if (path.startsWith('/api/organizations/fake200/')) {
      return ResponseBody.fromString('{"error":"This user does not exist"}',
          200, headers: json);
    }
    return ResponseBody.fromString('{"error":"boom"}', 500, headers: json);
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('200 判组织、404 判个人、5xx 保持未知，且命中缓存不再请求', () async {
    final hits = <String>[];
    final dio = Dio()..httpClientAdapter = _FakeAdapter(hits);
    final dir = OrgDirectory(dio, () => 'https://hf.example');

    await dir.resolveAll(['Qwen', 'alice', 'fake200', 'broken']);

    expect(dir.verdict('Qwen'), isTrue);
    expect(dir.verdict('alice'), isFalse);
    // 200 但带 error（个别线路行为）：不当组织
    expect(dir.verdict('fake200'), isFalse);
    // 5xx：未知，不写缓存 → 下次仍会重试
    expect(dir.verdict('broken'), isNull);
    expect(hits.length, 4);

    // 二次调用：已判定的不再发请求，只有 broken 重试
    await dir.resolveAll(['Qwen', 'alice', 'broken']);
    expect(hits.length, 5);
    expect(dir.verdict('Qwen'), isTrue);
  });
}
