import 'package:flutter_test/flutter_test.dart';
import 'package:cgh_app/core/img_url.dart';

/// 图片地址瘦身规则：魔搭 OSS 直接向服务端要小图 + WebP，其它站保持原样
void main() {
  const ms = 'https://resources.modelscope.cn/avatar/763ba0f4-2937-4e94-9dcc-392e9a327f67.png';
  const msTypo = 'https://resouces.modelscope.cn/avatar/ce66f246-537f-4582-86c6-aea46b80b709.jpeg';
  const hf = 'https://cdn-avatars.huggingface.co/v1/production/uploads/6603/a.png';

  group('魔搭 / OSS', () {
    test('头像按宽度取图并转 WebP', () {
      final u = ImgUrl.thumb(ms, width: 96);
      expect(u, contains('x-oss-process=image/resize,w_96/format,webp/quality,q_82'));
      expect(u.startsWith(ms), isTrue);
    });

    test('旧域名（少一个 r）同样处理', () {
      expect(ImgUrl.thumb(msTypo, width: 64), contains('resize,w_64'));
    });

    test('已带查询串时用 & 拼接', () {
      final u = ImgUrl.thumb('$ms?v=2', width: 96);
      expect(u, contains('?v=2&x-oss-process='));
    });

    test('已有处理参数不重复叠加', () {
      final src = '$ms?x-oss-process=image/resize,w_300';
      expect(ImgUrl.thumb(src, width: 96), src);
    });

    test('宽度越界时收敛到合法范围', () {
      expect(ImgUrl.thumb(ms, width: 4), contains('w_16'));
      expect(ImgUrl.thumb(ms, width: 9999), contains('w_4096'));
    });
  });

  group('其它站', () {
    test('HF 头像 CDN 原样返回（不支持服务端裁剪）', () {
      expect(ImgUrl.thumb(hf, width: 96), hf);
    });

    test('空地址原样返回', () {
      expect(ImgUrl.thumb('', width: 96), '');
    });

    test('非法地址不抛异常', () {
      expect(ImgUrl.thumb('not a url', width: 96), 'not a url');
    });
  });

  group('尺寸预算', () {
    test('头像按 2x 且不超过 128', () {
      expect(ImgUrl.avatarPx(18, 3), 54);
      expect(ImgUrl.avatarPx(56, 3), 128);
      expect(ImgUrl.avatarPx(18, 1), 24);
    });

    test('正文图上限 1440', () {
      expect(ImgUrl.contentPx(390, 3), 1170);
      expect(ImgUrl.contentPx(1080, 3), 1440);
    });
  });
}
