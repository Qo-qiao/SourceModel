import 'package:cgh_app/app.dart';
import 'package:cgh_app/core/store/local_store.dart';
import 'package:cgh_app/core/theme.dart';
import 'package:cgh_app/ui/detail/detail_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// 模型介绍正文支持自由选择复制：外层 SelectionArea 跨段选取，长按弹出复制菜单。
/// 菜单文案跟随 App 内语言设置，且固定为「复制 / 分享 / 全选 / 翻译」四项：
/// 不带系统注入的 ProcessText 条目（如「系统翻译」），也不出现溢出「更多」。
void main() {
  tearDown(() => LocalStore.I.lang = 'zh');

  Future<void> pumpMarkdown(
    WidgetTester tester,
    String lang, {
    Future<String> Function(String text)? translator,
  }) async {
    LocalStore.I.lang = lang;
    final th = AppTheme.light();
    await tester.pumpWidget(MaterialApp(
      theme: th,
      locale: appLocale(lang),
      supportedLocales: appSupportedLocales,
      localizationsDelegates: appLocalizationsDelegates,
      home: Scaffold(
        body: SingleChildScrollView(
          child: SelectableMarkdownBody(
            data: '# Model Introduction\n\n'
                'Hy4.1 flash is our most cost-effective model.\n\n'
                'Second paragraph for free selection.',
            styleSheet: readmeStyleSheet(th),
            translator: translator,
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();
  }

  Future<void> longPressBody(WidgetTester tester) async {
    await tester.longPressAt(
        tester.getCenter(find.byType(SelectableMarkdownBody)));
    await tester.pumpAndSettle();
  }

  testWidgets('中文界面：选择菜单固定四项且全部中文', (tester) async {
    await pumpMarkdown(tester, 'zh');

    expect(find.byType(SelectionArea), findsOneWidget);
    await longPressBody(tester);

    expect(find.text('复制'), findsOneWidget);
    expect(find.text('分享'), findsOneWidget);
    expect(find.text('全选'), findsOneWidget);
    expect(find.text('翻译'), findsOneWidget);
    // 系统 ProcessText 注入项与溢出「更多」不再出现
    expect(find.text('系统翻译'), findsNothing);
    expect(find.byIcon(Icons.more_vert), findsNothing);
    expect(find.text('Copy'), findsNothing);
    expect(find.text('Select all'), findsNothing);
  });

  testWidgets('英文界面：选择菜单保持英文', (tester) async {
    await pumpMarkdown(tester, 'en');
    await longPressBody(tester);

    expect(find.text('Copy'), findsOneWidget);
    expect(find.text('Share'), findsOneWidget);
    expect(find.text('Select all'), findsOneWidget);
    expect(find.text('Translate'), findsOneWidget);
    expect(find.text('翻译'), findsNothing);
  });

  testWidgets('点「翻译」弹出译文弹层', (tester) async {
    await pumpMarkdown(tester, 'zh', translator: (s) async => '这是翻译结果');
    await longPressBody(tester);

    await tester.tap(find.text('翻译'));
    await tester.pumpAndSettle();

    expect(find.text('原文'), findsOneWidget);
    expect(find.text('译文'), findsOneWidget);
    expect(find.text('这是翻译结果'), findsOneWidget);
  });
}
