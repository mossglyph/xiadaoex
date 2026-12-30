import 'package:device_info_plus/device_info_plus.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:loader_overlay/loader_overlay.dart';
import 'package:permission_handler/permission_handler.dart';

import '../data/services/blacklist.dart';
import '../data/services/draft.dart';
import '../data/services/emoticon.dart';
import '../data/services/forum.dart';
import '../data/services/image.dart';
import '../data/services/settings.dart';
import '../data/services/tag.dart';
import '../data/services/user.dart';
import '../utils/backup.dart';
import '../utils/file_picker_os.dart';
import '../utils/history.dart';
import '../utils/isar.dart';
import '../utils/platform_file.dart';
import '../utils/reference.dart';
import '../utils/responsive.dart';
import '../utils/theme.dart';
import '../utils/time.dart';
import '../utils/toast.dart';
import '../widgets/dialog.dart';
import '../widgets/list_tile.dart';

/// Android 11 或以上版本需要`MANAGE_EXTERNAL_STORAGE`权限
///
/// 返回是否成功获取权限
Future<bool> _requestStoragePermission() async {
  if (kIsWeb) return true;
  if (GetPlatform.isAndroid &&
      (await DeviceInfoPlugin().androidInfo).version.sdkInt >= 30) {
    PermissionStatus status = await Permission.manageExternalStorage.status;
    if (status.isDenied) {
      showToast('请授予应用相应存储权限');
      status = await Permission.manageExternalStorage.request();
    }

    return status.isGranted;
  }

  return ImageService.to.hasStoragePermission;
}

void _showDialog(String text) => WidgetsBinding.instance.addPostFrameCallback(
  (timeStamp) => Get.dialog(
    ConfirmCancelDialog(
      contentWidget: Text(text, style: AppTheme.boldRed),
      onConfirm: Get.back,
    ),
  ),
);

void _showResultDialog(String text) =>
    WidgetsBinding.instance.addPostFrameCallback(
      (timeStamp) => Get.dialog(
        ConfirmCancelDialog(
          title: '恢复结果',
          contentWidget: Text(text),
          onConfirm: Get.back,
        ),
      ),
    );

/// 失败原因只显示简短中文说明，异常原文不给用户看。
String _friendlyReason(String? reason, String fallback) {
  if (reason == null || reason.isEmpty || reason.length > 90) {
    return fallback;
  }
  if (reason.contains('\n') || !RegExp(r'[\u4e00-\u9fff]').hasMatch(reason)) {
    return fallback;
  }
  return reason;
}

void _showProgress(
  OverlayExtensionHelper overlay,
  RxInt num,
  List<BackupRestoreBase> items,
  String verb,
) {
  overlay.show(
    widgetBuilder: (_) => Center(
      child: Obx(
        () => num.value < items.length
            ? Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  ValueListenableBuilder(
                    valueListenable: items[num.value].progressListenable,
                    builder: (context, value, child) => Text(
                      '正在$verb ${items[num.value].title} ：'
                      '${(value * 100.0).toInt()}%',
                      style: AppTheme.boldRed,
                    ),
                  ),
                  const SizedBox(height: 5.0),
                  CircularProgressIndicator(value: num.value / items.length),
                ],
              )
            : const SizedBox.shrink(),
      ),
    ),
  );
}

class _Selection<T> {
  final T value;

  final RxBool _isSelected;

  bool get isSelected => _isSelected.value;

  set isSelected(bool isSelected) => _isSelected.value = isSelected;

  _Selection(this.value, [bool isSelected = true])
    : _isSelected = isSelected.obs;
}

Widget _selectionTile<T extends BackupRestoreBase>(_Selection<T> selection) =>
    Obx(
      () => TightCheckboxListTile(
        title: Text(selection.value.title),
        subtitle: selection.value.subTitle != null
            ? Text(selection.value.subTitle!)
            : null,
        value: selection.isSelected,
        onChanged: (value) {
          if (value != null) {
            selection.isSelected = value;
          }
        },
      ),
    );

class _BackupDialog extends StatefulWidget {
  // ignore: unused_element
  const _BackupDialog();

  @override
  State<_BackupDialog> createState() => _BackupDialogState();
}

