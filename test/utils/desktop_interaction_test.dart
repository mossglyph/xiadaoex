import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_easyloading/flutter_easyloading.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:image/image.dart' as img;
import 'package:nmbxd/app/modules/post_list.dart';
import 'package:nmbxd/app/utils/desktop_interaction.dart';
import 'package:nmbxd/app/utils/desktop_io.dart';
import 'package:nmbxd/app/utils/navigation.dart';
import 'package:nmbxd/app/utils/theme.dart';
import 'package:nmbxd/app/widgets/anchored_popover.dart';
import 'package:nmbxd/app/widgets/desktop_interactions.dart';
import 'package:nmbxd/app/widgets/forum.dart';
import 'package:nmbxd/app/widgets/listenable.dart';
import 'package:nmbxd/app/widgets/post.dart';
import 'package:nmbxd/app/widgets/thread.dart';

import '../support/fakes.dart';

KeyDownEvent _down(PhysicalKeyboardKey physical, LogicalKeyboardKey logical) =>
    KeyDownEvent(
      physicalKey: physical,
      logicalKey: logical,
      timeStamp: Duration.zero,
    );

KeyUpEvent _up(PhysicalKeyboardKey physical, LogicalKeyboardKey logical) =>
    KeyUpEvent(
      physicalKey: physical,
      logicalKey: logical,
      timeStamp: Duration.zero,
    );

