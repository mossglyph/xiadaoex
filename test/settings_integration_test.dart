import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:hive_ce/hive.dart';
import 'package:nmbxd/app/data/services/settings.dart';
import 'package:nmbxd/app/modules/basic_ui_settings.dart';
import 'package:nmbxd/app/modules/settings.dart';

class _FakeBox implements Box {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// 只提供界面基本设置页真正读到的成员，切换写入记录在这里，
/// 用来断言外观模式和字体仍然写回原来的设置项。
class _FakeSettingsService extends GetxService implements SettingsService {
  AppThemeModeSetting? writtenThemeMode;
  bool? writtenFontChoice;
  bool _fixMissingFont = true;

  final ValueNotifier<Box> _boxNotifier = ValueNotifier<Box>(_FakeBox());

  ValueListenable<Box> get _listenable => _boxNotifier;

  @override
  set themeModeSetting(AppThemeModeSetting mode) {
    writtenThemeMode = mode;
    SettingsService.themeModeRx.value = mode;
  }

  @override
  bool get fixMissingFont => _fixMissingFont;

  @override
  ValueListenable<Box> get fixMissingFontListenable => _listenable;

  @override
  Future<void> saveFontChoice(bool useBuiltinFont) async {
    writtenFontChoice = useBuiltinFont;
    _fixMissingFont = useBuiltinFont;
    _boxNotifier.value = _FakeBox();
  }

  @override
  TextStyle postHeaderTextStyle([TextStyle? textStyle]) =>
      const TextStyle(fontSize: 14.0);

  @override
  TextStyle postContentTextStyle([TextStyle? textStyle]) =>
      const TextStyle(fontSize: 16.0);

  @override
  ValueListenable<Box> get wideLayoutListenable => _listenable;

  @override
  int get wideLayoutMode => 0;

  @override
  bool get showWideTabBar => true;

  @override
  bool get wideSidebarExpanded => true;

  @override
  bool get enableDesktopHover => true;

  @override
  double get waterfallMaxCardWidth => 400.0;

  @override
  int get waterfallMaxLines => 10;

  @override
  double get splitPaneRatio => 0.42;

  @override
  ValueListenable<Box> get endDrawerSettingListenable => _listenable;

  @override
  int get endDrawerSetting => 1;

  @override
  ValueListenable<Box> get autoHideAppBarListenable => _listenable;

  @override
  bool get autoHideAppBar => false;

  @override
  ValueListenable<Box> get floatingButtonSettingListenable => _listenable;

  @override
  int get floatingButtonSetting => 0;

  @override
  ValueListenable<Box> get drawerEdgeDragWidthRatioListenable => _listenable;

  @override
  double get drawerEdgeDragWidthRatio => 0.2;

  @override
  ValueListenable<Box> get transparentSystemNavigationBarListListenable =>
      _listenable;

  @override
  bool get transparentSystemNavigationBar => false;

  @override
  ValueListenable<Box> get showPoCookieTagListenable => _listenable;

  @override
  bool get showPoCookieTag => true;

  @override
  ValueListenable<Box> get poCookieColorListenable => _listenable;

  @override
  Color get poCookieColor => Colors.red;

  @override
  ValueListenable<Box> get showUserCookieNoteListenable => _listenable;

  @override
  bool get showUserCookieNote => true;

  @override
  ValueListenable<Box> get showUserCookieColorListenable => _listenable;

  @override
  bool get showUserCookieColor => true;

  @override
  ValueListenable<Box> get showRelativeTimeListenable => _listenable;

  @override
  bool get showRelativeTime => true;

  @override
  bool get useHtmlFeed => false;

  @override
  ValueListenable<Box> get showLatestPostTimeInFeedListenable => _listenable;

  @override
  int get showLatestPostTimeInFeed => 0;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late _FakeSettingsService fake;

  setUpAll(() {
    SettingsService.isAllowTransparentSystemNavigationBar = false;
  });

  setUp(() {
    fake = _FakeSettingsService();
    Get.put<SettingsService>(fake);
    SettingsService.themeModeRx.value = AppThemeModeSetting.light;
  });

  tearDown(() async {
    await Get.delete<SettingsService>(force: true);
  });

  Future<void> pumpBasicUI(WidgetTester tester) async {
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(800, 1200);
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    await tester.pumpWidget(
      const GetMaterialApp(home: BasicUISettingsView(embedded: true)),
    );
    await tester.pump();
  }

  testWidgets('界面基本设置里有外观模式和字体下拉，切换写回原设置项',
      (tester) async {
    await pumpBasicUI(tester);

    expect(find.text('外观模式'), findsOneWidget);
    expect(find.text('字体'), findsOneWidget);
    expect(
      find.byType(DropdownButton<AppThemeModeSetting>),
      findsOneWidget,
    );
    expect(find.byType(DropdownButton<bool>), findsOneWidget);
    // 字体下拉默认显示当前取值：内置字体。
    expect(find.text('内置字体'), findsOneWidget);

    await tester.tap(find.byType(DropdownButton<AppThemeModeSetting>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('黑夜').last);
    await tester.pumpAndSettle();
    expect(fake.writtenThemeMode, AppThemeModeSetting.dark);
    expect(SettingsService.themeModeRx.value, AppThemeModeSetting.dark);

    await tester.tap(find.byType(DropdownButton<bool>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('系统字体').last);
    // 字体切换会调用 Get.forceAppUpdate 全应用刷新，
    // 不能用 pumpAndSettle 等它，用真实异步等刷新完成。
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });
    await tester.pump();
    expect(fake.writtenFontChoice, isFalse);
    expect(fake.fixMissingFont, isFalse);
  });

  testWidgets('设置条目里不再有单独的外观模式条目', (tester) async {
    tester.view.devicePixelRatio = 1.0;
    // 窄屏只渲染条目列表，不渲染详情，外观模式不该再作为条目出现。
    tester.view.physicalSize = const Size(400, 1600);
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    await tester.pumpWidget(const GetMaterialApp(home: SettingsView()));
    await tester.pump();

    expect(find.text('外观与界面'), findsOneWidget);
    expect(find.text('界面基本设置'), findsOneWidget);
    expect(find.text('串字体设置'), findsOneWidget);
    expect(find.text('外观模式'), findsNothing);
  });

  test('串字体设置里没有字体单选，参数和恢复按钮保留', () {
    final source =
        File('lib/app/modules/post_settings.dart').readAsStringSync();
    expect(source.contains('RadioListTile'), isFalse);
    expect(source.contains('系统字体'), isFalse);
    expect(source.contains('内置字体'), isFalse);
    expect(source.contains('恢复默认数值'), isTrue);
    expect(source.contains('串首字体大小'), isTrue);
    expect(source.contains('串内容字体大小'), isTrue);
  });
}