class _BackupDialogState extends State<_BackupDialog> {
  final List<_Selection<BackupData>> _backups = [
    SettingsBackupData(),
    BlacklistBackupData(),
    PostDraftListBackupData(),
    EmoticonListBackupData(),
    ForumListBackupData(),
    CookiesBackupData(),
    IsarBackupData(),
  ].map((backup) => _Selection(backup)).toList();

  @override
  Widget build(BuildContext context) => LoaderOverlay(
    child: ConfirmCancelDialog(
      title: '备份',
      contentWidget: Column(
        mainAxisSize: MainAxisSize.min,
        children: _backups.map(_selectionTile).toList(),
      ),
      confirmText: '备份',
      onConfirm: () async {
        final backups = _backups
            .where((backup) => backup.isSelected)
            .map((backup) => backup.value)
            .toList();
        if (backups.isEmpty) {
          Get.back();
          return;
        }
        final overlay = context.loaderOverlay;
        final num = 0.obs;

        try {
          if (kIsWeb) {
            _showProgress(overlay, num, backups, '备份');
            final bytes = await encodeJsonBackupPackage(
              backups,
              (value) => num.value = value,
            );
            final fname = 'xdnmb_backup_${filenameFromTime()}.zip';
            await triggerBrowserDownload(
              Uint8List.fromList(bytes),
              fname,
              mimeType: 'application/zip',
            );
            showToast('已开始下载备份：$fname');
            return;
          }
          showToast('请选择备份文件的保存位置');
          // autocorrect: false
          final path = await getDirectoryPathOsFirst(dialogTitle: 'X岛');
          // autocorrect: true
          if (path != null) {
            if (GetPlatform.isAndroid && path == '/') {
              throw '获取备份保存文件夹失败';
            } else {
              _showProgress(overlay, num, backups, '备份');

              final file = await BackupData.backupData(
                path,
                backups,
                (value) => num.value = value,
              );
              _showDialog('备份成功，请重启应用。文件：$file');
            }
          } else {
            debugPrint('用户放弃或者获取备份保存文件夹失败');
          }
        } catch (e) {
          debugPrint('备份应用数据出现错误：$e');
          _showDialog('备份失败，请马上重启应用。');
        } finally {
          if (overlay.visible) {
            overlay.hide();
          }

          Get.back();
        }
      },
      onCancel: Get.back,
    ),
  );
}

class _Backup extends StatelessWidget {
  // ignore: unused_element
  const _Backup();

  @override
  Widget build(BuildContext context) => ListTile(
    title: const Text('备份应用数据'),
    onTap: () async {
      if (!BackupData.isBackup && !RestoreData.isRestored) {
        if (await _requestStoragePermission()) {
          Get.dialog(const _BackupDialog());
        } else {
          showToast('没有存储权限无法备份应用数据');
        }
      } else {
        showToast('请重启应用后再备份应用数据');
      }
    },
  );
}

/// 预检汇总：每项可导入数、跳过数和不兼容原因，确认后才落盘。
class _PreflightDialog extends StatelessWidget {
  final List<RestorePreflight> preflights;

  const _PreflightDialog({required this.preflights});

  @override
  Widget build(BuildContext context) {
    final anyCompatible = preflights.any((p) => p.isCompatible);
    final mutedStyle = Theme.of(context).textTheme.bodySmall?.copyWith(
      color: Theme.of(context).colorScheme.onSurfaceVariant,
    );
    return ConfirmCancelDialog(
      title: '恢复确认',
      contentWidget: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final preflight in preflights) ...[
            Text(
              preflight.isCompatible
                  ? '${preflight.title}：可导入 ${preflight.importableCount}，'
                        '跳过 ${preflight.skippedCount}'
                  : '${preflight.title}：不可导入',
            ),
            if (!preflight.isCompatible)
              Text(
                _friendlyReason(preflight.incompatibleReason, '这一项无法导入。'),
                style: mutedStyle,
              ),
            if (preflight.note != null)
              Text(_friendlyReason(preflight.note, ''), style: mutedStyle),
          ],
        ],
      ),
      confirmText: anyCompatible ? '恢复' : '关闭',
      onConfirm: () => Get.back(result: anyCompatible),
      onCancel: anyCompatible ? () => Get.back(result: false) : null,
    );
  }
}

class _RestoreDialog extends StatefulWidget {
  final BackupPackage pkg;

  // ignore: unused_element
  const _RestoreDialog({required this.pkg});

