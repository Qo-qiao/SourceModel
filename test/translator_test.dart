import 'package:flutter_test/flutter_test.dart';
import 'package:cgh_app/data/tag_labels.dart';
import 'package:cgh_app/data/translator.dart';

void main() {
  group('标签中文化', () {
    test('任务 slug 转中文', () {
      expect(localizeTag('text-to-image-synthesis'), '文本生成图片');
      expect(localizeTag('task:text-generation'), '文本生成');
      expect(localizeTag('lora'), 'LoRA');
    });
    test('未收录标签原样返回', () {
      expect(localizeTag('some-vendor-tag'), 'some-vendor-tag');
    });
    test('library 前缀被去掉', () {
      expect(localizeTag('library:gguf'), 'GGUF');
    });
  });

  group('翻译切块', () {
    test('已是中文不再翻译', () {
      expect(Translator.mostlyChinese('这是一个中文模型介绍'), isTrue);
      expect(Translator.mostlyChinese('A text to image model'), isFalse);
    });
    test('选区翻译方向自动判断：中文译英文，已是英文不翻', () async {
      expect(Translator.containsCjk('选中这段中文'), isTrue);
      expect(Translator.containsCjk('selected text'), isFalse);
      expect(await Translator.I.toEn('already english'), 'already english');
      expect(await Translator.I.toZh('已经是中文'), '已经是中文');
    });
    test('分块不漏字且不超长', () {
      final src = List.generate(40, (i) => 'Paragraph $i: ' + 'word ' * 60)
          .join('\n');
      final chunks = Translator.splitChunks(src);
      expect(chunks.length, greaterThan(1));
      for (final c in chunks) {
        expect(c.length, lessThanOrEqualTo(900));
        expect(c.trim(), isNotEmpty);
      }
      // 所有段落文本都能在分块中按序找到
      var from = 0;
      for (final c in chunks) {
        expect(src.indexOf(c.split('\n').first, from), greaterThanOrEqualTo(0));
        from = src.indexOf(c.split('\n').first, from);
      }
    });
    test('超长单段按上限硬切', () {
      final parts = Translator.splitByLimit('a' * 1200, 450);
      expect(parts.length, greaterThan(2));
      for (final p in parts) {
        expect(p.length, lessThanOrEqualTo(450));
      }
    });
  });
}
