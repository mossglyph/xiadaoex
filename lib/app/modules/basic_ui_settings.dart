import 'package:flutter/material.dart';
import 'package:flutter_colorpicker/flutter_colorpicker.dart';
import 'package:get/get.dart';

import '../data/services/settings.dart';
import '../utils/responsive.dart';
import '../utils/theme.dart';
import '../utils/toast.dart';
import '../widgets/desktop_interactions.dart';
import '../widgets/dialog.dart';
import '../widgets/font_pack_tile.dart';
import '../widgets/listenable.dart';

/// 外观模式：白天 / 黑夜 / 跟随系统，只有一项，
/// 直接放在界面基本设置里，不再单独占一个条目和页面。
class _AppearanceMode extends StatelessWidget {
  const _AppearanceMode();

  @override
  Widget build(BuildContext context) {
    final settings = SettingsService.to;
    final textStyle = Theme.of(context).textTheme.bodyMedium;

    return Obx(() {
      final mode = SettingsService.themeModeRx.value;
      return ListTile(
        title: const Text('外观模式'),
        trailing: DropdownButton<AppThemeModeSetting>(
          value: mode,
          alignment: Alignment.centerRight,
          underline: const SizedBox.shrink(),
          icon: const SizedBox.shrink(),
          style: textStyle,
          onChanged: (value) {
            if (value != null) {
              settings.themeModeSetting = value;
            }
          },
          items: const [
            DropdownMenuItem<AppThemeModeSetting>(
              value: AppThemeModeSetting.light,
              alignment: Alignment.centerRight,
              child: Text('白天'),
            ),
            DropdownMenuItem<AppThemeModeSetting>(
              value: AppThemeModeSetting.dark,
              alignment: Alignment.centerRight,
              child: Text('黑夜'),
            ),
            DropdownMenuItem<AppThemeModeSetting>(
              value: AppThemeModeSetting.system,
              alignment: Alignment.centerRight,
              child: Text('跟随系统'),
            ),
          ],
        ),
      );
    });
  }
}

/// 字体二选一：系统字体 / 内置字体（按需下载字体包），
/// 与首次启动弹窗同一选项，存储键和取值不变。
class _FontChoice extends StatelessWidget {
  const _FontChoice();

  @override
  Widget build(BuildContext context) {
    final settings = SettingsService.to;
    final textStyle = Theme.of(context).textTheme.bodyMedium;

    return ListenBuilder(
      listenable: settings.fixMissingFontListenable,
      builder: (context, child) => ListTile(
        title: const Text('字体'),
        trailing: DropdownButton<bool>(
          value: settings.fixMissingFont,
          alignment: Alignment.centerRight,
          underline: const SizedBox.shrink(),
          icon: const SizedBox.shrink(),
          style: textStyle,
          onChanged: (value) async {
            if (value == null) {
              return;
            }
            if (value) {
              // 内置字体是按需下载的字体包，下好才切换，
              // 失败保持系统字体。
              final ok = await ensureFontPack(context);
              if (!ok) {
                showToast('字体包下载失败');
                return;
              }
            }
            await settings.saveFontChoice(value);
            AppTheme.updatePostTextStyles();
            Get.forceAppUpdate();
          },
          items: const [
            DropdownMenuItem<bool>(
              value: false,
              alignment: Alignment.centerRight,
              child: Text('系统字体'),
            ),
            DropdownMenuItem<bool>(
              value: true,
              alignment: Alignment.centerRight,
              child: Text('内置字体'),
            ),
          ],
        ),
      ),
    );
  }
}

class _WideLayoutSettings extends StatelessWidget {
  const _WideLayoutSettings();

