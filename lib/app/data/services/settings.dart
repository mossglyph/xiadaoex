import 'dart:async';
import 'dart:math';

import 'package:device_info_plus/device_info_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:hive_ce_flutter/hive_flutter.dart';
import 'package:uuid/uuid.dart';
import 'package:xdnmb_api/xdnmb_api.dart';

import '../../utils/backup.dart';
import '../../utils/debug_log.dart';
import '../../utils/extensions.dart';
import '../../utils/responsive.dart';
import '../../utils/theme.dart';
import '../../utils/toast.dart';
import '../../widgets/post_list_scope.dart';
import '../models/forum.dart';
import '../models/hive.dart';
import '../models/settings.dart';
import 'image.dart';
import 'stack.dart';
import 'user.dart';

final ForumData defaultForum = ForumData(
    id: 1,
    name: '综合线',
    displayName: '综合线',
    message: '主时间线',
    maxPage: 20,
    isTimeline: true);

/// 外观模式：白天 / 黑夜 / 跟随系统
///
/// 直接映射到 Flutter 原生的 [ThemeMode] 并传给 MaterialApp 的
/// themeMode，跟随系统由框架自己监听系统深浅色并切换 theme 与
/// darkTheme，不自己写监听和手动切换的胶水代码。
enum AppThemeModeSetting {
  light,
  dark,
  system;

  ThemeMode get themeMode => switch (this) {
        AppThemeModeSetting.light => ThemeMode.light,
        AppThemeModeSetting.dark => ThemeMode.dark,
        AppThemeModeSetting.system => ThemeMode.system,
      };

  static AppThemeModeSetting parse(String? value) => switch (value) {
        'light' => AppThemeModeSetting.light,
        'dark' => AppThemeModeSetting.dark,
        _ => AppThemeModeSetting.system,
      };
}

/// 设置服务
class SettingsService extends GetxService with WidgetsBindingObserver {
  static const int defaultConnectionTimeout = 15;

  static const double minDrawerEdgeDragWidthRatio = 0.1;

  static const double maxDrawerEdgeDragWidthRatio = 0.5;

  static const double minPostFontSize = 10.0;

  static const double maxPostFontSize = 30.0;

  static const double compactPostHeaderFontSize = 12.0;

  static const double largeScreenPostHeaderFontSize = 14.0;

  static const double compactPostContentFontSize = 14.0;

  static const double largeScreenPostContentFontSize = 16.0;

  static double get defaultPostHeaderFontSize => isLargeScreenDevice
      ? largeScreenPostHeaderFontSize
      : compactPostHeaderFontSize;

  static double get defaultPostContentFontSize => isLargeScreenDevice
      ? largeScreenPostContentFontSize
      : compactPostContentFontSize;

  static final int minFontWeight = FontWeight.values.first.toInt();

  static final int maxFontWeight = FontWeight.values.last.toInt();

  static final int defaultFontWeight = FontWeight.normal.toInt();

  static const double minLineHeight = 1.0;

  static const double maxLineHeight = 3.0;

  static const double defaultLineHeight = 1.2;

  static const double largeScreenContentLineHeight = 1.4;

  static double get defaultPostContentLineHeight =>
      isLargeScreenDevice ? largeScreenContentLineHeight : defaultLineHeight;

  static const double minLetterSpacing = -3.0;

  static const double maxLetterSpacing = 30.0;

  static const double defaultLetterSpacing = 0.25;

  static final SettingsService to = Get.find<SettingsService>();

  static late final bool isAllowTransparentSystemNavigationBar;

  static Duration connectionTimeoutSecond =
      const Duration(seconds: defaultConnectionTimeout);

  static late final bool isRestoreForumPage;

  static bool isFixMissingFont = true;

  /// 首次启动尚未选择字体（系统默认 / 内置），需要弹窗让用户选。
  static bool needsFontChoice = false;

  /// 当前设备是否为大屏设备（安卓/iOS 平板、折叠屏展开态、桌面端、宽屏 H5）
  static bool isLargeScreenDevice = false;

  static bool shouldShowGuide = false;

  /// 启动时从存储里读出的外观模式，首帧就传给 MaterialApp。
  static AppThemeModeSetting initialThemeMode = AppThemeModeSetting.system;

  static bool isShowGuide = false;

  late final Box _settingsBox;

  /// 当前实际生效的是否黑夜，只给 Android 状态栏这类原生机制
  /// 覆盖不到的平台部件用，主题本身走原生 ThemeMode。
  final RxBool isDarkModeRx = false.obs;

  /// 外观模式的响应式状态。做成静态的是因为 MaterialApp 首帧
  /// 就要读它传 themeMode，那时服务还没通过 Bindings 注册。
  static final Rx<AppThemeModeSetting> themeModeRx =
      SettingsService.initialThemeMode.obs;

  /// 字体选择的响应式状态，应用根部监听它重建主题，
  /// 切换字体后所有界面立即换字体，不靠强制全应用刷新。
  static final RxBool fontChoiceRx = isFixMissingFont.obs;

  late final RxInt _endDrawerContent;

  late final RxBool _autoHideAppBar;

  late final RxDouble _drawerEdgeDragWidthRatio;

  late final RxInt _showLatestPostTimeInFeed;

  late final RxInt _wideLayoutMode;

  late final RxDouble _splitPaneRatio;

  late final RxBool _wideSidebarExpanded;

  late final RxBool _showWideTabBar;

  late final RxDouble _waterfallMaxCardWidth;

  late final RxInt _waterfallMaxLines;

  late final RxBool _enableDesktopHover;

  final RxBool isReady = false.obs;

  bool get showNotice =>
      _settingsBox.get(Settings.showNotice, defaultValue: true);

  set showNotice(bool showNotice) =>
      _settingsBox.put(Settings.showNotice, showNotice);

  bool get isRestoreTabs =>
      _settingsBox.get(Settings.isRestoreTabs, defaultValue: true);

  set isRestoreTabs(bool isRestoreTabs) =>
      _settingsBox.put(Settings.isRestoreTabs, isRestoreTabs);

  ForumData get initialForum =>
      _settingsBox.get(Settings.initialForum, defaultValue: defaultForum);

  set initialForum(ForumData forum) =>
      _settingsBox.put(Settings.initialForum, forum.copy());

  bool get showImage =>
      _settingsBox.get(Settings.showImage, defaultValue: true);

  set showImage(bool showImage) =>
      _settingsBox.put(Settings.showImage, showImage);

  bool get showLargeImageInPost =>
      _settingsBox.get(Settings.showLargeImageInPost, defaultValue: false);

  set showLargeImageInPost(bool showLargeImageInPost) =>
      _settingsBox.put(Settings.showLargeImageInPost, showLargeImageInPost);

  bool get isWatermark =>
      _settingsBox.get(Settings.isWatermark, defaultValue: false);

  set isWatermark(bool isWatermark) =>
      _settingsBox.put(Settings.isWatermark, isWatermark);

  bool get isJumpToLastBrowsePage =>
      _settingsBox.get(Settings.isJumpToLastBrowsePage, defaultValue: true);

  set isJumpToLastBrowsePage(bool isJumpToLastBrowseHistory) => _settingsBox
      .put(Settings.isJumpToLastBrowsePage, isJumpToLastBrowseHistory);

  bool get isJumpToLastBrowsePosition =>
      _settingsBox.get(Settings.isJumpToLastBrowsePosition, defaultValue: true);

  set isJumpToLastBrowsePosition(bool isJumpToLastBrowsePosition) =>
      _settingsBox.put(
          Settings.isJumpToLastBrowsePosition, isJumpToLastBrowsePosition);

  /// 0 是跳转位置，1 是只跳转页数，2 是不跳转
  int get jumpToLastBrowseSetting =>
      isJumpToLastBrowsePage ? (isJumpToLastBrowsePosition ? 0 : 1) : 2;

  set jumpToLastBrowseSetting(int jumpToLastBrowseSetting) {
    switch (jumpToLastBrowseSetting.clamp(0, 2)) {
      case 0:
        isJumpToLastBrowsePage = true;
        isJumpToLastBrowsePosition = true;
        break;
      case 1:
        isJumpToLastBrowsePage = true;
        isJumpToLastBrowsePosition = false;
        break;
      case 2:
        isJumpToLastBrowsePage = false;
        isJumpToLastBrowsePosition = false;
        break;
    }
  }

