import 'package:cgh_app/ui/widgets/double_back_exit.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// 根页面二次返回确认：防止全面屏侧边左右滑动返回时误触直接退出到桌面。
void main() {
  final exitCalls = <MethodCall>[];

  setUp(() {
    exitCalls.clear();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'SystemNavigator.pop') exitCalls.add(call);
      return null;
    });
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, null);
  });

  Future<void> pumpRoot(WidgetTester tester) async {
    await tester.pumpWidget(const MaterialApp(
      home: DoubleBackExit(
        child: Scaffold(body: Center(child: Text('root'))),
      ),
    ));
  }

  Future<void> triggerBack(WidgetTester tester) async {
    final nav = tester.state<NavigatorState>(find.byType(Navigator));
    await nav.maybePop();
    await tester.pump();
  }

  testWidgets('第一次返回只提示，不退出', (tester) async {
    await pumpRoot(tester);
    await triggerBack(tester);

    expect(find.text('再滑一次返回桌面'), findsOneWidget);
    expect(exitCalls, isEmpty);
    expect(find.text('root'), findsOneWidget);
  });

  testWidgets('时间窗内第二次返回才退出到桌面', (tester) async {
    await pumpRoot(tester);
    await triggerBack(tester);
    await tester.pump(const Duration(milliseconds: 300));
    await triggerBack(tester);

    expect(exitCalls.length, 1);
  });

  testWidgets('超过时间窗后再返回，重新开始计时不退出', (tester) async {
    await pumpRoot(tester);
    await triggerBack(tester);
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    await triggerBack(tester);

    expect(exitCalls, isEmpty);
    expect(find.text('再滑一次返回桌面'), findsOneWidget);
  });
}