  @override
  State<_RestoreDialog> createState() => _RestoreDialogState();
}

class _RestoreDialogState extends State<_RestoreDialog> {
  late final List<_Selection<RestoreData>> _restores =
      [
            SettingsRestoreData(),
            FeedIdRestoreData(),
            ForumBlacklistRestoreData(),
            PostBlacklistRestoreData(),
            UserBlacklistRestoreData(),
            PostDraftListRestoreData(),
            EmoticonListRestoreData(),
            ForumListRestoreData(),
            CookiesRestoreData(),
            BrowseDataHistoryRestoreData(),
            PostHistoryRestoreData(),
            ReplyHistoryRestoreData(),
            TagRestoreData(),
          ]
          .map((restore) => _Selection(restore))
          .followedBy([_Selection(ReferencesRestoreData(), false)])
          .where((restore) => _isInPackage(restore.value.itemId))
          .toList();

  /// 包里有这一项，或有包含它的父项，就列出来勾选。
  bool _isInPackage(String itemId) {
    if (widget.pkg.hasItem(itemId)) return true;
    final parent = backupParentItemId(itemId);
    return parent != null && widget.pkg.hasItem(parent);
  }

  /// 逐项预检；不兼容集合变化时再检一轮，
  /// 让依赖历史项的标记按最终结果判断。
  Future<List<RestorePreflight>> _preflightAll(
    List<RestoreData> restores,
  ) async {
    final selectedIds = {for (final restore in restores) restore.itemId};
    var incompatibleIds = <String>{};
    var preflights = <RestorePreflight>[];
    for (var round = 0; round < 3; round++) {
      final context = RestorePreflightContext(
        selectedItemIds: selectedIds,
        incompatibleItemIds: incompatibleIds,
      );
      preflights = [];
      for (final restore in restores) {
        try {
          preflights.add(await restore.preflight(widget.pkg, context: context));
        } catch (e) {
          debugPrint('预检 ${restore.title} 出现错误：$e');
          preflights.add(
            RestorePreflight(
              itemId: restore.itemId,
              title: restore.title,
              incompatibleReason: '这一项检查失败，无法导入。',
            ),
          );
        }
      }
      final nextIncompatible = {
        for (final preflight in preflights)
          if (!preflight.isCompatible) preflight.itemId,
      };
      if (nextIncompatible.length == incompatibleIds.length &&
          nextIncompatible.containsAll(incompatibleIds)) {
        break;
      }
      incompatibleIds = nextIncompatible;
    }
    return preflights;
  }

  Future<void> _restore(BuildContext context) async {
    final restores = _restores
        .where((restore) => restore.isSelected)
        .map((restore) => restore.value)
        .toList();
    if (restores.isEmpty) {
      Get.back();
      return;
    }
    final overlay = context.loaderOverlay;
    final num = 0.obs;

    try {
      overlay.show(
        widgetBuilder: (_) => const Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              CircularProgressIndicator(),
              SizedBox(height: 8.0),
              Text('正在检查备份包…'),
            ],
          ),
        ),
      );
      final preflights = await _preflightAll(restores);
      if (overlay.visible) {
        overlay.hide();
      }

      final confirmed = await Get.dialog<bool>(
        _PreflightDialog(preflights: preflights),
      );
      if (confirmed != true) {
        return;
      }

      final context2 = RestorePreflightContext(
        selectedItemIds: {for (final restore in restores) restore.itemId},
        incompatibleItemIds: {
          for (final preflight in preflights)
            if (!preflight.isCompatible) preflight.itemId,
        },
      );
      final compatible = [
        for (var i = 0; i < restores.length; i++)
          if (preflights[i].isCompatible) restores[i],
      ];

      RestoreData.isRestored = true;
      _showProgress(overlay, num, compatible, '恢复');
      final applied = await applyWithRollback([
        for (var i = 0; i < compatible.length; i++)
          RestoreApplyStep(
            itemId: compatible[i].itemId,
            snapshot: compatible[i].snapshot,
            apply: () {
              num.value = i;
              return compatible[i].applyPackage(widget.pkg, context: context2);
            },
            rollback: compatible[i].rollback,
          ),
      ]);
      num.value = compatible.length;

      final outcomeById = {
        for (final outcome in applied) outcome.itemId: outcome,
      };
      final lines = <String>[];
      var anyImported = false;
      for (var i = 0; i < restores.length; i++) {
        final preflight = preflights[i];
        if (!preflight.isCompatible) {
          lines.add(
            '${restores[i].title}：未导入，'
            '${_friendlyReason(preflight.incompatibleReason, '这一项无法导入。')}',
          );
          continue;
        }
        final outcome = outcomeById[restores[i].itemId];
        if (outcome == null || !outcome.isSuccess) {
          lines.add(
            '${restores[i].title}：失败，'
            '${_friendlyReason(outcome?.failureReason, '导入失败，已回滚这一项。')}',
          );
        } else {
          anyImported = true;
          lines.add(
            '${restores[i].title}：导入 ${outcome.importedCount}，'
            '跳过 ${outcome.skippedCount}',
          );
        }
      }
      lines.add(anyImported ? '恢复完成，请重启应用。' : '未导入任何数据，请重启应用。');

      if (overlay.visible) {
        overlay.hide();
      }
      Get.back();
      _showResultDialog(lines.join('\n'));
    } catch (e) {
      debugPrint('恢复应用数据出现错误：$e');
      if (overlay.visible) {
        overlay.hide();
      }
      Get.back();
      _showDialog('恢复失败，未完成的数据已回滚，请马上重启应用。');
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_restores.isEmpty) {
      return ConfirmCancelDialog(
        contentWidget: const Text('备份包里没有可恢复的数据。', style: AppTheme.boldRed),
        onConfirm: Get.back,
      );
    }

    return LoaderOverlay(
      child: ConfirmCancelDialog(
        title: '恢复',
        contentWidget: Column(
          mainAxisSize: MainAxisSize.min,
          children: _restores.map(_selectionTile).toList(),
        ),
        confirmText: '恢复',
        onConfirm: () => _restore(context),
        onCancel: Get.back,
      ),
    );
  }
}

