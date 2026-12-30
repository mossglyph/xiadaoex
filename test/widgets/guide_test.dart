import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:nmbxd/app/data/services/settings.dart';
import 'package:nmbxd/app/utils/theme.dart';
import 'package:nmbxd/app/widgets/desktop_interactions.dart';
import 'package:nmbxd/app/widgets/guide.dart';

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
    for (final desc in _descriptions) tester.getTopLeft(find.text(desc)).dx,
  ];
  for (final left in lefts) {
    expect(left, closeTo(lefts.first, 0.1), reason: '说明列起点应全表对齐到同一条竖线');
  }
}

void main() {
  testWidgets('标记与标签页文案分开：查询入口叫标记，浏览容器仍叫标签页', (tester) async {
    await _pumpDialog(tester, size: const Size(900, 900));

    expect(find.text('查询串号/标记'), findsOneWidget);
    expect(find.text('查询串号/标签'), findsNothing);
    expect(find.text('新建 / 关闭当前标签页'), findsOneWidget);
    expect(find.text('后台打开；中键关闭标签页'), findsOneWidget);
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

  group('Guide widgets without ShowCaseWidget ancestor (desktop wide mode)', () {
    testWidgets(
      'FloatingButtonGuide and ThreadGuide render child without throwing when ShowCaseWidget is absent',
      (tester) async {
        SettingsService.shouldShowGuide = false;
        SettingsService.isShowGuide = true;

        await tester.pumpWidget(
          const MaterialApp(
            home: Scaffold(
              body: ThreadGuide(Text('主串内容')),
              floatingActionButton: FloatingButtonGuide(
                FloatingActionButton(onPressed: null, child: Icon(Icons.edit)),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(find.text('主串内容'), findsOneWidget);
        expect(find.byIcon(Icons.edit), findsOneWidget);
      },
    );
  });
}