  bool get isAfterPostRefresh =>
      _settingsBox.get(Settings.isAfterPostRefresh, defaultValue: true);

  set isAfterPostRefresh(bool isAfterPostRefresh) =>
      _settingsBox.put(Settings.isAfterPostRefresh, isAfterPostRefresh);

  bool get dismissibleTab =>
      _settingsBox.get(Settings.dismissibleTab, defaultValue: false);

  set dismissibleTab(bool dismissibleTab) =>
      _settingsBox.put(Settings.dismissibleTab, dismissibleTab);

  bool get selectCookieBeforePost =>
      _settingsBox.get(Settings.selectCookieBeforePost, defaultValue: false);

  set selectCookieBeforePost(bool selectCookieBeforePost) =>
      _settingsBox.put(Settings.selectCookieBeforePost, selectCookieBeforePost);

  bool get forbidDuplicatedPosts =>
      _settingsBox.get(Settings.forbidDuplicatedPosts, defaultValue: true);

  set forbidDuplicatedPosts(bool forbidDuplicatedPosts) =>
      _settingsBox.put(Settings.forbidDuplicatedPosts, forbidDuplicatedPosts);

  String get feedId => _settingsBox.get(Settings.feedId);

  set feedId(String feedId) => _settingsBox.put(Settings.feedId, feedId);

  bool get useHtmlFeed => UserService.to.hasBrowseCookie
      ? _settingsBox.get(Settings.useHtmlFeed, defaultValue: false)
      : false;

  set useHtmlFeed(bool useHtmlFeed) {
    if (UserService.to.hasBrowseCookie) {
      _settingsBox.put(Settings.useHtmlFeed, useHtmlFeed);
    }
  }

  bool get useBackupApi =>
      _settingsBox.get(Settings.useBackupApi, defaultValue: false);

  set useBackupApi(bool useBackupApi) =>
      _settingsBox.put(Settings.useBackupApi, useBackupApi);

  int get connectionTimeout => max(
      _settingsBox.get(Settings.connectionTimeout,
          defaultValue: defaultConnectionTimeout),
      1);

  set connectionTimeout(int timeout) {
    timeout = max(timeout, 1);
    _settingsBox.put(Settings.connectionTimeout, timeout);
    connectionTimeoutSecond = Duration(seconds: timeout);
  }

  String? get saveImagePath =>
      (!kIsWeb && !(GetPlatform.isIOS || GetPlatform.isMacOS))
          ? _settingsBox.get(Settings.saveImagePath, defaultValue: null)
          : null;

  set saveImagePath(String? directory) {
    if (!kIsWeb && !(GetPlatform.isIOS || GetPlatform.isMacOS)) {
      _settingsBox.put(Settings.saveImagePath, directory);
      ImageService.savePath = directory;
    }
  }

  int get cacheImageCount =>
      _settingsBox.get(Settings.cacheImageCount, defaultValue: 200);

  set cacheImageCount(int count) =>
      _settingsBox.put(Settings.cacheImageCount, count);

  /// 当前外观模式，三态原样存下来并传给 MaterialApp 的 themeMode，
  /// 全平台一致，不再有旧的布尔黑夜开关和跟随系统开关两套。
  AppThemeModeSetting get themeModeSetting => themeModeRx.value;

  set themeModeSetting(AppThemeModeSetting mode) {
    _settingsBox.put(Settings.themeMode, mode.name);
    themeModeRx.value = mode;
    _syncEffectiveDarkMode();
  }

  /// 当前实际生效的是否黑夜。主题切换本身走原生 ThemeMode，
  /// 这个值只给 Android 状态栏颜色这类原生机制覆盖不到的
  /// 平台部件用。
  bool get effectiveIsDarkMode => switch (themeModeRx.value) {
        AppThemeModeSetting.light => false,
        AppThemeModeSetting.dark => true,
        AppThemeModeSetting.system =>
          WidgetsBinding.instance.platformDispatcher.platformBrightness ==
              Brightness.dark,
      };

  void _syncEffectiveDarkMode() {
    isDarkModeRx.value = effectiveIsDarkMode;
    _setSystemUIOverlayStyle();
  }

  /// 系统深浅色变化时框架会自己切换主题，这里只同步 Android
  /// 状态栏颜色这个平台部件，不参与主题切换本身。
  @override
  void didChangePlatformBrightness() {
    _syncEffectiveDarkMode();
  }

  /// 白天 -> 黑夜 -> 跟随系统 -> 白天 循环切换
  void cycleThemeMode() {
    themeModeSetting = switch (themeModeSetting) {
      AppThemeModeSetting.light => AppThemeModeSetting.dark,
      AppThemeModeSetting.dark => AppThemeModeSetting.system,
      AppThemeModeSetting.system => AppThemeModeSetting.light,
    };
  }

  bool get addBlueIslandEmoticons =>
      _settingsBox.get(Settings.addBlueIslandEmoticons, defaultValue: true);

  set addBlueIslandEmoticons(bool addBlueIslandEmoticons) =>
      _settingsBox.put(Settings.addBlueIslandEmoticons, addBlueIslandEmoticons);

  bool get restoreForumPage =>
      _settingsBox.get(Settings.restoreForumPage, defaultValue: false);

  set restoreForumPage(bool restoreForumPage) =>
      _settingsBox.put(Settings.restoreForumPage, restoreForumPage);

  bool get addDeleteFeedInThread =>
      _settingsBox.get(Settings.addDeleteFeedInThread, defaultValue: false);

  set addDeleteFeedInThread(bool addDeleteFeedInThread) =>
      _settingsBox.put(Settings.addDeleteFeedInThread, addDeleteFeedInThread);

  bool get longPressButtonToOpenNewTab => _settingsBox
      .get(Settings.longPressButtonToOpenNewTab, defaultValue: false);

  set longPressButtonToOpenNewTab(bool longPressButtonToOpenNewTab) =>
      _settingsBox.put(
          Settings.longPressButtonToOpenNewTab, longPressButtonToOpenNewTab);

  int get maxPagesEachTab =>
      max(_settingsBox.get(Settings.maxPagesEachTab, defaultValue: 0), 0);

  set maxPagesEachTab(int maxPages) =>
      _settingsBox.put(Settings.maxPagesEachTab, max(maxPages, 0));

  int get imageDisposeDistance => max(
      _settingsBox.get(Settings.imageDisposeDistance, defaultValue: 120), 0);

  set imageDisposeDistance(int distance) =>
      _settingsBox.put(Settings.imageDisposeDistance, max(distance, 0));

  double get fixedImageDisposeRatio =>
      (_settingsBox.get(Settings.fixedImageDisposeRatio, defaultValue: 0.35)
              as double)
          .clamp(0.0, 1.0);

  set fixedImageDisposeRatio(double ratio) =>
      _settingsBox.put(Settings.fixedImageDisposeRatio, ratio.clamp(0.0, 1.0));

  bool get fixMissingFont =>
      _settingsBox.get(Settings.fixMissingFont, defaultValue: true);

  set fixMissingFont(bool fixMissingFont) {
    _settingsBox.put(Settings.fixMissingFont, fixMissingFont);
    isFixMissingFont = fixMissingFont;
    fontChoiceRx.value = fixMissingFont;
  }

  /// 保存首次启动的字体选择：true 为内置字体，false 为系统默认字体。
  Future<void> saveFontChoice(bool useBuiltinFont) async {
    await _settingsBox.put(Settings.fixMissingFont, useBuiltinFont);
    await _settingsBox.put(Settings.fontChoiceMade, true);
    isFixMissingFont = useBuiltinFont;
    fontChoiceRx.value = useBuiltinFont;
    needsFontChoice = false;
  }

  bool get rawShowGuide =>
      _settingsBox.get(Settings.showGuide, defaultValue: true);

  bool get showGuide => rawShowGuide || showDrawerAndEndDrawerGuide;

  set showGuide(bool showGuide) =>
      _settingsBox.put(Settings.showGuide, showGuide);

  /// 打开调试日志前是否必须先选日志文件夹。没选文件夹时不写
  /// 应用内部目录，设置页先弹选文件夹，选好确认能写才打开开关；
  /// 网页版没有本地文件系统，不受这个限制。
  static bool debugLogNeedsFolder({
    required bool turningOn,
    required bool isWeb,
    required String? folderPath,
  }) =>
      turningOn && !isWeb && folderPath == null;