  @override
  Widget build(BuildContext context) {
    final settings = SettingsService.to;
    final textStyle = Theme.of(context).textTheme.bodyMedium;

    return ListenBuilder(
      listenable: settings.wideLayoutListenable,
      builder: (context, child) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(
            title: const Text('宽屏主界面布局模式'),
            trailing: DropdownButton<int>(
              value: settings.wideLayoutMode,
              alignment: Alignment.centerRight,
              underline: const SizedBox.shrink(),
              icon: const SizedBox.shrink(),
              style: textStyle,
              onChanged: (value) {
                if (value != null) {
                  settings.wideLayoutMode = value;
                }
              },
              items: const [
                DropdownMenuItem<int>(
                  value: 0,
                  alignment: Alignment.centerRight,
                  child: Text('主从分栏'),
                ),
                DropdownMenuItem<int>(
                  value: 1,
                  alignment: Alignment.centerRight,
                  child: Text('多列瀑布流'),
                ),
              ],
            ),
          ),
          SwitchListTile(
            title: const Text('顶部多标签栏'),
            value: settings.showWideTabBar,
            onChanged: (value) => settings.showWideTabBar = value,
          ),
          SwitchListTile(
            title: const Text('左侧常驻导航栏'),
            value: settings.wideSidebarExpanded,
            onChanged: (value) => settings.wideSidebarExpanded = value,
          ),
          SwitchListTile(
            title: const Text('桌面悬停交互'),
            value: settings.enableDesktopHover,
            onChanged: (value) => settings.enableDesktopHover = value,
          ),
          ListTile(
            title: const Text('快捷键与键鼠操作指南'),
            trailing: const Icon(Icons.keyboard_outlined, size: 20.0),
            onTap: showShortcutCheatSheetDialog,
          ),
          ListTile(
            title: const Text('瀑布流卡片最大宽度'),
            trailing: Text('${settings.waterfallMaxCardWidth.toInt()} px'),
            onTap: () async {
              final width = await Get.dialog<double>(NumRangeDialog<double>(
                text: '最大宽度',
                initialValue: settings.waterfallMaxCardWidth,
                min: SettingsService.minWaterfallMaxCardWidth,
                max: SettingsService.maxWaterfallMaxCardWidth,
              ));
              if (width != null) {
                settings.waterfallMaxCardWidth = width;
              }
            },
          ),
          ListTile(
            title: const Text('瀑布流卡片最大预览行数'),
            trailing: Text('${settings.waterfallMaxLines} 行'),
            onTap: () async {
              final lines = await Get.dialog<int>(NumRangeDialog<int>(
                text: '最大行数',
                initialValue: settings.waterfallMaxLines,
                min: SettingsService.minWaterfallMaxLines,
                max: SettingsService.maxWaterfallMaxLines,
              ));
              if (lines != null) {
                settings.waterfallMaxLines = lines;
              }
            },
          ),
          ListTile(
            title: const Text('重置分栏宽度'),
            trailing: Text('${(settings.splitPaneRatio * 100).round()}%'),
            onTap: () {
              settings.splitPaneRatio = 0.42;
              showToast('已重置分栏宽度');
            },
          ),
        ],
      ),
    );
  }
}

class _EndDrawerContent extends StatelessWidget {
  // ignore: unused_element
  const _EndDrawerContent();

  @override
  Widget build(BuildContext context) {
    final settings = SettingsService.to;
    final textStyle = Theme.of(context).textTheme.bodyMedium;

    return ListenBuilder(
      listenable: settings.endDrawerSettingListenable,
      builder: (context, child) => ListTile(
        title: const Text('右边侧边栏'),
        trailing: DropdownButton<int>(
          value: settings.endDrawerSetting,
          alignment: Alignment.centerRight,
          underline: const SizedBox.shrink(),
          icon: const SizedBox.shrink(),
          style: textStyle,
          onChanged: (value) {
            if (value != null) {
              settings.endDrawerSetting = value;
            }
          },
          items: const [
            DropdownMenuItem<int>(
              value: 1,
              alignment: Alignment.centerRight,
              child: Text('版块'),
            ),
            DropdownMenuItem<int>(
              value: 2,
              alignment: Alignment.centerRight,
              child: Text('标签页'),
            ),
          ],
        ),
      ),
    );
  }
}

class _AutoHideAppBar extends StatelessWidget {
  // ignore: unused_element
  const _AutoHideAppBar();

  @override
  Widget build(BuildContext context) {
    final settings = SettingsService.to;

    return ListenBuilder(
      listenable: settings.autoHideAppBarListenable,
      builder: (context, child) => SwitchListTile(
        title: const Text('下滑隐藏标题栏'),
        value: settings.autoHideAppBar,
        onChanged: (value) => settings.autoHideAppBar = value,
      ),
    );
  }
}

class _FloatingButton extends StatelessWidget {
  // ignore: unused_element
  const _FloatingButton();

