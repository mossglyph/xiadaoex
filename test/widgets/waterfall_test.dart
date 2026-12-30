import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:infinite_scroll_pagination/infinite_scroll_pagination.dart';
import 'package:nmbxd/app/utils/theme.dart';
import 'package:nmbxd/app/widgets/bilistview.dart';
import 'package:nmbxd/app/widgets/post.dart';
import 'package:nmbxd/app/widgets/post_list_scope.dart';

import '../support/fakes.dart';

void main() {
  final harness = WaterfallTestHarness()..register();

  group(
    '5. Waterfall Grid, WaterfallGridScope, Narrow Cards, Sidebar Toggle & AutoHideAppBar',
    () {
      testWidgets(
        'BiListView.buildPagedSliver(columns: 2, isReverse: true) renders cleanly inside Viewport(center) and places appendix BEFORE SliverMasonryGrid in SliverMainAxisGroup',
        (tester) async {
          harness.setDesktopSurface(tester);

          final scrollController = ScrollController();
          addTearDown(scrollController.dispose);
          final upKey = UniqueKey();
          final downKey = UniqueKey();

          final upPagingController = PagingController<int, String>(
            value: PagingState<int, String>(
              pages: const [
                ['上页卡片 1', '上页卡片 2', '上页卡片 3', '上页卡片 4'],
              ],
              keys: const [1],
              hasNextPage: false,
            ),
            getNextPageKey: (_) => null,
            fetchPage: (_) async => const <String>[],
          );
          addTearDown(upPagingController.dispose);

          final downPagingController = PagingController<int, String>(
            value: PagingState<int, String>(
              pages: const [
                ['下页卡片 1', '下页卡片 2', '下页卡片 3', '下页卡片 4'],
              ],
              keys: const [2],
              hasNextPage: false,
            ),
            getNextPageKey: (_) => null,
            fetchPage: (_) async => const <String>[],
          );
          addTearDown(downPagingController.dispose);

          await tester.pumpWidget(
            MaterialApp(
              home: Scaffold(
                body: SizedBox(
                  width: 900,
                  height: 700,
                  child: Scrollable(
                    controller: scrollController,
                    viewportBuilder: (context, position) => Viewport(
                      offset: position,
                      center: downKey,
                      slivers: [
                        BiListView.buildPagedSliver<String>(
                          key: upKey,
                          pagingController: upPagingController,
                          columns: 2,
                          horizontalMargin: 12.0,
                          isReverse: true,
                          builderDelegate: PagedChildBuilderDelegate<String>(
                            itemBuilder: (_, item, _) => SizedBox(
                              height: 110,
                              child: Card(child: Center(child: Text(item))),
                            ),
                            noMoreItemsIndicatorBuilder: (_) => const SizedBox(
                              height: 48,
                              child: Center(child: Text('反向顶部附录')),
                            ),
                          ),
                        ),
                        BiListView.buildPagedSliver<String>(
                          key: downKey,
                          pagingController: downPagingController,
                          columns: 2,
                          horizontalMargin: 12.0,
                          builderDelegate: PagedChildBuilderDelegate<String>(
                            itemBuilder: (_, item, _) => SizedBox(
                              height: 110,
                              child: Card(child: Center(child: Text(item))),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();

          // Scroll up to reveal the entire reverse masonry sliver + appendix
          scrollController.jumpTo(scrollController.position.minScrollExtent);
          await tester.pumpAndSettle();

          expect(tester.takeException(), isNull);
          expect(find.text('反向顶部附录'), findsOneWidget);
          expect(find.text('上页卡片 1'), findsOneWidget);
          expect(find.text('下页卡片 1'), findsOneWidget);

          // Verify structural ordering inside SliverMainAxisGroup:
          // appendix sliver MUST be index 0, SliverMasonryGrid MUST be index 1 (closest to center seam)
          final reverseGroupFinder = find.descendant(
            of: find.byKey(upKey),
            matching: find.byType(SliverMainAxisGroup),
          );
          expect(reverseGroupFinder, findsOneWidget);
          final group = tester.widget<SliverMainAxisGroup>(reverseGroupFinder);
          expect(group.children.length, 2);
          expect(group.children.first, isNot(isA<SliverMasonryGrid>()));
          expect(group.children.last, isA<SliverMasonryGrid>());

          // Verify visual vertical ordering: appendix at top edge -> reverse cards -> forward cards (no seam misplacement!)
          final appendixY = tester.getTopLeft(find.text('反向顶部附录')).dy;
          final upCardY = tester.getTopLeft(find.text('上页卡片 1')).dy;
          final downCardY = tester.getTopLeft(find.text('下页卡片 1')).dy;
          expect(appendixY, lessThan(upCardY));
          expect(upCardY, lessThan(downCardY));
        },
      );

      testWidgets(
        'Narrow PostCard (width: 260px) with long userHash, full post time, post ID, forum name, and reply count renders with zero RenderFlex overflow',
        (tester) async {
          final extremePost = makeWaterfallPost(
            id: 999999999,
            forumId: 999,
            replyCount: 99999,
            userHash: 'VeryLongCookieHashIdentifier_1234567890',
            title: '超长标题测试窄瀑布流卡片不溢出',
            name: '超长名称测试',
            content:
                '测试在 260px 极窄瀑布流卡片中，长饼干、完整时间、串号、超长版块名与高回复数全部展示时无 RenderFlex 溢出。',
          );

          await tester.pumpWidget(
            GetMaterialApp(
              theme: AppTheme.theme,
              home: Scaffold(
                body: Center(
                  child: SizedBox(
                    width: 260.0,
                    child: WaterfallGridScope(
                      isWaterfallGrid: true,
                      child: PostCard(
                        child: PostInkWell(
                          post: extremePost,
                          poUserHash: extremePost.userHash,
                          showFullTime: true,
                          showPostId: true,
                          showForumName: true,
                          showReplyCount: true,
                          showPoTag: true,
                          showPostTags: false,
                          contentMaxLines: 4,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();

          expect(tester.takeException(), isNull);
          expect(find.byType(PostCard), findsOneWidget);
          expect(find.text('99999'), findsOneWidget);
        },
      );

      testWidgets(
        'SettingsService.isEffectiveAutoHideAppBar and isEffectiveAutoHideAppBarRx are disabled on wide viewports even in Waterfall Mode (isSplitViewActive == false)',
        (tester) async {
          await tester.pumpWidget(
            GetMaterialApp(
              theme: AppTheme.theme,
              home: Scaffold(
                body: Obx(
                  () => Text(
                    harness.settings.isEffectiveAutoHideAppBarRx
                        ? 'AUTO_HIDE'
                        : 'PINNED',
                  ),
                ),
              ),
            ),
          );
          await tester.pump();

          // autoHideAppBar = false, narrow -> disabled
          harness.settings.autoHideAppBar = false;
          harness.stacks.syncLayoutState(isWide: false, wideLayoutMode: 0);
          await tester.pump();
          expect(harness.settings.isEffectiveAutoHideAppBar, isFalse);
          expect(harness.settings.isEffectiveAutoHideAppBarRx, isFalse);
          expect(find.text('PINNED'), findsOneWidget);

          // autoHideAppBar = true, narrow -> enabled
          harness.settings.autoHideAppBar = true;
          await tester.pump();
          expect(harness.settings.isEffectiveAutoHideAppBar, isTrue);
          expect(harness.settings.isEffectiveAutoHideAppBarRx, isTrue);
          expect(find.text('AUTO_HIDE'), findsOneWidget);

          // autoHideAppBar = true, wide Split View -> disabled
          harness.stacks.syncLayoutState(isWide: true, wideLayoutMode: 0);
          await tester.pump();
          expect(harness.stacks.isSplitViewActive.value, isTrue);
          expect(harness.settings.isEffectiveAutoHideAppBar, isFalse);
          expect(harness.settings.isEffectiveAutoHideAppBarRx, isFalse);
          expect(find.text('PINNED'), findsOneWidget);

          // autoHideAppBar = true, wide Waterfall Mode (isSplitViewActive == false!) -> STILL disabled!
          harness.stacks.syncLayoutState(isWide: true, wideLayoutMode: 1);
          await tester.pump();
          expect(harness.stacks.isSplitViewActive.value, isFalse);
          expect(harness.stacks.isWideViewport.value, isTrue);
          expect(harness.settings.isEffectiveAutoHideAppBar, isFalse);
          expect(harness.settings.isEffectiveAutoHideAppBarRx, isFalse);
          expect(find.text('PINNED'), findsOneWidget);

          // Returning to narrow viewport with autoHideAppBar = true re-enables cleanly with zero Obx errors
          harness.stacks.syncLayoutState(isWide: false, wideLayoutMode: 1);
          await tester.pump();
          expect(harness.settings.isEffectiveAutoHideAppBar, isTrue);
          expect(harness.settings.isEffectiveAutoHideAppBarRx, isTrue);
          expect(find.text('AUTO_HIDE'), findsOneWidget);
          expect(tester.takeException(), isNull);
        },
      );
    },
  );

  testWidgets(
    'BiListView.buildPagedSliver preserves Viewport center key with horizontalMargin > 0',
    (tester) async {
      final downKey = UniqueKey();
      final pagingController = PagingController<int, String>(
        value: PagingState<int, String>(
          pages: const [
            ['瀑布流卡片 A', '瀑布流卡片 B', '瀑布流卡片 C'],
          ],
          keys: const [1],
          hasNextPage: false,
        ),
        getNextPageKey: (_) => null,
        fetchPage: (_) async => const <String>[],
      );
      addTearDown(pagingController.dispose);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 1680,
              height: 900,
              child: Scrollable(
                viewportBuilder: (context, position) => Viewport(
                  offset: position,
                  center: downKey,
                  slivers: [
                    const SliverToBoxAdapter(child: SizedBox.shrink()),
                    BiListView.buildPagedSliver<String>(
                      key: downKey,
                      pagingController: pagingController,
                      columns: 2,
                      horizontalMargin: 290.0,
                      builderDelegate: PagedChildBuilderDelegate<String>(
                        itemBuilder: (context, item, index) =>
                            Card(child: Text(item)),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.text('瀑布流卡片 A'), findsOneWidget);
      expect(find.text('瀑布流卡片 B'), findsOneWidget);
      expect(find.text('瀑布流卡片 C'), findsOneWidget);
    },
  );
}