  /// 调试日志开关，默认关闭，打开后日志写入选好的日志文件夹。
  bool get debugLogEnabled =>
      _settingsBox.get(Settings.debugLogEnabled, defaultValue: false);

  set debugLogEnabled(bool value) {
    if (debugLogNeedsFolder(
        turningOn: value, isWeb: kIsWeb, folderPath: debugLogFolderPath)) {
      return;
    }
    _settingsBox.put(Settings.debugLogEnabled, value);
    DebugLog.enabled = value;
    if (value) {
      DebugLog.log('调试日志已打开');
    }
  }

  /// 用户提前选好的日志文件夹，没选时调试日志不能打开。
  String? get debugLogFolderPath =>
      _settingsBox.get(Settings.debugLogFolderPath, defaultValue: null);

  set debugLogFolderPath(String? directory) {
    _settingsBox.put(Settings.debugLogFolderPath, directory);
    DebugLog.folderPath = directory;
  }

  bool get showDrawerAndEndDrawerGuide => _settingsBox
      .get(Settings.showDrawerAndEndDrawerGuide, defaultValue: true);

  set showDrawerAndEndDrawerGuide(bool showDrawerAndEndDrawerGuide) =>
      _settingsBox.put(
          Settings.showDrawerAndEndDrawerGuide, showDrawerAndEndDrawerGuide);

  /// 1 是版块侧边栏，2 是标签页侧边栏
  int get endDrawerSetting =>
      (_settingsBox.get(Settings.endDrawerContent, defaultValue: 1) as int)
          .clamp(1, 2);

  set endDrawerSetting(int endDrawerSetting) {
    final value = endDrawerSetting.clamp(1, 2);
    _settingsBox.put(Settings.endDrawerContent, value);
    _endDrawerContent.value = value;
  }

  /// 1 是版块侧边栏，2 是标签页侧边栏
  int get endDrawerSettingRx => _endDrawerContent.value;

  bool get autoHideAppBar =>
      _settingsBox.get(Settings.autoHideAppBar, defaultValue: false);

  set autoHideAppBar(bool autoHideAppBar) {
    _settingsBox.put(Settings.autoHideAppBar, autoHideAppBar);
    _autoHideAppBar.value = autoHideAppBar;
  }

  bool get autoHideAppBarRx => _autoHideAppBar.value;

  /// 实际生效的自动隐藏标题栏状态（宽屏主从分栏与多列瀑布流下标题栏均常驻不叠加）
  bool get isEffectiveAutoHideAppBar {
    if (!autoHideAppBar) return false;
    if (!Get.isRegistered<ControllerStacksService>()) return true;
    final stacks = ControllerStacksService.to;
    return !stacks.isSplitViewActive.value && !stacks.isWideViewport.value;
  }

  /// 在 `Obx` 中安全读取（先无条件读取全部 `Rx`，避免逻辑短路导致 GetX 空监听异常）
  bool get isEffectiveAutoHideAppBarRx {
    final autoHide = autoHideAppBarRx;
    if (!Get.isRegistered<ControllerStacksService>()) return autoHide;
    final stacks = ControllerStacksService.to;
    final isSplit = stacks.isSplitViewActive.value;
    final isWide = stacks.isWideViewport.value;
    return autoHide && !isSplit && !isWide;
  }

  bool get hideFloatingButton =>
      _settingsBox.get(Settings.hideFloatingButton, defaultValue: false);

  set hideFloatingButton(bool hideFloatingButton) =>
      _settingsBox.put(Settings.hideFloatingButton, hideFloatingButton);

  bool get autoHideFloatingButton =>
      _settingsBox.get(Settings.autoHideFloatingButton, defaultValue: false);

  set autoHideFloatingButton(bool autoHideFloatingButton) =>
      _settingsBox.put(Settings.autoHideFloatingButton, autoHideFloatingButton);

  /// 0 是始终显示悬浮球，1 是隐藏悬浮球，2 是向下滑动时隐藏悬浮球
  int get floatingButtonSetting =>
      hideFloatingButton ? 1 : (autoHideFloatingButton ? 2 : 0);

  set floatingButtonSetting(int floatingButtonSetting) {
    switch (floatingButtonSetting.clamp(0, 2)) {
      case 0:
        hideFloatingButton = false;
        autoHideFloatingButton = false;
        break;
      case 1:
        hideFloatingButton = true;
        autoHideFloatingButton = false;
        break;
      case 2:
        hideFloatingButton = false;
        autoHideFloatingButton = true;
        break;
    }
  }

  double get drawerEdgeDragWidthRatio =>
      (_settingsBox.get(Settings.drawerEdgeDragWidthRatio, defaultValue: 0.25)
              as double)
          .clamp(minDrawerEdgeDragWidthRatio, maxDrawerEdgeDragWidthRatio);

  set drawerEdgeDragWidthRatio(double ratio) {
    ratio =
        ratio.clamp(minDrawerEdgeDragWidthRatio, maxDrawerEdgeDragWidthRatio);
    _settingsBox.put(Settings.drawerEdgeDragWidthRatio, ratio);
    _drawerEdgeDragWidthRatio.value = ratio;
  }

  double get drawerEdgeDragWidthRatioRx => _drawerEdgeDragWidthRatio.value;

  bool get transparentSystemNavigationBar =>
      isAllowTransparentSystemNavigationBar
          ? _settingsBox.get(Settings.transparentSystemNavigationBar,
              defaultValue: true)
          : false;

  set transparentSystemNavigationBar(bool transparentSystemNavigationBar) =>
      _settingsBox.put(Settings.transparentSystemNavigationBar,
          transparentSystemNavigationBar);

  bool get showPoCookieTag =>
      _settingsBox.get(Settings.showPoCookieTag, defaultValue: false);

  set showPoCookieTag(bool showPoCookieTag) =>
      _settingsBox.put(Settings.showPoCookieTag, showPoCookieTag);

  Color get poCookieColor =>
      Color(_settingsBox.get(Settings.poCookieColor, defaultValue: 0xff0097a7));

  set poCookieColor(Color color) =>
      _settingsBox.put(Settings.poCookieColor, color.toARGB32());

  bool get showUserCookieNote =>
      _settingsBox.get(Settings.showUserCookieNote, defaultValue: false);

  set showUserCookieNote(bool showUserCookieNote) =>
      _settingsBox.put(Settings.showUserCookieNote, showUserCookieNote);

  bool get showUserCookieColor =>
      _settingsBox.get(Settings.showUserCookieColor, defaultValue: true);

  set showUserCookieColor(bool showUserCookieColor) =>
      _settingsBox.put(Settings.showUserCookieColor, showUserCookieColor);

  bool get showRelativeTime =>
      _settingsBox.get(Settings.showRelativeTime, defaultValue: false);

  set showRelativeTime(bool showRelativeTime) =>
      _settingsBox.put(Settings.showRelativeTime, showRelativeTime);

  /// 0 是不显示，1 是显示具体时间，2 是显示相对时间
  int get showLatestPostTimeInFeed =>
      (_settingsBox.get(Settings.showLatestPostTimeInFeed, defaultValue: 0)
              as int)
          .clamp(0, 2);

  set showLatestPostTimeInFeed(int mode) {
    mode = mode.clamp(0, 2);
    _settingsBox.put(Settings.showLatestPostTimeInFeed, mode);
    _showLatestPostTimeInFeed.value = mode;
  }

  bool get isNotShowLatestPostTimeInFeed => showLatestPostTimeInFeed == 0;

  bool get isShowLatestAbsolutePostTimeInFeed => showLatestPostTimeInFeed == 1;

  bool get isShowLatestRelativePostTimeInFeed => showLatestPostTimeInFeed == 2;

  int get showLatestPostTimeInFeedRx => _showLatestPostTimeInFeed.value;

  double get postHeaderFontSize =>
      ((_settingsBox.get(Settings.postHeaderFontSize,
                  defaultValue: defaultPostHeaderFontSize) as num)
              .toDouble())
          .roundToDouble()
          .clamp(minPostFontSize, maxPostFontSize);

  set postHeaderFontSize(double fontSize) => _settingsBox.put(
      Settings.postHeaderFontSize,
      fontSize.roundToDouble().clamp(minPostFontSize, maxPostFontSize));

  int get postHeaderFontWeight =>
      (_settingsBox.get(Settings.postHeaderFontWeight,
              defaultValue: defaultFontWeight) as int)
          .clamp(minFontWeight, maxFontWeight);

