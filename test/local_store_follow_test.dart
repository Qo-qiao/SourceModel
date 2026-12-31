import 'package:flutter_test/flutter_test.dart';
import 'package:cgh_app/core/constants.dart';
import 'package:cgh_app/core/store/local_store.dart';

/// 「动态」关注组织的本地存储逻辑：
/// 作者页的「关注」按钮直接调 followOrg / unfollowOrg，
/// 动态页的移除调 hideOrg，三者必须互不打架。
void main() {
  final store = LocalStore.I;

  setUp(() {
    store.orgFollows.clear();
    store.orgHidden.clear();
  });

  group('关注组织', () {
    test('关注后按「源 + 名称」判定为已关注', () {
      expect(store.isOrgFollowed(Source.hf, 'Qwen'), isFalse);
      store.followOrg(Source.hf, 'Qwen');
      expect(store.isOrgFollowed(Source.hf, 'Qwen'), isTrue);
      // 大小写与首尾空格都不敏感
      expect(store.isOrgFollowed(Source.hf, '  qwen '), isTrue);
      // 另一个源是独立的关注项
      expect(store.isOrgFollowed(Source.modelscope, 'Qwen'), isFalse);
    });

    test('重复关注不会产生重复条目', () {
      store.followOrg(Source.hf, 'deepseek-ai');
      store.followOrg(Source.hf, 'deepseek-ai');
      expect(store.orgFollows.length, 1);
    });

    test('空名称不入库', () {
      store.followOrg(Source.hf, '   ');
      expect(store.orgFollows, isEmpty);
    });

    test('取消关注只删对应源', () {
      store.followOrg(Source.hf, 'Qwen');
      store.followOrg(Source.modelscope, 'Qwen');
      store.unfollowOrg(Source.hf, 'Qwen');
      expect(store.isOrgFollowed(Source.hf, 'Qwen'), isFalse);
      expect(store.isOrgFollowed(Source.modelscope, 'Qwen'), isTrue);
    });
  });

  group('关注与移除的关系', () {
    test('移除会同时清掉关注（两站同名只留一条）', () {
      store.followOrg(Source.hf, 'Qwen');
      store.followOrg(Source.modelscope, 'Qwen');
      store.hideOrg('Qwen');
      expect(store.orgFollows, isEmpty);
      expect(store.isOrgHidden('qwen'), isTrue);
      expect(store.hiddenOrgCount, 1);
    });

    test('重新关注会解除移除标记，卡片能回到动态里', () {
      store.hideOrg('Qwen');
      store.followOrg(Source.hf, 'Qwen');
      expect(store.isOrgHidden('Qwen'), isFalse);
      expect(store.isOrgFollowed(Source.hf, 'Qwen'), isTrue);
    });

    test('撤销移除只清标记，不自动重新关注', () {
      store.followOrg(Source.hf, 'Qwen');
      store.hideOrg('Qwen');
      store.restoreOrg('Qwen');
      expect(store.isOrgHidden('Qwen'), isFalse);
      expect(store.isOrgFollowed(Source.hf, 'Qwen'), isFalse);
    });
  });
}
