import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:hive_ce/hive.dart';
import 'package:nmbxd/app/data/models/forum.dart';
import 'package:nmbxd/app/data/models/tag.dart';
import 'package:nmbxd/app/data/services/blacklist.dart';
import 'package:nmbxd/app/data/services/forum.dart';
import 'package:nmbxd/app/data/services/persistent.dart';
import 'package:nmbxd/app/data/services/settings.dart';
import 'package:nmbxd/app/data/services/stack.dart';
import 'package:nmbxd/app/data/services/tag.dart';
import 'package:nmbxd/app/data/services/time.dart';
import 'package:nmbxd/app/data/services/user.dart';
import 'package:nmbxd/app/data/services/xdnmb_client.dart';
import 'package:nmbxd/app/modules/post_list.dart';
import 'package:nmbxd/app/utils/desktop_interaction.dart';
import 'package:nmbxd/app/utils/navigation.dart';
import 'package:nmbxd/app/utils/theme.dart';
import 'package:nmbxd/app/widgets/forum.dart';
import 'package:nmbxd/app/widgets/listenable.dart';
import 'package:xdnmb_api/xdnmb_api.dart';

class FakeBox implements Box {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class FakeBoxListenable extends ChangeNotifier implements ValueListenable<Box> {
  @override
  Box get value => throw UnimplementedError();
}

class FakeUserService extends GetxService implements UserService {
  @override
  final Notifier cookieNotifier = Notifier();

  @override
  Color? getCookieColor(String name) => null;

