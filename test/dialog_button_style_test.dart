import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nmbxd/app/utils/responsive.dart';
import 'package:nmbxd/app/utils/theme.dart';
import 'package:nmbxd/app/widgets/dialog.dart';

Future<void> _pumpDialog(
  WidgetTester tester,
  Widget dialog, {
  ThemeData? theme,
}) async {
  tester.view.physicalSize = const Size(1200.0, 800.0);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: theme ?? AppTheme.theme,
      home: Scaffold(body: Center(child: dialog)),
    ),
  );
  await tester.pump();
}

Size _dialogSurfaceSize(WidgetTester tester, Type dialogType) {
  return tester.getSize(
    find
        .descendant(of: find.byType(dialogType), matching: find.byType(Material))
        .first,
  );
}

void main() {
  test('弹窗和按钮主题收在霞岛的红灰基调里', () {
    final light = AppTheme.theme;
    expect(
      light.dialogTheme.constraints?.maxWidth,
      AppResponsive.dialogMaxWidth,
    );
    expect(light.dialogTheme.titleTextStyle?.color, AppTheme.accentColorLight);
    expect(
      light.elevatedButtonTheme.style?.backgroundColor?.resolve({}),
      AppTheme.primaryColorLight,
    );
    expect(
      light.elevatedButtonTheme.style?.foregroundColor?.resolve({}),
      Colors.white,
    );
    expect(
      light.textButtonTheme.style?.foregroundColor?.resolve({}),
      AppTheme.accentColorLight,
    );
    expect(
      light.chipTheme.padding,
      const EdgeInsets.symmetric(horizontal: 10.0, vertical: 4.0),
    );
    expect(light.chipTheme.labelPadding, EdgeInsets.zero);
    expect(
      light.iconButtonTheme.style?.minimumSize?.resolve({}),
      const Size(40.0, 40.0),
    );
    expect(
      light.popupMenuTheme.menuPadding,
      const EdgeInsets.symmetric(vertical: 4.0),
    );
    expect(light.tabBarTheme.indicatorColor, AppTheme.primaryColorLight);
    expect(light.tabBarTheme.indicatorColor, isNot(Colors.blue));

    final dark = AppTheme.darkTheme;
    expect(
      dark.dialogTheme.constraints?.maxWidth,
      AppResponsive.dialogMaxWidth,
    );
    expect(
      dark.elevatedButtonTheme.style?.backgroundColor?.resolve({}),
      AppTheme.primaryColorDark,
    );
    expect(
      dark.elevatedButtonTheme.style?.foregroundColor?.resolve({}),
      AppTheme.colorDark,
    );
    expect(
      dark.textButtonTheme.style?.foregroundColor?.resolve({}),
      AppTheme.accentColorDark,
    );
  });

  testWidgets('宽屏下确认弹窗不再撑宽，取消描边确定实底', (tester) async {
    await _pumpDialog(
      tester,
      ConfirmCancelDialog(
        title: '确定屏蔽？',
        content: '屏蔽后可以在黑名单里取消。',
        onCancel: () {},
        onConfirm: () {},
      ),
    );

    final size = _dialogSurfaceSize(tester, AlertDialog);
    expect(size.width, lessThanOrEqualTo(AppResponsive.dialogMaxWidth));
    expect(find.byType(OutlinedButton), findsOneWidget);
    expect(find.byType(ElevatedButton), findsOneWidget);
    expect(tester.getSize(find.byType(OutlinedButton)).height, 40.0);
    expect(tester.getSize(find.byType(ElevatedButton)).height, 40.0);
  });

  testWidgets('宽屏下菜单弹窗同样收在普通档宽度里', (tester) async {
    await _pumpDialog(
      tester,
      SimpleDialog(
        title: const Text('No.12345678'),
        children: [
          SimpleDialogOption(padding: const EdgeInsets.symmetric(horizontal: 20.0, vertical: 10.0), onPressed: () {}, child: const Text('举报')),
          SimpleDialogOption(padding: const EdgeInsets.symmetric(horizontal: 20.0, vertical: 10.0), onPressed: () {}, child: const Text('分享')),
        ],
      ),
    );

    final size = _dialogSurfaceSize(tester, SimpleDialog);
    expect(size.width, lessThanOrEqualTo(AppResponsive.dialogMaxWidth));
    // 菜单行收紧后不再比底部按钮还高。
    for (final option in find.byType(SimpleDialogOption).evaluate()) {
      expect(tester.getSize(find.byWidget(option.widget)).height,
          lessThanOrEqualTo(44.0));
    }
  });

  testWidgets('长文本确认弹窗走宽档', (tester) async {
    await _pumpDialog(
      tester,
      ConfirmCancelDialog(
        wide: true,
        content: '这是一段需要连续阅读的长文本，宽度应该和公告版规同一档，不挤在普通确认框里。' * 4,
        onConfirm: () {},
      ),
    );

    final size = _dialogSurfaceSize(tester, AlertDialog);
    expect(size.width, greaterThan(AppResponsive.dialogMaxWidth));
    expect(size.width, lessThanOrEqualTo(AppResponsive.wideDialogMaxWidth));
  });

  testWidgets('夜间确认弹窗按钮跟顶栏同为灰底浅字', (tester) async {
    await _pumpDialog(
      tester,
      ConfirmCancelDialog(
        content: '确定清空？',
        onCancel: () {},
        onConfirm: () {},
      ),
      theme: AppTheme.darkTheme,
    );

    final size = _dialogSurfaceSize(tester, AlertDialog);
    expect(size.width, lessThanOrEqualTo(AppResponsive.dialogMaxWidth));
    expect(find.byType(OutlinedButton), findsOneWidget);
    expect(find.byType(ElevatedButton), findsOneWidget);
  });
}
