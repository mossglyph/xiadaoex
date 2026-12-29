import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nmbxd/app/data/services/version.dart';
import 'package:nmbxd/app/modules/settings.dart';
import 'package:nmbxd/app/utils/url.dart';

void main() {
  group('CheckAppVersionService.parseReleaseTag', () {
    test('解析 release tag，非法输入返回 null', () {
      const cases = <(String?, String?, String)>[
        ('', null, '空字符串返回 null，不再抛 FormatException'),
        (null, null, 'null 返回 null'),
        ('v', null, '只有 v 前缀返回 null'),
        ('v0.0.2+2', '0.0.2', '带 v 前缀和 build 后缀的 tag 正常解析'),
        ('0.0.2', '0.0.2', '不带前缀的版本号正常解析'),
        ('  v0.0.2  ', '0.0.2', '首尾空白会被去掉'),
        ('不是版本号', null, '乱码字符串返回 null'),
        ('abc', null, '乱码字符串返回 null'),
      ];
      for (final (input, expected, reason) in cases) {
        expect(
          CheckAppVersionService.parseReleaseTag(input),
          expected,
          reason: reason,
        );
      }
    });
  });

  group('Urls.appFeedback', () {
    test('反馈入口指向本仓库的 GitHub Issues', () {
      expect(Urls.appFeedback, 'https://github.com/mossglyph/xiadaoex/issues');
      expect(Urls.appFeedback, startsWith(Urls.appSource));
    });
  });

  testWidgets('更新记录按 Markdown 渲染，不显示标记符号', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: ChangelogMarkdown(
              '# 更新记录\n\n'
              '## v0.0.1\n\n'
              '- **宽屏**布局，按 `Ctrl+Shift+T` 恢复标签页。\n'
              '- [源码](https://example.com)\n',
            ),
          ),
        ),
      ),
    );

    expect(find.byType(MarkdownBody), findsOneWidget);
    expect(find.textContaining('更新记录'), findsWidgets);
    expect(find.textContaining('宽屏'), findsWidgets);
    expect(find.textContaining('Ctrl+Shift+T'), findsWidgets);
    expect(find.textContaining('**'), findsNothing);
    expect(find.textContaining('`'), findsNothing);
    expect(find.textContaining('##'), findsNothing);
  });
}
