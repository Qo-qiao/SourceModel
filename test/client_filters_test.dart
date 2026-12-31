import 'package:flutter_test/flutter_test.dart';
import 'package:cgh_app/data/client_filters.dart';
import 'package:cgh_app/data/unified_card.dart';

UnifiedCard msCard(Map<String, dynamic> raw, {String title = 'm', String sub = 'ns'}) =>
    UnifiedCard(source: '魔搭', itemId: 'ns/m', title: title, subtitle: sub, raw: raw);

void main() {
  group('魔搭 任务筛选（Tasks[{Name}]）', () {
    test('命中任务', () {
      final c = msCard({
        'Path': 'mlx-community', 'Name': 'm1',
        'Tasks': [
          {'Name': 'text-generation', 'Zh': '文本生成'}
        ],
        'Tags': ['safetensors'],
      });
      expect(matchCardFilters({'task': 'text-generation'}, c), isTrue);
    });
    test('任务不符被过滤', () {
      final c = msCard({
        'Path': 'mlx-community', 'Name': 'm1',
        'Tasks': [
          {'Name': 'image-text-to-text'}
        ],
      });
      expect(matchCardFilters({'task': 'text-generation'}, c), isFalse);
    });
    test('无任务字段被过滤', () {
      final c = msCard({'Path': 'a', 'Name': 'b'});
      expect(matchCardFilters({'task': 'text-generation'}, c), isFalse);
    });
  });

  group('HF 语种筛选（tags 里的语言码）', () {
    test('tags 含 zh 命中（HF 列表无 language 字段）', () {
      final c = UnifiedCard(
          source: 'HF', itemId: 'Qwen/m', title: 'm',
          author: 'Qwen', raw: {'id': 'Qwen/m', 'tags': ['zh', 'en', 'license:mit']});
      expect(matchCardFilters({'language': 'zh'}, c), isTrue);
      expect(matchCardFilters({'language': 'ja'}, c), isFalse);
    });
    test('zh-CN 写法按主语言命中', () {
      final c = UnifiedCard(
          source: 'HF', itemId: 'a/m', title: 'm',
          author: 'a', raw: {'id': 'a/m', 'language': ['zh-CN']});
      expect(matchCardFilters({'language': 'zh'}, c), isTrue);
    });
  });

  group('魔搭 格式筛选（tags / 名称）', () {
    test('tags 命中', () {
      final c = msCard({'Tags': ['mlx', 'gguf']}, title: 'm1');
      expect(matchCardFilters({'library': 'gguf'}, c), isTrue);
    });
    test('Libraries 字段命中（结构化字段）', () {
      final c = msCard({
        'Libraries': ['gguf', 'pytorch'],
      }, title: 'm2');
      expect(matchCardFilters({'library': 'gguf'}, c), isTrue);
    });
    test('仅模型名含关键字不算命中（避免结果与实际不符）', () {
      final c = msCard({'Tags': []}, title: 'Qwen3-GGUF');
      expect(matchCardFilters({'library': 'gguf'}, c), isFalse);
    });
    test('不匹配被过滤', () {
      final c = msCard({'Tags': ['safetensors']}, title: 'hd-media');
      expect(matchCardFilters({'library': 'gguf'}, c), isFalse);
    });
  });

  group('HF 格式筛选（library_name / tags）', () {
    test('library_name 命中', () {
      final c = UnifiedCard(
          source: 'HF',
          itemId: 'a/b',
          title: 'a/b',
          raw: {'library_name': 'gguf', 'tags': ['gguf']});
      expect(matchCardFilters({'library': 'gguf'}, c), isTrue);
    });
    test('tags 命中 safetensors', () {
      final c = UnifiedCard(
          source: 'HF',
          itemId: 'a/b',
          title: 'a/b',
          raw: {'library_name': 'transformers', 'tags': ['safetensors', 'pytorch']});
      expect(matchCardFilters({'library': 'safetensors'}, c), isTrue);
    });
    test('library: 前缀 tags 命中', () {
      final c = UnifiedCard(
          source: 'HF', itemId: 'a/b', title: 'a/b',
          raw: {'tags': ['library:onnx']});
      expect(matchCardFilters({'library': 'onnx'}, c), isTrue);
    });
    test('不匹配被过滤', () {
      final c = UnifiedCard(
          source: 'HF', itemId: 'a/b', title: 'a/b',
          raw: {'library_name': 'sentence-transformers', 'tags': ['safetensors']});
      expect(matchCardFilters({'library': 'gguf'}, c), isFalse);
    });
  });

  group('魔搭 开源协议（License）', () {
    test('apache-2.0 命中官网两种写法', () {
      expect(
          matchCardFilters({'license': 'apache-2.0'},
              msCard({'License': 'apache-2.0'})),
          isTrue);
      expect(
          matchCardFilters({'license': 'apache-2.0'},
              msCard({'License': 'Apache License 2.0'})),
          isTrue);
    });
    test('mit 命中 "MIT License" 写法', () {
      expect(
          matchCardFilters({'license': 'mit'}, msCard({'License': 'MIT License'})),
          isTrue);
    });
    test('cc-by-nc-nd 命中 cc-by-nc-nd-4.0 写法', () {
      expect(
          matchCardFilters({'license': 'cc-by-nc-nd'},
              msCard({'License': 'cc-by-nc-nd-4.0'})),
          isTrue);
    });
    test('协议不符被过滤', () {
      expect(
          matchCardFilters({'license': 'mit'}, msCard({'License': 'gpl-3.0'})),
          isFalse);
    });
  });

  group('魔搭 结构（ModelType）', () {
    test('qwen3 命中', () {
      final c = msCard({
        'ModelType': ['qwen3'],
        'Architectures': ['Qwen3ForCausalLM'],
      });
      expect(matchCardFilters({'architecture': 'qwen3'}, c), isTrue);
    });
    test('qwen2 不误命中 qwen2_5_vl', () {
      final c = msCard({
        'ModelType': ['qwen2_5_vl'],
      });
      expect(matchCardFilters({'architecture': 'qwen2'}, c), isFalse);
    });
  });

  group('魔搭 语种（Language）', () {
    test('中文命中 zh / cn', () {
      expect(matchCardFilters({'language': 'zh'}, msCard({'Language': ['zh']})),
          isTrue);
      expect(matchCardFilters({'language': 'zh'}, msCard({'Language': ['cn']})),
          isTrue);
    });
    test('语种字段为空/缺失时被过滤', () {
      expect(matchCardFilters({'language': 'zh'}, msCard({'Language': null})),
          isFalse);
      expect(matchCardFilters({'language': 'zh'}, msCard({})), isFalse);
    });
  });

  group('任务分类分组取值（官网真实 slug）', () {
    test('语音识别 auto-speech-recognition 命中', () {
      final c = msCard({
        'Tasks': [
          {'Name': 'auto-speech-recognition', 'ChineseName': '语音识别'}
        ],
      });
      expect(
          matchCardFilters({'task': 'auto-speech-recognition'}, c), isTrue);
    });
    test('音频分类 / 光学字符识别 命中', () {
      for (final t in ['audio-classification', 'ocr']) {
        final c = msCard({
          'Tasks': [
            {'Name': t}
          ],
        });
        expect(matchCardFilters({'task': t}, c), isTrue, reason: t);
      }
    });
    test('蛋白质结构生成 protein-structure 命中', () {
      final c = msCard({
        'Tasks': [
          {'Name': 'protein-structure', 'ChineseName': '蛋白质结构生成'}
        ],
      });
      expect(matchCardFilters({'task': 'protein-structure'}, c), isTrue);
    });
  });

  group('发布方：仅企业 / 组织', () {
    test('魔搭：组织条目保留，个人条目被过滤', () {
      final org = msCard({
        'Path': 'iic', 'Name': 'm',
        'Organization': {'Id': 1, 'Name': 'iic', 'FullName': '通义实验室'},
      });
      final personal = msCard({
        'Path': 'alice', 'Name': 'm',
        'Organization': {'Id': 0, 'Name': '', 'FullName': ''},
      });
      expect(matchCardFilters({'org': 'org'}, org), isTrue);
      expect(matchCardFilters({'org': 'org'}, personal), isFalse);
    });
    test('HF：按 orgByAuthor 判定，未知归属不误杀', () {
      UnifiedCard hfCard(String author) => UnifiedCard(
          source: 'HF', itemId: '$author/m', title: 'm',
          author: author, raw: {'id': '$author/m'});
      expect(matchCardFilters({'org': 'org'}, hfCard('Qwen'),
              orgByAuthor: {'Qwen': true}),
          isTrue);
      expect(matchCardFilters({'org': 'org'}, hfCard('alice'),
              orgByAuthor: {'alice': false}),
          isFalse);
      // 未解析（网络失败 / 超出单批上限）时保留，避免把组织模型误杀
      expect(matchCardFilters({'org': 'org'}, hfCard('unknown'),
              orgByAuthor: const {}),
          isTrue);
    });
  });

  test('空筛选全通过', () {
    final c = msCard({});
    expect(matchCardFilters({}, c), isTrue);
    expect(
        matchCardFilters(
            {
              'task': '', 'library': '', 'license': '', 'architecture': '',
              'language': '', 'other': '', 'org': '',
            },
            c),
        isTrue);
  });

  group('多选字段：同字段内 OR、字段之间 AND', () {
    test('格式多选命中任一即可', () {
      final gguf = msCard({'Tags': ['gguf']});
      final safe = msCard({'Tags': ['safetensors']});
      final onnx = msCard({'Tags': ['onnx']});
      const f = {'library': 'gguf,safetensors'};
      expect(matchCardFilters(f, gguf), isTrue);
      expect(matchCardFilters(f, safe), isTrue);
      expect(matchCardFilters(f, onnx), isFalse);
    });
    test('协议 + 语种多选：字段之间仍要同时满足', () {
      final hit = msCard({'License': 'mit', 'Language': ['zh']});
      final miss = msCard({'License': 'mit', 'Language': ['ja']});
      const f = {'license': 'mit,apache-2.0', 'language': 'zh,en'};
      expect(matchCardFilters(f, hit), isTrue);
      expect(matchCardFilters(f, miss), isFalse);
    });
    test('HF 格式多选', () {
      final c = UnifiedCard(
          source: 'HF', itemId: 'a/b', title: 'a/b',
          raw: {'library_name': 'transformers', 'tags': ['safetensors']});
      expect(matchCardFilters({'library': 'gguf,safetensors'}, c), isTrue);
      expect(matchCardFilters({'library': 'gguf,onnx'}, c), isFalse);
    });
  });

  test('任务+格式组合筛选', () {
    final hit = msCard({
      'Tasks': [
        {'Name': 'text-generation'}
      ],
      'Tags': ['gguf'],
    });
    expect(matchCardFilters({'task': 'text-generation', 'library': 'gguf'}, hit), isTrue);
    final miss = msCard({
      'Tasks': [
        {'Name': 'text-generation'}
      ],
      'Tags': ['safetensors'],
    });
    expect(matchCardFilters({'task': 'text-generation', 'library': 'gguf'}, miss), isFalse);
  });
}
