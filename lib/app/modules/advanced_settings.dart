import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../data/services/image.dart';
import '../data/services/settings.dart';
import '../utils/debug_log.dart';
import '../utils/file_picker_os.dart';
import '../utils/image.dart';
import '../utils/responsive.dart';
import '../utils/toast.dart';
import '../widgets/dialog.dart';
import '../widgets/listenable.dart';

class _SaveImagePath extends StatelessWidget {
  // ignore: unused_element
  const _SaveImagePath();

  @override
  Widget build(BuildContext context) {
    final settings = SettingsService.to;

    return ListenBuilder(
      listenable: settings.saveImagePathListenable,
      builder: (context, child) => ListTile(
        title: const Text('图片保存位置'),
        subtitle: settings.saveImagePath != null
            ? Text(settings.saveImagePath!)
            : null,
        onTap: () async {
          try {
            final path = await getDirectoryPathOsFirst(
              // autocorrect: false
              dialogTitle: 'X岛',
              // autocorrect: true
              initialDirectory: settings.saveImagePath,
            );
            if (path != null) {
              if (GetPlatform.isAndroid && path == '/') {
                showToast('获取图片保存文件夹失败');
              } else {
                settings.saveImagePath = path;
              }
            } else {
              debugPrint('用户放弃或者获取图片保存文件夹失败');
            }
          } catch (e) {
            showToast('获取图片保存文件夹失败：$e');
          }
        },
      ),
    );
  }
}

class _CacheImageCount extends StatelessWidget {
  // ignore: unused_element
  const _CacheImageCount();

  @override
  Widget build(BuildContext context) {
    final settings = SettingsService.to;

    return ListenBuilder(
      listenable: settings.cacheImageCountListenable,
      builder: (context, child) => ListTile(
        title: const Text('缓存图片存储数量'),
        trailing: Text('${settings.cacheImageCount}'),
        onTap: () async {
          final n = await Get.dialog<int>(NumRangeDialog<int>(
            text: '缓存',
            initialValue: settings.cacheImageCount,
            min: 0,
          ));

          if (n != null) {
            settings.cacheImageCount = n;
          }
        },
      ),
    );
  }
}

class _ClearImageCache extends StatelessWidget {
  // ignore: unused_element
  const _ClearImageCache();

  @override
  Widget build(BuildContext context) => ListTile(
        title: const Text('清除图片缓存'),
        onTap: () async {
          await clearXdnmbImageCache();
          showToast('清除图片缓存成功');
        },
      );
}

class _AddBlueIslandEmoticons extends StatelessWidget {
  // ignore: unused_element
  const _AddBlueIslandEmoticons();

  @override
  Widget build(BuildContext context) {
    final settings = SettingsService.to;

    return ListenBuilder(
      listenable: settings.addBlueIslandEmoticonsListenable,
      builder: (context, child) => SwitchListTile(
        title: const Text('添加蓝岛颜文字'),
        value: settings.addBlueIslandEmoticons,
        onChanged: (value) => settings.addBlueIslandEmoticons = value,
      ),
    );
  }
}

class _RestoreForumPage extends StatelessWidget {
  // ignore: unused_element
  const _RestoreForumPage();

  @override
  Widget build(BuildContext context) {
    final settings = SettingsService.to;

    return ListenBuilder(
      listenable: settings.restoreForumPageListenable,
      builder: (context, child) => SwitchListTile(
        title: const Text('恢复标签页页数'),
        value: settings.restoreForumPage,
        onChanged: (value) => settings.restoreForumPage = value,
      ),
    );
  }
}

class _AddDeleteFeedInThread extends StatelessWidget {
  // ignore: unused_element
  const _AddDeleteFeedInThread();

  @override
  Widget build(BuildContext context) {
    final settings = SettingsService.to;

    return ListenBuilder(
      listenable: settings.addDeleteFeedInThreadListenable,
      builder: (context, child) => SwitchListTile(
        title: const Text('串菜单显示取消订阅'),
        value: settings.addDeleteFeedInThread,
        onChanged: (value) => settings.addDeleteFeedInThread = value,
      ),
    );
  }
}

class _LongPressButtonToOpenNewTab extends StatelessWidget {
  // ignore: unused_element
  const _LongPressButtonToOpenNewTab();

  @override
  Widget build(BuildContext context) {
    final settings = SettingsService.to;

    return ListenBuilder(
      listenable: settings.longPressButtonToOpenNewTabListenable,
      builder: (context, child) => SwitchListTile(
        title: const Text('长按历史/订阅按钮新标签页打开'),
        value: settings.longPressButtonToOpenNewTab,
        onChanged: (value) => settings.longPressButtonToOpenNewTab = value,
      ),
    );
  }
}

class _MaxPagesEachTab extends StatelessWidget {
  // ignore: unused_element
  const _MaxPagesEachTab();

  @override
  Widget build(BuildContext context) {
    final settings = SettingsService.to;

    return ListenBuilder(
      listenable: settings.maxPagesEachTabListenable,
      builder: (context, child) => ListTile(
        title: const Text('每标签页保留页数上限'),
        // autocorrect: false
        // autocorrect: true
        trailing: Text('${settings.maxPagesEachTab}'),
        onTap: () async {
          final n = await Get.dialog<int>(NumRangeDialog<int>(
              text: '页数', initialValue: settings.maxPagesEachTab, min: 0));

          if (n != null) {
            settings.maxPagesEachTab = n;
          }
        },
      ),
    );
  }
}

class _ImageDisposeDistance extends StatelessWidget {
  // ignore: unused_element
  const _ImageDisposeDistance();

