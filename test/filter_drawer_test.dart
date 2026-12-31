import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:cgh_app/core/constants.dart';
import 'package:cgh_app/ui/browse/filter_panel.dart';

/// 抽屉状态同步：外部改了 initial（切源 / 重置）后，面板不能还留着旧 chips
void main() {
  Widget host(Map<String, String> initial) => MaterialApp(
        home: Scaffold(
          body: FilterDrawer(
            source: Source.modelscope,
            initial: initial,
            hotSearches: const [],
            onApply: (_) {},
          ),
        ),
      );

  testWidgets('initial 变化后已选 chips 跟着变', (tester) async {
    await tester.pumpWidget(host(const {'task': 'text-generation'}));
    await tester.pumpAndSettle();
    // 切到「任务」页
    await tester.tap(find.text('任务'));
    await tester.pumpAndSettle();

    ChoiceChip chipOf(String label) => tester.widget<ChoiceChip>(
        find.ancestor(
            of: find.text(label), matching: find.byType(ChoiceChip)));

    expect(chipOf('文本生成').selected, isTrue);
    expect(chipOf('全部').selected, isFalse);

    // 外部清空（等价于切换源 / 重置）
    await tester.pumpWidget(host(const {}));
    await tester.pumpAndSettle();
    await tester.tap(find.text('任务'));
    await tester.pumpAndSettle();

    expect(chipOf('全部').selected, isTrue);
    expect(chipOf('文本生成').selected, isFalse);
  });

  testWidgets('顶部六个类别标签都渲染', (tester) async {
    await tester.pumpWidget(host(const {}));
    await tester.pumpAndSettle();
    for (final label in ['主要', '任务', '格式', '语种', '协议', '其他']) {
      expect(find.text(label), findsOneWidget, reason: label);
    }
  });
}
