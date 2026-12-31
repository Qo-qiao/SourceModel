import 'package:flutter_test/flutter_test.dart';
import 'package:cgh_app/core/constants.dart';
import 'package:cgh_app/ui/browse/filter_panel.dart';

/// 筛选项结构测试：两个站点共用同一套面板样式（字段顺序 / 控件类型 / 取值范围）
void main() {
  test('两个站点的筛选项字段顺序一致', () {
    final hf = buildFilterFields(source: Source.hf).map((f) => f.key).toList();
    final ms =
        buildFilterFields(source: Source.modelscope).map((f) => f.key).toList();
    expect(hf, ['pipeline_tag', 'library', 'license', 'other', 'language', 'org']);
    expect(ms, ['task', 'library', 'license', 'architecture', 'language', 'org']);
    expect(hf.length, ms.length, reason: '两源字段数应一致，只有「结构 / 其他特性」一项按站点能力替换');
  });

  test('任务分类都按模态分组，首组首项为「全部」，且组内无重复取值', () {
    for (final src in [Source.hf, Source.modelscope]) {
      final f = buildFilterFields(source: src).first;
      expect(f.isGrouped, isTrue, reason: src.name);
      expect(f.groups.first.$1, '多模态', reason: src.name);
      expect(f.groups.first.$2.first, ('', '全部'), reason: src.name);
      final ids = f.groups
          .expand((g) => g.$2)
          .map((o) => o.$1)
          .where((e) => e.isNotEmpty)
          .toList();
      expect(ids.toSet().length, ids.length, reason: '${src.name} 任务取值重复');
    }
  });

  test('HF 任务分类覆盖官方 52 个 pipeline_tag', () {
    final f = buildFilterFields(source: Source.hf).first;
    final ids = f.groups
        .expand((g) => g.$2)
        .map((o) => o.$1)
        .where((e) => e.isNotEmpty)
        .toSet();
    expect(ids.length, 52);
    expect(
        ids,
        containsAll([
          'text-generation',
          'image-text-to-text',
          'automatic-speech-recognition',
          'tabular-regression',
          'time-series-forecasting',
        ]));
  });

  test('魔搭任务分类覆盖官网 75 个常用 Tasks', () {
    final f = buildFilterFields(source: Source.modelscope).first;
    final ids = f.groups
        .expand((g) => g.$2)
        .map((o) => o.$1)
        .where((e) => e.isNotEmpty)
        .toSet();
    expect(ids.length, 75);
    expect(ids, containsAll(['text-to-image-synthesis', 'ocr', 'protein-structure']));
  });

  test('发布方字段两源都有，并说明只显示企业 / 组织', () {
    for (final src in [Source.hf, Source.modelscope]) {
      final f = buildFilterFields(source: src).last;
      expect(f.key, 'org', reason: src.name);
      expect(f.options.map((o) => o.$1).toList(), ['', 'org'], reason: src.name);
      expect(f.note, isNotEmpty, reason: src.name);
    }
  });

  test('每个单选字段首项都是「全部」', () {
    for (final src in [Source.hf, Source.modelscope]) {
      for (final f in buildFilterFields(source: src).where((f) => f.isSelect)) {
        expect(f.options.first, ('', '全部'), reason: '${src.name}/${f.key}');
      }
    }
  });

  test('格式 / 协议 / 语种等字段支持多选（不选 = 全部，无「全部」选项）', () {
    for (final src in [Source.hf, Source.modelscope]) {
      final fields = buildFilterFields(source: src);
      for (final key in ['library', 'license', 'language']) {
        final f = fields.firstWhere((e) => e.key == key, orElse: () => fields.first);
        expect(f.key, key, reason: '${src.name}/$key');
        expect(f.isMulti, isTrue, reason: '${src.name}/$key');
        expect(f.options.any((o) => o.$1.isEmpty), isFalse,
            reason: '${src.name}/$key 多选不应含空值选项');
      }
    }
  });
}
