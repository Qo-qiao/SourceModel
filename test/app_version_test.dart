import 'dart:io';

import 'package:cgh_app/core/constants.dart';
import 'package:flutter_test/flutter_test.dart';

/// 版本号防漂移：界面显示用 [AppMeta]，打包用 pubspec.yaml 的 `version:`。
/// 这两处必须同步，否则会出现「装了 1.3.1 的包，设置页还写着 1.3.0」。
void main() {
  group('版本号与 pubspec 对齐', () {
    late String pubspec;

    setUpAll(() {
      // flutter test 的工作目录就是包根目录
      pubspec = File('pubspec.yaml').readAsStringSync();
    });

    test('AppMeta.version 等于 pubspec 的版本名', () {
      final m = RegExp(r'^version:\s*(\d+\.\d+\.\d+)', multiLine: true)
          .firstMatch(pubspec);
      expect(m, isNotNull, reason: 'pubspec.yaml 里没有 version: 段');
      expect(AppMeta.version, m!.group(1));
    });

    test('AppMeta.build 等于 pubspec 的 build number', () {
      final m = RegExp(r'^version:\s*\d+\.\d+\.\d+\+(\d+)', multiLine: true)
          .firstMatch(pubspec);
      expect(m, isNotNull, reason: 'pubspec.yaml 的 version 没带 +build');
      expect(AppMeta.build, int.parse(m!.group(1)!));
    });

    test('展示文案带 v 前缀', () {
      expect(AppMeta.display, 'v${AppMeta.version}');
    });
  });
}
