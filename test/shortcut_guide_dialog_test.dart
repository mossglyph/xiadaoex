import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:nmbxd/app/utils/theme.dart';
import 'package:nmbxd/app/widgets/desktop_interactions.dart';

const _descriptions = [
  '后退 / 前进历史记录',
  '失焦/收起浮层/返回',
  '新建 / 关闭当前标签页',
  '恢复最近关闭的标签页',
  '切换下 / 上一个标签页',
  '直达第 N 个 / 最后一个标签页',
  '后台打开；中键关闭标签页',
  '刷新',
  '向下 / 向上翻屏',
];

Future<void> _pumpDialog(
  WidgetTester tester, {
  required Size size,
  Brightness brightness = Brightness.dark,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  tester.platformDispatcher.platformBrightnessTestValue = brightness;
  addTearDown(() {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
    tester.platformDispatcher.clearPlatformBrightnessTestValue();
  });
  await tester.pumpWidget(
    GetMaterialApp(
      theme: AppTheme.theme,
      darkTheme: AppTheme.darkTheme,
      themeMode: ThemeMode.system,
      home: const Scaffold(body: ShortcutCheatSheetDialog()),
    ),
  );
  await tester.pump();
}

void _expectDescriptionsAligned(WidgetTester tester) {
  final lefts = [
    for (final desc in _descriptions)
      tester.getTopLeft(find.text(desc)).dx,
  ];
  for (final left in lefts) {
    expect(left, closeTo(lefts.first, 0.1),
        reason: '说明列起点应全表对齐到同一条竖线');
  }
}

void main() {
  testWidgets('快捷键弹窗说明列对齐，按键拆成单个键帽', (tester) async {
    await _pumpDialog(tester, size: const Size(900, 900));

    _expectDescriptionsAligned(tester);
    // 组合键拆开成帽，不再整串塞进一个胶囊。
    expect(find.text('Esc'), findsOneWidget);
    expect(find.text('Ctrl'), findsWidgets);
    expect(find.text('Shift'), findsWidgets);
    expect(find.text('Ctrl + Shift + T'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('标记与标签页文案分开：查询入口叫标记，浏览容器仍叫标签页', (tester) async {
    await _pumpDialog(tester, size: const Size(900, 900));

    expect(find.text('查询串号/标记'), findsOneWidget);
    expect(find.text('查询串号/标签'), findsNothing);
    expect(find.text('新建 / 关闭当前标签页'), findsOneWidget);
    expect(find.text('后台打开；中键关闭标签页'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('长备选行均衡分行，分隔符不挂行首', (tester) async {
    await _pumpDialog(tester, size: const Size(900, 900));

    // PgUp 和 PgDn 应落在同一行，而不是 PgDn 单独挂到下一行。
    final pgUp = tester.getTopLeft(find.text('PgUp'));
    final pgDn = tester.getTopLeft(find.text('PgDn'));
    expect(pgDn.dy, closeTo(pgUp.dy, 0.1), reason: 'PgUp 与 PgDn 应在同一行');
    expect(pgDn.dx, greaterThan(pgUp.dx));

    // 任何斜杠分隔符都不应出现在按键列左边缘。
    final keyColumnLeft = tester.getTopLeft(find.text('Esc')).dx;
    for (final element in find.text('/').evaluate()) {
      final slash = tester.getTopLeft(find.byWidget(element.widget));
      expect(slash.dx, greaterThan(keyColumnLeft + 8.0), reason: '分隔符不应挂在行首');
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('窄屏下不溢出，说明列仍对齐且可滚动到底', (tester) async {
    await _pumpDialog(tester, size: const Size(360, 640));

    _expectDescriptionsAligned(tester);
    expect(tester.takeException(), isNull);

    await tester.scrollUntilVisible(
      find.text('串内切图 / 放大平移 / 缩放适配 / 旋转镜像'),
      120.0,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pump();
    expect(find.text('串内切图 / 放大平移 / 缩放适配 / 旋转镜像'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('系统深浅色切换后说明文字颜色跟随主题', (tester) async {
    await _pumpDialog(
      tester,
      size: const Size(900, 900),
      brightness: Brightness.light,
    );

    Color? descColor() =>
        tester.widget<Text>(find.text('刷新')).style?.color;
    expect(
      descColor(),
      AppTheme.theme.colorScheme.onSurface.withValues(alpha: 0.82),
    );

    tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
    // 逐帧推进主题过渡动画，确认文字不停在中间帧的插值颜色上。
    for (var i = 0; i < 30; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(
      descColor(),
      AppTheme.darkTheme.colorScheme.onSurface.withValues(alpha: 0.82),
    );
  });
}
