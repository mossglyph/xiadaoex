import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:nmbxd/app/modules/paint.dart';

void main() {
  testWidgets('涂鸦完成后再收到关闭回调，只退一页且结果送达', (tester) async {
    final controller = PaintController();
    Uint8List? received;
    var completed = false;

    await tester.pumpWidget(
      GetMaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                received = await Get.to<Uint8List>(
                  () => const Scaffold(body: Text('paint page')),
                );
                completed = true;
              },
              child: const Text('home page'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('home page'));
    await tester.pumpAndSettle();
    expect(find.text('paint page'), findsOneWidget);

    // pro_image_editor 点「完成」时先回调完成、再回调关闭。
    final bytes = Uint8List.fromList([1, 2, 3]);
    await controller.onEditingComplete(bytes);
    controller.onEditorClose();
    await tester.pumpAndSettle();

    expect(completed, isTrue);
    expect(received, bytes);
    // 第二次回调不能把首页也弹掉。
    expect(find.text('home page'), findsOneWidget);
  });

  testWidgets('涂鸦取消关闭只退一页且无结果', (tester) async {
    final controller = PaintController();
    var completed = false;
    Uint8List? received = Uint8List.fromList([9]);

    await tester.pumpWidget(
      GetMaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                received = await Get.to<Uint8List>(
                  () => const Scaffold(body: Text('paint page')),
                );
                completed = true;
              },
              child: const Text('home page'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('home page'));
    await tester.pumpAndSettle();

    controller.onEditorClose();
    controller.onEditorClose();
    await tester.pumpAndSettle();

    expect(completed, isTrue);
    expect(received, isNull);
    expect(find.text('home page'), findsOneWidget);
  });
}
