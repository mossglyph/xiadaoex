import 'package:flutter_test/flutter_test.dart';
import 'package:nmbxd/app/data/services/version.dart';

void main() {
  group('CheckAppVersionService.parseReleaseTag', () {
    test('空字符串返回 null，不再抛 FormatException', () {
      expect(CheckAppVersionService.parseReleaseTag(''), isNull);
    });

    test('null 返回 null', () {
      expect(CheckAppVersionService.parseReleaseTag(null), isNull);
    });

    test('只有 v 前缀返回 null', () {
      expect(CheckAppVersionService.parseReleaseTag('v'), isNull);
    });

    test('带 v 前缀和 build 后缀的 tag 正常解析', () {
      expect(CheckAppVersionService.parseReleaseTag('v0.0.2+2'), '0.0.2');
    });

    test('不带前缀的版本号正常解析', () {
      expect(CheckAppVersionService.parseReleaseTag('0.0.2'), '0.0.2');
    });

    test('首尾空白会被去掉', () {
      expect(CheckAppVersionService.parseReleaseTag('  v0.0.2  '), '0.0.2');
    });

    test('乱码字符串返回 null', () {
      expect(CheckAppVersionService.parseReleaseTag('不是版本号'), isNull);
      expect(CheckAppVersionService.parseReleaseTag('abc'), isNull);
    });
  });
}
