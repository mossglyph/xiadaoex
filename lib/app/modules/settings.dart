import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../data/services/settings.dart';
import '../data/services/version.dart';
import '../routes/routes.dart';
import 'advanced_settings.dart';
import 'backup.dart';
import 'basic_settings.dart';
import 'basic_ui_settings.dart';
import 'blacklist.dart';
import 'cookie.dart';
import 'network_settings.dart';
import 'post_settings.dart';
import '../utils/responsive.dart';
import '../utils/toast.dart';
import '../utils/url.dart';
import '../widgets/dialog.dart';
import '../widgets/listenable.dart';

class _DarkMode extends StatelessWidget {
  // ignore: unused_element
  const _DarkMode();

  @override
  Widget build(BuildContext context) {
    final settings = SettingsService.to;

    return ListenBuilder(
      listenable: settings.isDarkModeListenable,
      builder: (context, child) => ListenBuilder(
        listenable: settings.followPlatformBrightnessListenable,
        builder: (context, child) {
          final mode = settings.themeModeSetting;
          return ListTile(
            title: const Text('外观模式'),
            subtitle: Padding(
              padding: const EdgeInsets.only(top: 8.0),
              child: Wrap(
                spacing: 8.0,
                children: [
                  ChoiceChip(
                    label: const Text('白天'),
                    avatar: const Icon(Icons.wb_sunny_outlined, size: 18.0),
                    selected: mode == AppThemeModeSetting.light,
                    onSelected: (_) =>
                        settings.themeModeSetting = AppThemeModeSetting.light,
                  ),
                  ChoiceChip(
                    label: const Text('黑夜'),
                    avatar: const Icon(Icons.dark_mode_outlined, size: 18.0),
                    selected: mode == AppThemeModeSetting.dark,
                    onSelected: (_) =>
                        settings.themeModeSetting = AppThemeModeSetting.dark,
                  ),
                  if (settings.canFollowPlatformBrightness)
                    ChoiceChip(
                      label: const Text('跟随系统'),
                      avatar: const Icon(Icons.brightness_auto_outlined,
                          size: 18.0),
                      selected: mode == AppThemeModeSetting.system,
                      onSelected: (_) => settings.themeModeSetting =
                          AppThemeModeSetting.system,
                    ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

class _Feedback extends StatelessWidget {
  // ignore: unused_element
  const _Feedback();

  @override
  Widget build(BuildContext context) => ListTile(
        title: const Text('反馈客户端问题与建议'),
        onTap: () {
          Get.back();
          AppRoutes.toFeedback();
        },
      );
}

class _AppSource extends StatelessWidget {
  // ignore: unused_element
  const _AppSource();

  @override
  Widget build(BuildContext context) => ListTile(
        title: const Text('源码'),
        subtitle: const Text(Urls.appSource),
        onTap: () => launchURL(Urls.appSource),
      );
}

class _AppLicense extends StatelessWidget {
  // ignore: unused_element
  const _AppLicense();

  @override
  Widget build(BuildContext context) => ListTile(
        title: const Text('开源许可证'),
        subtitle: const Text('GNU Affero General Public License Version 3'),
        onTap: () async => Get.dialog(
          ConfirmCancelDialog(
            content: await DefaultAssetBundle.of(context).loadString('LICENSE'),
            onConfirm: () => Get.back(),
          ),
        ),
      );
}

class _AppChangelog extends StatelessWidget {
  // ignore: unused_element
  const _AppChangelog();

  @override
  Widget build(BuildContext context) => ListTile(
        title: const Text('更新记录'),
        onTap: () async => Get.dialog(
          ConfirmCancelDialog(
            content:
                await DefaultAssetBundle.of(context).loadString('CHANGELOG.md'),
            onConfirm: () => Get.back(),
          ),
        ),
      );
}

class _AppVersion extends StatelessWidget {
  final Future<String> _getVersion =
      PackageInfo.fromPlatform().then((info) => info.version);

  // ignore: unused_element
  _AppVersion();

  @override
  Widget build(BuildContext context) => ListTile(
        title: const Text('版本'),
        subtitle: FutureBuilder<String>(
          future: _getVersion,
          builder: (context, snapshot) {
            if (snapshot.connectionState == ConnectionState.done &&
                snapshot.hasData) {
              return Text('${snapshot.data}');
            }

            if (snapshot.connectionState == ConnectionState.done &&
                snapshot.hasError) {
              showToast('获取版本号出现错误：${snapshot.error}');
            }

            return const SizedBox.shrink();
          },
        ),
        onTap: () => CheckAppVersionService.to.checkUpdate(),
      );
}

/// 设置页：窄屏为逐级跳转的列表；宽屏（>= [AppResponsive.splitViewMinWidth]）
/// 为主从分栏，左侧分类列表、右侧直接显示对应设置，不再一页页跳转。
class SettingsView extends StatefulWidget {
  const SettingsView({super.key});

  @override
  State<SettingsView> createState() => _SettingsViewState();
}

class _SettingsViewState extends State<SettingsView> {
  static const List<String> _categories = [
    '饼干',
    '黑名单',
    '基本设置',
    '界面基本设置',
    '串字体设置',
    '高级设置',
    '网络设置',
    '应用数据备份与恢复',
    '关于',
  ];

  static const int _postFontIndex = 4;
  static const int _networkIndex = 6;

  int _selected = 2;

  @override
  void dispose() {
    if (Get.isRegistered<PostFontSettingsController>()) {
      Get.delete<PostFontSettingsController>();
    }
    super.dispose();
  }

  void _select(int index) {
    if (index == _postFontIndex) {
      // 串字体设置走路由时由 Binding 注入控制器；嵌入时手动注入，
      // 每次进入都重新读取当前设置，避免残留上次未确认的调整。
      if (Get.isRegistered<PostFontSettingsController>()) {
        Get.delete<PostFontSettingsController>();
      }
      Get.put(PostFontSettingsController());
    }
    setState(() => _selected = index);
  }

  Widget _detail() {
    switch (_selected) {
      case 0:
        return const CookieView(embedded: true);
      case 1:
        return const BlacklistView(embedded: true);
      case 2:
        return const BasicSettingsView(embedded: true);
      case 3:
        return const BasicUISettingsView(embedded: true);
      case _postFontIndex:
        return const PostFontSettingsView(embedded: true);
      case 5:
        return AdvancedSettingsView(
          embedded: true,
          onOpenNetworkSettings: () => _select(_networkIndex),
        );
      case _networkIndex:
        return const NetworkSettingsView(embedded: true);
      case 7:
        return const BackupView(embedded: true);
      default:
        return Scaffold(
          body: ResponsivePageBody(
            maxWidth: double.infinity,
            child: ListView(
              children: [
                const _DarkMode(),
                const _Feedback(),
                const ListTile(title: Text('客户端作者'), subtitle: Text('mossglyph、Orzogc')),
                const _AppSource(),
                const _AppLicense(),
                const _AppChangelog(),
                _AppVersion(),
              ],
            ),
          ),
        );
    }
  }

  Widget _wideBody(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      children: [
        SizedBox(
          width: 300.0,
          child: ListView.builder(
            itemCount: _categories.length,
            itemBuilder: (context, index) => ListTile(
              title: Text(_categories[index]),
              selected: index == _selected,
              selectedTileColor:
                  theme.colorScheme.primaryContainer.withValues(alpha: 0.5),
              onTap: () => _select(index),
            ),
          ),
        ),
        const VerticalDivider(width: 1.0, thickness: 1.0),
        Expanded(
          child: KeyedSubtree(
            key: ValueKey<int>(_selected),
            child: _detail(),
          ),
        ),
      ],
    );
  }

  Widget _narrowBody() => ResponsivePageBody(
        child: ListView(
          children: [
            const ListTile(title: Text('饼干'), onTap: AppRoutes.toUser),
            const ListTile(title: Text('黑名单'), onTap: AppRoutes.toBlacklist),
            const ListTile(
                title: Text('基本设置'), onTap: AppRoutes.toBasicSettings),
            const ListTile(title: Text('界面设置'), onTap: AppRoutes.toUISettings),
            const ListTile(
                title: Text('高级设置'), onTap: AppRoutes.toAdvancedSettings),
            const _DarkMode(),
            const ListTile(title: Text('应用数据备份与恢复'), onTap: AppRoutes.toBackup),
            const _Feedback(),
            const ListTile(title: Text('客户端作者'), subtitle: Text('mossglyph、Orzogc')),
            const _AppSource(),
            const _AppLicense(),
            const _AppChangelog(),
            _AppVersion(),
          ],
        ),
      );

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('设置')),
        body:
            AppResponsive.isWide(context) ? _wideBody(context) : _narrowBody(),
      );
}
