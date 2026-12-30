import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:hive_ce/hive.dart';
import 'package:nmbxd/app/data/models/controller.dart';
import 'package:nmbxd/app/data/models/cookie.dart';
import 'package:nmbxd/app/data/models/emoticon.dart';
import 'package:nmbxd/app/data/services/forum.dart';
import 'package:nmbxd/app/data/services/persistent.dart';
import 'package:nmbxd/app/data/services/user.dart';
import 'package:nmbxd/app/modules/edit_post.dart';
import 'package:nmbxd/app/modules/post_list.dart';
import 'package:nmbxd/app/utils/extensions.dart';
import 'package:nmbxd/app/utils/icons.dart';
import 'package:nmbxd/app/utils/responsive.dart';
import 'package:nmbxd/app/utils/theme.dart';
import 'package:nmbxd/app/widgets/composer_panel.dart';
import 'package:nmbxd/app/widgets/edit_post.dart';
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
  }) {
    return forumId == 117 ? '技术支持' : '综合版1';
  }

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
      ValueNotifier<Box>(FakeBox());

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakePersistentDataService extends GetxService
    implements PersistentDataService {
  @override
  final RxBool isReady = true.obs;

  @override
  final ValueNotifier<double> bottomHeight = ValueNotifier(0.0);

  @override
  bool get isKeyboardVisible => false;

  @override
  double? get keyboardHeight => null;

  @override
  bool get wideComposerSidePanelOpen => true;

  @override
  set wideComposerSidePanelOpen(bool open) {}

  int _lastEmoticonCategory = 1;

  @override
  int get lastEmoticonCategory => _lastEmoticonCategory;

  @override
  set lastEmoticonCategory(int index) => _lastEmoticonCategory = index;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  group('发串布局', () {
    setUpAll(() {
      Get.put<ForumListService>(_FakeForumListService());
      Get.put<UserService>(_FakeUserService());
    });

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

    Widget buildHarness({
      required double width,
      required double height,
      required EditPostLayoutMode layoutMode,
      PostListType postListType = PostListType.forum,
      int id = 117,
      int? forumId = 117,
    }) {
      final draft = EditPostController(
        postListType: postListType,
        id: id,
        forumId: forumId,
      );

      return GetMaterialApp(
        theme: AppTheme.darkTheme,
        home: Scaffold(
          body: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: width,
              height: height,
              child: EditPost.fromController(
                controller: draft,
                layoutMode: layoutMode,
              ),
            ),
          ),
        ),
      );
    }

    group('EditPost non-fullscreen / narrow-pane layout', () {
      testWidgets(
        'dockedPane renders editor without GetX ObxError when pane width < 660 (non-fullscreen)',
        (tester) async {
          setDesktopSurface(tester);

          // 模拟桌面端非全屏窗口（如 1280x720）分栏后右侧面板宽度约 580px (< 660px)
          await tester.pumpWidget(
            buildHarness(
              width: 580,
              height: 640,
              layoutMode: EditPostLayoutMode.dockedPane,
            ),
          );
          await tester.pumpAndSettle();

          expect(find.byType(ErrorWidget), findsNothing);
          expect(find.text('技术支持', findRichText: true), findsOneWidget);
          expect(find.byIcon(Icons.send_rounded), findsOneWidget);
          expect(find.byType(TextField), findsWidgets);
          // 窄于 660 时不展开内嵌双栏侧边面板
          expect(find.byType(ComposerSidePanel), findsNothing);
        },
      );

      testWidgets(
        'dockedPane renders cleanly at minimum split-pane width (320x400) and opens popovers',
        (tester) async {
          setDesktopSurface(tester, size: const Size(800, 600));

          await tester.pumpWidget(
            buildHarness(
              width: 320,
              height: 400,
              layoutMode: EditPostLayoutMode.dockedPane,
            ),
          );
          await tester.pumpAndSettle();

          expect(find.byType(ErrorWidget), findsNothing);
          expect(find.byIcon(Icons.send_rounded), findsOneWidget);

          // 点击表情与骰子工具按钮时应弹出锚定气泡面板而非崩溃
          await tester.tap(find.byIcon(Icons.insert_emoticon));
          await tester.pumpAndSettle();
          expect(find.byType(ComposerSidePanel), findsOneWidget);

          // 关闭气泡
          await tester.tapAt(const Offset(750, 50));
          await tester.pumpAndSettle();
          expect(find.byType(ComposerSidePanel), findsNothing);

          await tester.tap(find.byIcon(AppIcons.dice));
          await tester.pumpAndSettle();
          expect(find.text('快捷骰子'), findsOneWidget);
        },
      );

      testWidgets(
        'dockedPane renders dual-pane editor when pane width >= 660 (fullscreen)',
        (tester) async {
          setDesktopSurface(tester);

          await tester.pumpWidget(
            buildHarness(
              width: 900,
              height: 760,
              layoutMode: EditPostLayoutMode.dockedPane,
            ),
          );
          await tester.pumpAndSettle();

          expect(find.byType(ErrorWidget), findsNothing);
          expect(find.text('技术支持', findRichText: true), findsOneWidget);
          expect(find.byIcon(Icons.send_rounded), findsOneWidget);
          expect(find.byType(ComposerSidePanel), findsOneWidget);
        },
      );

      testWidgets(
        'wideDialog and fullPage render without error when width < 660',
        (tester) async {
          setDesktopSurface(tester);

          await tester.pumpWidget(
            buildHarness(
              width: 600,
              height: 540,
              layoutMode: EditPostLayoutMode.wideDialog,
            ),
          );
          await tester.pumpAndSettle();
          expect(find.byType(ErrorWidget), findsNothing);
          expect(find.byIcon(Icons.send_rounded), findsOneWidget);

          await tester.pumpWidget(
            buildHarness(
              width: 480,
              height: 640,
              layoutMode: EditPostLayoutMode.fullPage,
            ),
          );
          await tester.pumpAndSettle();
          expect(find.byType(ErrorWidget), findsNothing);
          expect(find.byIcon(Icons.send_rounded), findsOneWidget);
        },
      );

      testWidgets(
        'resizing dockedPane from non-fullscreen (< 660) to fullscreen (>= 660) preserves text and toggles side panel',
        (tester) async {
          setDesktopSurface(tester);

          final widthNotifier = ValueNotifier<double>(560);
          addTearDown(widthNotifier.dispose);

          final draft = EditPostController(
            postListType: PostListType.forum,
            id: 117,
            forumId: 117,
          );

          await tester.pumpWidget(
            GetMaterialApp(
              theme: AppTheme.darkTheme,
              home: Scaffold(
                body: ValueListenableBuilder<double>(
                  valueListenable: widthNotifier,
                  builder: (context, w, _) => Align(
                    alignment: Alignment.topLeft,
                    child: SizedBox(
                      width: w,
                      height: 680,
                      child: EditPost.fromController(
                        controller: draft,
                        layoutMode: EditPostLayoutMode.dockedPane,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(find.byType(ErrorWidget), findsNothing);
          expect(find.byType(ComposerSidePanel), findsNothing);

          // 在非全屏状态下输入正文
          await tester.enterText(find.byType(TextField).last, '非全屏测试正文');
          await tester.pump();
          expect(find.text('非全屏测试正文'), findsOneWidget);

          // 非全屏 -> 全屏：应展开右侧面板且保留已输入内容
          widthNotifier.value = 900;
          await tester.pumpAndSettle();
          expect(find.byType(ErrorWidget), findsNothing);
          expect(find.byType(ComposerSidePanel), findsOneWidget);
          expect(find.text('非全屏测试正文'), findsOneWidget);

          // 在全屏状态下点击收起/展开右侧表情栏按钮，验证 Obx 订阅正常响应
          await tester.tap(find.byIcon(Icons.view_sidebar));
          await tester.pumpAndSettle();
          expect(find.byType(ComposerSidePanel), findsNothing);
          expect(find.byIcon(Icons.view_sidebar_outlined), findsOneWidget);

          await tester.tap(find.byIcon(Icons.view_sidebar_outlined));
          await tester.pumpAndSettle();
          expect(find.byType(ComposerSidePanel), findsOneWidget);

          // 全屏 -> 非全屏
          widthNotifier.value = 560;
          await tester.pumpAndSettle();
          expect(find.byType(ErrorWidget), findsNothing);
          expect(find.byType(ComposerSidePanel), findsNothing);
          expect(find.text('非全屏测试正文'), findsOneWidget);
        },
      );
    });

    group('窄屏底部收紧', () {
      EdgeInsets toolbarPadding(WidgetTester tester) {
        // 发送键的祖先里有 IconButton 内部 Padding(8) 和编辑列的横向
        // Padding(12)，工具栏那层是左右为 0 的竖向 Padding。
        final paddings = tester.widgetList<Padding>(
          find.ancestor(
            of: find.byIcon(Icons.send_rounded),
            matching: find.byType(Padding),
          ),
        );
        return paddings
            .map((p) => p.padding)
            .whereType<EdgeInsets>()
            .firstWhere((p) => p.left == 0.0 && p.right == 0.0);
      }

      testWidgets('narrow width tightens editor bottom toolbar', (
        tester,
      ) async {
        setDesktopSurface(tester, size: const Size(400, 800));

        await tester.pumpWidget(
          buildHarness(
            width: 400,
            height: 640,
            layoutMode: EditPostLayoutMode.fullPage,
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byType(ErrorWidget), findsNothing);
        // 图标、饼干号、发送键都保留
        expect(find.byIcon(Icons.insert_emoticon), findsOneWidget);
        expect(find.byIcon(AppIcons.dice), findsOneWidget);
        expect(find.byIcon(AppIcons.spoiler), findsOneWidget);
        expect(find.byIcon(AppIcons.fullWidthSpace), findsOneWidget);
        expect(find.text('6cq066B'), findsOneWidget);
        expect(find.byIcon(Icons.send_rounded), findsOneWidget);
        // 窄屏去掉工具栏上下留白，整栏只剩按钮本身的 40 高
        expect(toolbarPadding(tester), EdgeInsets.zero);
        final sendButton = find.ancestor(
          of: find.byIcon(Icons.send_rounded),
          matching: find.byType(IconButton),
        );
        expect(tester.getSize(sendButton).height, 40.0);
      });

      testWidgets('wide width keeps editor bottom toolbar padding', (
        tester,
      ) async {
        setDesktopSurface(tester);

        await tester.pumpWidget(
          buildHarness(
            width: 900,
            height: 760,
            layoutMode: EditPostLayoutMode.fullPage,
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byType(ErrorWidget), findsNothing);
        expect(
          toolbarPadding(tester),
          const EdgeInsets.symmetric(vertical: 4.0),
        );
      });

      testWidgets('mobile bottom sheet has no dead space under editor', (
        tester,
      ) async {
        // 真机 360x800、底部安全区 24、面板高 320（屏高 0.4）
        setDesktopSurface(tester, size: const Size(360, 800));
        tester.view.padding = const FakeViewPadding(bottom: 24.0);
        tester.view.viewPadding = const FakeViewPadding(bottom: 24.0);
        addTearDown(() {
          tester.view.resetPadding();
          tester.view.resetViewPadding();
        });
        PostListView.padding = const EdgeInsets.only(bottom: 24.0).obs;
        PostListView.viewPadding = const EdgeInsets.only(bottom: 24.0).obs;
        Get.put<PersistentDataService>(_FakePersistentDataService());
        addTearDown(() async {
          await Get.delete<PersistentDataService>(force: true);
          PostListView.padding = EdgeInsets.zero.obs;
          PostListView.viewPadding = EdgeInsets.zero.obs;
        });

        final draft = EditPostController(
          postListType: PostListType.forum,
          id: 117,
          forumId: 117,
        );
        await tester.pumpWidget(
          GetMaterialApp(
            theme: AppTheme.darkTheme,
            home: Scaffold(
              body: Align(
                alignment: Alignment.bottomCenter,
                child: EditPost.fromController(
                  controller: draft,
                  height: 320,
                  layoutMode: EditPostLayoutMode.bottomSheet,
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byType(ErrorWidget), findsNothing);
        final contentField = find.byType(TextField).last;
        final sendButton = find.ancestor(
          of: find.byIcon(Icons.send_rounded),
          matching: find.byType(IconButton),
        );
        final gapAboveToolbar =
            tester.getRect(sendButton).top -
            tester.getRect(contentField).bottom;
        final gapBelowToolbar =
            tester.getRect(find.byType(EditPost)).bottom -
            tester.getRect(sendButton).bottom;
        // 正文框底边到工具栏、工具栏到面板底边都不留死空高
        expect(
          gapAboveToolbar,
          lessThanOrEqualTo(8.0),
          reason: 'gap above toolbar was $gapAboveToolbar',
        );
        expect(
          gapBelowToolbar,
          lessThanOrEqualTo(8.0),
          reason: 'gap below toolbar was $gapBelowToolbar',
        );
        expect(tester.getSize(sendButton).height, 40.0);
      });

      Widget buildPicker() {
        return MaterialApp(
          theme: AppTheme.darkTheme,
          home: Scaffold(
            body: SizedBox(
              width: 360,
              height: 460,
              child: EmoticonPickerView(
                compact: true,
                includeBlueIslandOverride: true,
                customEmoticonsOverride: const <EmoticonData>[],
                recentTextsOverride: const <String>[],
                onInsert: (text, [offset]) {},
                onQuickDice: () {},
              ),
            ),
          ),
        );
      }

      testWidgets('narrow width hides emoticon panel quick format bar', (
        tester,
      ) async {
        setDesktopSurface(tester, size: const Size(400, 800));

        await tester.pumpWidget(buildPicker());
        await tester.pumpAndSettle();

        expect(find.byType(ErrorWidget), findsNothing);
        expect(find.text('防剧透 [h]'), findsNothing);
        expect(find.text('全角空格'), findsNothing);
        expect(find.text('🎲 [1,100]'), findsNothing);
      });

      testWidgets('wide width keeps emoticon panel quick format bar', (
        tester,
      ) async {
        setDesktopSurface(tester, size: const Size(800, 600));

        await tester.pumpWidget(buildPicker());
        await tester.pumpAndSettle();

        expect(find.byType(ErrorWidget), findsNothing);
        expect(find.text('防剧透 [h]'), findsOneWidget);
        expect(find.text('全角空格'), findsOneWidget);
        expect(find.text('🎲 [1,100]'), findsOneWidget);
      });
    });
  });

  group('输入框对齐', () {
    setUpAll(() {});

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
      testWidgets('composer controls share one center line ($density)', (
        tester,
      ) async {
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

    testWidgets('multiline input keeps buttons on the last line', (
      tester,
    ) async {
      final controller = await pumpBar(tester, density: VisualDensity.compact);
      final singleLineBottom = tester
          .getBottomLeft(find.byIcon(Icons.send_rounded))
          .dy;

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
  });

  test(
    'insertText preserves existing text when unfocused & wrapSelection wraps text',
    () {
      final controller = TextEditingController(text: '>>No.123456\n');
      addTearDown(controller.dispose);
      controller.selection = const TextSelection.collapsed(offset: -1);

      controller.insertText('|∀ﾟ');
      expect(controller.text, '>>No.123456\n|∀ﾟ');
      expect(controller.selection.baseOffset, controller.text.length);

      controller.selection = const TextSelection(
        baseOffset: 0,
        extentOffset: 11,
      );
      controller.wrapSelection('[h]', '[/h]');
      expect(controller.text, '[h]>>No.123456[/h]\n|∀ﾟ');

      controller.selection = TextSelection.collapsed(
        offset: controller.text.length,
      );
      controller.wrapSelection('[h]', '[/h]');
      expect(controller.text, '[h]>>No.123456[/h]\n|∀ﾟ[h][/h]');
      expect(controller.selection.baseOffset, controller.text.length - 4);
    },
  );

  test(
    'ComposerEmoticonCatalog categorizes kaomoji vs ASCII art and searches',
    () {
      expect(ComposerEmoticonCatalog.classicKaomoji, isNotEmpty);
      expect(
        ComposerEmoticonCatalog.classicKaomoji.every(
          (e) => !ComposerEmoticonCatalog.isAsciiArt(e),
        ),
        isTrue,
      );
      final arts = ComposerEmoticonCatalog.asciiArt(includeBlueIsland: true);
      expect(arts.any((e) => e.name == '举高高'), isTrue);
      expect(arts.any((e) => e.name == '大嘘'), isTrue);
      expect(arts.every(ComposerEmoticonCatalog.isAsciiArt), isTrue);

      final hits = ComposerEmoticonCatalog.search(
        query: '举高高',
        customEmoticons: const <EmoticonData>[],
        includeBlueIsland: true,
      );
      expect(hits.map((e) => e.name), contains('举高高'));

      final recents = ComposerEmoticonCatalog.resolveRecent(
        recentTexts: ['|∀ﾟ', '( ﾟ∀。)'],
        customEmoticons: const <EmoticonData>[],
        includeBlueIsland: true,
      );
      expect(recents.map((e) => e.text).toList(), ['|∀ﾟ', '( ﾟ∀。)']);
    },
  );

  test(
    'fixed-column kaomoji grid computes spans and packs multi-column items',
    () {
      // 348px 侧边栏减去左右 20px 内边距 = 328px -> 固定 3 列
      expect(computeEmoticonGridColumns(availableWidth: 328), 3);
      // 宽区域 420px -> 固定 4 列
      expect(computeEmoticonGridColumns(availableWidth: 420), 4);

      const double slotWidth = 105.0;
      const double spacing = 6.0;
      expect(
        computeEmoticonGridSpan(
          contentWidth: 50,
          slotWidth: slotWidth,
          spacing: spacing,
          columns: 3,
        ),
        1,
      );
      expect(
        computeEmoticonGridSpan(
          contentWidth: 160,
          slotWidth: slotWidth,
          spacing: spacing,
          columns: 3,
        ),
        2,
      );
      expect(
        computeEmoticonGridSpan(
          contentWidth: 260,
          slotWidth: slotWidth,
          spacing: spacing,
          columns: 3,
        ),
        3,
      );

      final a = EmoticonData(name: 'a', text: 'a');
      final b = EmoticonData(name: 'b', text: 'b');
      final wide = EmoticonData(name: 'wide', text: 'wide');
      final c = EmoticonData(name: 'c', text: 'c');

      // densePack=true: 窄项 c 自动补齐第 1 行剩余 1 格，wide 占满第 2 行前 2 格
      final denseRows = packEmoticonGridRows(
        cells: [
          EmoticonGridCell(emoticon: a, span: 1),
          EmoticonGridCell(emoticon: b, span: 1),
          EmoticonGridCell(emoticon: wide, span: 2),
          EmoticonGridCell(emoticon: c, span: 1),
        ],
        columns: 3,
        densePack: true,
      );
      expect(denseRows.length, 2);
      expect(denseRows[0].map((e) => e.emoticon.name).toList(), [
        'a',
        'b',
        'c',
      ]);
      expect(denseRows[1].map((e) => e.emoticon.name).toList(), ['wide']);
      expect(denseRows[1].first.span, 2);

      // densePack=false（最近使用）严格保序
      final strictRows = packEmoticonGridRows(
        cells: [
          EmoticonGridCell(emoticon: a, span: 1),
          EmoticonGridCell(emoticon: b, span: 1),
          EmoticonGridCell(emoticon: wide, span: 2),
          EmoticonGridCell(emoticon: c, span: 1),
        ],
        columns: 3,
        densePack: false,
      );
      expect(strictRows.length, 2);
      expect(strictRows[0].map((e) => e.emoticon.name).toList(), ['a', 'b']);
      expect(strictRows[1].map((e) => e.emoticon.name).toList(), ['wide', 'c']);
    },
  );

  testWidgets(
    'EmoticonPickerView searches, switches categories, and inserts emoticons',
    (tester) async {
      String? insertedText;

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.theme,
          home: Scaffold(
            body: SizedBox(
              width: 360,
              height: 460,
              child: EmoticonPickerView(
                includeBlueIslandOverride: true,
                customEmoticonsOverride: const <EmoticonData>[],
                recentTextsOverride: const <String>[],
                onInsert: (text, [offset]) => insertedText = text,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('颜文字'), findsOneWidget);
      expect(find.text('字符画'), findsOneWidget);
      expect(find.text('自定义'), findsOneWidget);

      await tester.tap(find.text('|∀ﾟ'));
      await tester.pump();
      expect(insertedText, '|∀ﾟ');

      await tester.enterText(find.byType(TextField), '举高高');
      await tester.pumpAndSettle();
      final resultFinder = find.descendant(
        of: find.byType(ListView),
        matching: find.text('举高高'),
      );
      expect(resultFinder, findsOneWidget);
      await tester.tap(resultFinder);
      await tester.pump();
      expect(insertedText, contains('举高高'));
    },
  );

  testWidgets(
    'ComposerSidePanel switches to Tools tab and inserts dice preset',
    (tester) async {
      ComposerPanelTab activeTab = ComposerPanelTab.emoticons;
      String? inserted;

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.theme,
          home: Scaffold(
            body: StatefulBuilder(
              builder: (context, setState) => SizedBox(
                width: AppResponsive.rightPanelWidth,
                height: 520,
                child: ComposerSidePanel(
                  activeTab: activeTab,
                  onTabChanged: (t) => setState(() => activeTab = t),
                  onInsertText: (text, [offset]) => inserted = text,
                  onInsertSpoiler: () => inserted = '[h][/h]',
                  onInsertFullWidthSpace: () => inserted = '　',
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('工具'));
      await tester.pumpAndSettle();
      expect(find.text('快捷骰子'), findsOneWidget);

      await tester.tap(find.text('[1,100]'));
      await tester.pump();
      expect(inserted, '[1,100]');
    },
  );
}
