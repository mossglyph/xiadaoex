import 'dart:collection';

import 'package:flutter/foundation.dart';

import 'backup_json.dart';
import 'backup_package.dart';
import 'backup_web.dart' if (dart.library.io) 'backup_io.dart' as platform;

export 'backup_json.dart';
export 'backup_package.dart';

class ExtractedBackupDir {
  final String path;
  final Future<void> Function() _cleanup;

  const ExtractedBackupDir(this.path, this._cleanup);

  Future<void> dispose() => _cleanup();
}

/// 当前平台写出的编码：原生端原生格式加 JSON，网页端只有 JSON。
List<String> backupEncodings({bool isar = false}) => kIsWeb
    ? const [BackupEncoding.json]
    : [isar ? BackupEncoding.isar : BackupEncoding.hive, BackupEncoding.json];

/// 父项包含的子项：子项没有独立 BackupData，数据在父项的
/// JSON 段和原生文件里，清单里把子项一并列明，恢复时逐项勾选。
const Map<String, List<String>> backupSubItemIds = {
  BackupItemId.settings: [BackupItemId.feedId],
  BackupItemId.blacklist: [
    BackupItemId.forumBlacklist,
    BackupItemId.postBlacklist,
    BackupItemId.userBlacklist,
  ],
  BackupItemId.history: [
    BackupItemId.browseHistory,
    BackupItemId.postHistory,
    BackupItemId.replyHistory,
    BackupItemId.tags,
    BackupItemId.references,
  ],
};

/// 子项所属的父项，没有父项时返回 null。
String? backupParentItemId(String itemId) {
  for (final e in backupSubItemIds.entries) {
    if (e.value.contains(itemId)) return e.key;
  }
  return null;
}

/// 按勾选的备份项构建清单条目，父项和子项都列明编码；
/// JSON 条目名记在 files 里，子项指向父项的 JSON 文件。
List<BackupManifestItem> backupManifestItems(List<BackupData> list) => [
  for (final data in list) ...[
    BackupManifestItem(
      id: data.itemId,
      encodings: data.encodings,
      files: {
        if (data.encodings.contains(BackupEncoding.json))
          BackupEncoding.json: '${data.itemId}.json',
      },
    ),
    for (final subId in backupSubItemIds[data.itemId] ?? const <String>[])
      BackupManifestItem(
        id: subId,
        encodings: data.encodings,
        files: {
          if (data.encodings.contains(BackupEncoding.json))
            BackupEncoding.json: '${data.itemId}.json',
        },
      ),
  ],
];

/// 网页端统一 zip 备份：勾选的每项写 JSON 条目，附 manifest。
Future<List<int>> encodeJsonBackupPackage(
  List<BackupData> list,
  ValueSetter<int> setCompleteNum,
) async {
  final entries = <String, List<int>>{};
  for (var i = 0; i < list.length; i++) {
    setCompleteNum(i);
    final data = await list[i].jsonData();
    if (data != null) {
      entries['${list[i].itemId}.json'] = encodeJsonEntry(data);
    }
    list[i].progress = 1.0;
  }
  setCompleteNum(list.length);
  return encodeBackupPackage(
    entries,
    buildBackupManifest(backupManifestItems(list)),
  );
}

/// 把一项的 JSON 数据写进备份目录，条目名用 `<itemId>.json`。
/// 网页端没有备份目录，什么都不做，导出走 jsonData。
Future<void> writeBackupJsonFile(
  String dir,
  String itemId,
  Map<String, dynamic> data,
) => platform.writeBackupJsonFile(dir, itemId, data);

/// 测试夹具注入点：正常界面不传，测试时用内存存储代替真实数据，
/// 这样 jsonData 与 applyPackage 的往返不碰现有数据。
/// [apply] 收到的是校验规范化后的数据，具体形态见各 RestoreData。
class RestoreFixture {
  final Future<Object?> Function()? snapshot;
  final Future<RestoreOutcome> Function(Object? normalized) apply;
  final Future<void> Function(Object? snapshot)? rollback;

  const RestoreFixture({required this.apply, this.snapshot, this.rollback});
}

abstract class BackupRestoreBase {
  final ValueNotifier<double> _progressListenable = ValueNotifier(0.0);

  String get title;

  String? get subTitle => null;