  set postHeaderFontWeight(int fontWeight) => _settingsBox.put(
      Settings.postHeaderFontWeight,
      fontWeight.clamp(minFontWeight, maxFontWeight));

  double get postHeaderLineHeight =>
      ((_settingsBox.get(Settings.postHeaderLineHeight,
                  defaultValue: defaultLineHeight) as num)
              .toDouble())
          .clamp(minLineHeight, maxLineHeight);

  set postHeaderLineHeight(double height) => _settingsBox.put(
      Settings.postHeaderLineHeight,
      height.clamp(minLineHeight, maxLineHeight));

  double get postHeaderDefaultLineHeight =>
      postHeaderLineHeight < defaultLineHeight
          ? postHeaderLineHeight
          : defaultLineHeight;

  double get postHeaderLetterSpacing =>
      ((_settingsBox.get(Settings.postHeaderLetterSpacing,
                  defaultValue: defaultLetterSpacing) as num)
              .toDouble())
          .clamp(minLetterSpacing, maxLetterSpacing);

  set postHeaderLetterSpacing(double letterSpacing) => _settingsBox.put(
      Settings.postHeaderLetterSpacing,
      letterSpacing.clamp(minLetterSpacing, maxLetterSpacing));

  double get postContentFontSize =>
      ((_settingsBox.get(Settings.postContentFontSize,
                  defaultValue: defaultPostContentFontSize) as num)
              .toDouble())
          .roundToDouble()
          .clamp(minPostFontSize, maxPostFontSize);

  set postContentFontSize(double fontSize) => _settingsBox.put(
      Settings.postContentFontSize,
      fontSize.roundToDouble().clamp(minPostFontSize, maxPostFontSize));

  int get postContentFontWeight =>
      (_settingsBox.get(Settings.postContentFontWeight,
              defaultValue: defaultFontWeight) as int)
          .clamp(minFontWeight, maxFontWeight);

  set postContentFontWeight(int fontWeight) => _settingsBox.put(
      Settings.postContentFontWeight,
      fontWeight.clamp(minFontWeight, maxFontWeight));

  double get postContentLineHeight =>
      ((_settingsBox.get(Settings.postContentLineHeight,
                  defaultValue: defaultPostContentLineHeight) as num)
              .toDouble())
          .clamp(minLineHeight, maxLineHeight);

  set postContentLineHeight(double height) => _settingsBox.put(
      Settings.postContentLineHeight,
      height.clamp(minLineHeight, maxLineHeight));

  double get postContentLetterSpacing =>
      ((_settingsBox.get(Settings.postContentLetterSpacing,
                  defaultValue: defaultLetterSpacing) as num)
              .toDouble())
          .clamp(minLetterSpacing, maxLetterSpacing);

  set postContentLetterSpacing(double letterSpacing) => _settingsBox.put(
      Settings.postContentLetterSpacing,
      letterSpacing.clamp(minLetterSpacing, maxLetterSpacing));

  static String get defaultWebProxyUrl {
    if (!kIsWeb) return '';
    final host = Uri.base.host.toLowerCase();
    if ((host == 'localhost' || host == '127.0.0.1') && Uri.base.port != 8787) {
      return 'http://127.0.0.1:8787/proxy';
    }
    return '/proxy';
  }

  String get webProxyUrl =>
      _settingsBox.get(Settings.webProxyUrl, defaultValue: defaultWebProxyUrl)
          as String;

  set webProxyUrl(String value) {
    final trimmed = value.trim();
    _settingsBox.put(Settings.webProxyUrl, trimmed);
    XdnmbProxy.proxyUrl = trimmed;
  }

  bool get proxyImages =>
      _settingsBox.get(Settings.proxyImages, defaultValue: kIsWeb) as bool;

  set proxyImages(bool value) {
    _settingsBox.put(Settings.proxyImages, value);
    XdnmbProxy.proxyImages = value;
  }

  /// 0: 主从分栏模式，1: 多列瀑布流模式
  int get wideLayoutMode =>
      (_settingsBox.get(Settings.wideLayoutMode, defaultValue: 0) as int)
          .clamp(0, 1);

  set wideLayoutMode(int mode) {
    final v = mode.clamp(0, 1);
    _settingsBox.put(Settings.wideLayoutMode, v);
    _wideLayoutMode.value = v;
    if (Get.isRegistered<ControllerStacksService>()) {
      ControllerStacksService.to.syncWideLayoutMode(v);
    }
  }

  int get wideLayoutModeRx => _wideLayoutMode.value;

  double get splitPaneRatio =>
      ((_settingsBox.get(Settings.splitPaneRatio, defaultValue: 0.42) as num)
              .toDouble())
          .clamp(0.28, 0.68);

  set splitPaneRatio(double ratio) {
    final v = ratio.clamp(0.28, 0.68);
    _settingsBox.put(Settings.splitPaneRatio, v);
    _splitPaneRatio.value = v;
  }

  double get splitPaneRatioRx => _splitPaneRatio.value;

  bool get wideSidebarExpanded =>
      _settingsBox.get(Settings.wideSidebarExpanded, defaultValue: true)
          as bool;

  set wideSidebarExpanded(bool value) {
    _settingsBox.put(Settings.wideSidebarExpanded, value);
    _wideSidebarExpanded.value = value;
  }

  bool get wideSidebarExpandedRx => _wideSidebarExpanded.value;

  bool get showWideTabBar =>
      _settingsBox.get(Settings.showWideTabBar, defaultValue: true) as bool;

  set showWideTabBar(bool value) {
    _settingsBox.put(Settings.showWideTabBar, value);
    _showWideTabBar.value = value;
  }

  bool get showWideTabBarRx => _showWideTabBar.value;

  static const double minWaterfallMaxCardWidth = 260.0;

  static const double maxWaterfallMaxCardWidth = 640.0;

  static const double defaultWaterfallMaxCardWidth = 440.0;

  double get waterfallMaxCardWidth =>
      ((_settingsBox.get(Settings.waterfallMaxCardWidth,
                  defaultValue: defaultWaterfallMaxCardWidth) as num)
              .toDouble())
          .clamp(minWaterfallMaxCardWidth, maxWaterfallMaxCardWidth);

  set waterfallMaxCardWidth(double width) {
    final v = width.clamp(minWaterfallMaxCardWidth, maxWaterfallMaxCardWidth);
    _settingsBox.put(Settings.waterfallMaxCardWidth, v);
    _waterfallMaxCardWidth.value = v;
  }

  double get waterfallMaxCardWidthRx => _waterfallMaxCardWidth.value;

  static const int minWaterfallMaxLines = 2;

  static const int maxWaterfallMaxLines = 12;

  static const int defaultWaterfallMaxLines = 4;

  int get waterfallMaxLines =>
      (_settingsBox.get(Settings.waterfallMaxLines,
              defaultValue: defaultWaterfallMaxLines) as int)
          .clamp(minWaterfallMaxLines, maxWaterfallMaxLines);

  set waterfallMaxLines(int lines) {
    final v = lines.clamp(minWaterfallMaxLines, maxWaterfallMaxLines);
    _settingsBox.put(Settings.waterfallMaxLines, v);
    _waterfallMaxLines.value = v;
  }

  int get waterfallMaxLinesRx => _waterfallMaxLines.value;

  bool get enableDesktopHover =>
      _settingsBox.get(Settings.enableDesktopHover, defaultValue: true) as bool;

  set enableDesktopHover(bool value) {
    _settingsBox.put(Settings.enableDesktopHover, value);
    _enableDesktopHover.value = value;
  }

  bool get enableDesktopHoverRx => _enableDesktopHover.value;

  static const int minReferenceExpandDepth = 1;

  static const int maxReferenceExpandDepth = 5;

  static const int defaultReferenceExpandDepth = 5;

  /// 引用默认展开层数，也是点未展开引用行每次再展开的层数，取值 1–5。
  int get referenceExpandDepth {
    final value = _settingsBox.get(Settings.referenceExpandDepth,
        defaultValue: defaultReferenceExpandDepth);
    return value is num
        ? value
            .toInt()
            .clamp(minReferenceExpandDepth, maxReferenceExpandDepth)
        : defaultReferenceExpandDepth;
  }

  set referenceExpandDepth(int depth) => _settingsBox.put(
      Settings.referenceExpandDepth,
      depth.clamp(minReferenceExpandDepth, maxReferenceExpandDepth));