  @override
  String? getCookieNote(String name) => null;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class FakeTimeService extends GetxService implements TimeService {
  @override
  DateTime get now => DateTime.now();

  @override
  String relativeTime(DateTime time) => '1天前';

  @override
  void updateTime() {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class FakeTagBoxListenable extends ChangeNotifier
    implements ValueListenable<Box<TagData>> {
  @override
  Box<TagData> get value => throw UnimplementedError();
}

/// Extends [SettingsService] without opening Hive so real getters such as
/// [isEffectiveAutoHideAppBar], [isEffectiveAutoHideAppBarRx],
/// [listCardMaxLinesRx], and text style builders execute production logic.
class TestSettingsService extends SettingsService {
  final RxBool _wideSidebarExpandedRx = true.obs;
  final RxBool _showWideTabBarRx = true.obs;
  final RxInt _wideLayoutModeRx = 0.obs;
  final RxBool _autoHideAppBarRx = false.obs;
  final RxDouble _waterfallMaxCardWidthRx =
      SettingsService.defaultWaterfallMaxCardWidth.obs;
  final RxInt _waterfallMaxLinesRx =
      SettingsService.defaultWaterfallMaxLines.obs;
  final RxBool _enableDesktopHoverRx = true.obs;
  final RxDouble _splitPaneRatioRx = 0.42.obs;

  final FakeBoxListenable _sharedListenable = FakeBoxListenable();

  double testHeaderFontSize = 14.0;
  double testContentFontSize = 16.0;
  bool testShowImage = false;
  bool testShowRelativeTime = false;
  bool testShowPoCookieTag = true;
  int testMaxPagesEachTab = 0;

  TestSettingsService() {
    isReady.value = true;
  }

  @override
  // ignore: must_call_super
  void onInit() {}

  @override
  // ignore: must_call_super
  void onClose() {}

  @override
  bool get isDarkMode => isDarkModeRx.value;

  @override
  set isDarkMode(bool value) => isDarkModeRx.value = value;

  @override
  bool get autoHideAppBar => _autoHideAppBarRx.value;

  @override
  set autoHideAppBar(bool value) => _autoHideAppBarRx.value = value;

  @override
  bool get autoHideAppBarRx => _autoHideAppBarRx.value;

  @override
  int get wideLayoutMode => _wideLayoutModeRx.value;

  @override
  set wideLayoutMode(int mode) {
    final v = mode.clamp(0, 1);
    _wideLayoutModeRx.value = v;
    if (Get.isRegistered<ControllerStacksService>()) {
      ControllerStacksService.to.syncWideLayoutMode(v);
    }
  }

  @override
  int get wideLayoutModeRx => _wideLayoutModeRx.value;

  @override
  double get splitPaneRatio => _splitPaneRatioRx.value;

  @override
  set splitPaneRatio(double ratio) =>
      _splitPaneRatioRx.value = ratio.clamp(0.28, 0.68);

  @override
  double get splitPaneRatioRx => _splitPaneRatioRx.value;

  @override
  bool get wideSidebarExpanded => _wideSidebarExpandedRx.value;

  @override
  set wideSidebarExpanded(bool value) => _wideSidebarExpandedRx.value = value;

  @override
  bool get wideSidebarExpandedRx => _wideSidebarExpandedRx.value;

  @override
  bool get showWideTabBar => _showWideTabBarRx.value;

  @override
  set showWideTabBar(bool value) => _showWideTabBarRx.value = value;

  @override
  bool get showWideTabBarRx => _showWideTabBarRx.value;

  @override
  double get waterfallMaxCardWidth => _waterfallMaxCardWidthRx.value;

  @override
  set waterfallMaxCardWidth(double width) =>
      _waterfallMaxCardWidthRx.value = width.clamp(
        SettingsService.minWaterfallMaxCardWidth,
        SettingsService.maxWaterfallMaxCardWidth,
      );

  @override
  double get waterfallMaxCardWidthRx => _waterfallMaxCardWidthRx.value;

  @override
  int get waterfallMaxLines => _waterfallMaxLinesRx.value;

  @override
  set waterfallMaxLines(int lines) => _waterfallMaxLinesRx.value = lines.clamp(
    SettingsService.minWaterfallMaxLines,
    SettingsService.maxWaterfallMaxLines,
  );

  @override
  int get waterfallMaxLinesRx => _waterfallMaxLinesRx.value;

  @override
  bool get enableDesktopHover => _enableDesktopHoverRx.value;

  @override
  set enableDesktopHover(bool value) => _enableDesktopHoverRx.value = value;

  @override
  bool get enableDesktopHoverRx => _enableDesktopHoverRx.value;

  @override
  bool get showImage => testShowImage;

  @override
  bool get showLargeImageInPost => false;

  @override
  bool get showRelativeTime => testShowRelativeTime;

  @override
  bool get showPoCookieTag => testShowPoCookieTag;

  @override
  Color get poCookieColor => const Color(0xff0097a7);

  @override
  bool get showUserCookieNote => false;

  @override
  bool get showUserCookieColor => false;

  @override
  bool get forbidDuplicatedPosts => true;

  @override
  bool get dismissibleTab => false;

  @override
  bool get longPressButtonToOpenNewTab => false;

  @override
  int get maxPagesEachTab => testMaxPagesEachTab;

  @override
  double get postHeaderFontSize => testHeaderFontSize;

  @override
  int get postHeaderFontWeight => SettingsService.defaultFontWeight;

  @override
  double get postHeaderLineHeight => SettingsService.defaultLineHeight;

  @override
  double get postHeaderDefaultLineHeight => SettingsService.defaultLineHeight;

  @override
  double get postHeaderLetterSpacing => SettingsService.defaultLetterSpacing;

  @override
  double get postContentFontSize => testContentFontSize;

  @override
  int get postContentFontWeight => SettingsService.defaultFontWeight;

  @override
  double get postContentLineHeight => SettingsService.defaultLineHeight;

  @override
  double get postContentLetterSpacing => SettingsService.defaultLetterSpacing;

  @override
  ForumData get initialForum => ForumData(
    id: 4,
    forumGroupId: 1,
    name: '综合版1',
    displayName: '综合版1',
    maxPage: 100,
  );

  @override
  ValueListenable<Box> get dismissibleTabListenable => _sharedListenable;

  @override
  ValueListenable<Box> get longPressButtonToOpenNewTabListenable =>
      _sharedListenable;

  @override
  ValueListenable<Box> get showImageListenable => _sharedListenable;

  @override
  ValueListenable<Box> get maxPagesEachTabListenable => _sharedListenable;

  @override
  ValueListenable<Box> get forbidDuplicatedPostsListenable => _sharedListenable;

  @override
  ValueListenable<Box> get showPoCookieTagListenable => _sharedListenable;

  @override
  ValueListenable<Box> get poCookieColorListenable => _sharedListenable;

  @override
  ValueListenable<Box> get showUserCookieNoteListenable => _sharedListenable;

  @override
  ValueListenable<Box> get showUserCookieColorListenable => _sharedListenable;

  @override
  ValueListenable<Box> get showRelativeTimeListenable => _sharedListenable;

  @override
  ValueListenable<Box> get showLatestPostTimeInFeedListenable =>
      _sharedListenable;
}

class WaterfallFakeForumListService extends GetxService
    implements ForumListService {
  @override
  final Notifier updateForumNameNotifier = Notifier();

  @override
  final Notifier displayedForumIndexNotifier = Notifier();

  @override
  bool get hasAnyCollapsedGroup => false;

  @override
  List<ForumSidebarItem> get sidebarItems => const [];

  @override
  String? forumName(
    int forumId, {
    bool isTimeline = false,
    bool isDisplay = true,
  }) {
    if (isTimeline) {
      return forumId == 2 ? '创作线' : '综合线';
    }
    switch (forumId) {
      case 117:
        return '技术支持';
      case 20:
        return '欢乐恶搞';
      case 999:
        return '超长测试版块名称综合讨论区A';
      default:
        return '综合版1';
    }
  }

  @override
  int maxPage(int forumId, {bool isTimeline = false}) {
    if (isTimeline) {
      return forumId == 2 ? 30 : 20;
    }
    return forumId == 117 ? 88 : 100;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class WaterfallFakeXdnmbClient implements XdnmbClient {
  @override
  Future<List<ForumThread>> getForum(
    int id, {
    String? cookie,
    int page = 1,
  }) async => const <ForumThread>[];

  @override
  Future<List<ForumThread>> getTimeline(
    int id, {
    String? cookie,
    int page = 1,
  }) async => const <ForumThread>[];

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class WaterfallFakeClientService extends GetxService
    implements XdnmbClientService {
  @override
  final RxBool isReady = true.obs;

  final WaterfallFakeXdnmbClient _client = WaterfallFakeXdnmbClient();

  @override
  XdnmbClient get client => _client;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class WaterfallFakeBlacklistService extends GetxService
    implements BlacklistService {
  @override
  final RxBool isReady = true.obs;

  @override
  final Notifier forumBlacklistNotifier = Notifier();

  @override
  final Notifier postAndUserBlacklistNotifier = Notifier();

  @override
  bool hasPost(int postId) => false;

  @override
  bool hasUser(String userHash) => false;

  @override
  bool hasForum({required int forumId, required int timelineId}) => false;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class WaterfallFakePersistentDataService extends GetxService
    implements PersistentDataService {
  @override
  final RxBool isReady = false.obs;

  @override
  bool get isKeyboardVisible => false;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class WaterfallFakeUserService extends GetxService implements UserService {
  @override
  final RxBool isReady = true.obs;

  @override
  final Notifier cookieNotifier = Notifier();

  @override
  final ValueListenable<Box> browseCookieListenable = FakeBoxListenable();

  @override
  bool get hasBrowseCookie => false;

  @override
  bool get hasPostCookie => false;

  @override
  Color? getCookieColor(String userHash) => null;

  @override
  String? getCookieNote(String userHash) => null;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class WaterfallFakeTimeService extends GetxService implements TimeService {
  @override
  final RxBool isReady = true.obs;

  @override
  DateTime now = DateTime(2026, 12, 23, 12, 0, 0);

  @override
  void updateTime() {}

  @override
  String relativeTime(DateTime time) => '3分钟前';

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class WaterfallFakeTagService extends GetxService implements TagService {
  @override
  final RxBool isReady = true.obs;

  final FakeTagBoxListenable _listenable = FakeTagBoxListenable();

  @override
  ValueListenable<Box<TagData>> tagListenable(List<int>? keys) => _listenable;

  @override
  TagData? getTagData(int id) =>
      TagData(id: id, name: '测试标记$id', pinnedPosts: <int>[]);

  @override
  bool tagIdExists(int id) => true;

  @override
  int get tagsCount => 1;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class DeclarativeTestPage extends Page<void> {
  final Widget child;

  const DeclarativeTestPage({super.key, required this.child});

  @override
  Route<void> createRoute(BuildContext context) =>
      MaterialPageRoute<void>(settings: this, builder: (_) => child);
}

Post makeWaterfallPost({
  required int id,
  int forumId = 4,
  int replyCount = 0,
  String userHash = 'Tester1',
  String title = '无标题',
  String name = '无名氏',
  String content = '测试正文',
  bool isAdmin = false,
  DateTime? postTime,
}) => Post(
  id: id,
  forumId: forumId,
  replyCount: replyCount,
  postTime: postTime ?? DateTime(2026, 12, 23, 23, 59, 59),
  userHash: userHash,
  name: name,
  title: title,
  content: content,
  image: '',
  imageExtension: '',
  isAdmin: isAdmin,
);

/// 瀑布流相关用例共用的服务注册与状态重置，拆分到多个文件后仍只维护一份。
class WaterfallTestHarness {
  late TestSettingsService settings;
  late ControllerStacksService stacks;
  final hub = DesktopInteractionHub.instance;

  void resetStacksWith(List<PostListController> controllers) {
    final previousCount = stacks.length;
    for (final controller in controllers) {
      stacks.addNewStack(controller);
    }
    for (int i = previousCount - 1; i >= 0; i--) {
      stacks.removeStackAt(i, recordClosed: false);
    }
    stacks.index = 0;
  }

  void setDesktopSurface(
    WidgetTester tester, {
    Size size = const Size(1280, 800),
  }) {
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = size;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
  }

  Future<void> sendChord(
    WidgetTester tester,
    List<LogicalKeyboardKey> modifiers,
    LogicalKeyboardKey key,
  ) async {
    for (final mod in modifiers) {
      await tester.sendKeyDownEvent(mod);
    }
    try {
      await tester.sendKeyEvent(key);
    } finally {
      for (final mod in modifiers.reversed) {
        await tester.sendKeyUpEvent(mod);
      }
    }
  }

  void register() {
    setUpAll(() {
      SettingsService.shouldShowGuide = false;
      SettingsService.isShowGuide = false;

      settings = TestSettingsService();
      stacks = ControllerStacksService(enablePersistence: false);
      stacks.isReady.value = true;

      Get.put<SettingsService>(settings);
      Get.put<ForumListService>(WaterfallFakeForumListService());
      Get.put<XdnmbClientService>(WaterfallFakeClientService());
      Get.put<BlacklistService>(WaterfallFakeBlacklistService());
      Get.put<PersistentDataService>(WaterfallFakePersistentDataService());
      Get.put<UserService>(WaterfallFakeUserService());
      Get.put<TimeService>(WaterfallFakeTimeService());
      Get.put<TagService>(WaterfallFakeTagService());
      Get.put<ControllerStacksService>(stacks);

      AppTheme.updatePostTextStyles();
    });

    setUp(() {
      settings.wideSidebarExpanded = true;
      settings.showWideTabBar = true;
      settings.autoHideAppBar = false;
      settings.wideLayoutMode = 0;
      settings.waterfallMaxCardWidth =
          SettingsService.defaultWaterfallMaxCardWidth;
      settings.waterfallMaxLines = SettingsService.defaultWaterfallMaxLines;
      settings.enableDesktopHover = true;
      settings.testShowImage = false;
      settings.testShowRelativeTime = false;
      settings.testShowPoCookieTag = true;
      settings.testMaxPagesEachTab = 0;
      settings.testHeaderFontSize = 14.0;
      settings.testContentFontSize = 16.0;
      AppTheme.updatePostTextStyles();

      stacks.syncLayoutState(isWide: false, wideLayoutMode: 0);
      hub.resetPaneTrackingForTest();
      hub.onEscapeSplitPanel = null;
      hub.activeAutoscrollCancel = null;
      hub.dismissAllHoverOverlays();
      MiddleClickCoordinator.reset();
      TabPopupTracker.reset();
      resetStacksWith([ForumController(id: 4, page: 1)]);
    });
  }
}