void main() {
  setUp(DesktopInteractionHub.clearTrackedModifiers);
  tearDown(DesktopInteractionHub.clearTrackedModifiers);

  test('Ctrl 按下和松开正确维护状态', () {
    expect(DesktopInteractionHub.isCtrlOrMetaPressed(), isFalse);
    DesktopInteractionHub.trackModifierKeyEvent(
      _down(PhysicalKeyboardKey.controlLeft, LogicalKeyboardKey.controlLeft),
    );
    expect(DesktopInteractionHub.isCtrlOrMetaPressed(), isTrue);
    DesktopInteractionHub.trackModifierKeyEvent(
      _up(PhysicalKeyboardKey.controlLeft, LogicalKeyboardKey.controlLeft),
    );
    expect(DesktopInteractionHub.isCtrlOrMetaPressed(), isFalse);
  });

  test('失焦清空残留的 Ctrl 状态', () {
    DesktopInteractionHub.trackModifierKeyEvent(
      _down(PhysicalKeyboardKey.controlLeft, LogicalKeyboardKey.controlLeft),
    );
    DesktopInteractionHub.clearTrackedModifiers('lifecycle inactive');
    expect(DesktopInteractionHub.isCtrlOrMetaPressed(), isFalse);
  });

  test('引擎状态校准清掉残留并认真实按下的键', () {
    DesktopInteractionHub.trackModifierKeyEvent(
      _down(PhysicalKeyboardKey.controlLeft, LogicalKeyboardKey.controlLeft),
    );
    // 引擎说没有任何键按下，残留状态必须被清掉。
    DesktopInteractionHub.applyEngineKeyboardState({});
    expect(DesktopInteractionHub.isCtrlOrMetaPressed(), isFalse);

    // 引擎说 Ctrl 真的按着，状态应为真。
    DesktopInteractionHub.applyEngineKeyboardState({
      PhysicalKeyboardKey.controlLeft.usbHidUsage:
          LogicalKeyboardKey.controlLeft.keyId,
    });
    expect(DesktopInteractionHub.isCtrlOrMetaPressed(), isTrue);

    // 引擎查询失败返回 null 时保留现有状态。
    DesktopInteractionHub.applyEngineKeyboardState(null);
    expect(DesktopInteractionHub.isCtrlOrMetaPressed(), isTrue);
  });

  test('Windows 上 Win 键不触发后台打开，Ctrl 才触发', () {
    DesktopInteractionHub.debugPlatformOverride = TargetPlatform.windows;
    addTearDown(() => DesktopInteractionHub.debugPlatformOverride = null);
    // 引擎残留的假左 Win 键（usbHidUsage 458979）不能被校准塞回来。
    DesktopInteractionHub.applyEngineKeyboardState({
      PhysicalKeyboardKey.metaLeft.usbHidUsage:
          LogicalKeyboardKey.metaLeft.keyId,
    });
    expect(DesktopInteractionHub.isCtrlOrMetaPressed(), isFalse);
    DesktopInteractionHub.trackModifierKeyEvent(
      _down(PhysicalKeyboardKey.metaLeft, LogicalKeyboardKey.metaLeft),
    );
    expect(DesktopInteractionHub.isCtrlOrMetaPressed(), isFalse);
    DesktopInteractionHub.trackModifierKeyEvent(
      _down(PhysicalKeyboardKey.controlLeft, LogicalKeyboardKey.controlLeft),
    );
    expect(DesktopInteractionHub.isCtrlOrMetaPressed(), isTrue);
  });

  test('macOS 上 Cmd 触发后台打开，Ctrl 不触发', () {
    DesktopInteractionHub.debugPlatformOverride = TargetPlatform.macOS;
    addTearDown(() => DesktopInteractionHub.debugPlatformOverride = null);
    DesktopInteractionHub.trackModifierKeyEvent(
      _down(PhysicalKeyboardKey.controlLeft, LogicalKeyboardKey.controlLeft),
    );
    expect(DesktopInteractionHub.isCtrlOrMetaPressed(), isFalse);
    DesktopInteractionHub.trackModifierKeyEvent(
      _down(PhysicalKeyboardKey.metaLeft, LogicalKeyboardKey.metaLeft),
    );
    expect(DesktopInteractionHub.isCtrlOrMetaPressed(), isTrue);
  });

  final harness = WaterfallTestHarness()..register();

  group(
    '1. TabPopupTracker + TabPopupRouteObserver + DesktopInteractionHub in Waterfall Mode',
    () {
      testWidgets(
        'Waterfall State B (2+ declarative pages) keeps hasTabPopupOpen false, allows all global shortcuts, and blocks them only while a real DialogRoute is open',
        (tester) async {
          harness.setDesktopSurface(tester);

          harness.settings.wideLayoutMode = 1;
          harness.stacks.syncLayoutState(isWide: true, wideLayoutMode: 1);

          final threadMainPost = makeWaterfallPost(
            id: 62000100,
            forumId: 4,
            replyCount: 40,
            userHash: 'PoAuthor',
            content: '瀑布流串详情测试',
          );
          final threadController = ThreadController(
            id: 62000100,
            page: 1,
            mainPost: threadMainPost,
          );
          harness.resetStacksWith([ForumController(id: 4, page: 1)]);
          harness.stacks.pushController(threadController);

          int refreshCount = 0;
          threadController.addListener(() => refreshCount++);

          final keyId = harness.stacks.getKeyId(0);

          await tester.pumpWidget(
            GetMaterialApp(
              theme: AppTheme.theme,
              builder: (context, child) => DesktopGlobalInputWrapper(
                child: EasyLoading.init()(context, child),
              ),
              home: Scaffold(
                body: ListenBuilder(
                  listenable: harness.stacks.getStackNotifier(0),
                  builder: (context, _) {
                    final controllers = harness.stacks.getControllers(0);
                    return Navigator(
                      key: Get.nestedKey(keyId),
                      observers: [TabPopupTracker.observerFor(keyId)],
                      pages: [
                        for (final data in controllers)
                          DeclarativeTestPage(
                            key: ValueKey<int>(data.key),
                            child: Center(
                              child: Text(
                                'page_${data.controller.postListType.name}_${data.controller.id}',
                              ),
                            ),
                          ),
                      ],
                      onDidRemovePage: (_) {},
                    );
                  },
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();

          final nestedNav = Get.nestedKey(keyId)!.currentState!;
          expect(harness.stacks.controllersCount(0), 2);
          expect(nestedNav.canPop(), isTrue);
          // Core parity fix: multi-page Navigator stack is NOT a tab popup!
          expect(TabPopupTracker.hasPopup(keyId), isFalse);
          expect(harness.hub.hasTabPopupOpen(), isFalse);

          // F5 & Ctrl+R refresh the active thread controller
          await tester.sendKeyEvent(LogicalKeyboardKey.f5);
          await tester.pump();
          expect(refreshCount, 1);

          await harness.sendChord(tester, [
            LogicalKeyboardKey.controlLeft,
          ], LogicalKeyboardKey.keyR);
          await tester.pump();
          expect(refreshCount, 2);

          // P toggles Only-Po in-place without growing the stack
          await tester.sendKeyEvent(LogicalKeyboardKey.keyP);
          await tester.pumpAndSettle();
          expect(harness.stacks.controllersCount(0), 2);
          expect(harness.stacks.getController(0).isOnlyPoThread, isTrue);
          expect(harness.stacks.getController(0).id, 62000100);

          await tester.sendKeyEvent(LogicalKeyboardKey.keyP);
          await tester.pumpAndSettle();
          expect(harness.stacks.controllersCount(0), 2);
          expect(harness.stacks.getController(0).isThread, isTrue);
          expect(harness.stacks.getController(0).id, 62000100);

          // Re-attach listener to the freshly replaced ThreadController
          int postToggleRefreshes = 0;
          harness.stacks
              .getController(0)
              .addListener(() => postToggleRefreshes++);

          // Ctrl+\ toggles layout synchronously on wide viewport
          expect(harness.settings.wideLayoutMode, 1);
          expect(harness.stacks.isSplitViewActive.value, isFalse);
          await harness.sendChord(tester, [
            LogicalKeyboardKey.controlLeft,
          ], LogicalKeyboardKey.backslash);
          expect(harness.settings.wideLayoutMode, 0);
          expect(harness.stacks.isSplitViewActive.value, isTrue);

          await harness.sendChord(tester, [
            LogicalKeyboardKey.controlLeft,
          ], LogicalKeyboardKey.backslash);
          expect(harness.settings.wideLayoutMode, 1);
          expect(harness.stacks.isSplitViewActive.value, isFalse);

          // Ctrl+\ is a no-op on narrow viewport
          harness.stacks.syncLayoutState(isWide: false, wideLayoutMode: 1);
          await harness.sendChord(tester, [
            LogicalKeyboardKey.controlLeft,
          ], LogicalKeyboardKey.backslash);
          expect(harness.settings.wideLayoutMode, 1);
          expect(harness.stacks.isSplitViewActive.value, isFalse);
          harness.stacks.syncLayoutState(isWide: true, wideLayoutMode: 1);

          // Push a real DialogRoute (PopupRoute) onto the nested Navigator
          nestedNav.push<void>(
            DialogRoute<void>(
              context: nestedNav.context,
              builder: (_) => const AlertDialog(content: Text('嵌套弹窗内容')),
            ),
          );
          await tester.pumpAndSettle();

          expect(find.text('嵌套弹窗内容'), findsOneWidget);
          expect(TabPopupTracker.hasPopup(keyId), isTrue);
          expect(TabPopupTracker.observerFor(keyId).popupCount, 1);
          expect(harness.hub.hasTabPopupOpen(), isTrue);

          // Main shortcuts are blocked while popup is open
          await tester.sendKeyEvent(LogicalKeyboardKey.f5);
          await harness.sendChord(tester, [
            LogicalKeyboardKey.controlLeft,
          ], LogicalKeyboardKey.keyR);
          await tester.sendKeyEvent(LogicalKeyboardKey.keyP);
          await harness.sendChord(tester, [
            LogicalKeyboardKey.controlLeft,
          ], LogicalKeyboardKey.backslash);
          await tester.pump();

          expect(postToggleRefreshes, 0);
          expect(harness.stacks.getController(0).isThread, isTrue);
          expect(harness.settings.wideLayoutMode, 1);
          expect(harness.stacks.controllersCount(0), 2);

          // Esc pops ONLY the popup, preserving the 2-page Waterfall stack
          await tester.sendKeyEvent(LogicalKeyboardKey.escape);
          await tester.pumpAndSettle();

          expect(find.text('嵌套弹窗内容'), findsNothing);
          expect(TabPopupTracker.hasPopup(keyId), isFalse);
          expect(harness.hub.hasTabPopupOpen(), isFalse);
          expect(harness.stacks.controllersCount(0), 2);
          expect(nestedNav.canPop(), isTrue);

          // Shortcuts work again immediately after popup dismissal
          await tester.sendKeyEvent(LogicalKeyboardKey.f5);
          await tester.pump();
          expect(postToggleRefreshes, 1);

          // Alt+Left goes back and populates forwardStack; Alt+Right restores
          await harness.sendChord(tester, [
            LogicalKeyboardKey.altLeft,
          ], LogicalKeyboardKey.arrowLeft);
          await tester.pumpAndSettle();
          expect(harness.stacks.controllersCount(0), 1);
          expect(harness.stacks.getController(0).isForum, isTrue);
          expect(harness.stacks.canGoForward(0), isTrue);

          await harness.sendChord(tester, [
            LogicalKeyboardKey.altLeft,
          ], LogicalKeyboardKey.arrowRight);
          await tester.pumpAndSettle();
          expect(harness.stacks.controllersCount(0), 2);
          expect(harness.stacks.getController(0).id, 62000100);
          expect(harness.stacks.canGoForward(0), isFalse);

          // Esc with no popup goes back via harness.stacks.goBack() recording forwardStack
          await tester.sendKeyEvent(LogicalKeyboardKey.escape);
          await tester.pumpAndSettle();
          expect(harness.stacks.controllersCount(0), 1);
          expect(harness.stacks.getController(0).isForum, isTrue);
          expect(harness.stacks.canGoForward(0), isTrue);

          await harness.sendChord(tester, [
            LogicalKeyboardKey.altLeft,
          ], LogicalKeyboardKey.arrowRight);
          await tester.pumpAndSettle();
          expect(harness.stacks.controllersCount(0), 2);
          expect(harness.stacks.getController(0).id, 62000100);

          EasyLoading.dismiss(animation: false);
          await tester.pump(const Duration(seconds: 3));
        },
      );

      testWidgets(
        'Ctrl+Tab / Ctrl+Shift+Tab / Ctrl+PageDown / Ctrl+PageUp switch tabs cleanly in Waterfall State B (2+ pages)',
        (tester) async {
          harness.setDesktopSurface(tester);

          harness.settings.wideLayoutMode = 1;
          harness.stacks.syncLayoutState(isWide: true, wideLayoutMode: 1);

          harness.resetStacksWith([
            ForumController(id: 4, page: 1),
            ForumController(id: 117, page: 1),
            TimelineController(id: 1, page: 1),
          ]);
          // Push a second page on tab 0 so its nested Navigator has canPop() == true
          harness.stacks.pushController(ForumController(id: 20, page: 1), 0);

          await tester.pumpWidget(
            GetMaterialApp(
              theme: AppTheme.theme,
              builder: (context, child) => DesktopGlobalInputWrapper(
                child: EasyLoading.init()(context, child),
              ),
              home: Scaffold(
                body: PostListPage(
                  key: PostListPage.pageKey,
                  isSplitView: false,
                  showInlineAppBar: true,
                  useDockedSidebar: true,
                  hasTopTabBar: true,
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();

          final tab0KeyId = harness.stacks.getKeyId(0);
          expect(Get.nestedKey(tab0KeyId)!.currentState!.canPop(), isTrue);
          expect(harness.hub.hasTabPopupOpen(), isFalse);
          expect(harness.stacks.index, 0);

          // Ctrl+Tab cycles forward 0 -> 1 -> 2 -> 0
          await harness.sendChord(tester, [
            LogicalKeyboardKey.controlLeft,
          ], LogicalKeyboardKey.tab);
          await tester.pumpAndSettle();
          expect(harness.stacks.index, 1);

          await harness.sendChord(tester, [
            LogicalKeyboardKey.controlLeft,
          ], LogicalKeyboardKey.tab);
          await tester.pumpAndSettle();
          expect(harness.stacks.index, 2);

          await harness.sendChord(tester, [
            LogicalKeyboardKey.controlLeft,
          ], LogicalKeyboardKey.tab);
          await tester.pumpAndSettle();
          expect(harness.stacks.index, 0);

          // Ctrl+Shift+Tab wraps backward 0 -> 2
          await harness.sendChord(tester, [
            LogicalKeyboardKey.controlLeft,
            LogicalKeyboardKey.shiftLeft,
          ], LogicalKeyboardKey.tab);
          await tester.pumpAndSettle();
          expect(harness.stacks.index, 2);

          // Ctrl+PageDown wraps forward 2 -> 0 -> 1
          await harness.sendChord(tester, [
            LogicalKeyboardKey.controlLeft,
          ], LogicalKeyboardKey.pageDown);
          await tester.pumpAndSettle();
          expect(harness.stacks.index, 0);

          await harness.sendChord(tester, [
            LogicalKeyboardKey.controlLeft,
          ], LogicalKeyboardKey.pageDown);
          await tester.pumpAndSettle();
          expect(harness.stacks.index, 1);

          // Ctrl+PageUp moves backward 1 -> 0 -> 2
          await harness.sendChord(tester, [
            LogicalKeyboardKey.controlLeft,
          ], LogicalKeyboardKey.pageUp);
          await tester.pumpAndSettle();
          expect(harness.stacks.index, 0);

          await harness.sendChord(tester, [
            LogicalKeyboardKey.controlLeft,
          ], LogicalKeyboardKey.pageUp);
          await tester.pumpAndSettle();
          expect(harness.stacks.index, 2);

          EasyLoading.dismiss(animation: false);
          await tester.pump(const Duration(seconds: 3));
        },
      );

      test(
        'TabPopupRouteObserver tracks push/pop/remove/replace and TabPopupTracker disposes with closed tabs',
        () {
          harness.resetStacksWith([
            ForumController(id: 4, page: 1),
            ForumController(id: 20, page: 1),
          ]);
          final tab1KeyId = harness.stacks.getKeyId(1);
          final observer = TabPopupTracker.observerFor(tab1KeyId);

          final pageRoute = MaterialPageRoute<void>(
            builder: (_) => const SizedBox(),
          );
          final popup1 = RawDialogRoute<void>(
            pageBuilder: (_, _, _) => const SizedBox(),
          );
          final popup2 = RawDialogRoute<void>(
            pageBuilder: (_, _, _) => const SizedBox(),
          );

          observer.didPush(pageRoute, null);
          expect(observer.hasPopup, isFalse);

          observer.didPush(popup1, pageRoute);
          expect(observer.hasPopup, isTrue);
          expect(observer.popupCount, 1);

          // Replacing a PopupRoute with another PopupRoute preserves count
          observer.didReplace(newRoute: popup2, oldRoute: popup1);
          expect(observer.popupCount, 1);

          // Removing the PopupRoute brings count back to 0
          observer.didRemove(popup2, pageRoute);
          expect(observer.hasPopup, isFalse);
          expect(observer.popupCount, 0);

          // Closing the tab disposes its tracker entry
          observer.didPush(popup1, pageRoute);
          expect(TabPopupTracker.hasPopup(tab1KeyId), isTrue);
          harness.stacks.removeStackAt(1, recordClosed: false);
          expect(TabPopupTracker.hasPopup(tab1KeyId), isFalse);
        },
      );

      testWidgets(
        'TabPopupTracker.registerObserver / unregisterObserver resets popup count when a tab Navigator unmounts with an open dialog',
        (tester) async {
          harness.setDesktopSurface(tester);

          harness.settings.wideLayoutMode = 1;
          harness.stacks.syncLayoutState(isWide: true, wideLayoutMode: 1);
          harness.resetStacksWith([
            ForumController(id: 4, page: 1),
            ForumController(id: 117, page: 1),
          ]);

          final mountPages = ValueNotifier<bool>(true);
          addTearDown(mountPages.dispose);

          await tester.pumpWidget(
            GetMaterialApp(
              theme: AppTheme.theme,
              builder: (context, child) => DesktopGlobalInputWrapper(
                child: EasyLoading.init()(context, child),
              ),
              home: Scaffold(
                body: ValueListenableBuilder<bool>(
                  valueListenable: mountPages,
                  builder: (_, mounted, _) => mounted
                      ? PostListPage(
                          key: PostListPage.pageKey,
                          isSplitView: false,
                          showInlineAppBar: true,
                          useDockedSidebar: true,
                          hasTopTabBar: true,
                        )
                      : const Center(child: Text('已卸载导航宿主')),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();

          final tab0KeyId = harness.stacks.getKeyId(0);
          final tab0Nav = Get.nestedKey(tab0KeyId)!.currentState!;

          // Open a real DialogRoute inside Tab 0's nested Navigator
          tab0Nav.push<void>(
            DialogRoute<void>(
              context: tab0Nav.context,
              builder: (_) => const AlertDialog(content: Text('切换标签页前弹窗')),
            ),
          );
          await tester.pumpAndSettle();

          expect(find.text('切换标签页前弹窗'), findsOneWidget);
          expect(TabPopupTracker.hasPopup(tab0KeyId), isTrue);
          expect(harness.hub.hasTabPopupOpen(), isTrue);

          // Switching to Tab 1 isolates active-tab popup state (Tab 1 has no popup)
          PostListPage.pageKey.currentState!.jumpToPage(1);
          await tester.pumpAndSettle();
          expect(harness.stacks.index, 1);
          expect(harness.hub.hasTabPopupOpen(), isFalse);

          // Unmounting PostListPage disposes Tab 0's _TabNavigatorHost while its DialogRoute is still open
          // (Flutter's Navigator.dispose does NOT invoke didPop; unregisterObserver must reset popupCount)
          mountPages.value = false;
          await tester.pumpAndSettle();

          expect(find.text('已卸载导航宿主'), findsOneWidget);
          expect(TabPopupTracker.hasPopup(tab0KeyId), isFalse);
          expect(harness.hub.hasTabPopupOpen(0), isFalse);

          // Remounting PostListPage and returning to Tab 0 starts with clean hasTabPopupOpen == false
          harness.stacks.index = 0;
          mountPages.value = true;
          await tester.pumpAndSettle();

          expect(TabPopupTracker.hasPopup(tab0KeyId), isFalse);
          expect(harness.hub.hasTabPopupOpen(), isFalse);

          // Also verify registerObserver / unregisterObserver identity guard directly
          final oldObserver = TabPopupRouteObserver();
          final newObserver = TabPopupRouteObserver();
          final popup = RawDialogRoute<void>(
            pageBuilder: (_, _, _) => const SizedBox(),
          );
          oldObserver.didPush(popup, null);
          newObserver.didPush(popup, null);

          TabPopupTracker.registerObserver(9001, oldObserver);
          TabPopupTracker.registerObserver(9001, newObserver);
          TabPopupTracker.unregisterObserver(9001, oldObserver);
          // Old observer reset, but newer registered observer remains intact
          expect(oldObserver.popupCount, 0);
          expect(TabPopupTracker.hasPopup(9001), isTrue);

          TabPopupTracker.unregisterObserver(9001, newObserver);
          expect(newObserver.popupCount, 0);
          expect(TabPopupTracker.hasPopup(9001), isFalse);
        },
      );
    },
  );

  group(
    '3. Middle-Click Autoscroll + MiddleClickCoordinator + PostMiddleClickListener',
    () {
      testWidgets(
        'middle-clicking a card/link followed by a single middle-click on empty scroll area STILL enters sticky autoscroll',
        (tester) async {
          final scrollController = ScrollController();
          addTearDown(scrollController.dispose);
          int cardMiddleTaps = 0;

          await tester.pumpWidget(
            MaterialApp(
              home: Scaffold(
                body: SizedBox(
                  width: 600,
                  height: 400,
                  child: MiddleClickAutoscrollWrapper(
                    scrollController: scrollController,
                    child: ListView.builder(
                      controller: scrollController,
                      itemCount: 80,
                      itemBuilder: (_, index) {
                        if (index == 0) {
                          return PostMiddleClickListener(
                            onMiddleTap: () => cardMiddleTaps++,
                            child: const SizedBox(
                              height: 60,
                              child: Center(child: Text('可中键卡片')),
                            ),
                          );
                        }
                        return SizedBox(
                          height: 60,
                          child: Center(child: Text('空白滚动行 $index')),
                        );
                      },
                    ),
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();

          // Step 1: Middle-click on card triggers onMiddleTap and does NOT activate autoscroll
          final cardCenter = tester.getCenter(find.text('可中键卡片'));
          final cardMouse = await tester.createGesture(
            kind: PointerDeviceKind.mouse,
            buttons: kMiddleMouseButton,
          );
          await cardMouse.down(cardCenter);
          await tester.pump();
          await cardMouse.up();
          await tester.pump();

          expect(cardMiddleTaps, 1);
          expect(harness.hub.activeAutoscrollCancel, isNull);

          // Step 2: Simulate stale link-handled state (regression for beginLinkTargetPress + completeLinkTargetPress)
          MiddleClickCoordinator.beginLinkTargetPress();
          expect(MiddleClickCoordinator.completeLinkTargetPress(), isTrue);
          expect(MiddleClickCoordinator.wasHandledByLinkTarget, isTrue);

          // Step 3: Single middle-click on empty scroll area MUST STILL enter sticky autoscroll
          final emptyCenter = tester.getCenter(find.text('空白滚动行 3'));
          final emptyMouse = await tester.createGesture(
            kind: PointerDeviceKind.mouse,
            buttons: kMiddleMouseButton,
          );
          await emptyMouse.down(emptyCenter);
          await tester.pump();
          await emptyMouse.up();
          await tester.pump();

          expect(harness.hub.activeAutoscrollCancel, isNotNull);
          expect(find.byIcon(Icons.keyboard_arrow_down), findsOneWidget);

          // Moving pointer in sticky mode (without holding button) scrolls the list
          await emptyMouse.moveTo(emptyCenter + const Offset(0, 120));
          await tester.pump(const Duration(milliseconds: 50));
          await tester.pump(const Duration(milliseconds: 140));

          expect(scrollController.offset, greaterThan(40.0));

          // Cancel sticky autoscroll cleanly
          harness.hub.activeAutoscrollCancel!.call();
          await tester.pumpAndSettle();
          expect(harness.hub.activeAutoscrollCancel, isNull);
          expect(find.byIcon(Icons.keyboard_arrow_down), findsNothing);
        },
      );

      testWidgets(
        'dragging >= 8px on a card with middle button cancels onMiddleTap and onPointerCancel resets coordinator cleanly',
        (tester) async {
          int middleTaps = 0;

          await tester.pumpWidget(
            MaterialApp(
              home: Scaffold(
                body: Center(
                  child: PostMiddleClickListener(
                    onMiddleTap: () => middleTaps++,
                    child: const SizedBox(
                      width: 240,
                      height: 120,
                      child: ColoredBox(
                        color: Colors.blueGrey,
                        child: Center(child: Text('中键卡片')),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();

          final center = tester.getCenter(find.text('中键卡片'));

          // Dragging >= 8px cancels onMiddleTap and resets coordinator
          final dragMouse = await tester.createGesture(
            kind: PointerDeviceKind.mouse,
            buttons: kMiddleMouseButton,
          );
          await dragMouse.down(center);
          await tester.pump();
          expect(MiddleClickCoordinator.isPointerDownOnLinkTarget, isTrue);

          await dragMouse.moveTo(center + const Offset(0, 12));
          await tester.pump();
          await dragMouse.up();
          await tester.pump();

          expect(middleTaps, 0);
          expect(MiddleClickCoordinator.isPointerDownOnLinkTarget, isFalse);
          expect(MiddleClickCoordinator.wasHandledByLinkTarget, isFalse);

          // Pointer cancel resets coordinator cleanly and leaves card usable for next tap
          final cancelMouse = await tester.createGesture(
            kind: PointerDeviceKind.mouse,
            buttons: kMiddleMouseButton,
          );
          await cancelMouse.down(center);
          await tester.pump();
          expect(MiddleClickCoordinator.isPointerDownOnLinkTarget, isTrue);

          await cancelMouse.cancel();
          await tester.pump();

          expect(middleTaps, 0);
          expect(MiddleClickCoordinator.isPointerDownOnLinkTarget, isFalse);
          expect(MiddleClickCoordinator.wasConsumedByAutoscroll, isFalse);
          expect(MiddleClickCoordinator.wasHandledByLinkTarget, isFalse);

          // Subsequent normal middle-click succeeds
          final clickMouse = await tester.createGesture(
            kind: PointerDeviceKind.mouse,
            buttons: kMiddleMouseButton,
          );
          await clickMouse.down(center);
          await tester.pump();
          await clickMouse.up();
          await tester.pump();

          expect(middleTaps, 1);
        },
      );
    },
  );

  group('4. Hover Popover Esc Ordering & DesktopImageDropTarget Guards', () {
    testWidgets(
      'TelegramHoverPopoverTrigger registers with DesktopInteractionHub so Esc dismisses peek BEFORE back navigation or route pop',
      (tester) async {
        harness.setDesktopSurface(tester);

        harness.settings.wideLayoutMode = 1;
        harness.stacks.syncLayoutState(isWide: true, wideLayoutMode: 1);
        harness.resetStacksWith([ForumController(id: 4, page: 1)]);
        harness.stacks.pushController(ThreadController(id: 62000200, page: 1));

        await tester.pumpWidget(
          GetMaterialApp(
            theme: AppTheme.theme,
            builder: (context, child) => DesktopGlobalInputWrapper(
              child: EasyLoading.init()(context, child),
            ),
            home: Scaffold(
              body: Center(
                child: TelegramHoverPopoverTrigger(
                  enableHoverPeek: true,
                  hoverDelay: const Duration(milliseconds: 20),
                  dismissDelay: const Duration(milliseconds: 300),
                  popoverBuilder: (_, _) => const Padding(
                    padding: EdgeInsets.all(12),
                    child: Text('悬停气泡预览'),
                  ),
                  childBuilder: (_, isPeeking) => SizedBox(
                    width: 120,
                    height: 44,
                    child: Center(child: Text(isPeeking ? '正在预览' : '悬停触发按钮')),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
        await mouse.addPointer(location: Offset.zero);
        addTearDown(mouse.removePointer);

        await mouse.moveTo(tester.getCenter(find.text('悬停触发按钮')));
        await tester.pump(const Duration(milliseconds: 40));
        await tester.pumpAndSettle();

        expect(find.text('悬停气泡预览'), findsOneWidget);
        expect(harness.stacks.controllersCount(), 2);

        // 1st Esc: dismisses hover peek ONLY, does NOT call harness.stacks.goBack()
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();

        expect(find.text('悬停气泡预览'), findsNothing);
        expect(harness.stacks.controllersCount(), 2);

        // 2nd Esc: now invokes harness.stacks.goBack()
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        expect(harness.stacks.controllersCount(), 1);

        // Also verify Esc ordering when a pushed root route (e.g. Settings/Drafts)
        // contains TelegramHoverPopoverTrigger:
        // 1st Esc dismisses hover peek, 2nd Esc pops the pushed root route.
        Navigator.of(
          tester.element(find.byType(Scaffold)),
          rootNavigator: true,
        ).push<void>(
          MaterialPageRoute<void>(
            builder: (_) => Scaffold(
              body: Center(
                child: TelegramHoverPopoverTrigger(
                  enableHoverPeek: true,
                  hoverDelay: const Duration(milliseconds: 20),
                  dismissDelay: const Duration(milliseconds: 300),
                  popoverBuilder: (_, _) => const Padding(
                    padding: EdgeInsets.all(12),
                    child: Text('二级页悬停预览'),
                  ),
                  childBuilder: (_, _) => const SizedBox(
                    width: 120,
                    height: 40,
                    child: Center(child: Text('二级页触发器')),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('二级页触发器'), findsOneWidget);

        await mouse.moveTo(const Offset(5, 5));
        await tester.pump();
        await mouse.moveTo(tester.getCenter(find.text('二级页触发器')));
        await tester.pump(const Duration(milliseconds: 40));
        await tester.pumpAndSettle();
        expect(find.text('二级页悬停预览'), findsOneWidget);

        // 1st Esc closes ONLY hover peek, keeping pushed route open
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        expect(find.text('二级页悬停预览'), findsNothing);
        expect(find.text('二级页触发器'), findsOneWidget);

        // Move mouse off center before popping so home trigger isn't re-hovered at teardown
        await mouse.moveTo(const Offset(5, 5));
        await tester.pump();

        // 2nd Esc pops the pushed root route
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        expect(find.text('二级页触发器'), findsNothing);
      },
    );

    testWidgets(
      'DesktopImageDropTarget(enabled: false) ignores drop and paste events while enabled: true accepts them',
      (tester) async {
        const channel = MethodChannel('xiadaoex/desktop_io');
        final pngBytes = Uint8List.fromList(
          img.encodePng(img.Image(width: 4, height: 4)),
        );
        final tempDir = Directory.systemTemp.createTempSync('waterfall_drop_');
        final pngFile = File('${tempDir.path}/sample.png')
          ..writeAsBytesSync(pngBytes);
        addTearDown(() {
          if (tempDir.existsSync()) {
            tempDir.deleteSync(recursive: true);
          }
        });

        int clipboardReadCalls = 0;
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, (call) async {
              if (call.method == 'readClipboardImage') {
                clipboardReadCalls++;
                return <String, Object>{
                  'bytes': pngBytes,
                  'name': 'clipboard.png',
                };
              }
              return null;
            });
        addTearDown(() {
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
              .setMockMethodCallHandler(channel, null);
        });

        final imported = <DesktopImportedImage>[];
        final enabledNotifier = ValueNotifier<bool>(false);
        addTearDown(enabledNotifier.dispose);
        final textController = TextEditingController();
        addTearDown(textController.dispose);
        late BuildContext childContext;

        await tester.pumpWidget(
          GetMaterialApp(
            theme: AppTheme.theme,
            builder: EasyLoading.init(),
            home: Scaffold(
              body: ValueListenableBuilder<bool>(
                valueListenable: enabledNotifier,
                builder: (context, enabled, _) => Center(
                  child: SizedBox(
                    width: 300,
                    height: 160,
                    child: DesktopImageDropTarget(
                      enabled: enabled,
                      acceptDropAnywhere: true,
                      textController: textController,
                      onImageImported: imported.add,
                      child: Builder(
                        builder: (ctx) {
                          childContext = ctx;
                          return TextField(
                            controller: textController,
                            autofocus: true,
                          );
                        },
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        Future<void> dispatchNativeDragRaw(
          String method,
          Map<String, Object?> args,
        ) async {
          final encoded = const StandardMethodCodec().encodeMethodCall(
            MethodCall(method, args),
          );
          await TestDefaultBinaryMessengerBinding
              .instance
              .defaultBinaryMessenger
              .handlePlatformMessage('xiadaoex/desktop_io', encoded, null);
        }

        Future<void> dispatchNativeDrag(
          String method,
          Map<String, Object?> args,
        ) async {
          await dispatchNativeDragRaw(method, args);
          await tester.pump();
        }

        // enabled: false -> PasteTextIntent action is NOT registered on DesktopImageDropTarget's Actions
        final disabledActions = tester.widget<Actions>(
          find
              .descendant(
                of: find.byType(DesktopImageDropTarget),
                matching: find.byType(Actions),
              )
              .first,
        );
        expect(disabledActions.actions.containsKey(PasteTextIntent), isFalse);

        Actions.maybeInvoke(
          childContext,
          const PasteTextIntent(SelectionChangedCause.keyboard),
        );
        await tester.pump();
        expect(clipboardReadCalls, 0);
        expect(imported, isEmpty);

        // On Windows, also exercise native drag enter/drop & clipboard paste via MethodChannel
        if (Platform.isWindows) {
          await dispatchNativeDrag('onDragEnter', {'x': 150.0, 'y': 80.0});
          expect(find.text('松开鼠标以添加图片'), findsNothing);

          await dispatchNativeDrag('onDrop', {
            'x': 150.0,
            'y': 80.0,
            'paths': [pngFile.path],
          });
          await tester.pump(const Duration(milliseconds: 50));
          expect(imported, isEmpty);

          // Flip to enabled: true -> PasteTextIntent registers & drag overlay + drop + paste work
          enabledNotifier.value = true;
          await tester.pump();

          final enabledActions = tester.widget<Actions>(
            find
                .descendant(
                  of: find.byType(DesktopImageDropTarget),
                  matching: find.byType(Actions),
                )
                .first,
          );
          expect(enabledActions.actions.containsKey(PasteTextIntent), isTrue);

          await dispatchNativeDrag('onDragEnter', {'x': 150.0, 'y': 80.0});
          expect(find.text('松开鼠标以添加图片'), findsOneWidget);

          // Disabling mid-drag clears the drag overlay immediately
          enabledNotifier.value = false;
          await tester.pump();
          expect(find.text('松开鼠标以添加图片'), findsNothing);

          // Re-enable and verify real drop imports the PNG file
          enabledNotifier.value = true;
          await tester.pump();
          await dispatchNativeDrag('onDrop', {
            'x': 150.0,
            'y': 80.0,
            'paths': [pngFile.path],
          });
          for (int i = 0; i < 30 && imported.isEmpty; i++) {
            await tester.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 15)),
            );
            await tester.pump();
          }
          expect(imported.length, 1);
          expect(imported.first.name, 'sample.png');

          // Verify real PasteTextIntent imports clipboard image when enabled: true
          Actions.maybeInvoke(
            childContext,
            const PasteTextIntent(SelectionChangedCause.keyboard),
          );
          for (int i = 0; i < 30 && imported.length < 2; i++) {
            await tester.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 15)),
            );
            await tester.pump();
          }
          expect(clipboardReadCalls, 1);
          expect(imported.length, 2);
          expect(imported.last.name, 'clipboard.png');
        }

        EasyLoading.dismiss(animation: false);
        await tester.pump(const Duration(seconds: 3));
      },
    );

    testWidgets(
      'DesktopInteractionHub.isContextMenuOpen (pushContextMenu / popContextMenu) is independent of hasRootRouteAboveHome()',
      (tester) async {
        int closedNotifications = 0;
        void onClosed() => closedNotifications++;
        harness.hub.registerContextMenuClosed(onClosed);
        addTearDown(() => harness.hub.unregisterContextMenuClosed(onClosed));

        // Nested pushContextMenu / popContextMenu depth tracking
        expect(harness.hub.isContextMenuOpen, isFalse);
        harness.hub.pushContextMenu();
        expect(harness.hub.isContextMenuOpen, isTrue);
        harness.hub.pushContextMenu();
        expect(harness.hub.isContextMenuOpen, isTrue);

        harness.hub.popContextMenu();
        expect(harness.hub.isContextMenuOpen, isTrue);
        expect(closedNotifications, 0);

        harness.hub.popContextMenu();
        expect(harness.hub.isContextMenuOpen, isFalse);
        expect(closedNotifications, 1);

        // Pushing a non-context-menu root route makes hasRootRouteAboveHome true while isContextMenuOpen stays false
        await tester.pumpWidget(
          GetMaterialApp(
            theme: AppTheme.theme,
            home: const Scaffold(body: Center(child: Text('首页'))),
          ),
        );
        await tester.pumpAndSettle();

        expect(harness.hub.hasRootRouteAboveHome(), isFalse);
        expect(harness.hub.isContextMenuOpen, isFalse);

        Get.key.currentState!.push<void>(
          MaterialPageRoute<void>(
            builder: (_) => const Scaffold(body: Center(child: Text('独立二级页'))),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('独立二级页'), findsOneWidget);
        expect(harness.hub.hasRootRouteAboveHome(), isTrue);
        expect(harness.hub.isContextMenuOpen, isFalse);

        // Opening a real cursor context menu sets isContextMenuOpen true and notifies on dismiss
        showCursorContextMenu(
          context: tester.element(find.text('独立二级页')),
          globalPosition: const Offset(200, 200),
          header: '测试菜单',
          items: [
            CursorContextMenuItem(
              icon: Icons.copy_outlined,
              label: '复制',
              onTap: () {},
            ),
          ],
        );
        await tester.pumpAndSettle();

        expect(find.text('测试菜单'), findsOneWidget);
        expect(harness.hub.isContextMenuOpen, isTrue);

        await tester.tapAt(const Offset(10, 10));
        await tester.pumpAndSettle();

        expect(find.text('测试菜单'), findsNothing);
        expect(harness.hub.isContextMenuOpen, isFalse);
        expect(harness.hub.hasRootRouteAboveHome(), isTrue);
        expect(closedNotifications, 2);
      },
    );

    testWidgets(
      'unmounting TelegramHoverPopoverTrigger while hover peek is open does not throw setState() called during build',
      (tester) async {
        harness.setDesktopSurface(tester);

        final showTrigger = ValueNotifier<bool>(true);
        addTearDown(showTrigger.dispose);

        await tester.pumpWidget(
          GetMaterialApp(
            theme: AppTheme.theme,
            home: Scaffold(
              body: Center(
                child: ValueListenableBuilder<bool>(
                  valueListenable: showTrigger,
                  builder: (_, visible, _) => visible
                      ? TelegramHoverPopoverTrigger(
                          enableHoverPeek: true,
                          hoverDelay: const Duration(milliseconds: 20),
                          dismissDelay: const Duration(milliseconds: 300),
                          popoverBuilder: (_, _) => const Padding(
                            padding: EdgeInsets.all(12),
                            child: Text('卸载时活跃预览'),
                          ),
                          childBuilder: (_, _) => const SizedBox(
                            width: 120,
                            height: 44,
                            child: Center(child: Text('待卸载触发器')),
                          ),
                        )
                      : const Text('触发器已卸载'),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
        await mouse.addPointer(location: Offset.zero);
        addTearDown(mouse.removePointer);

        await mouse.moveTo(tester.getCenter(find.text('待卸载触发器')));
        await tester.pump(const Duration(milliseconds: 40));
        await tester.pumpAndSettle();
        expect(find.text('卸载时活跃预览'), findsOneWidget);

        // Unmount while peeking -> deactivate() + dispose() must not throw setState() during build
        showTrigger.value = false;
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(find.text('触发器已卸载'), findsOneWidget);
        expect(find.text('卸载时活跃预览'), findsNothing);
        expect(harness.hub.dismissAllHoverOverlays(), isFalse);
      },
    );
  });

  test(
    'DesktopInteractionHub resolves split-pane target intuitively by hover -> last interaction -> thread/forum intent',
    () {
      final stacks = harness.stacks;
      stacks.syncLayoutState(isWide: true, wideLayoutMode: 0);
      harness.resetStacksWith([ForumController(id: 4, page: 1)]);
      stacks.openThreadController(
        ThreadController(id: 555, page: 1),
        fromList: true,
      );
      final hub = DesktopInteractionHub.instance;
      hub.resetPaneTrackingForTest();
      addTearDown(hub.resetPaneTrackingForTest);

      // 默认优先右侧详情串
      expect(hub.resolveTargetController()?.id, 555);

      // 鼠标悬停到左侧列表时，通用操作自动跟随左侧列表
      hub.setHoveredPane(ActivePane.master);
      expect(hub.resolveTargetController()?.id, 4);

      // 串专属操作（如 R 回复 / P 只看 Po）即使悬停左侧仍锁定右侧串
      expect(hub.resolveTargetController(preferThread: true)?.id, 555);
      // 版块专属操作（如 N 发新串）即使悬停右侧仍锁定左侧版块
      hub.setHoveredPane(ActivePane.detail);
      expect(hub.resolveTargetController(preferForum: true)?.id, 4);

      // 鼠标移出后回退到最后一次点击交互的面板
      hub.markPaneInteracted(ActivePane.master);
      hub.clearHoveredPane(ActivePane.detail);
      expect(hub.resolveTargetController()?.id, 4);
    },
  );

  test(
    'MiddleClickAutoscrollWrapper speed curve & MiddleClickCoordinator prevent link/autoscroll conflicts',
    () {
      expect(MiddleClickAutoscrollWrapper.computePixelsPerSecond(0.0), 0.0);
      expect(MiddleClickAutoscrollWrapper.computePixelsPerSecond(11.9), 0.0);
      expect(MiddleClickAutoscrollWrapper.computePixelsPerSecond(-11.9), 0.0);
      expect(
        MiddleClickAutoscrollWrapper.computePixelsPerSecond(60.0),
        greaterThan(200.0),
      );
      expect(
        MiddleClickAutoscrollWrapper.computePixelsPerSecond(-60.0),
        lessThan(-200.0),
      );
      expect(
        MiddleClickAutoscrollWrapper.computePixelsPerSecond(5000.0),
        4800.0,
      );

      // 中键单击卡片（无拖动）→ 触发卡片后台打开
      MiddleClickCoordinator.reset();
      MiddleClickCoordinator.beginLinkTargetPress();
      expect(MiddleClickCoordinator.completeLinkTargetPress(), isTrue);

      // 中键按住卡片并拖动启动自动滚屏 → 取消卡片后台打开
      MiddleClickCoordinator.reset();
      MiddleClickCoordinator.beginLinkTargetPress();
      MiddleClickCoordinator.markConsumedByAutoscroll();
      expect(MiddleClickCoordinator.completeLinkTargetPress(), isFalse);
      MiddleClickCoordinator.reset();
    },
  );

  testWidgets(
    'MiddleClickAutoscrollWrapper scrolls list when middle button is held and dragged down',
    (tester) async {
      final scrollController = ScrollController();
      addTearDown(scrollController.dispose);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: MiddleClickAutoscrollWrapper(
              scrollController: scrollController,
              child: ListView.builder(
                controller: scrollController,
                itemCount: 80,
                itemBuilder: (_, i) =>
                    SizedBox(height: 60, child: Text('Item $i')),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(scrollController.offset, 0.0);

      final center = tester.getCenter(find.byType(ListView));
      final mouse = await tester.createGesture(
        kind: PointerDeviceKind.mouse,
        buttons: kMiddleMouseButton,
      );
      await mouse.down(center);
      await tester.pump();
      await mouse.moveTo(center + const Offset(0, 120));
      await tester.pump(const Duration(milliseconds: 50));
      await tester.pump(const Duration(milliseconds: 120));

      expect(scrollController.offset, greaterThan(50.0));

      await mouse.up();
      await tester.pumpAndSettle();
      final stoppedOffset = scrollController.offset;
      await tester.pump(const Duration(milliseconds: 120));
      expect(scrollController.offset, stoppedOffset);
    },
  );
}