  /// 安全读取桌面端悬停交互开关（支持未注册服务的测试环境默认开启）
  static bool get isDesktopHoverEnabledSafe {
    if (!Get.isRegistered<SettingsService>()) return true;
    final service = SettingsService.to;
    if (!service.isReady.value) return true;
    return service.enableDesktopHoverRx;
  }

  /// 通过快捷键或 Ctrl+滚轮即时调节串正文/串首阅读字号
  void adjustPostFontSize(double delta, {bool reset = false}) {
    if (!isReady.value) return;
    final double targetContent = reset
        ? defaultPostContentFontSize
        : (postContentFontSize + delta)
            .roundToDouble()
            .clamp(minPostFontSize, maxPostFontSize);
    final double actualDelta = targetContent - postContentFontSize;
    final double targetHeader = reset
        ? defaultPostHeaderFontSize
        : (postHeaderFontSize + actualDelta)
            .roundToDouble()
            .clamp(minPostFontSize, maxPostFontSize);

    if (!reset &&
        targetContent == postContentFontSize &&
        targetHeader == postHeaderFontSize) {
      showToast(
        delta > 0
            ? '已是最大字号 (${postContentFontSize.toInt()} px)'
            : '已是最小字号 (${postContentFontSize.toInt()} px)',
      );
      return;
    }

    postContentFontSize = targetContent;
    postHeaderFontSize = targetHeader;
    AppTheme.updatePostTextStyles();
    if (Get.isRegistered<ControllerStacksService>()) {
      ControllerStacksService.to.notifier.notify();
    }
    Get.forceAppUpdate();
    showToast(
      reset
          ? '已恢复默认字号 (${targetContent.toInt()} px)'
          : '字号：${targetContent.toInt()} px',
    );
  }

  /// 在 `Obx` 中安全读取列表卡片最大预览行数（瀑布流模式下收紧正文行数以降低信息密度）
  int listCardMaxLinesRx(BuildContext context, {int normalMaxLines = 8}) {
    final mode = wideLayoutModeRx;
    final wfLines = waterfallMaxLinesRx;
    final isSplit = Get.isRegistered<ControllerStacksService>()
        ? ControllerStacksService.to.isSplitViewActive.value
        : false;
    final waterfallScope = WaterfallGridScope.maybeOf(context);
    if (waterfallScope != null) {
      return waterfallScope.isWaterfallGrid ? wfLines : normalMaxLines;
    }
    final postListScope = PostListScope.maybeOf(context);
    if (postListScope == null) {
      return normalMaxLines;
    }
    final inSplitPane =
        postListScope.isMasterPane || postListScope.isDetailPane;
    if (!inSplitPane && !isSplit && AppResponsive.isWide(context) && mode == 1) {
      return wfLines;
    }
    return normalMaxLines;
  }

  late final ValueListenable<Box> themeModeListenable;

  late final ValueListenable<Box> isRestoreTabsListenable;

  late final ValueListenable<Box> initialForumListenable;

  late final ValueListenable<Box> showImageListenable;

  late final ValueListenable<Box> showLargeImageInPostListenable;

  late final ValueListenable<Box> isWatermarkListenable;

  late final ValueListenable<Box> jumpToLastBrowseSettingListenable;

  late final ValueListenable<Box> isAfterPostRefreshListenable;

  late final ValueListenable<Box> dismissibleTabListenable;

  late final ValueListenable<Box> selectCookieBeforePostListenable;

  late final ValueListenable<Box> forbidDuplicatedPostsListenable;

  late final ValueListenable<Box> feedIdListenable;

  late final ValueListenable<Box> useHtmlFeedListenable;

  late final ValueListenable<Box> useBackupApiListenable;

  late final ValueListenable<Box> connectionTimeoutListenable;

  late final ValueListenable<Box> saveImagePathListenable;

  late final ValueListenable<Box> cacheImageCountListenable;

  late final ValueListenable<Box> addBlueIslandEmoticonsListenable;

  late final ValueListenable<Box> restoreForumPageListenable;

  late final ValueListenable<Box> addDeleteFeedInThreadListenable;

  late final ValueListenable<Box> longPressButtonToOpenNewTabListenable;

  late final ValueListenable<Box> maxPagesEachTabListenable;

  late final ValueListenable<Box> imageDisposeDistanceListenable;

  late final ValueListenable<Box> fixedImageDisposeRatioListenable;

  late final ValueListenable<Box> fixMissingFontListenable;

  late final ValueListenable<Box> showGuideListenable;

  late final ValueListenable<Box> debugLogListenable;

  late final ValueListenable<Box> endDrawerSettingListenable;

  late final ValueListenable<Box> autoHideAppBarListenable;

  late final ValueListenable<Box> floatingButtonSettingListenable;

  late final ValueListenable<Box> drawerEdgeDragWidthRatioListenable;

  late final ValueListenable<Box> transparentSystemNavigationBarListListenable;

  late final ValueListenable<Box> showPoCookieTagListenable;

  late final ValueListenable<Box> poCookieColorListenable;

  late final ValueListenable<Box> showUserCookieNoteListenable;

  late final ValueListenable<Box> showUserCookieColorListenable;

  late final ValueListenable<Box> showRelativeTimeListenable;

  late final ValueListenable<Box> showLatestPostTimeInFeedListenable;

  late final ValueListenable<Box> webProxyListenable;

  late final ValueListenable<Box> wideLayoutListenable;

  late final ValueListenable<Box> referenceExpandDepthListenable;

  late final StreamSubscription<BoxEvent>
      _transparentSystemNavigationBarSubscription;

  /// 根据运行平台与物理视口逻辑尺寸判定是否为大屏设备（用于初始化字体与全局排版比例）
  @visibleForTesting
  static bool resolveIsLargeScreen({
    required bool isWeb,
    required bool isDesktopPlatform,
    required TargetPlatform targetPlatform,
    Size? logicalViewSize,
  }) {
    if (!isWeb && isDesktopPlatform) {
      return true;
    }
    if (logicalViewSize != null && !logicalViewSize.isEmpty) {
      if (logicalViewSize.shortestSide >= AppResponsive.compactMaxWidth ||
          (isWeb && logicalViewSize.width >= AppResponsive.splitViewMinWidth)) {
        return true;
      }
      return false;
    }
    if (isWeb &&
        targetPlatform != TargetPlatform.android &&
        targetPlatform != TargetPlatform.iOS) {
      return true;
    }
    return false;
  }

  static bool detectLargeScreenDevice() {
    Size? logicalSize;
    final views = WidgetsBinding.instance.platformDispatcher.views;
    if (views.isNotEmpty) {
      final view = views.first;
      final dpr = view.devicePixelRatio;
      if (dpr > 0 && !view.physicalSize.isEmpty) {
        logicalSize = view.physicalSize / dpr;
      }
    }
    return resolveIsLargeScreen(
      isWeb: kIsWeb,
      isDesktopPlatform: GetPlatform.isDesktop,
      targetPlatform: defaultTargetPlatform,
      logicalViewSize: logicalSize,
    );
  }

  static Future<void> getSettings() async {
    isLargeScreenDevice = detectLargeScreenDevice();
    final box = await Hive.openBox(HiveBoxName.settings);

    ImageService.savePath =
        (!kIsWeb && !(GetPlatform.isIOS || GetPlatform.isMacOS))
            ? box.get(Settings.saveImagePath, defaultValue: null)
            : null;
    connectionTimeoutSecond = Duration(
        seconds: max(
            box.get(Settings.connectionTimeout,
                defaultValue: defaultConnectionTimeout),
            1));
    isRestoreForumPage =
        box.get(Settings.restoreForumPage, defaultValue: false);
    // 外观模式三态：新存储直接读，旧的布尔黑夜开关和跟随系统
    // 开关只在这里迁移一次，迁移后删掉旧键，不再两套并存。
    if (box.containsKey(Settings.themeMode)) {
      initialThemeMode =
          AppThemeModeSetting.parse(box.get(Settings.themeMode) as String?);
    } else if (box.get('followPlatformBrightness', defaultValue: false)
        as bool) {
      initialThemeMode = AppThemeModeSetting.system;
    } else if (box.containsKey('isDarkMode')) {
      initialThemeMode = (box.get('isDarkMode') as bool)
          ? AppThemeModeSetting.dark
          : AppThemeModeSetting.light;
    } else {
      initialThemeMode = AppThemeModeSetting.system;
    }
    await box.put(Settings.themeMode, initialThemeMode.name);
    await box.delete('isDarkMode');
    await box.delete('followPlatformBrightness');
    // 默认启用内置思源黑体（完整 CJK 支持）
    isFixMissingFont = box.get(Settings.fixMissingFont, defaultValue: true);
    fontChoiceRx.value = isFixMissingFont;
    // 首次启动（引导还没看完）且从未选过字体时，弹窗让用户选字体；
    // 老用户已看完引导则不弹，保持原有字体设置。
    needsFontChoice = !box.containsKey(Settings.fontChoiceMade) &&
        !box.containsKey(Settings.fixMissingFont) &&
        (box.get(Settings.showGuide, defaultValue: true) as bool);

    XdnmbProxy.isWeb = kIsWeb;
    XdnmbProxy.proxyUrl =
        box.get(Settings.webProxyUrl, defaultValue: defaultWebProxyUrl)
            as String?;
    XdnmbProxy.proxyImages =
        box.get(Settings.proxyImages, defaultValue: kIsWeb) as bool;
  }

