import 'package:flutter_test/flutter_test.dart';
import 'package:nmbxd/app/utils/url.dart';

void main() {
  group('Urls.appFeedback', () {
    test('反馈入口指向本仓库的 GitHub Issues', () {
      expect(Urls.appFeedback, 'https://github.com/mossglyph/xiadaoex/issues');
    });

    test('反馈地址与源码地址同属一个仓库', () {
      expect(Urls.appFeedback, startsWith(Urls.appSource));
    });
  });
}
