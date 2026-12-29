import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nmbxd/app/data/services/settings.dart';
import 'package:nmbxd/app/utils/responsive.dart';
import 'package:nmbxd/app/utils/theme.dart';
import 'package:nmbxd/app/widgets/anchored_popover.dart';
import 'package:nmbxd/app/widgets/composer_panel.dart';

void main() {
  test('computes responsive breakpoints and masonry column counts', () {
    expect(AppResponsive.isCompactWidth(390), isTrue);
    expect(AppResponsive.canUseSplitView(600), isFalse);
    expect(AppResponsive.canUseSplitView(800), isTrue);
    expect(AppResponsive.useDockedSidebar(960), isTrue);

    expect(
      AppResponsive.waterfallColumns(availableWidth: 420, maxCardWidth: 440),
      1,
    );
    expect(
      AppResponsive.waterfallColumns(availableWidth: 800, maxCardWidth: 440),
      2,
    );
    expect(
      AppResponsive.waterfallColumns(availableWidth: 1680, maxCardWidth: 440),
      2,
    );
    expect(
      AppResponsive.waterfallColumns(availableWidth: 1680, maxCardWidth: 350),
      3,
    );
    expect(
      AppResponsive.waterfallColumns(availableWidth: 1680, maxCardWidth: 260),
      4,
    );
  });

  test('adapts initial default font sizes for phone vs tablet/desktop/H5', () {
    // 手机竖屏 -> 小屏默认字号 (12 / 14 / 1.2)
    expect(
      SettingsService.resolveIsLargeScreen(
        isWeb: false,
        isDesktopPlatform: false,
        targetPlatform: TargetPlatform.android,
        logicalViewSize: const Size(393, 852),
      ),
      isFalse,
    );
    SettingsService.isLargeScreenDevice = false;
    expect(SettingsService.defaultPostHeaderFontSize, 12.0);
    expect(SettingsService.defaultPostContentFontSize, 14.0);
    expect(SettingsService.defaultPostContentLineHeight, 1.2);

    // 安卓平板 -> 大屏默认字号 (14 / 16 / 1.4)
    expect(
      SettingsService.resolveIsLargeScreen(
        isWeb: false,
        isDesktopPlatform: false,
        targetPlatform: TargetPlatform.android,
        logicalViewSize: const Size(1280, 800),
      ),
      isTrue,
    );
    // 原生桌面端 -> 大屏默认字号
    expect(
      SettingsService.resolveIsLargeScreen(
        isWeb: false,
        isDesktopPlatform: true,
        targetPlatform: TargetPlatform.windows,
        logicalViewSize: const Size(1440, 900),
      ),
      isTrue,
    );
    // 宽屏 H5 -> 大屏默认字号
    expect(
      SettingsService.resolveIsLargeScreen(
        isWeb: true,
        isDesktopPlatform: false,
        targetPlatform: TargetPlatform.windows,
        logicalViewSize: const Size(1280, 720),
      ),
      isTrue,
    );
    // 手机浏览器窄屏 H5 -> 小屏默认字号
    expect(
      SettingsService.resolveIsLargeScreen(
        isWeb: true,
        isDesktopPlatform: false,
        targetPlatform: TargetPlatform.android,
        logicalViewSize: const Size(390, 844),
      ),
      isFalse,
    );

    SettingsService.isLargeScreenDevice = true;
    expect(SettingsService.defaultPostHeaderFontSize, 14.0);
    expect(SettingsService.defaultPostContentFontSize, 16.0);
    expect(SettingsService.defaultPostContentLineHeight, 1.4);
  });

  test('evaluates right docked panel and dual-pane composer breakpoints', () {
    expect(AppResponsive.canUseDualPaneComposer(899), isFalse);
    expect(AppResponsive.canUseDualPaneComposer(900), isTrue);
    expect(AppResponsive.canDockRightPanel(1119), isFalse);
    expect(AppResponsive.canDockRightPanel(1120), isTrue);
  });

  test(
    'computeAnchoredPopoverLayout clamps within viewport and auto-flips',
    () {
      final layoutAbove = computeAnchoredPopoverLayout(
        viewport: const Size(1280, 800),
        anchor: const Rect.fromLTWH(1150, 740, 40, 40),
        width: 360,
        maxHeight: 420,
        placement: PopoverPlacement.above,
      );
      expect(
        layoutAbove.left + layoutAbove.width,
        lessThanOrEqualTo(1280 - 12),
      );
      expect(layoutAbove.top, greaterThanOrEqualTo(12));
      expect(layoutAbove.scaleAlignment.y, 1.0);

      // 锚点紧贴顶部时，优先上方应自动翻转为下方
      final flippedBelow = computeAnchoredPopoverLayout(
        viewport: const Size(1280, 800),
        anchor: const Rect.fromLTWH(600, 20, 40, 36),
        width: 300,
        maxHeight: 300,
        placement: PopoverPlacement.above,
      );
      expect(flippedBelow.scaleAlignment.y, -1.0);
      expect(flippedBelow.top, greaterThanOrEqualTo(56));
    },
  );

  test(
    'computeFloatingPreviewRect places preview outside panel without overlap',
    () {
      // 右侧常驻栏（left=1092）时预览浮层放在面板左侧，不遮挡面板也不挤压列表高度
      final leftOfPanel = computeFloatingPreviewRect(
        viewport: const Size(1440, 900),
        panelRect: const Rect.fromLTWH(1092, 42, 348, 858),
        itemRect: const Rect.fromLTWH(1110, 620, 150, 86),
      );
      expect(leftOfPanel.right, lessThanOrEqualTo(1092));
      expect(leftOfPanel.top, greaterThanOrEqualTo(12));
      expect(leftOfPanel.bottom, lessThanOrEqualTo(900 - 12));

      // 窄屏全宽底部抽屉（left=0, right=400）时预览浮层浮在卡片上方
      final aboveBottomSheet = computeFloatingPreviewRect(
        viewport: const Size(400, 800),
        panelRect: const Rect.fromLTWH(0, 520, 400, 280),
        itemRect: const Rect.fromLTWH(200, 680, 180, 86),
      );
      expect(aboveBottomSheet.bottom, lessThanOrEqualTo(680));
      expect(aboveBottomSheet.left, greaterThanOrEqualTo(12));
      expect(aboveBottomSheet.right, lessThanOrEqualTo(400 - 12));
    },
  );

  testWidgets(
    'showAnchoredPopover & showCursorContextMenu open and invoke action',
    (tester) async {
      bool menuInvoked = false;

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.theme,
          home: Scaffold(
            body: Center(
              child: Builder(
                builder: (anchorCtx) => Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    ElevatedButton(
                      onPressed: () => showAnchoredPopover<void>(
                        anchorContext: anchorCtx,
                        width: 240,
                        maxHeight: 160,
                        builder: (_) => const Center(child: Text('气泡内容')),
                      ),
                      child: const Text('打开气泡'),
                    ),
                    const SizedBox(width: 12),
                    ElevatedButton(
                      onPressed: () => showCursorContextMenu(
                        context: anchorCtx,
                        globalPosition: const Offset(300, 300),
                        header: 'No.10001',
                        items: [
                          CursorContextMenuItem(
                            icon: Icons.reply_outlined,
                            label: '引用回复',
                            onTap: () => menuInvoked = true,
                          ),
                        ],
                      ),
                      child: const Text('打开右键菜单'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('打开气泡'));
      await tester.pumpAndSettle();
      expect(find.text('气泡内容'), findsOneWidget);

      // 点击气泡外区域关闭
      await tester.tapAt(const Offset(10, 10));
      await tester.pumpAndSettle();
      expect(find.text('气泡内容'), findsNothing);

      await tester.tap(find.text('打开右键菜单'));
      await tester.pumpAndSettle();
      expect(find.text('No.10001'), findsOneWidget);
      await tester.tap(find.text('引用回复'));
      await tester.pumpAndSettle();
      expect(menuInvoked, isTrue);
    },
  );
}