  @override
  Widget build(BuildContext context) {
    final settings = SettingsService.to;

    return ListenBuilder(
      listenable: settings.imageDisposeDistanceListenable,
      builder: (context, child) => ListTile(
        title: const Text('未放大图片滑动返回距离'),
        trailing: Text('${settings.imageDisposeDistance}'),
        onTap: () async {
          final n = await Get.dialog<int>(NumRangeDialog<int>(
            text: '距离',
            initialValue: settings.imageDisposeDistance,
            min: 0,
          ));

          if (n != null) {
            settings.imageDisposeDistance = n;
          }
        },
      ),
    );
  }
}

class _FixedImageDisposeRatio extends StatelessWidget {
  // ignore: unused_element
  const _FixedImageDisposeRatio();

  @override
  Widget build(BuildContext context) {
    final settings = SettingsService.to;

    return ListenBuilder(
      listenable: settings.fixedImageDisposeRatioListenable,
      builder: (context, child) => ListTile(
        title: const Text('大图滑动返回距离比例'),
        trailing: Text('${settings.fixedImageDisposeRatio}'),
        onTap: () async {
          final ratio = await Get.dialog<double>(NumRangeDialog<double>(
              text: '比例',
              initialValue: settings.fixedImageDisposeRatio,
              min: 0.0,
              max: 1.0));

          if (ratio != null) {
            settings.fixedImageDisposeRatio = ratio;
          }
        },
      ),
    );
  }
}

class _ShowGuide extends StatelessWidget {
  // ignore: unused_element
  const _ShowGuide();

  @override
  Widget build(BuildContext context) {
    final settings = SettingsService.to;

    return ListenBuilder(
      listenable: settings.showGuideListenable,
      builder: (context, child) => SwitchListTile(
        title: const Text('下次启动显示用户指导'),
        value: settings.rawShowGuide,
        onChanged: (value) => settings.showGuide = value,
      ),
    );
  }
}

class _DebugLog extends StatefulWidget {
  const _DebugLog();

  @override
  State<_DebugLog> createState() => _DebugLogState();
}

class _DebugLogState extends State<_DebugLog> {
  bool _selecting = false;

  /// 选日志文件夹，选好并确认能写才返回 true，取消或失败返回 false。
  Future<bool> _selectLogFolder(SettingsService settings) async {
    if (_selecting) return false;
    _selecting = true;
    try {
      if (!await requestFolderWritePermission()) {
        showToast('没有存储权限无法选择日志文件夹');
        return false;
      }
      final path = await getDirectoryPathOsFirst(
        dialogTitle: '日志文件夹',
        initialDirectory: settings.debugLogFolderPath,
      );
      if (path == null) return false;
      if (GetPlatform.isAndroid && path == '/') {
        showToast('获取日志文件夹失败');
        return false;
      }
      await DebugLog.switchFolder(path);
      settings.debugLogFolderPath = path;
      DebugLog.log('日志文件夹已设置');
      showToast('日志文件夹已设置');
      return true;
    } catch (e) {
      showToast('设置日志文件夹失败：$e');
      return false;
    } finally {
      _selecting = false;
      if (mounted) setState(() {});
    }
  }

  Future<void> _onSwitchChanged(SettingsService settings, bool value) async {
    // 没选日志文件夹时打开开关先选文件夹，取消或失败开关保持关闭；
    // 已经选过文件夹时直接生效，关闭开关不清除已选文件夹。
    if (SettingsService.debugLogNeedsFolder(
        turningOn: value,
        isWeb: kIsWeb,
        folderPath: settings.debugLogFolderPath)) {
      if (await _selectLogFolder(settings)) {
        settings.debugLogEnabled = true;
      }
      return;
    }
    settings.debugLogEnabled = value;
  }

  @override
  Widget build(BuildContext context) {
    final settings = SettingsService.to;

    return ListenBuilder(
      listenable: settings.debugLogListenable,
      builder: (context, child) => Column(
        children: [
          SwitchListTile(
            title: const Text('调试日志'),
            value: settings.debugLogEnabled,
            onChanged: (value) => _onSwitchChanged(settings, value),
          ),
          if (!kIsWeb)
            ListTile(
              title: const Text('日志文件夹'),
              subtitle: settings.debugLogFolderPath != null
                  ? Text(settings.debugLogFolderPath!)
                  : null,
              onTap: () => _selectLogFolder(settings),
            ),
        ],
      ),
    );
  }
}

class AdvancedSettingsView extends StatelessWidget {
  /// 宽屏设置主从分栏中嵌入右侧时为 true，不显示返回按钮。
  final bool embedded;

  const AdvancedSettingsView({super.key, this.embedded = false});

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: embedded ? null : AppBar(
          automaticallyImplyLeading: !embedded,
          title: const Text('高级设置'),
        ),
        body: ResponsivePageBody(
          maxWidth: embedded ? double.infinity : 760.0,
          child: ListView(
            children: [
              if (!kIsWeb &&
                  !(GetPlatform.isIOS || GetPlatform.isMacOS) &&
                  ImageService.to.hasStoragePermission)
                const _SaveImagePath(),
              if (!kIsWeb) const _CacheImageCount(),
              const _ClearImageCache(),
              const _AddBlueIslandEmoticons(),
              const _RestoreForumPage(),
              const _AddDeleteFeedInThread(),
              const _LongPressButtonToOpenNewTab(),
              const _MaxPagesEachTab(),
              const _ImageDisposeDistance(),
              const _FixedImageDisposeRatio(),
              const _ShowGuide(),
              const _DebugLog(),
            ],
          ),
        ),
      );
}
