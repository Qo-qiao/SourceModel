import 'package:flutter_test/flutter_test.dart';
import 'package:cgh_app/core/constants.dart';
import 'package:cgh_app/core/url_resolver.dart';

/// UrlResolver 纯函数单测
void main() {
  group('HF 链接', () {
    test('模型详情', () {
      final e = UrlResolver.parse('https://huggingface.co/Qwen/Qwen3');
      expect(e, isA<ModelEntity>());
      expect((e as ModelEntity).source, Source.hf);
      expect(e.owner, 'Qwen');
      expect(e.name, 'Qwen3');
    });

    test('短域名 hf.co', () {
      final e = UrlResolver.parse('https://hf.co/black-forest-labs/FLUX.1-schnell');
      expect(e, isA<ModelEntity>());
    });

    test('hf-mirror 链接按 HF 处理', () {
      final e = UrlResolver.parse('https://hf-mirror.com/Qwen/Qwen3');
      expect(e, isA<ModelEntity>());
      expect((e as ModelEntity).source, Source.hf);
    });

    test('datasets/spaces/papers 降级浏览器', () {
      expect(UrlResolver.parse('https://huggingface.co/datasets/x/y'),
          isA<BrowserEntity>());
    });

    test('组织 / 作者主页（单段路径）', () {
      final e = UrlResolver.parse('https://huggingface.co/Qwen');
      expect(e, isA<AuthorEntity>());
      expect((e as AuthorEntity).source, Source.hf);
      expect(e.owner, 'Qwen');
    });

    test('/organizations/ 路径同样是组织主页', () {
      final e = UrlResolver.parse('https://huggingface.co/organizations/deepseek-ai');
      expect(e, isA<AuthorEntity>());
      expect((e as AuthorEntity).owner, 'deepseek-ai');
    });

    test('站点保留路径不当作作者', () {
      expect(UrlResolver.parse('https://huggingface.co/pricing'),
          isA<BrowserEntity>());
      expect(UrlResolver.parse('https://huggingface.co/tasks'),
          isA<BrowserEntity>());
    });
  });

  group('魔搭 链接', () {
    test('魔搭模型', () {
      final e = UrlResolver.parse(
          'https://modelscope.cn/models/Qwen/Qwen2.5-72B-Instruct');
      expect(e, isA<ModelEntity>());
      expect((e as ModelEntity).source, Source.modelscope);
    });

    test('组织主页 /organization/xxx', () {
      final e = UrlResolver.parse('https://modelscope.cn/organization/qwen');
      expect(e, isA<AuthorEntity>());
      expect((e as AuthorEntity).source, Source.modelscope);
      expect(e.owner, 'qwen');
    });

    test('/models/{owner} 按作者主页处理', () {
      final e = UrlResolver.parse('https://modelscope.cn/models/Qwen');
      expect(e, isA<AuthorEntity>());
    });
  });

  group('搜索框链接识别', () {
    test('链接能识别，普通关键词不识别', () {
      expect(UrlResolver.linkOf('https://huggingface.co/Qwen/Qwen3'),
          isA<ModelEntity>());
      expect(UrlResolver.linkOf('https://huggingface.co/Qwen'),
          isA<AuthorEntity>());
      expect(UrlResolver.linkOf('qwen3'), isNull);
      expect(UrlResolver.linkOf('https://huggingface.co/pricing'), isNull);
    });
  });

  group('GitHub 链接已移除（降级浏览器）', () {
    test('github.com 不再解析为站内实体', () {
      expect(UrlResolver.parse('https://github.com/QwenLM/Qwen3'),
          isA<BrowserEntity>());
    });
  });

  group('安全与降级', () {
    test('非白名单域名', () {
      expect(UrlResolver.parse('https://evil.com/x'), isA<BrowserEntity>());
    });

    test('http 明文拒绝', () {
      expect(UrlResolver.parse('http://huggingface.co/Qwen/Qwen3'), isA<BrowserEntity>());
    });

    test('user@host 拒绝', () {
      expect(UrlResolver.parse('https://user@huggingface.co/Qwen/Qwen3'), isA<BrowserEntity>());
    });

    test('超长链接拒绝', () {
      final e = UrlResolver.parse('https://huggingface.co/Qwen/Qwen3?q=${'a' * 3000}');
      expect(e, isA<BrowserEntity>());
    });

    test('空链接', () {
      expect(UrlResolver.parse(''), isA<BrowserEntity>());
    });
  });
}
