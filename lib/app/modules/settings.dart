import 'package:flutter/material.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';
import 'package:get/get.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../data/services/version.dart';
import '../utils/responsive.dart';
import '../utils/toast.dart';
import '../utils/url.dart';
import '../widgets/dialog.dart';
import 'advanced_settings.dart';
import 'backup.dart';
import 'basic_settings.dart';
import 'basic_ui_settings.dart';
import 'blacklist.dart';
import 'cookie.dart';
import 'network_settings.dart';
import 'post_settings.dart';

class _Feedback extends StatelessWidget {
  const _Feedback();

  @override
  Widget build(BuildContext context) => ListTile(
    title: const Text('反馈客户端问题与建议'),
    subtitle: const Text(Urls.appFeedback),
    onTap: () => launchURL(Urls.appFeedback),
  );
}

class _AppSource extends StatelessWidget {
  const _AppSource();

  @override
  Widget build(BuildContext context) => ListTile(
    title: const Text('源码'),
    subtitle: const Text(Urls.appSource),
    onTap: () => launchURL(Urls.appSource),
  );
}

class _AppLicense extends StatelessWidget {
  const _AppLicense();

  @override
  Widget build(BuildContext context) => ListTile(
    title: const Text('开源许可证'),
    subtitle: const Text('GNU Affero General Public License Version 3'),
    onTap: () async => Get.dialog(
      ConfirmCancelDialog(
        wide: true,
        content: await DefaultAssetBundle.of(context).loadString('LICENSE'),
        onConfirm: () => Get.back(),
      ),
    ),
  );
}

/// 更新记录的 Markdown 渲染，只用在设置里的更新记录弹窗。
/// 论坛串内容不走这里，仍然按原来的方式解析和显示。
class ChangelogMarkdown extends StatelessWidget {
  final String data;

  const ChangelogMarkdown(this.data, {super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final styleSheet = MarkdownStyleSheet.fromTheme(theme).copyWith(
      h1: theme.textTheme.titleLarge,
      h2: theme.textTheme.titleMedium,
      h3: theme.textTheme.titleSmall?.copyWith(
        color: theme.colorScheme.primary,
      ),
      p: theme.textTheme.bodyMedium?.copyWith(height: 1.5),
      listBullet: theme.textTheme.bodyMedium?.copyWith(height: 1.5),
      code: theme.textTheme.bodyMedium?.copyWith(
        fontFamily: 'monospace',
        backgroundColor: theme.colorScheme.surfaceContainerHighest,
      ),
      a: TextStyle(
        color: theme.colorScheme.primary,
        decoration: TextDecoration.underline,
      ),
    );

    return MarkdownBody(
      data: data,
      selectable: true,
      styleSheet: styleSheet,
      onTapLink: (text, href, title) {
        if (href != null && href.isNotEmpty) {
          launchURL(href);
        }
      },
    );
  }
}

class _AppChangelog extends StatelessWidget {
  const _AppChangelog();

  @override
  Widget build(BuildContext context) => ListTile(
    title: const Text('更新记录'),
    onTap: () async {
      final changelog = await DefaultAssetBundle.of(
        context,
      ).loadString('CHANGELOG.md');
      if (!context.mounted) {
        return;
      }
      Get.dialog(
        ConfirmCancelDialog(
          wide: true,
          contentWidget: ChangelogMarkdown(changelog),
          onConfirm: () => Get.back(),
        ),
      );
    },
  );
}

class _AppVersion extends StatelessWidget {
  final Future<String> _getVersion = PackageInfo.fromPlatform().then(
    (info) => info.version,
  );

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

class _AboutSettings extends StatelessWidget {
  const _AboutSettings();

  @override
  Widget build(BuildContext context) => Scaffold(
    body: ResponsivePageBody(
      maxWidth: double.infinity,
      child: ListView(
        children: [
          const _Feedback(),
          const ListTile(
            title: Text('客户端作者'),
            subtitle: Text('mossglyph、Orzogc'),
          ),
          const _AppSource(),
          const _AppLicense(),
          const _AppChangelog(),
          _AppVersion(),
        ],
      ),
    ),
  );
}

/// 设置条目：标题、图标和详情内容只在这里定义一份，
/// 宽屏和窄屏都从同一份定义渲染，不存在两套设置。
class _SettingsEntry {
  final String title;
  final IconData icon;
  final WidgetBuilder builder;

  /// 进入该条目详情前需要准备的状态，例如串字体设置的控制器。
  final VoidCallback? onEnter;

  /// 详情自带顶栏（标题、分类切换、菜单都在里面），窄屏推入时不再套一层标题栏。
  final bool ownAppBar;

  const _SettingsEntry({
    required this.title,
    required this.icon,
    required this.builder,
    this.onEnter,
    this.ownAppBar = false,
  });
}

/// 设置分类：一组条目共用一个分类标题，条目只能归属一个分类。
class _SettingsGroup {
  final String title;
  final List<_SettingsEntry> entries;

