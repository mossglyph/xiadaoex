import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:nmbxd/app/utils/theme.dart';
import 'package:nmbxd/app/widgets/forum_list.dart';
import 'package:nmbxd/app/widgets/forum_name.dart';

Color? _spanColor(WidgetTester tester, String text) {
  for (final richText in tester.widgetList<RichText>(find.byType(RichText))) {
    Color? found;
    richText.text.visitChildren((span) {
      if (span is TextSpan && (span.text ?? '').contains(text)) {
        found = span.style?.color;
        return false;
      }
      return true;
    });
    if (found != null) return found;
  }
  return null;
}

Future<void> _switchBrightness(
  WidgetTester tester,
  Brightness brightness,
) async {
  tester.platformDispatcher.platformBrightnessTestValue = brightness;
  // 逐帧推进主题过渡动画，模拟真机上每一帧都重建。
  // 一次跳过动画测不出中间帧样式被缓存下来的问题。
  for (var i = 0; i < 30; i++) {
    await tester.pump(const Duration(milliseconds: 16));
  }
}

void main() {
  testWidgets('系统白天黑夜切换时版块名和主题颜色跟随主题', (tester) async {
    tester.platformDispatcher.platformBrightnessTestValue = Brightness.light;
    addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);

    await tester.pumpWidget(
      GetMaterialApp(
        theme: AppTheme.theme,
        darkTheme: AppTheme.darkTheme,
        themeMode: ThemeMode.system,
        home: Scaffold(
          body: ListView(
            children: [
              ListTile(
                title: ForumNameText(
                  forumName: '综合版1',
                  maxLines: 1,
                  forumNameCache: ForumNameStyle.bodyLarge,
                ),
              ),
              ListTile(
                title: ForumNameText(
                  forumName: '速报2',
                  maxLines: 1,
                  forumNameCache: ForumNameStyle.bodySmallWithHeaderColor,
                ),
              ),
              Builder(
                builder: (context) => Text(
                  '分组标题探针',
                  style: TextStyle(color: forumGroupHeaderColor(context)),
                ),
              ),
              Builder(
                builder: (context) => Text(
                  '主题颜色探针',
                  style: TextStyle(color: AppTheme.specialTextColorOf(context)),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pump();

    final lightColor = _spanColor(tester, '综合版1');
    expect(lightColor, isNotNull);
    expect(lightColor, isNot(AppTheme.colorDark));
    expect(_spanColor(tester, '速报2'), AppTheme.headerColor);

    await _switchBrightness(tester, Brightness.dark);

    expect(
      _spanColor(tester, '综合版1'),
      AppTheme.colorDark,
      reason:
          '系统切到黑夜后版块名应使用深色主题文字色，'
          '不能停在主题过渡动画中间帧的插值颜色上',
    );
    expect(_spanColor(tester, '速报2'), AppTheme.headerColor);
    expect(
      tester.widget<Text>(find.text('分组标题探针')).style?.color,
      Colors.red.shade300,
    );
    expect(
      tester.widget<Text>(find.text('主题颜色探针')).style?.color,
      AppTheme.colorDark,
    );

    await _switchBrightness(tester, Brightness.light);

    expect(
      _spanColor(tester, '综合版1'),
      lightColor,
      reason: '系统切回白天后版块名应回到浅色主题文字色',
    );
    expect(
      tester.widget<Text>(find.text('分组标题探针')).style?.color,
      Colors.red.shade700,
    );
    expect(
      tester.widget<Text>(find.text('主题颜色探针')).style?.color,
      AppTheme.primaryColorLight,
    );
  });
}
