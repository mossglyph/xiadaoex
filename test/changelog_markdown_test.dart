import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nmbxd/app/modules/settings.dart';

void main() {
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

  test('更新记录只讲霞岛EX 的新特性，没有原版的旧版本号', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final changelog = await rootBundle.loadString('CHANGELOG.md');

    expect(changelog, contains('## v0.0.1'));
    expect(changelog, contains('引用默认展开'));
    expect(changelog, isNot(contains('v0.5.2')));
    expect(changelog, isNot(contains('v0.1.0')));
  });

  test('README 只讲新特性，没有继承功能清单', () {
    final readme = File('README.md').readAsStringSync();

    expect(readme, contains('引用默认展开'));
    expect(readme, contains('版块按官方分组'));
    expect(readme, isNot(contains('继承自原版霞岛的功能')));
  });
}
