import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart' as mui;
import 'package:nmbxd/app/modules/paint.dart';
import 'package:nmbxd/app/utils/localizations.dart';

void main() {
  testWidgets('涂鸦线宽按钮能打开滑杆并调整', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    addTearDown(Get.reset);

    final png = img.encodePng(img.Image(width: 800, height: 600));
    Get.put(PaintController(Uint8List.fromList(png)));

    await tester.pumpWidget(
      GetMaterialApp(
        localizationsDelegates: appLocalizationsDelegates,
        supportedLocales: const [Locale('zh')],
        home: const PaintView(),
      ),
    );
    await _pumpFrames(tester);

    // 主编辑器底部没有表情工具。
    expect(find.text('表情'), findsNothing);

    await tester.tap(find.text('涂鸦').last);
    await _pumpFrames(tester);

    // 顶栏第二个图标是线宽。
    await tester.tapAt(const Offset(96, 28));
    await _pumpFrames(tester);

    expect(find.text('线宽'), findsOneWidget);
    final slider = find.byType(mui.Slider);
    expect(slider, findsOneWidget);
    final before = tester.widget<mui.Slider>(slider).value;
    await tester.drag(slider, const Offset(120, 0));
    await _pumpFrames(tester);
    final after = tester.widget<mui.Slider>(slider).value;
    expect(after, greaterThan(before));
  });
}

Future<void> _pumpFrames(WidgetTester tester) async {
  for (var i = 0; i < 15; i++) {
    await tester.pump(const Duration(milliseconds: 200));
  }
}
