import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:hive_ce/hive.dart';
import 'package:nmbxd/app/data/models/cookie.dart';
import 'package:nmbxd/app/data/services/user.dart';
import 'package:nmbxd/app/utils/icons.dart';
import 'package:nmbxd/app/utils/theme.dart';
import 'package:nmbxd/app/widgets/edit_post.dart';

class _FakeBox implements Box {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeUserService extends GetxService implements UserService {
  @override
  bool get hasPostCookie => true;

  @override
  CookieData? get postCookie => CookieData(name: '6cq066B', userHash: 'x');

  @override
  ValueListenable<Box> get postCookieListenable =>
      ValueNotifier<Box>(_FakeBox());

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  setUpAll(() {
    Get.put<UserService>(_FakeUserService());
  });

  Future<InlineThreadComposerController> pumpBar(
    WidgetTester tester, {
    required VisualDensity density,
    double width = 980,
  }) async {
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = Size(width, 400);
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    final controller = InlineThreadComposerController();
    await tester.pumpWidget(
      GetMaterialApp(
        theme: AppTheme.theme.copyWith(visualDensity: density),
        home: Scaffold(
          body: Align(
            alignment: Alignment.bottomCenter,
            child: InlineThreadComposerBar(
              controller: controller,
              canDockRightPanel: width >= 700,
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    return controller;
  }

  // 桌面端主题密度是 compact，移动端是 standard，两种都要对齐。
  for (final density in [VisualDensity.compact, VisualDensity.standard]) {
    testWidgets('composer controls share one center line ($density)',
        (tester) async {
      await pumpBar(tester, density: density);

      final fieldCenter = tester.getCenter(find.byType(TextField)).dy;
      expect(tester.getSize(find.byType(TextField)).height, 40.0);

      final icons = <Finder>[
        find.byIcon(Icons.add_circle_outline),
        find.byIcon(Icons.image),
        find.byIcon(AppIcons.dice),
        find.byIcon(Icons.insert_emoticon),
        find.byIcon(Icons.send_rounded),
      ];
      for (final icon in icons) {
        expect(icon, findsOneWidget);
        expect(
          (tester.getCenter(icon).dy - fieldCenter).abs(),
          lessThanOrEqualTo(1.0),
          reason: 'icon center should match the input capsule center',
        );
      }
      for (final button in find.byType(IconButton).evaluate()) {
        final finder = find.byWidget(button.widget);
        expect(tester.getSize(finder).height, 40.0);
        expect(
          (tester.getCenter(finder).dy - fieldCenter).abs(),
          lessThanOrEqualTo(1.0),
        );
      }

      // 饼干按钮、饼干文字和蓝点都要与胶囊同中心。
      expect(tester.getSize(find.byType(TextButton)).height, 40.0);
      expect(
        (tester.getCenter(find.byType(TextButton)).dy - fieldCenter).abs(),
        lessThanOrEqualTo(1.0),
      );
      expect(
        (tester.getCenter(find.text('6cq066B')).dy - fieldCenter).abs(),
        lessThanOrEqualTo(1.0),
      );
      final dot = find.descendant(
        of: find.byType(TextButton),
        matching: find.byType(Container),
      );
      expect(dot, findsOneWidget);
      expect(
        (tester.getCenter(dot).dy - fieldCenter).abs(),
        lessThanOrEqualTo(1.0),
      );
    });
  }

  testWidgets('multiline input keeps buttons on the last line',
      (tester) async {
    final controller =
        await pumpBar(tester, density: VisualDensity.compact);
    final singleLineBottom =
        tester.getBottomLeft(find.byIcon(Icons.send_rounded)).dy;

    controller.contentController.text = '第一行\n第二行\n第三行';
    await tester.pump();

    final field = find.byType(TextField);
    final fieldBottom = tester.getBottomLeft(field).dy;
    // 最后一行中心落在输入框底部 40 区域的中心，按钮中心与之重合，
    // 并且按钮底边不随行数增加而跳动。
    final lastLineCenter = fieldBottom - 20.0;
    expect(
      (tester.getCenter(find.byIcon(Icons.send_rounded)).dy - lastLineCenter)
          .abs(),
      lessThanOrEqualTo(1.0),
    );
    expect(
      (tester.getCenter(find.text('6cq066B')).dy - lastLineCenter).abs(),
      lessThanOrEqualTo(1.0),
    );
    expect(
      tester.getBottomLeft(find.byIcon(Icons.send_rounded)).dy,
      singleLineBottom,
    );
  });

  testWidgets('narrow width keeps the same alignment', (tester) async {
    await pumpBar(tester, density: VisualDensity.standard, width: 420);
    final fieldCenter = tester.getCenter(find.byType(TextField)).dy;
    for (final icon in [
      find.byIcon(Icons.add_circle_outline),
      find.byIcon(Icons.send_rounded),
    ]) {
      expect(
        (tester.getCenter(icon).dy - fieldCenter).abs(),
        lessThanOrEqualTo(1.0),
      );
    }
  });
}