  Future<void> _updateTransparentSystemNavigationBar() async {
    if (!kIsWeb &&
        GetPlatform.isAndroid &&
        (await DeviceInfoPlugin().androidInfo).version.sdkInt >= 30) {
      isAllowTransparentSystemNavigationBar = true;
    } else {
      isAllowTransparentSystemNavigationBar = false;
      transparentSystemNavigationBar = false;
    }
  }

  static const MethodChannel _systemUiChannel = MethodChannel('system_ui');

  void _setSystemUIOverlayStyle() {
    // 原生状态栏色同步（手动黑夜时系统主题仍是白天，XML 里的粉红会露出来）
    _systemUiChannel.invokeMethod<void>('setStatusBarColor', {
      'color': (isDarkModeRx.value
              ? AppTheme.primaryColorDark
              : AppTheme.primaryColorLight)
          .toARGB32(),
    }).catchError((_) {});
    SystemChrome.setSystemUIOverlayStyle((isDarkModeRx.value
              ? (transparentSystemNavigationBar
                  ? const SystemUiOverlayStyle(
                      systemNavigationBarColor: Colors.transparent,
                      systemNavigationBarDividerColor: Colors.transparent,
                      systemNavigationBarIconBrightness: Brightness.light,
                      systemNavigationBarContrastEnforced: false)
                  : SystemUiOverlayStyle.light)
              : (transparentSystemNavigationBar
                  ? const SystemUiOverlayStyle(
                      systemNavigationBarColor: Colors.transparent,
                      systemNavigationBarDividerColor: Colors.transparent,
                      systemNavigationBarIconBrightness: Brightness.dark,
                      systemNavigationBarContrastEnforced: false)
                  : SystemUiOverlayStyle.dark))
          .copyWith(
              // 状态栏纯色，与 AppBar 同色，不再透明露黑底
              statusBarColor: isDarkModeRx.value
                  ? AppTheme.primaryColorDark
                  : AppTheme.primaryColorLight,
              statusBarIconBrightness: Brightness.light,
              systemStatusBarContrastEnforced: false));
  }

  void updateSaveImagePath() {
    if (!kIsWeb &&
        !(GetPlatform.isIOS || GetPlatform.isMacOS) &&
        saveImagePath != ImageService.savePath) {
      saveImagePath = ImageService.savePath;
    }
  }

  Future<void> checkDarkMode() async {
    _syncEffectiveDarkMode();
  }

  TextStyle postHeaderTextStyle([TextStyle? textStyle]) => TextStyle(
        fontFamily: AppTheme.fontFamily,
        fontFamilyFallback: AppTheme.fontFamilyFallback,
        fontSize: postHeaderFontSize,
        fontWeight: FontWeightExtension.fromInt(postHeaderFontWeight),
        height: postHeaderDefaultLineHeight,
        letterSpacing: postHeaderLetterSpacing,
      ).merge(textStyle);

  TextStyle postContentTextStyle([TextStyle? textStyle]) => TextStyle(
        fontFamily: AppTheme.fontFamily,
        fontFamilyFallback: AppTheme.fontFamilyFallback,
        fontSize: postContentFontSize,
        fontWeight: FontWeightExtension.fromInt(postContentFontWeight),
        height: postContentLineHeight,
        letterSpacing: postContentLetterSpacing,
      ).merge(textStyle);

  @override
  void onInit() async {
    super.onInit();

    _settingsBox = await Hive.openBox(HiveBoxName.settings);

    await _updateTransparentSystemNavigationBar();

    themeModeRx.value = initialThemeMode;
    WidgetsBinding.instance.addObserver(this);
    _syncEffectiveDarkMode();

    if (!_settingsBox.containsKey(Settings.feedId)) {
      feedId = const Uuid().v4();
    }

    themeModeListenable = _settingsBox.listenable(keys: [Settings.themeMode]);
    isRestoreTabsListenable =
        _settingsBox.listenable(keys: [Settings.isRestoreTabs]);
    initialForumListenable = _settingsBox
        .listenable(keys: [Settings.isRestoreTabs, Settings.initialForum]);
    showImageListenable = _settingsBox.listenable(keys: [Settings.showImage]);
    isWatermarkListenable =
        _settingsBox.listenable(keys: [Settings.isWatermark]);
    jumpToLastBrowseSettingListenable = _settingsBox.listenable(keys: [
      Settings.isJumpToLastBrowsePage,
      Settings.isJumpToLastBrowsePosition,
    ]);
    isAfterPostRefreshListenable =
        _settingsBox.listenable(keys: [Settings.isAfterPostRefresh]);
    dismissibleTabListenable =
        _settingsBox.listenable(keys: [Settings.dismissibleTab]);
    selectCookieBeforePostListenable =
        _settingsBox.listenable(keys: [Settings.selectCookieBeforePost]);
    forbidDuplicatedPostsListenable =
        _settingsBox.listenable(keys: [Settings.forbidDuplicatedPosts]);
    feedIdListenable =
        _settingsBox.listenable(keys: [Settings.feedId, Settings.useHtmlFeed]);
    useHtmlFeedListenable =
        _settingsBox.listenable(keys: [Settings.useHtmlFeed]);
    useBackupApiListenable =
        _settingsBox.listenable(keys: [Settings.useBackupApi]);
    connectionTimeoutListenable =
        _settingsBox.listenable(keys: [Settings.connectionTimeout]);
    saveImagePathListenable =
        _settingsBox.listenable(keys: [Settings.saveImagePath]);
    showLargeImageInPostListenable =
        _settingsBox.listenable(keys: [Settings.showLargeImageInPost]);
    cacheImageCountListenable =
        _settingsBox.listenable(keys: [Settings.cacheImageCount]);
    addBlueIslandEmoticonsListenable =
        _settingsBox.listenable(keys: [Settings.addBlueIslandEmoticons]);
    restoreForumPageListenable =
        _settingsBox.listenable(keys: [Settings.restoreForumPage]);
    addDeleteFeedInThreadListenable =
        _settingsBox.listenable(keys: [Settings.addDeleteFeedInThread]);
    longPressButtonToOpenNewTabListenable =
        _settingsBox.listenable(keys: [Settings.longPressButtonToOpenNewTab]);
    maxPagesEachTabListenable =
        _settingsBox.listenable(keys: [Settings.maxPagesEachTab]);
    imageDisposeDistanceListenable =
        _settingsBox.listenable(keys: [Settings.imageDisposeDistance]);
    fixedImageDisposeRatioListenable =
        _settingsBox.listenable(keys: [Settings.fixedImageDisposeRatio]);
    fixMissingFontListenable =
        _settingsBox.listenable(keys: [Settings.fixMissingFont]);
    showGuideListenable = _settingsBox.listenable(keys: [Settings.showGuide]);
    debugLogListenable = _settingsBox.listenable(
        keys: [Settings.debugLogEnabled, Settings.debugLogFolderPath]);
    endDrawerSettingListenable =
        _settingsBox.listenable(keys: [Settings.endDrawerContent]);
    autoHideAppBarListenable =
        _settingsBox.listenable(keys: [Settings.autoHideAppBar]);
    floatingButtonSettingListenable = _settingsBox.listenable(keys: [
      Settings.hideFloatingButton,
      Settings.autoHideFloatingButton,
    ]);
    drawerEdgeDragWidthRatioListenable =
        _settingsBox.listenable(keys: [Settings.drawerEdgeDragWidthRatio]);
    transparentSystemNavigationBarListListenable = _settingsBox
        .listenable(keys: [Settings.transparentSystemNavigationBar]);
    showPoCookieTagListenable =
        _settingsBox.listenable(keys: [Settings.showPoCookieTag]);
    poCookieColorListenable =
        _settingsBox.listenable(keys: [Settings.poCookieColor]);
    showUserCookieNoteListenable =
        _settingsBox.listenable(keys: [Settings.showUserCookieNote]);
    showUserCookieColorListenable =
        _settingsBox.listenable(keys: [Settings.showUserCookieColor]);
    showRelativeTimeListenable =
        _settingsBox.listenable(keys: [Settings.showRelativeTime]);
    showLatestPostTimeInFeedListenable = _settingsBox.listenable(
        keys: [Settings.useHtmlFeed, Settings.showLatestPostTimeInFeed]);
    webProxyListenable = _settingsBox
        .listenable(keys: [Settings.webProxyUrl, Settings.proxyImages]);
    wideLayoutListenable = _settingsBox.listenable(keys: [
      Settings.wideLayoutMode,
      Settings.splitPaneRatio,
      Settings.wideSidebarExpanded,
      Settings.showWideTabBar,
      Settings.waterfallMaxCardWidth,
      Settings.waterfallMaxLines,
      Settings.enableDesktopHover,
    ]);
    referenceExpandDepthListenable =
        _settingsBox.listenable(keys: [Settings.referenceExpandDepth]);

    _endDrawerContent = endDrawerSetting.obs;
    _autoHideAppBar = autoHideAppBar.obs;
    _drawerEdgeDragWidthRatio = drawerEdgeDragWidthRatio.obs;
    _showLatestPostTimeInFeed = showLatestPostTimeInFeed.obs;
    _wideLayoutMode = wideLayoutMode.obs;
    _splitPaneRatio = splitPaneRatio.obs;
    _wideSidebarExpanded = wideSidebarExpanded.obs;
    _showWideTabBar = showWideTabBar.obs;
    _waterfallMaxCardWidth = waterfallMaxCardWidth.obs;
    _waterfallMaxLines = waterfallMaxLines.obs;
    _enableDesktopHover = enableDesktopHover.obs;
    DebugLog.folderPath = debugLogFolderPath;
    // 旧版本没选文件夹也能开日志，升级后把这种开关关掉，
    // 下次打开时先选文件夹，不再往应用内部目录写。
    if (debugLogNeedsFolder(
        turningOn: debugLogEnabled,
        isWeb: kIsWeb,
        folderPath: debugLogFolderPath)) {
      _settingsBox.put(Settings.debugLogEnabled, false);
    }
    DebugLog.enabled = debugLogEnabled;
    shouldShowGuide = kIsWeb ? false : showGuide;
    isShowGuide = shouldShowGuide;

    _transparentSystemNavigationBarSubscription = _settingsBox
        .watch(key: Settings.transparentSystemNavigationBar)
        .listen((event) => _setSystemUIOverlayStyle());

    AppTheme.updatePostTextStyles();

    isReady.value = true;
    await checkDarkMode();

    debugPrint('读取设置数据成功');
  }

