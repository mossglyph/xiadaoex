import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:hive_ce/hive.dart';
import 'package:nmbxd/app/data/models/forum.dart';
import 'package:nmbxd/app/data/services/blacklist.dart';
import 'package:nmbxd/app/data/services/forum.dart';
import 'package:nmbxd/app/data/services/settings.dart';
import 'package:nmbxd/app/data/services/time.dart';
import 'package:nmbxd/app/data/services/user.dart';
import 'package:nmbxd/app/modules/basic_ui_settings.dart';
import 'package:nmbxd/app/modules/blacklist.dart';
import 'package:nmbxd/app/modules/post_settings.dart';
import 'package:nmbxd/app/utils/theme.dart';
import 'package:nmbxd/app/widgets/listenable.dart';

import '../support/fakes.dart';

class _FakeForumListService extends GetxService implements ForumListService {
  @override
  final Notifier updateForumNameNotifier = Notifier();

  @override
  String? forumName(
    int forumId, {
    bool isTimeline = false,
    bool isDisplay = true,
  }) => '综合版1';

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// 只提供界面基本设置页真正读到的成员，切换写入记录在这里，
/// 用来断言外观模式和字体仍然写回原来的设置项。
class _FakeSettingsService extends GetxService implements SettingsService {
  AppThemeModeSetting? writtenThemeMode;
  bool? writtenFontChoice;
  bool _fixMissingFont = true;

  double _postHeaderFontSize = 15.0;
  int _postHeaderFontWeight = 5;
  double _postHeaderLineHeight = 1.3;
  double _postHeaderLetterSpacing = 0.5;
  double _postContentFontSize = 17.0;
  int _postContentFontWeight = 6;
  double _postContentLineHeight = 1.5;
  double _postContentLetterSpacing = 0.75;

  /// 串字体八项被写入的次数，用来断言改动当场就落盘。
  int postFontWriteCount = 0;

  void resetPostFontValues() {
    _postHeaderFontSize = 15.0;
    _postHeaderFontWeight = 5;
    _postHeaderLineHeight = 1.3;
    _postHeaderLetterSpacing = 0.5;
    _postContentFontSize = 17.0;
    _postContentFontWeight = 6;
    _postContentLineHeight = 1.5;
    _postContentLetterSpacing = 0.75;
    postFontWriteCount = 0;
  }

  @override
  double get postHeaderFontSize => _postHeaderFontSize;

  @override
  set postHeaderFontSize(double value) {
    _postHeaderFontSize = value;
    postFontWriteCount++;
  }

  @override
  int get postHeaderFontWeight => _postHeaderFontWeight;

  @override
  set postHeaderFontWeight(int value) {
    _postHeaderFontWeight = value;
    postFontWriteCount++;
  }

  @override
  double get postHeaderLineHeight => _postHeaderLineHeight;

  @override
  set postHeaderLineHeight(double value) {
    _postHeaderLineHeight = value;
    postFontWriteCount++;
  }

  @override
  double get postHeaderLetterSpacing => _postHeaderLetterSpacing;

  @override
  set postHeaderLetterSpacing(double value) {
    _postHeaderLetterSpacing = value;
    postFontWriteCount++;
  }

  @override
  double get postContentFontSize => _postContentFontSize;

  @override
  set postContentFontSize(double value) {
    _postContentFontSize = value;
    postFontWriteCount++;
  }

  @override
  int get postContentFontWeight => _postContentFontWeight;

  @override
  set postContentFontWeight(int value) {
    _postContentFontWeight = value;
    postFontWriteCount++;
  }

  @override
  double get postContentLineHeight => _postContentLineHeight;

  @override
  set postContentLineHeight(double value) {
    _postContentLineHeight = value;
    postFontWriteCount++;
  }

  @override
  double get postContentLetterSpacing => _postContentLetterSpacing;

  @override
  set postContentLetterSpacing(double value) {
    _postContentLetterSpacing = value;
    postFontWriteCount++;
  }

  final ValueNotifier<Box> _boxNotifier = ValueNotifier<Box>(FakeBox());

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
    _boxNotifier.value = FakeBox();
  }

  @override
  TextStyle postHeaderTextStyle([TextStyle? textStyle]) =>
      textStyle ??
      TextStyle(
        fontSize: _postHeaderFontSize,
        height: _postHeaderLineHeight,
        letterSpacing: _postHeaderLetterSpacing,
      );

  @override
  TextStyle postContentTextStyle([TextStyle? textStyle]) =>
      textStyle ??
      TextStyle(
        fontSize: _postContentFontSize,
        height: _postContentLineHeight,
        letterSpacing: _postContentLetterSpacing,
      );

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
  ValueListenable<Box> get showImageListenable => _listenable;

  @override
  bool get showImage => false;

  @override
  int get cacheImageCount => 200;

  @override
  bool get useHtmlFeed => false;