class _Restore extends StatelessWidget {
  // ignore: unused_element
  const _Restore();

  @override
  Widget build(BuildContext context) => ListTile(
    title: const Text('恢复合并应用数据'),
    onTap: () async {
      if (!BackupData.isBackup && !RestoreData.isRestored) {
        if (await _requestStoragePermission()) {
          showToast('请选取应用备份数据');

          ExtractedBackupDir? backupDir;
          try {
            final List<int>? bytes;
            final String? nativePath;
            if (kIsWeb) {
              final file = await FilePicker.pickFile(
                dialogTitle: '霞岛EX 备份',
                type: FileType.custom,
                allowedExtensions: ['zip', 'json'],
              );
              bytes = file == null ? null : await file.readAsBytes();
              nativePath = null;
            } else {
              final file = await pickFileOsFirst(
                dialogTitle: 'xdnmb',
                type: FileType.custom,
                allowedExtensions: ['zip'],
              );
              bytes = file == null ? null : await file.readAsBytes();
              nativePath = file?.path;
            }
            if (bytes == null) {
              return;
            }

            // 先解码校验，包损坏只报告原因，不改动现有数据。
            var pkg = decodeBackupPackage(bytes);
            if (!kIsWeb && nativePath != null) {
              // 原生条目靠解压目录读取，旧包也一样。
              backupDir = await RestoreData.unzipBackupFile(nativePath);
              pkg = pkg.withExtractedDir(backupDir.path);
            }

            await Get.dialog(_RestoreDialog(pkg: pkg));
          } on BackupPackageException catch (e) {
            _showDialog(e.message);
          } catch (e) {
            debugPrint('选取和恢复应用备份数据出现错误：$e');
            _showDialog('读取备份包失败，未改动现有数据。');
          } finally {
            await backupDir?.dispose();
          }
        } else {
          showToast('没有存储权限无法恢复应用数据');
        }
      } else {
        showToast('请重启应用后再恢复应用数据');
      }
    },
  );
}

class BackupView extends StatelessWidget {
  /// 宽屏设置主从分栏中嵌入右侧时为 true，不显示返回按钮。
  final bool embedded;

  const BackupView({super.key, this.embedded = false});

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: embedded
        ? null
        : AppBar(
            automaticallyImplyLeading: !embedded,
            title: const Text('数据备份与恢复'),
          ),
    body: ResponsivePageBody(
      maxWidth: embedded ? double.infinity : 760.0,
      child: ListView(children: const [_Backup(), _Restore()]),
    ),
  );
}
