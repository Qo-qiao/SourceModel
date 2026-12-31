import 'package:cgh_app/data/update_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('版本更新比较', () {
    test('远端版本更高时返回 true', () {
      expect(isNewerVersion('1.3.6', '1.3.5'), isTrue);
      expect(isNewerVersion('1.4.0', '1.3.9'), isTrue);
      expect(isNewerVersion('2.0.0', '1.9.9'), isTrue);
    });

    test('相同或更低版本不提示更新', () {
      expect(isNewerVersion('1.3.5', '1.3.5'), isFalse);
      expect(isNewerVersion('1.3.4', '1.3.5'), isFalse);
      expect(isNewerVersion('1.2.9', '1.3.5'), isFalse);
    });

    test('带后缀/前缀的 tag 也能正确比较', () {
      expect(isNewerVersion('1.3.6-beta', '1.3.5'), isTrue);
      expect(isNewerVersion('v1.3.5', '1.3.5'), isFalse);
    });
  });
}