  @override
  ValueListenable<Box> get showLatestPostTimeInFeedListenable => _listenable;

  @override
  int get showLatestPostTimeInFeed => 0;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeBlacklistService extends BlacklistService {
  @override
  // ignore: must_call_super
  void onInit() {}

  @override
  int get forumBlacklistLength => 0;

  @override
  BlockForumData? blockedForum(int index) => null;

  @override
  int get postBlacklistLength => 1;

  @override
  int? blockedPost(int index) => 70000000;

  @override
  int get userBlacklistLength => 1;

  @override
  String? blockedUser(int index) => 'abc123';
}

class _BlacklistFakeForumListService extends ForumListService {
  @override
  // ignore: must_call_super
  void onInit() {}

  @override
  // ignore: must_call_super
  void onClose() {}
}

void main() {
  late _FakeSettingsService fake;

  setUpAll(() {
    SettingsService.isAllowTransparentSystemNavigationBar = false;
  });

  setUp(() {
    fake = _FakeSettingsService();
    Get.put<SettingsService>(fake);
    if (!Get.isRegistered<UserService>()) {
      Get.put<UserService>(FakeUserService());
    }
    if (!Get.isRegistered<TimeService>()) {
      Get.put<TimeService>(FakeTimeService());
    }
    if (!Get.isRegistered<ForumListService>()) {
      Get.put<ForumListService>(_FakeForumListService());
    }
    SettingsService.themeModeRx.value = AppThemeModeSetting.light;
  });

  tearDown(() async {
    if (Get.isRegistered<PostFontSettingsController>()) {
      await Get.delete<PostFontSettingsController>(force: true);
    }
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

  testWidgets('界面基本设置里有外观模式和字体下拉，切换写回原设置项', (tester) async {
    await pumpBasicUI(tester);

    expect(find.text('外观模式'), findsOneWidget);
    expect(find.text('字体'), findsOneWidget);
    expect(find.byType(DropdownButton<AppThemeModeSetting>), findsOneWidget);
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

  test('串字体设置里没有字体单选，参数和恢复按钮保留', () {
    final source = File(
      'lib/app/modules/post_settings.dart',
    ).readAsStringSync();
    expect(source.contains('RadioListTile'), isFalse);
    expect(source.contains('系统字体'), isFalse);
    expect(source.contains('内置字体'), isFalse);
    expect(source.contains('恢复默认数值'), isTrue);
    expect(source.contains('串首字体大小'), isTrue);
    expect(source.contains('串内容字体大小'), isTrue);
    expect(source.contains('Icons.check'), isFalse);
  });

  // SettingsService.to 是静态缓存，页面实际读写的就是它，
  // 断言也对着它，重置后再进入页面。
  _FakeSettingsService effectiveFake() {
    final service = SettingsService.to as _FakeSettingsService;
    service.resetPostFontValues();
    return service;
  }

  Future<void> settleForceUpdate(WidgetTester tester) async {
    // 保存会调用 Get.forceAppUpdate 全应用刷新，
    // 不能用 pumpAndSettle 等它，用真实异步等刷新完成。
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });
    await tester.pump();
  }

  testWidgets('串字体设置没有对勾，改动直接保存应用，返回不回滚，宽屏嵌入同样如此', (tester) async {
    final service = effectiveFake();
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(500, 1600);
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    Get.put(PostFontSettingsController());
    await tester.pumpWidget(
      GetMaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: ElevatedButton(
                onPressed: () =>
                    Get.to<void>(() => const PostFontSettingsView()),
                child: const Text('打开'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.tap(find.text('打开'));
    await tester.pumpAndSettle();

    expect(find.text('串字体设置'), findsOneWidget);
    expect(find.byIcon(Icons.check), findsNothing);
    expect(service.postHeaderFontSize, 15.0);
    expect(service.postFontWriteCount, 0);

    // 点串首字号滑杆右侧，不点任何确认就应保存并应用。
    final slider = find.byType(Slider).first;
    await tester.tapAt(tester.getCenter(slider) + const Offset(90, 0));
    await settleForceUpdate(tester);
    expect(service.postHeaderFontSize, greaterThan(15.0));
    expect(service.postFontWriteCount, greaterThan(0));
    expect(AppTheme.postHeaderTextStyle.fontSize, service.postHeaderFontSize);

    // 行高对话框改完点对话框自己的确定，同样直接保存。
    await tester.scrollUntilVisible(
      find.text('串首行高倍数'),
      100.0,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.pump();
    await tester.tap(find.text('串首行高倍数'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField), '1.6');
    await tester.tap(find.text('确定'));
    await settleForceUpdate(tester);
    expect(service.postHeaderLineHeight, 1.6);
    expect(AppTheme.postHeaderTextStyle.height, 1.6);

    // 恢复默认也直接保存应用。
    await tester.scrollUntilVisible(
      find.text('恢复默认数值'),
      -100.0,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.pump();
    await tester.tap(find.text('恢复默认数值'));
    await settleForceUpdate(tester);
    expect(
      service.postHeaderFontSize,
      SettingsService.defaultPostHeaderFontSize,
    );
    expect(service.postHeaderFontWeight, SettingsService.defaultFontWeight);
    expect(service.postHeaderLineHeight, SettingsService.defaultLineHeight);
    expect(
      service.postHeaderLetterSpacing,
      SettingsService.defaultLetterSpacing,
    );
    expect(
      service.postContentFontSize,
      SettingsService.defaultPostContentFontSize,
    );
    expect(service.postContentFontWeight, SettingsService.defaultFontWeight);
    expect(
      service.postContentLineHeight,
      SettingsService.defaultPostContentLineHeight,
    );
    expect(
      service.postContentLetterSpacing,
      SettingsService.defaultLetterSpacing,
    );
    expect(
      AppTheme.postContentTextStyle.fontSize,
      SettingsService.defaultPostContentFontSize,
    );

    // 再改一次后直接返回，数据不回滚。
    final sliderAgain = find.byType(Slider).first;
    await tester.tapAt(tester.getCenter(sliderAgain) + const Offset(90, 0));
    await settleForceUpdate(tester);
    final changed = service.postHeaderFontSize;
    expect(changed, greaterThan(SettingsService.defaultPostHeaderFontSize));
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(find.text('串字体设置'), findsNothing);
    expect(service.postHeaderFontSize, changed);

    // 宽屏嵌入（embedded: true）同样没有对勾，改动直接保存。
    final embeddedService = effectiveFake();
    tester.view.physicalSize = const Size(900, 1400);
    Get.put(PostFontSettingsController());
    await tester.pumpWidget(
      const GetMaterialApp(home: PostFontSettingsView(embedded: true)),
    );
    await tester.pump();

    expect(find.byIcon(Icons.check), findsNothing);
    final embeddedSlider = find.byType(Slider).first;
    await tester.tapAt(tester.getCenter(embeddedSlider) + const Offset(90, 0));
    await settleForceUpdate(tester);
    expect(embeddedService.postHeaderFontSize, greaterThan(15.0));
    expect(embeddedService.postFontWriteCount, greaterThan(0));
  });

  setUpAll(() {
    Get.put<BlacklistService>(_FakeBlacklistService());
    Get.put<ForumListService>(_BlacklistFakeForumListService());
  });

  testWidgets('嵌入设置时黑名单仍有三个分类和清空菜单', (tester) async {
    await tester.pumpWidget(
      const GetMaterialApp(home: BlacklistView(embedded: true)),
    );
    await tester.pump();

    expect(find.text('版块'), findsOneWidget);
    expect(find.text('串号'), findsOneWidget);
    expect(find.text('饼干'), findsOneWidget);
    expect(find.byIcon(Icons.more_vert), findsOneWidget);
    // 分类条与顶栏同色（红底），字和指示线都是顶栏前景色，
    // 不能在白色主体上另起一套颜色，更不能是蓝线。
    final theme = Theme.of(tester.element(find.byType(TabBar)));
    final tabBar = tester.widget<TabBar>(find.byType(TabBar));
    expect(tabBar.labelColor, theme.colorScheme.onPrimary);
    expect(tabBar.indicatorColor, theme.colorScheme.onPrimary);
    final strip = tester.widget<Material>(
      find
          .ancestor(of: find.byType(TabBar), matching: find.byType(Material))
          .first,
    );
    expect(
      strip.color,
      theme.appBarTheme.backgroundColor ?? theme.colorScheme.primary,
    );
    expect(find.text('没有黑名单'), findsOneWidget);

    await tester.tap(find.text('串号'));
    await tester.pumpAndSettle();
    expect(find.text('70000000'), findsOneWidget);

    await tester.tap(find.text('饼干'));
    await tester.pumpAndSettle();
    expect(find.text('abc123'), findsOneWidget);

    await tester.tap(find.byIcon(Icons.more_vert));
    await tester.pumpAndSettle();
    expect(find.text('清空'), findsOneWidget);
  });

  testWidgets('窄屏黑名单标题和分类都在顶栏里', (tester) async {
    await tester.pumpWidget(const GetMaterialApp(home: BlacklistView()));
    await tester.pump();

    expect(find.text('版块黑名单'), findsOneWidget);
    expect(find.text('版块'), findsOneWidget);
    expect(find.text('串号'), findsOneWidget);
    expect(find.text('饼干'), findsOneWidget);
    expect(find.byIcon(Icons.more_vert), findsOneWidget);
    final tabBar = tester.widget<TabBar>(find.byType(TabBar));
    expect(tabBar.indicatorColor, isNot(Colors.blue));
  });
}