  ValueListenable<double> get progressListenable => _progressListenable;

  double get progress => _progressListenable.value.clamp(0.0, 1.0);

  set progress(double progress) =>
      _progressListenable.value = progress.clamp(0.0, 1.0);

  BackupRestoreBase();
}

abstract class BackupData extends BackupRestoreBase {
  static bool isBackup = false;

  static Future<String> backupData(
    String saveDir,
    List<BackupData> list,
    ValueSetter<int> setCompleteNum,
  ) => platform.runNativeBackupData(saveDir, list, setCompleteNum);

  /// 备份项 id，见 BackupItemId；旧子类未覆写时为空字符串。
  String get itemId => '';

  /// 包内编码，默认沿用旧 Hive 文件；JSON 数据项在后续逐项覆写。
  List<String> get encodings => const [BackupEncoding.hive];

  /// JSON 编码的数据，默认没有；支持 JSON 的项覆写后返回记录。
  Future<Map<String, dynamic>?> jsonData() async => null;

  Future<void> backup(String dir);

  BackupData();
}

abstract class CommonRestoreOperator {
  const CommonRestoreOperator();

  Future<void> beforeRestore(String dir) async {}

  Future<void> afterRestore(String dir) async {}
}

abstract class RestoreData extends BackupRestoreBase {
  static bool isRestored = false;

  static Future<ExtractedBackupDir> unzipBackupFile(String backupFile) =>
      platform.unzipNativeBackupFile(backupFile);

  static Future<List<(RestoreData, Object)>> restoreData(
    String backupDir,
    List<RestoreData> list,
    ValueSetter<int> setCompleteNum,
  ) async {
    final operatorSet = HashSet.of(
      list
          .map((data) => data.commonOperator)
          .whereType<CommonRestoreOperator>(),
    );
    debugPrint('operator 数量：${operatorSet.length}');

    try {
      for (final operator in operatorSet) {
        await operator.beforeRestore(backupDir);
      }

      final errors = <(RestoreData, Object)>[];
      for (var i = 0; i < list.length; i++) {
        try {
          setCompleteNum(i);

          debugPrint('正在恢复 ${list[i].title}');
          await list[i].restore(backupDir);
        } catch (e) {
          debugPrint('恢复 ${list[i].title} 出现错误：$e');
          errors.add((list[i], e));
        }
      }
      setCompleteNum(list.length);

      return errors;
    } finally {
      isRestored = true;
      for (final operator in operatorSet) {
        await operator.afterRestore(backupDir);
      }
    }
  }

  CommonRestoreOperator? get commonOperator => null;

  /// 备份项 id，见 BackupItemId；旧子类未覆写时为空字符串。
  String get itemId => '';

  /// 导入前预检，默认只看包里有没有这一项、版本是否兼容；
  /// 需要数记录的项在后续逐项覆写。
  Future<RestorePreflight> preflight(
    BackupPackage pkg, {
    RestorePreflightContext? context,
  }) async {
    final reason = pkg.incompatibilityReason(itemId);
    final present = itemId.isNotEmpty && pkg.hasItem(itemId);
    return RestorePreflight(
      itemId: itemId,
      title: title,
      importableCount: present && reason == null ? 1 : 0,
      incompatibleReason: reason ?? (present ? null : '备份包里没有这一项数据。'),
    );
  }

  /// 按包导入，默认走旧 restore(dir) 路径，dir 从包的解压目录取；
  /// 支持 JSON 的项在后续逐项覆写，不再依赖解压目录。
  Future<RestoreOutcome> applyPackage(
    BackupPackage pkg, {
    RestorePreflightContext? context,
  }) async {
    final dir = pkg.extractedDir;
    if (dir == null) {
      return RestoreOutcome(itemId: itemId, failureReason: '这一项还不支持从备份包直接导入。');
    }
    await restore(dir);
    return RestoreOutcome(itemId: itemId, importedCount: 1);
  }

  /// 落盘前留底，默认不留；需要回滚的项覆写 snapshot 与 rollback。
  Future<Object?> snapshot() async => null;

  /// 失败时回滚到 snapshot 的状态，默认什么都不做。
  Future<void> rollback(Object? snapshot) async {}

  Future<bool> canRestore(String dir);

  Future<void> restore(String dir);

  RestoreData();
}