  @override
  void onClose() async {
    WidgetsBinding.instance.removeObserver(this);
    await _transparentSystemNavigationBarSubscription.cancel();
    await _settingsBox.close();
    isReady.value = false;

    super.onClose();
  }
}


/// ForumData 转成 JSON 记录，字段与键表校验对齐。
Map<String, dynamic> forumDataToRecord(ForumData forum) => {
      'id': forum.id,
      'name': forum.name,
      'displayName': forum.displayName,
      'message': forum.message,
      'maxPage': forum.maxPage,
      'isTimeline': forum.isTimeline,
      'forumGroupId': forum.forumGroupId,
      'isDeprecated': forum.isDeprecated,
      'userDefinedName': forum.userDefinedName,
      'isHidden': forum.isHidden,
      'sort': forum.sort,
    };

ForumData forumDataFromRecord(Map<String, dynamic> record) => ForumData(
      id: record['id'] as int,
      name: record['name'] as String,
      displayName: record['displayName'] as String? ?? '',
      message: record['message'] as String? ?? '',
      maxPage: record['maxPage'] as int,
      isTimeline: record['isTimeline'] as bool? ?? false,
      forumGroupId: record['forumGroupId'] as int?,
      isDeprecated: record['isDeprecated'] as bool? ?? false,
      userDefinedName: record['userDefinedName'] as String?,
      isHidden: record['isHidden'] as bool? ?? false,
      sort: record['sort'] as int? ?? 0,
    );

/// 导出过滤：只留键表内的键（含 feedId、initialForum），
/// 本机路径类键和旧键不在键表里，自然不会导出。
/// initialForum 统一转成 Map。
Map<String, dynamic> filteredSettingsValues(Map<dynamic, dynamic> raw) {
  final result = <String, dynamic>{};
  for (final spec in settingSpecs) {
    if (!raw.containsKey(spec.key)) continue;
    final value = raw[spec.key];
    if (spec.key == Settings.initialForum) {
      if (value is ForumData) {
        result[spec.key] = forumDataToRecord(value);
      } else if (value is Map) {
        result[spec.key] = value.cast<String, dynamic>();
      }
    } else {
      result[spec.key] = value;
    }
  }
  return result;
}

/// 从包里取设置原始键值：优先 JSON，损坏或没有时回退旧 Hive 条目。
Future<({Map<String, dynamic>? values, String? error, String? note})>
    _settingsSource(BackupPackage pkg) async {
  final section = backupJsonSection(pkg, itemId: BackupItemId.settings);
  String? note;
  if (section.present && !section.corrupt && section.section is Map) {
    return (
      values: (section.section as Map).cast<String, dynamic>(),
      error: null,
      note: null
    );
  }
  if (section.corrupt) {
    note = 'JSON 数据损坏，已改用原生格式数据。';
  }
  final hasHive =
      pkg.entryBytes(BackupItemId.settings, BackupEncoding.hive) != null;
  if (!hasHive) {
    return (
      values: null,
      error: section.corrupt ? corruptBackupItemReason : missingBackupItemReason,
      note: null
    );
  }
  if (kIsWeb) {
    return (values: null, error: nativeOnlyBackupItemReason, note: null);
  }
  final dir = pkg.extractedDir;
  if (dir == null) {
    return (values: null, error: '备份包还没有解压，无法读取原生格式数据。', note: null);
  }
  try {
    final values = await _readSettingsHiveValues(dir);
    return (values: values, error: null, note: note);
  } catch (_) {
    return (values: null, error: corruptBackupItemReason, note: null);
  }
}

Future<Map<String, dynamic>> _readSettingsHiveValues(String dir) async {
  final box = await Hive.openBox(hiveBackupName(HiveBoxName.settings),
      path: dir);
  try {
    return filteredSettingsValues(box.toMap());
  } finally {
    await box.close();
    await deleteHiveBackupLockFileInDir(dir, HiveBoxName.settings);
  }
}

class SettingsBackupData extends BackupData {
  final Map<String, dynamic> Function()? _values;

  @override
  String get title => '设置';

  @override
  String get itemId => BackupItemId.settings;

  @override
  List<String> get encodings => backupEncodings();

  SettingsBackupData({Map<String, dynamic> Function()? values})
      : _values = values;

  @override
  Future<Map<String, dynamic>> jsonData() async => filteredSettingsValues(
      _values?.call() ?? SettingsService.to._settingsBox.toMap());

  @override
  Future<void> backup(String dir) async {
    final values = await jsonData();
    await writeBackupJsonFile(dir, itemId, values);
    if (!kIsWeb) {
      // 原生 Hive 条目只写过滤后的盒，不再整盒复制，
      // 本机路径类键不会进备份包。
      final box = await Hive.openBox(hiveBackupName(HiveBoxName.settings),
          path: dir);
      try {
        await box.clear();
        await box.putAll({
          for (final e in values.entries)
            e.key: e.key == Settings.initialForum && e.value is Map
                ? forumDataFromRecord(
                    (e.value as Map).cast<String, dynamic>())
                : e.value,
        });
      } finally {
        await box.close();
        await deleteHiveBackupLockFileInDir(dir, HiveBoxName.settings);
      }
    }
    progress = 1.0;
  }
}

class SettingsRestoreOperator implements CommonRestoreOperator {
  const SettingsRestoreOperator();

