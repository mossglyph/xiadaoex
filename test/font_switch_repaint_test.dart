import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:nmbxd/app/data/services/font_pack.dart';
import 'package:nmbxd/app/data/services/settings.dart';
import 'package:nmbxd/app/utils/theme.dart';

/// 根部与 main.dart 同构：字体包状态监听包住 Obx，
/// Obx 读字体选择后用 AppTheme 建主题。
class _Root extends StatelessWidget {
  const _Root();

  @override
  Widget build(BuildContext context) =>
      ValueListenableBuilder<bool>(
        valueListenable: FontPackService.instance.loadedListenable,
        builder: (context, fontPackLoaded, child) => Obx(() {
          SettingsService.fontChoiceRx.value;
          return GetMaterialApp(
            theme: AppTheme.theme,
            home: Scaffold(
              body: Builder(
                builder: (context) => Text(
                  '字体',
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
              ),
            ),
          );
        }),
      );
}

void main() {
  tearDown(() {
    SettingsService.isFixMissingFont = true;
    SettingsService.fontChoiceRx.value = true;
    FontPackService.instance.debugLoaded = false;
  });

  testWidgets('切换字体选择后界面立即换字体，不用退回主界面', (tester) async {
    FontPackService.instance.debugLoaded = true;
    SettingsService.isFixMissingFont = false;
    SettingsService.fontChoiceRx.value = false;

    await tester.pumpWidget(const _Root());
    await tester.pump();
    var text = tester.widget<Text>(find.text('字体'));
    expect(text.style?.fontFamily, isNot('Noto Sans SC'));

    SettingsService.isFixMissingFont = true;
    SettingsService.fontChoiceRx.value = true;
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    text = tester.widget<Text>(find.text('字体'));
    expect(text.style?.fontFamily, 'Noto Sans SC');

    SettingsService.isFixMissingFont = false;
    SettingsService.fontChoiceRx.value = false;
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    text = tester.widget<Text>(find.text('字体'));
    expect(text.style?.fontFamily, isNot('Noto Sans SC'));
  });
}
