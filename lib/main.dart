import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_easyloading/flutter_easyloading.dart';
import 'package:get/get.dart';

import 'app/data/services/font_pack.dart';
import 'app/data/services/persistent.dart';
import 'app/data/services/services.dart';
import 'app/data/services/settings.dart';
import 'app/modules/post_list.dart';
import 'app/routes/routes.dart';
import 'app/utils/directory.dart';
import 'app/utils/hive.dart';
import 'app/utils/http_client.dart';
import 'app/utils/isar.dart';
import 'app/utils/localizations.dart';
import 'app/utils/theme.dart';
import 'app/widgets/desktop_interactions.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  await addPlatformCerts();
  await XdnmbHttpClient.setUserAgent();

  await getDatabasePath();
  try {
    await initHive();
    await initIsar();
    debugPrint('初始化数据库成功');
  } catch (e) {
    debugPrint('初始化数据库失败：$e');
    return;
  }
  await SettingsService.getSettings();
  await PersistentDataService.getData();
  // 字体包已下载时启动即注册字体族，首帧就是内置字体。
  await FontPackService.instance.init();

  runApp(const _XdnmbApp());
}

/// 跨平台滚动行为，同时支持触屏、鼠标拖拽、触控板与手写笔
class AppScrollBehavior extends MaterialScrollBehavior {
  const AppScrollBehavior();

  @override
  Set<PointerDeviceKind> get dragDevices => const {
        PointerDeviceKind.touch,
        PointerDeviceKind.mouse,
        PointerDeviceKind.trackpad,
        PointerDeviceKind.stylus,
        PointerDeviceKind.invertedStylus,
        PointerDeviceKind.unknown,
      };
}

/// xdnmb 应用
class _XdnmbApp extends StatelessWidget {
  const _XdnmbApp();

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<bool>(
        valueListenable: FontPackService.instance.loadedListenable,
        builder: (context, fontPackLoaded, child) => Obx(() {
          // 读字体选择让根部随切换重建主题；字体包下载或删除
          // 由外层状态监听触发同样的重建。
          SettingsService.fontChoiceRx.value;
          return GetMaterialApp(
        title: '霞岛EX',
        scrollBehavior: const AppScrollBehavior(),
        initialBinding: servicesBindings(),
        initialRoute: AppRoutes.home,
        onGenerateInitialRoutes: (initialRoute) =>
            [MaterialPageRoute(builder: (context) => const PostListView())],
        onGenerateRoute: onGenerateRoute,
        theme: AppTheme.theme,
        darkTheme: AppTheme.darkTheme,
        // 白天 / 黑夜 / 跟随系统三态原样传给原生 themeMode，
        // 跟随系统由框架监听系统深浅色并切换 theme 与 darkTheme。
        themeMode: SettingsService.themeModeRx.value.themeMode,
        builder: (context, child) => Obx(() {
          // 状态栏颜色随外观模式走，避免手动黑夜时仍停留在白天粉红
          // （builder 的 context 在主题之上，Theme.of 拿到的是默认浅色）
          final isDark = SettingsService.to.isDarkModeRx.value;
          return AnnotatedRegion<SystemUiOverlayStyle>(
            value: SystemUiOverlayStyle(
              statusBarColor: isDark
                  ? AppTheme.primaryColorDark
                  : AppTheme.primaryColorLight,
              statusBarIconBrightness: Brightness.light,
              systemStatusBarContrastEnforced: false,
            ),
            child: DesktopGlobalInputWrapper(
              child: EasyLoading.init()(context, child),
            ),
          );
        }),
        // Flutter 官方的翻译（含 material_ui 版，涂鸦编辑器要用）
        localizationsDelegates: appLocalizationsDelegates,
        // 支持的 locale
        supportedLocales: const [
          Locale.fromSubtags(languageCode: 'zh'),
          Locale.fromSubtags(languageCode: 'zh', scriptCode: 'Hans'),
          Locale.fromSubtags(languageCode: 'zh', scriptCode: 'Hant'),
          Locale.fromSubtags(
              languageCode: 'zh', scriptCode: 'Hans', countryCode: 'CN'),
          Locale.fromSubtags(
              languageCode: 'zh', scriptCode: 'Hant', countryCode: 'TW'),
          Locale.fromSubtags(
              languageCode: 'zh', scriptCode: 'Hant', countryCode: 'HK'),
          Locale('en', ''),
          Locale('en', 'US'),
        ],
        debugShowCheckedModeBanner: false,
          );
        }),
      );
}
