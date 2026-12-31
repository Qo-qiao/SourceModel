import 'package:cgh_app/core/theme.dart';
import 'package:cgh_app/ui/detail/detail_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_markdown/flutter_markdown.dart';
import 'package:flutter_test/flutter_test.dart';

/// README 里 `> [!TIP]` 引用块曾经铺了一层浅蓝底，深色主题下很难看；
/// 代码块同理。这里锁住「不铺底色」这个约定，防止以后又改回强调色。
void main() {
  Future<ThemeData> pumpTheme(WidgetTester tester, ThemeData theme) async {
    late ThemeData resolved;
    await tester.pumpWidget(MaterialApp(
      theme: theme,
      home: Builder(builder: (ctx) {
        resolved = Theme.of(ctx);
        return const SizedBox.shrink();
      }),
    ));
    return resolved;
  }

  for (final entry in {
    '浅色': AppTheme.light,
    '深色': AppTheme.dark,
  }.entries) {
    testWidgets('${entry.key}：只去引用块底色，代码块保持原样式', (tester) async {
      final th = await pumpTheme(tester, entry.value());
      final sheet = readmeStyleSheet(th);
      final base = MarkdownStyleSheet.fromTheme(th);

      // 引用块（> [!TIP] 之类）：装饰为空 = 完全透明，页面背景直接透出来
      final quote = sheet.blockquoteDecoration;
      expect(quote, isA<BoxDecoration>());
      expect((quote as BoxDecoration).color, isNull);
      expect(quote.border, isNull);

      // 代码块：必须还是默认的底色，别被顺手一起改掉
      final code = sheet.codeblockDecoration;
      expect(code, isA<BoxDecoration>());
      expect((code as BoxDecoration).color, isNotNull);
      expect(code, base.codeblockDecoration);

      // 不再额外缩进，读起来和正文一致
      expect(sheet.blockquotePadding, EdgeInsets.zero);
    });
  }

  test('摘掉 GitHub 提示块标记，正文保留', () {
    const src = '> [!TIP]\n'
        '> 如果出现重复，请把 presence_penalty 设为 1.5。\n'
        '> [!IMPORTANT]\n'
        '> 需要 transformers >= 4.51。\n';
    final out = stripAlertMarkers(src);
    expect(out.contains('[!TIP]'), isFalse);
    expect(out.contains('[!IMPORTANT]'), isFalse);
    expect(out.contains('presence_penalty'), isTrue);
    expect(out.contains('transformers >= 4.51'), isTrue);
  });

  test('普通正文里的方括号内容不动', () {
    const src = '调用 `foo[!bar]` 不受影响。';
    expect(stripAlertMarkers(src), src);
  });
}