  @override
  Future<void> beforeRestore(String dir) =>
      copyHiveBackupFile(dir, HiveBoxName.settings);

  @override
  Future<void> afterRestore(String dir) async {
    await deleteHiveBackupFile(HiveBoxName.settings);
    await deleteHiveBackupLockFile(HiveBoxName.settings);
  }
}

class FeedIdRestoreData extends RestoreData {
  final RestoreFixture? _fixture;

  // autocorrect: false
  @override
  String get title => '订阅ID';

  @override
  String get subTitle => '会覆盖现有的订阅ID';
  // autocorrect: true

  @override
  String get itemId => BackupItemId.feedId;

  @override
  CommonRestoreOperator? get commonOperator => const SettingsRestoreOperator();

  FeedIdRestoreData({RestoreFixture? fixture}) : _fixture = fixture;

  Future<({String? feedId, String? error, String? note})> _source(
      BackupPackage pkg) async {
    final section = backupJsonSection(pkg,
        itemId: BackupItemId.feedId,
        parentItemId: BackupItemId.settings,
        sectionKey: Settings.feedId);
    if (section.present && !section.corrupt) {
      final raw = section.section;
      final value = raw is Map ? raw[Settings.feedId] : raw;
      final validated = validateSettings({Settings.feedId: value});
      if (validated.accepted.containsKey(Settings.feedId)) {
        return (
          feedId: validated.accepted[Settings.feedId] as String,
          error: null,
          note: null
        );
      }
      return (feedId: null, error: corruptBackupItemReason, note: null);
    }
    final settings = await _settingsSource(pkg);
    if (settings.values == null) {
      return (feedId: null, error: settings.error, note: null);
    }
    final validated = validateSettings(settings.values!);
    final feedId = validated.accepted[Settings.feedId] as String?;
    if (feedId == null) {
      return (feedId: null, error: missingBackupItemReason, note: null);
    }
    return (feedId: feedId, error: null, note: settings.note);
  }

  @override
  Future<RestorePreflight> preflight(BackupPackage pkg,
      {RestorePreflightContext? context}) async {
    final reason = pkg.incompatibilityReason(itemId) ??
        pkg.incompatibilityReason(BackupItemId.settings);
    if (reason != null) {
      return RestorePreflight(
          itemId: itemId, title: title, incompatibleReason: reason);
    }
    final source = await _source(pkg);
    return RestorePreflight(
      itemId: itemId,
      title: title,
      importableCount: source.feedId != null ? 1 : 0,
      skippedCount: source.feedId != null ? 0 : 1,
      incompatibleReason: source.error,
      note: source.note,
    );
  }

  @override
  Future<RestoreOutcome> applyPackage(BackupPackage pkg,
      {RestorePreflightContext? context}) async {
    final source = await _source(pkg);
    if (source.feedId == null) {
      return RestoreOutcome(
          itemId: itemId, skippedCount: 1, failureReason: source.error);
    }
    if (_fixture != null) {
      return _fixture.apply(source.feedId);
    }
    await SettingsService.to._settingsBox
        .put(Settings.feedId, source.feedId);
    progress = 1.0;
    return RestoreOutcome(itemId: itemId, importedCount: 1);
  }

  @override
  Future<Object?> snapshot() async {
    if (_fixture != null) return _fixture.snapshot?.call();
    final box = SettingsService.to._settingsBox;
    return (
      present: box.containsKey(Settings.feedId),
      value: box.get(Settings.feedId)
    );
  }

  @override
  Future<void> rollback(Object? snapshot) async {
    if (_fixture != null) {
      await _fixture.rollback?.call(snapshot);
      return;
    }
    if (snapshot is ({bool present, Object? value})) {
      final box = SettingsService.to._settingsBox;
      if (snapshot.present) {
        await box.put(Settings.feedId, snapshot.value);
      } else {
        await box.delete(Settings.feedId);
      }
    }
  }

  @override
  Future<bool> canRestore(String dir) =>
      hiveBackupFileInDir(dir, HiveBoxName.settings).exists();

  @override
  Future<void> restore(String dir) async {
    final values = await _readSettingsHiveValues(dir);
    final validated = validateSettings(values);
    final feedId = validated.accepted[Settings.feedId];
    if (feedId != null) {
      await SettingsService.to._settingsBox.put(Settings.feedId, feedId);
    }
    progress = 1.0;
  }
}

class SettingsRestoreData extends RestoreData {
  final RestoreFixture? _fixture;

  @override
  String get title => '设置';

  @override
  String get subTitle => '会覆盖大部分设置';

  @override
  String get itemId => BackupItemId.settings;

  @override
  CommonRestoreOperator? get commonOperator => const SettingsRestoreOperator();

  SettingsRestoreData({RestoreFixture? fixture}) : _fixture = fixture;

  static bool get _allowTransparentSystemNavigationBar {
    try {
      return SettingsService.isAllowTransparentSystemNavigationBar;
    } catch (_) {
      return true;
    }
  }

  /// 校验并去掉订阅 ID（单独一项）和本平台不允许的键。
  ({Map<String, dynamic> accepted, int skipped}) _validate(
      Map<String, dynamic> values) {
    final validated = validateSettings(values);
    final accepted = Map<String, dynamic>.of(validated.accepted)
      ..remove(Settings.feedId);
    var skipped = validated.skipped + validated.unknown;
    if (!_allowTransparentSystemNavigationBar &&
        accepted.remove(Settings.transparentSystemNavigationBar) != null) {
      skipped++;
    }
    return (accepted: accepted, skipped: skipped);
  }

  @override
  Future<RestorePreflight> preflight(BackupPackage pkg,
      {RestorePreflightContext? context}) async {
    final reason = pkg.incompatibilityReason(itemId);
    if (reason != null) {
      return RestorePreflight(
          itemId: itemId, title: title, incompatibleReason: reason);
    }
    final source = await _settingsSource(pkg);
    if (source.values == null) {
      return RestorePreflight(
          itemId: itemId,
          title: title,
          incompatibleReason: source.error);
    }
    final result = _validate(source.values!);
    return RestorePreflight(
      itemId: itemId,
      title: title,
      importableCount: result.accepted.length,
      skippedCount: result.skipped,
      note: source.note,
    );
  }

  Future<RestoreOutcome> _applyValues(Map<String, dynamic> values) async {
    final result = _validate(values);
    if (_fixture != null) {
      return _fixture.apply(result.accepted);
    }
    final box = SettingsService.to._settingsBox;
    for (final e in result.accepted.entries) {
      await box.put(
        e.key,
        e.key == Settings.initialForum && e.value is Map
            ? forumDataFromRecord((e.value as Map).cast<String, dynamic>())
            : e.value,
      );
    }
    progress = 1.0;
    return RestoreOutcome(
      itemId: itemId,
      importedCount: result.accepted.length,
      skippedCount: result.skipped,
    );
  }

  @override
  Future<RestoreOutcome> applyPackage(BackupPackage pkg,
      {RestorePreflightContext? context}) async {
    final source = await _settingsSource(pkg);
    if (source.values == null) {
      return RestoreOutcome(itemId: itemId, failureReason: source.error);
    }
    return _applyValues(source.values!);
  }

  @override
  Future<Object?> snapshot() async {
    if (_fixture != null) return _fixture.snapshot?.call();
    final box = SettingsService.to._settingsBox;
    final values = <String, dynamic>{};
    final absent = <String>{};
    for (final spec in settingSpecs) {
      if (spec.key == Settings.feedId) continue;
      if (box.containsKey(spec.key)) {
        final value = box.get(spec.key);
        values[spec.key] = value is ForumData ? value.copy() : value;
      } else {
        absent.add(spec.key);
      }
    }
    return (values: values, absent: absent);
  }

  @override
  Future<void> rollback(Object? snapshot) async {
    if (_fixture != null) {
      await _fixture.rollback?.call(snapshot);
      return;
    }
    if (snapshot is ({Map<String, dynamic> values, Set<String> absent})) {
      final box = SettingsService.to._settingsBox;
      await box.deleteAll(snapshot.absent);
      await box.putAll(snapshot.values);
    }
  }

  @override
  Future<bool> canRestore(String dir) =>
      hiveBackupFileInDir(dir, HiveBoxName.settings).exists();

  @override
  Future<void> restore(String dir) async {
    final values = await _readSettingsHiveValues(dir);
    await _applyValues(values);
  }
}