  const _SettingsGroup({required this.title, required this.entries});
}

void _preparePostFontSettings() {
  // 串字体设置走路由时由 Binding 注入控制器；从设置页进入时手动注入，
  // 每次进入都重新读取当前设置，改动在设置页内已经直接保存。
  if (Get.isRegistered<PostFontSettingsController>()) {
    Get.delete<PostFontSettingsController>();
  }
  Get.put(PostFontSettingsController());
}

/// 全部设置的唯一定义：分类、条目、顺序和层级都在这里，
/// 宽屏双栏和窄屏逐级跳转只是同一份定义的不同排布方式。
const List<_SettingsGroup> _settingsGroups = [
  _SettingsGroup(
    title: '外观与界面',
    entries: [
      _SettingsEntry(
        title: '界面基本设置',
        icon: Icons.view_quilt_outlined,
        builder: _buildBasicUISettings,
      ),
      _SettingsEntry(
        title: '串字体设置',
        icon: Icons.text_fields_outlined,
        builder: _buildPostFontSettings,
        onEnter: _preparePostFontSettings,
      ),
    ],
  ),
  _SettingsGroup(
    title: '阅读与发串',
    entries: [
      _SettingsEntry(
        title: '基本设置',
        icon: Icons.menu_book_outlined,
        builder: _buildBasicSettings,
      ),
    ],
  ),
  _SettingsGroup(
    title: '账号',
    entries: [
      _SettingsEntry(
        title: '饼干',
        icon: Icons.cookie_outlined,
        builder: _buildCookie,
      ),
      _SettingsEntry(
        title: '黑名单',
        icon: Icons.block_outlined,
        builder: _buildBlacklist,
        ownAppBar: true,
      ),
    ],
  ),
  _SettingsGroup(
    title: '网络与高级',
    entries: [
      _SettingsEntry(
        title: '网络设置',
        icon: Icons.language_outlined,
        builder: _buildNetworkSettings,
      ),
      _SettingsEntry(
        title: '高级设置',
        icon: Icons.tune_outlined,
        builder: _buildAdvancedSettings,
      ),
    ],
  ),
  _SettingsGroup(
    title: '数据',
    entries: [
      _SettingsEntry(
        title: '应用数据备份与恢复',
        icon: Icons.backup_outlined,
        builder: _buildBackup,
      ),
    ],
  ),
  _SettingsGroup(
    title: '关于',
    entries: [
      _SettingsEntry(
        title: '关于霞岛EX',
        icon: Icons.info_outline,
        builder: _buildAboutSettings,
      ),
    ],
  ),
];

Widget _buildBasicUISettings(BuildContext context) =>
    const BasicUISettingsView(embedded: true);
Widget _buildPostFontSettings(BuildContext context) =>
    const PostFontSettingsView(embedded: true);
Widget _buildBasicSettings(BuildContext context) =>
    const BasicSettingsView(embedded: true);
Widget _buildCookie(BuildContext context) => const CookieView(embedded: true);
Widget _buildBlacklist(BuildContext context) =>
    BlacklistView(embedded: AppResponsive.isWide(context));
Widget _buildNetworkSettings(BuildContext context) =>
    const NetworkSettingsView(embedded: true);
Widget _buildAdvancedSettings(BuildContext context) =>
    const AdvancedSettingsView(embedded: true);
Widget _buildBackup(BuildContext context) => const BackupView(embedded: true);
Widget _buildAboutSettings(BuildContext context) => const _AboutSettings();

/// 设置页：分类和条目只有一份定义。
/// 宽屏时左侧是条目列表、右侧并排显示选中条目的详情；
/// 窄屏时是同一份条目列表，点击后推入同一个详情。
/// 两种排布的条目、顺序、层级和行为完全一致。
class SettingsView extends StatefulWidget {
  const SettingsView({super.key});

  @override
  State<SettingsView> createState() => _SettingsViewState();
}

class _SettingsViewState extends State<SettingsView> {
  _SettingsEntry _selected = _settingsGroups.first.entries.first;

  @override
  void dispose() {
    if (Get.isRegistered<PostFontSettingsController>()) {
      Get.delete<PostFontSettingsController>();
    }
    super.dispose();
  }

  void _openEntry(BuildContext context, _SettingsEntry entry) {
    entry.onEnter?.call();
    if (AppResponsive.isWide(context)) {
      setState(() => _selected = entry);
    } else {
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (context) => Scaffold(
            appBar:
                entry.ownAppBar ? null : AppBar(title: Text(entry.title)),
            body: entry.builder(context),
          ),
        ),
      );
    }
  }

  Widget _entryList(BuildContext context, {required bool wide}) {
    final theme = Theme.of(context);
    return ListView(
      children: [
        for (final group in _settingsGroups) ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(16.0, 20.0, 16.0, 8.0),
            child: Text(
              group.title,
              style: theme.textTheme.titleSmall?.copyWith(
                color: theme.colorScheme.primary,
              ),
            ),
          ),
          for (final entry in group.entries)
            ListTile(
              leading: Icon(entry.icon),
              title: Text(entry.title),
              trailing: wide ? null : const Icon(Icons.chevron_right),
              selected: wide && entry == _selected,
              selectedTileColor: theme.colorScheme.primaryContainer.withValues(
                alpha: 0.5,
              ),
              onTap: () => _openEntry(context, entry),
            ),
        ],
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final wide = AppResponsive.isWide(context);
    return Scaffold(
      appBar: AppBar(title: const Text('设置')),
      body: wide
          ? Row(
              children: [
                SizedBox(width: 300.0, child: _entryList(context, wide: true)),
                const VerticalDivider(width: 1.0, thickness: 1.0),
                Expanded(
                  child: KeyedSubtree(
                    key: ValueKey<String>(_selected.title),
                    child: _selected.builder(context),
                  ),
                ),
              ],
            )
          : ResponsivePageBody(child: _entryList(context, wide: false)),
    );
  }
}
