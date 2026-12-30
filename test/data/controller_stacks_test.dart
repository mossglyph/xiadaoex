import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_easyloading/flutter_easyloading.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:nmbxd/app/data/services/stack.dart';
import 'package:nmbxd/app/modules/post_list.dart';
import 'package:nmbxd/app/utils/desktop_interaction.dart';
import 'package:nmbxd/app/utils/theme.dart';
import 'package:nmbxd/app/widgets/desktop_interactions.dart';
import 'package:nmbxd/app/widgets/feed.dart';
import 'package:nmbxd/app/widgets/forum.dart';
import 'package:nmbxd/app/widgets/history.dart';
import 'package:nmbxd/app/widgets/page.dart';
import 'package:nmbxd/app/widgets/tagged.dart';
import 'package:nmbxd/app/widgets/thread.dart';

import '../support/fakes.dart';

void main() {
  final harness = WaterfallTestHarness()..register();

  group('2. ControllerStacksService parity & history hygiene', () {
    test(
      'syncLayoutState and syncWideLayoutMode synchronously update isSplitViewActive and clear splitBackStack when exiting Split View',
      () {
        harness.stacks.syncLayoutState(isWide: true, wideLayoutMode: 0);
        expect(harness.stacks.isWideViewport.value, isTrue);
        expect(harness.stacks.isSplitViewActive.value, isTrue);

        harness.stacks.openThreadController(
          ThreadController(id: 101, page: 1),
          fromList: true,
        );
        harness.stacks.openThreadController(
          ThreadController(id: 102, page: 1),
          fromList: true,
        );
        expect(harness.stacks.canPopDetail(), isTrue);

        // Exiting Split View via wideLayoutMode -> Waterfall clears splitBackStack
        harness.stacks.syncWideLayoutMode(1);
        expect(harness.stacks.isSplitViewActive.value, isFalse);
        expect(harness.stacks.isWideViewport.value, isTrue);

        // Re-entering Split View confirms stale splitBackStack was cleared
        harness.stacks.syncWideLayoutMode(0);
        expect(harness.stacks.isSplitViewActive.value, isTrue);
        expect(harness.stacks.canPopDetail(), isFalse);

        // Rebuild splitBackStack, then exit Split View via narrow viewport resize
        harness.stacks.openThreadController(
          ThreadController(id: 103, page: 1),
          fromList: true,
        );
        expect(harness.stacks.canPopDetail(), isTrue);

        harness.stacks.syncLayoutState(isWide: false, wideLayoutMode: 0);
        expect(harness.stacks.isWideViewport.value, isFalse);
        expect(harness.stacks.isSplitViewActive.value, isFalse);

        harness.stacks.syncLayoutState(isWide: true, wideLayoutMode: 0);
        expect(harness.stacks.isSplitViewActive.value, isTrue);
        expect(harness.stacks.canPopDetail(), isFalse);
      },
    );

    test(
      'splitBackStack clears on non-thread pushController, closeDetailThreads, and popMasterController',
      () {
        harness.stacks.syncLayoutState(isWide: true, wideLayoutMode: 0);

        // Case A: non-thread pushController clears splitBackStack
        harness.stacks.openThreadController(
          ThreadController(id: 201, page: 1),
          fromList: true,
        );
        harness.stacks.openThreadController(
          ThreadController(id: 202, page: 1),
          fromList: true,
        );
        expect(harness.stacks.canPopDetail(), isTrue);

        harness.stacks.pushController(ForumController(id: 20, page: 1));
        harness.stacks.openThreadController(
          ThreadController(id: 203, page: 1),
          fromList: true,
        );
        expect(harness.stacks.canPopDetail(), isFalse);
        expect(harness.stacks.goBack(), isTrue);
        expect(harness.stacks.getController().isForum, isTrue);
        expect(harness.stacks.getController().id, 20);

        // Case B: closeDetailThreads clears splitBackStack
        harness.resetStacksWith([ForumController(id: 4, page: 1)]);
        harness.stacks.openThreadController(
          ThreadController(id: 301, page: 1),
          fromList: true,
        );
        harness.stacks.openThreadController(
          ThreadController(id: 302, page: 1),
          fromList: true,
        );
        expect(harness.stacks.canPopDetail(), isTrue);

        harness.stacks.closeDetailThreads();
        expect(harness.stacks.activeDetailThreadId(), isNull);
        expect(harness.stacks.canGoForward(), isTrue);

        harness.stacks.openThreadController(
          ThreadController(id: 303, page: 1),
          fromList: true,
        );
        expect(harness.stacks.canPopDetail(), isFalse);

        // Case C: popMasterController clears splitBackStack and restores previous master
        harness.resetStacksWith([ForumController(id: 4, page: 1)]);
        harness.stacks.pushController(ForumController(id: 20, page: 1));
        harness.stacks.openThreadController(
          ThreadController(id: 401, page: 1),
          fromList: true,
        );
        harness.stacks.openThreadController(
          ThreadController(id: 402, page: 1),
          fromList: true,
        );
        expect(harness.stacks.canPopDetail(), isTrue);

        harness.stacks.popMasterController();
        expect(harness.stacks.getController().isForum, isTrue);
        expect(harness.stacks.getController().id, 4);

        harness.stacks.openThreadController(
          ThreadController(id: 403, page: 1),
          fromList: true,
        );
        expect(harness.stacks.canPopDetail(), isFalse);
      },
    );

    test(
      'canPopDetail returns true when splitBackStack is non-empty (Thread A -> B -> C)',
      () {
        harness.stacks.syncLayoutState(isWide: true, wideLayoutMode: 0);

        harness.stacks.openThreadController(
          ThreadController(id: 501, page: 1),
          fromList: true,
        );
        expect(harness.stacks.canPopDetail(), isFalse);

        harness.stacks.openThreadController(
          ThreadController(id: 502, page: 1),
          fromList: true,
        );
        expect(harness.stacks.canPopDetail(), isTrue);

        harness.stacks.openThreadController(
          ThreadController(id: 503, page: 1),
          fromList: true,
        );
        expect(harness.stacks.canPopDetail(), isTrue);

        // Back C -> B: A still in splitBackStack => canPopDetail remains true
        expect(harness.stacks.goBack(), isTrue);
        expect(harness.stacks.activeDetailThreadId(), 502);
        expect(harness.stacks.canPopDetail(), isTrue);

        // Back B -> A: splitBackStack now empty => canPopDetail becomes false
        expect(harness.stacks.goBack(), isTrue);
        expect(harness.stacks.activeDetailThreadId(), 501);
        expect(harness.stacks.canPopDetail(), isFalse);
      },
    );

    test(
      'recordPopFromGesture pushes top controller to forwardStack and pops cleanly',
      () {
        harness.stacks.syncLayoutState(isWide: true, wideLayoutMode: 1);
        harness.stacks.pushController(ThreadController(id: 601, page: 3));
        expect(harness.stacks.controllersCount(), 2);
        expect(harness.stacks.canGoForward(), isFalse);

        harness.stacks.recordPopFromGesture();
        expect(harness.stacks.controllersCount(), 1);
        expect(harness.stacks.getController().isForum, isTrue);
        expect(harness.stacks.canGoForward(), isTrue);

        // Forward restores exact thread & page
        expect(harness.stacks.goForward(), isTrue);
        expect(harness.stacks.controllersCount(), 2);
        expect(harness.stacks.getController().id, 601);
        expect(harness.stacks.getController().page, 3);

        // Calling recordPopFromGesture at root (length 1) is a safe no-op
        harness.resetStacksWith([ForumController(id: 4, page: 1)]);
        harness.stacks.recordPopFromGesture();
        expect(harness.stacks.controllersCount(), 1);
        expect(harness.stacks.canGoForward(), isFalse);
      },
    );

    testWidgets(
      'Shift+F5 / resolveTargetController(preferMaster: true) resolves non-postable master controllers in Split View',
      (tester) async {
        harness.stacks.syncLayoutState(isWide: true, wideLayoutMode: 0);
        harness.hub.setHoveredPane(ActivePane.detail);

        final nonPostableMasters = <PostListController>[
          FeedController(page: 1),
          HistoryController(page: 1),
          TaggedPostListController(id: 7, page: 1),
        ];

        for (int i = 0; i < nonPostableMasters.length; i++) {
          final master = nonPostableMasters[i];
          final detail = ThreadController(id: 700 + i, page: 1);
          harness.resetStacksWith([master]);
          harness.stacks.openThreadController(detail, fromList: true);

          expect(master.canPost, isFalse);
          expect(
            harness.hub.resolveTargetController(preferForum: true),
            isNull,
          );
          expect(
            harness.hub.resolveTargetController(preferMaster: true),
            same(master),
          );
          expect(harness.hub.resolveTargetController(), same(detail));
        }

        // Verify real Shift+F5 keyboard shortcut refreshes FeedController master, not detail
        final feedMaster = FeedController(page: 1);
        final detailThread = ThreadController(id: 799, page: 1);
        int masterRefreshes = 0;
        int detailRefreshes = 0;
        feedMaster.addListener(() => masterRefreshes++);
        detailThread.addListener(() => detailRefreshes++);

        harness.resetStacksWith([feedMaster]);
        harness.stacks.openThreadController(detailThread, fromList: true);

        await tester.pumpWidget(
          GetMaterialApp(
            theme: AppTheme.theme,
            builder: (context, child) => DesktopGlobalInputWrapper(
              child: EasyLoading.init()(context, child),
            ),
            home: const Scaffold(body: SizedBox.expand()),
          ),
        );
        await tester.pump();

        await harness.sendChord(tester, [
          LogicalKeyboardKey.shiftLeft,
        ], LogicalKeyboardKey.f5);
        await tester.pump();

        expect(masterRefreshes, 1);
        expect(detailRefreshes, 0);
      },
    );

    test(
      'maxPageForController returns expected bounds for Thread, OnlyPoThread, Forum, Timeline, Feed, and non-paged lists',
      () {
        final post0 = makeWaterfallPost(id: 801, replyCount: 0);
        final post38 = makeWaterfallPost(id: 802, replyCount: 38);
        final post39 = makeWaterfallPost(id: 803, replyCount: 39);

        final t0 = ThreadController(id: 801, page: 1, mainPost: post0);
        final t38 = ThreadController(id: 802, page: 1, mainPost: post38);
        final t39 = OnlyPoThreadController(id: 803, page: 1, mainPost: post39);
        final tNoMain = ThreadController(id: 804, page: 1, mainPost: null);
        final forum4 = ForumController(id: 4, page: 1);
        final forum117 = ForumController(id: 117, page: 1);
        final timeline1 = TimelineController(id: 1, page: 1);
        final timeline2 = TimelineController(id: 2, page: 1);
        final feed = FeedController(page: 1);
        final history = HistoryController(page: 1);
        final tagged = TaggedPostListController(id: 1, page: 1);

        addTearDown(() {
          for (final c in <PostListController>[
            t0,
            t38,
            t39,
            tNoMain,
            forum4,
            forum117,
            timeline1,
            timeline2,
            feed,
            history,
            tagged,
          ]) {
            c.dispose();
          }
        });

        expect(maxPageForController(t0), 1);
        expect(maxPageForController(t38), 2);
        expect(maxPageForController(t39), 3);
        expect(maxPageForController(tNoMain), isNull);
        expect(maxPageForController(forum4), 100);
        expect(maxPageForController(forum117), 88);
        expect(maxPageForController(timeline1), 20);
        expect(maxPageForController(timeline2), 30);
        expect(maxPageForController(feed), isNull);
        expect(maxPageForController(history), isNull);
        expect(maxPageForController(tagged), isNull);
      },
    );

    test(
      'atomic replaceLastController on a 1-controller single-thread tab never throws StateError in listeners or on P toggle',
      () {
        harness.stacks.syncLayoutState(isWide: true, wideLayoutMode: 1);
        final singleThread = ThreadController(
          id: 62000900,
          page: 1,
          mainPost: makeWaterfallPost(id: 62000900, forumId: 4),
        );
        harness.resetStacksWith([singleThread]);
        expect(harness.stacks.controllersCount(), 1);

        final observedFromGlobal = <PostListController>[];
        final observedFromStack = <PostListController>[];
        void onGlobalChanged() =>
            observedFromGlobal.add(PostListController.get());
        void onStackChanged() =>
            observedFromStack.add(PostListController.get());

        harness.stacks.notifier.addListener(onGlobalChanged);
        harness.stacks.getStackNotifier(0).addListener(onStackChanged);
        addTearDown(() {
          harness.stacks.notifier.removeListener(onGlobalChanged);
          if (harness.stacks.length > 0) {
            harness.stacks.getStackNotifier(0).removeListener(onStackChanged);
          }
        });

        // Direct atomic replaceLastController on 1-controller stack notifies ONCE with new controller
        harness.stacks.replaceLastController(
          OnlyPoThreadController(
            id: 62000900,
            page: 1,
            mainPost: singleThread.mainPost,
          ),
        );

        expect(harness.stacks.controllersCount(), 1);
        expect(harness.stacks.getController().isOnlyPoThread, isTrue);
        expect(observedFromGlobal.length, 1);
        expect(observedFromGlobal.single.isOnlyPoThread, isTrue);
        expect(observedFromStack.length, 1);
        expect(observedFromStack.single.isOnlyPoThread, isTrue);

        // Pressing P through DesktopInteractionHub on 1-controller stack toggles back atomically
        final handled = harness.hub.handleKeyEvent(
          const KeyDownEvent(
            physicalKey: PhysicalKeyboardKey.keyP,
            logicalKey: LogicalKeyboardKey.keyP,
            timeStamp: Duration.zero,
          ),
          onOpenShortcutSheet: () {},
        );
        expect(handled, isTrue);
        expect(harness.stacks.controllersCount(), 1);
        expect(harness.stacks.getController().isThread, isTrue);
        expect(observedFromGlobal.length, 2);
        expect(observedFromGlobal.last.isThread, isTrue);
      },
    );
  });

  test(
    'ControllerStacksService supports browser-style Back/Forward in single & split view and tab restore',
    () {
      Get.reset();
      final stacks = ControllerStacksService(enablePersistence: false);
      Get.put<ControllerStacksService>(stacks);
      stacks.isReady.value = true;
      addTearDown(Get.reset);

      // 单栏模式：版块 -> 串100 -> 串200 -> 后退 -> 串100 -> 后退 -> 版块 -> 前进 -> 串100 -> 前进 -> 串200
      stacks.addNewStack(ForumController(id: 4, page: 1));
      stacks.pushController(ThreadController(id: 100, page: 1));
      stacks.pushController(ThreadController(id: 200, page: 2));

      expect(stacks.canGoBack(), isTrue);
      expect(stacks.canGoForward(), isFalse);
      expect(stacks.getController().id, 200);

      expect(stacks.goBack(), isTrue);
      expect(stacks.getController().id, 100);
      expect(stacks.canGoForward(), isTrue);

      expect(stacks.goBack(), isTrue);
      expect(stacks.getController().isForum, isTrue);
      expect(stacks.canGoBack(), isFalse);

      expect(stacks.goForward(), isTrue);
      expect(stacks.getController().id, 100);
      expect(stacks.goForward(), isTrue);
      expect(stacks.getController().id, 200);
      expect(stacks.canGoForward(), isFalse);

      // 主从分栏模式：左侧点串 A -> 点串 B -> 点串 C，后退/前进在 C <-> B <-> A <-> 空面板间流转
      stacks.isSplitViewActive.value = true;
      stacks.openThreadController(
        ThreadController(id: 301, page: 1),
        fromList: true,
      );
      stacks.openThreadController(
        ThreadController(id: 302, page: 1),
        fromList: true,
      );
      stacks.openThreadController(
        ThreadController(id: 303, page: 1),
        fromList: true,
      );
      expect(stacks.activeDetailThreadId(), 303);

      expect(stacks.goBack(), isTrue);
      expect(stacks.activeDetailThreadId(), 302);
      expect(stacks.goBack(), isTrue);
      expect(stacks.activeDetailThreadId(), 301);
      expect(stacks.goForward(), isTrue);
      expect(stacks.activeDetailThreadId(), 302);
      expect(stacks.goForward(), isTrue);
      expect(stacks.activeDetailThreadId(), 303);

      // 标签页关闭与 Ctrl+Shift+T 恢复
      stacks.addNewStack(ForumController(id: 20, page: 3));
      expect(stacks.length, 2);
      stacks.removeStackAt(1);
      expect(stacks.length, 1);
      expect(stacks.canReopenClosedTab, isTrue);

      final restoredIdx = stacks.reopenLastClosedTab();
      expect(restoredIdx, 1);
      expect(stacks.length, 2);
      expect(stacks.getController(1).id, 20);
      expect(stacks.getController(1).page, 3);
    },
  );
}