  @override
  Widget build(BuildContext context) {
    final settings = SettingsService.to;
    final textStyle = Theme.of(context).textTheme.bodyMedium;

    return ListenBuilder(
      listenable: settings.floatingButtonSettingListenable,
      builder: (context, child) => ListTile(
        title: const Text('右下角的悬浮球'),
        trailing: DropdownButton<int>(
          value: settings.floatingButtonSetting,
          alignment: Alignment.centerRight,
          underline: const SizedBox.shrink(),
          icon: const SizedBox.shrink(),
          style: textStyle,
          onChanged: (value) {
            if (value != null) {
              settings.floatingButtonSetting = value;
            }
          },
          items: const [
            DropdownMenuItem<int>(
              value: 0,
              alignment: Alignment.centerRight,
              child: Text('始终显示'),
            ),
            DropdownMenuItem<int>(
              value: 1,
              alignment: Alignment.centerRight,
              child: Text('隐藏'),
            ),
            DropdownMenuItem<int>(
              value: 2,
              alignment: Alignment.centerRight,
              child: Text('向下滑动时隐藏'),
            ),
          ],
        ),
      ),
    );
  }
}

class _DrawerDragRatio extends StatelessWidget {
  // ignore: unused_element
  const _DrawerDragRatio();

  @override
  Widget build(BuildContext context) {
    final settings = SettingsService.to;

    return ListenBuilder(
      listenable: settings.drawerEdgeDragWidthRatioListenable,
      builder: (context, child) => ListTile(
        title: const Text('侧边栏划开范围比例'),
        trailing: Text('${settings.drawerEdgeDragWidthRatio}'),
        onTap: () async {
          final ratio = await Get.dialog<double>(NumRangeDialog<double>(
              text: '比例',
              initialValue: settings.drawerEdgeDragWidthRatio,
              min: SettingsService.minDrawerEdgeDragWidthRatio,
              max: SettingsService.maxDrawerEdgeDragWidthRatio));

          if (ratio != null) {
            settings.drawerEdgeDragWidthRatio = ratio;
          }
        },
      ),
    );
  }
}

class _TransparentSystemNavigationBar extends StatelessWidget {
  // ignore: unused_element
  const _TransparentSystemNavigationBar();

  @override
  Widget build(BuildContext context) {
    final settings = SettingsService.to;

    return ListenBuilder(
      listenable: settings.transparentSystemNavigationBarListListenable,
      builder: (context, child) => SwitchListTile(
        title: const Text('系统底部导航栏透明化'),
        value: settings.transparentSystemNavigationBar,
        onChanged: (value) => settings.transparentSystemNavigationBar = value,
      ),
    );
  }
}

class _ShowPoCookieTag extends StatelessWidget {
  // ignore: unused_element
  const _ShowPoCookieTag();

  @override
  Widget build(BuildContext context) {
    final settings = SettingsService.to;

    return ListenBuilder(
      listenable: settings.showPoCookieTagListenable,
      builder: (context, child) => SwitchListTile(
        // autocorrect: false
        title: const Text('Po饼干显示Po标识'),
        // autocorrect: true
        value: settings.showPoCookieTag,
        onChanged: (value) => settings.showPoCookieTag = value,
      ),
    );
  }
}

class _PoCookieColor extends StatelessWidget {
  // ignore: unused_element
  const _PoCookieColor();

  @override
  Widget build(BuildContext context) {
    final settings = SettingsService.to;

    return ListenBuilder(
      listenable: settings.poCookieColorListenable,
      builder: (context, child) => ListTile(
        // autocorrect: false
        title: const Text('Po饼干颜色'),
        // autocorrect: true
        trailing: ColorIndicator(
          HSVColor.fromColor(settings.poCookieColor),
          key: ValueKey<Color>(settings.poCookieColor),
          width: 25.0,
          height: 25.0,
        ),
        onTap: () {
          Color? color;
          Get.dialog(ConfirmCancelDialog(
            contentWidget: HueRingPicker(
              pickerColor: settings.poCookieColor,
              onColorChanged: (value) => color = value,
              enableAlpha: true,
              displayThumbColor: true,
            ),
            onConfirm: () {
              if (color != null) {
                settings.poCookieColor = color!;
              }

              Get.back();
            },
            onCancel: Get.back,
          ));
        },
      ),
    );
  }
}

class _ShowUserCookieNote extends StatelessWidget {
  // ignore: unused_element
  const _ShowUserCookieNote();

