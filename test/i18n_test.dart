import 'package:cgh_app/core/constants.dart';
import 'package:cgh_app/core/format.dart';
import 'package:cgh_app/core/i18n.dart';
import 'package:cgh_app/core/store/local_store.dart';
import 'package:cgh_app/data/tag_labels.dart';
import 'package:cgh_app/ui/browse/filter_panel.dart';
import 'package:flutter_test/flutter_test.dart';

/// 中英切换：默认中文不变；英文界面下格式化 / 标签 / 筛选面板 / 来源角标切到英文
void main() {
  tearDown(() => LocalStore.I.lang = 'zh');

  test('默认中文', () {
    LocalStore.I.lang = 'zh';
    expect(tr('设置', 'Settings'), '设置');
    expect(fmtCount(12000), '1.2万');
    expect(fmtAgo(DateTime.now().subtract(const Duration(minutes: 5))), '5 分钟前');
    expect(localizeTag('text-to-image'), '文生图');
    expect(buildFilterFields(source: Source.hf).first.label, '任务分类');
    expect(FilterSection.main.label, '主要');
  });

  test('英文界面', () {
    LocalStore.I.lang = 'en';
    expect(tr('设置', 'Settings'), 'Settings');
    expect(fmtCount(1200000), '1.2M');
    expect(fmtAgo(DateTime.now().subtract(const Duration(hours: 3))), '3h ago');
    expect(localizeTag('text-to-image'), 'Text to Image');
    expect(localizeTag('lora'), 'LoRA');
    expect(localizeTag('task:text-generation'), 'Text Generation');
    expect(localizeTag('中文标签'), '中文标签');

    final hf = buildFilterFields(source: Source.hf);
    expect(hf.first.label, 'Task');
    expect(hf.first.groups.first.$1, 'Multimodal');
    expect(hf.first.groups.first.$2.first, ('', 'All'));
    expect(FilterSection.main.label, 'Main');
    expect(FilterSection.task.label, 'Tasks');
    // 取值 key 不受翻译影响
    final ids = hf.first.groups
        .expand((g) => g.$2)
        .map((o) => o.$1)
        .where((e) => e.isNotEmpty)
        .toSet();
    expect(ids.length, 52);
    expect(ids, contains('text-to-image'));

    final ms = buildFilterFields(source: Source.modelscope);
    expect(ms.first.label, 'Task');
    expect(ms.last.label, 'Publisher');
    expect(ms.last.options.last.$2, 'Organizations only');
  });
}