  @override
  Widget build(BuildContext context) {
    final settings = SettingsService.to;

    return ListenBuilder(
      listenable: settings.showUserCookieNoteListenable,
      builder: (context, child) => SwitchListTile(
        title: const Text('饼干下方显示备注'),
        value: settings.showUserCookieNote,
        onChanged: (value) => settings.showUserCookieNote = value,
      ),
    );
  }
}

class _ShowUserCookieColor extends StatelessWidget {
  // ignore: unused_element
  const _ShowUserCookieColor();

  @override
  Widget build(BuildContext context) {
    final settings = SettingsService.to;

    return ListenBuilder(
      listenable: settings.showUserCookieColorListenable,
      builder: (context, child) => SwitchListTile(
        title: const Text('饼干使用自定义颜色'),
        value: settings.showUserCookieColor,
        onChanged: (value) => settings.showUserCookieColor = value,
      ),
    );
  }
}

class _ShowRelativeTime extends StatelessWidget {
  // ignore: unused_element
  const _ShowRelativeTime();

  @override
  Widget build(BuildContext context) {
    final settings = SettingsService.to;

    return ListenBuilder(
      listenable: settings.showRelativeTimeListenable,
      builder: (context, child) => SwitchListTile(
        title: const Text('串时间使用相对时间'),
        value: settings.showRelativeTime,
        onChanged: (value) => settings.showRelativeTime = value,
      ),
    );
  }
}

class _ShowLatestPostTimeInFeed extends StatelessWidget {
  // ignore: unused_element
  const _ShowLatestPostTimeInFeed();

  @override
  Widget build(BuildContext context) {
    final settings = SettingsService.to;
    final textStyle = Theme.of(context).textTheme.bodyMedium;

    return ListenBuilder(
      listenable: settings.showLatestPostTimeInFeedListenable,
      builder: (context, child) => ListTile(
        title: Text(
          '订阅显示最后回复时间',
          style: TextStyle(
            color: settings.useHtmlFeed ? AppTheme.inactiveSettingColorOf(context) : null,
          ),
        ),
        trailing: DropdownButton<int>(
          value: !settings.useHtmlFeed ? settings.showLatestPostTimeInFeed : 0,
          alignment: Alignment.centerRight,
          underline: const SizedBox.shrink(),
          icon: const SizedBox.shrink(),
          style: textStyle,
          onChanged: !settings.useHtmlFeed
              ? (value) {
                  if (value != null) {
                    settings.showLatestPostTimeInFeed = value;
                  }
                }
              : null,
          items: const [
            DropdownMenuItem<int>(
              value: 0,
              alignment: Alignment.centerRight,
              child: Text('不显示'),
            ),
            DropdownMenuItem<int>(
              value: 1,
              alignment: Alignment.centerRight,
              child: Text('显示具体时间'),
            ),
            DropdownMenuItem<int>(
              value: 2,
              alignment: Alignment.centerRight,
              child: Text('显示相对时间'),
            ),
          ],
        ),
      ),
    );
  }
}

class BasicUISettingsView extends StatelessWidget {
  /// 宽屏设置主从分栏中嵌入右侧时为 true，不显示返回按钮。
  final bool embedded;

  const BasicUISettingsView({super.key, this.embedded = false});

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: embedded ? null : AppBar(
            automaticallyImplyLeading: !embedded,
            title: const Text('界面基本设置')),
        body: ResponsivePageBody(
          maxWidth: embedded ? double.infinity : 760.0,
          child: ListView(
            children: [
              const _AppearanceMode(),
              const _FontChoice(),
              const FontPackTile(),
              const Divider(height: 10.0, thickness: 1.0),
              const _WideLayoutSettings(),
              const Divider(height: 10.0, thickness: 1.0),
              const _EndDrawerContent(),
              const Divider(height: 10.0, thickness: 1.0),
              const _AutoHideAppBar(),
              const _FloatingButton(),
              if (GetPlatform.isMobile) const _DrawerDragRatio(),
              if (SettingsService.isAllowTransparentSystemNavigationBar)
                const _TransparentSystemNavigationBar(),
              const Divider(height: 10.0, thickness: 1.0),
              const _ShowPoCookieTag(),
              const _PoCookieColor(),
              const _ShowUserCookieNote(),
              const _ShowUserCookieColor(),
              const Divider(height: 10.0, thickness: 1.0),
              const _ShowRelativeTime(),
              const _ShowLatestPostTimeInFeed(),
            ],
          ),
        ),
      );
}
