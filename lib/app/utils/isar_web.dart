import 'package:hive_ce_flutter/hive_flutter.dart';

import '../data/models/hive.dart';
import '../data/models/tag.dart';
import 'backup.dart';

late Box<Map> webBrowseHistoryBox;
late Box<Map> webPostHistoryBox;
late Box<Map> webReplyHistoryBox;
late Box<Map> webReferencesBox;
late Box<Map> webTaggedPostsBox;

Future<void> initIsar([int? extraSizeMiB]) async {
  webBrowseHistoryBox = await Hive.openBox<Map>(HiveBoxName.webBrowseHistory);
  webPostHistoryBox = await Hive.openBox<Map>(HiveBoxName.webPostHistory);
  webReplyHistoryBox = await Hive.openBox<Map>(HiveBoxName.webReplyHistory);
  webReferencesBox = await Hive.openBox<Map>(HiveBoxName.webReferences);
  webTaggedPostsBox = await Hive.openBox<Map>(HiveBoxName.webTaggedPosts);
}

List<Map<String, dynamic>> _boxRecords(Box<Map> box) => [
      for (final raw in box.values) raw.cast<String, dynamic>(),
    ];

class IsarBackupData extends BackupData {
  final Map<String, dynamic> Function()? _data;

  @override
  String get title => '历史记录、标记及其他数据';

  @override
  String get itemId => BackupItemId.history;

  @override
  List<String> get encodings => backupEncodings(isar: true);

  IsarBackupData({Map<String, dynamic> Function()? data}) : _data = data;

  /// 从网页 Hive 盒导出 JSON，字段与原生端导出对齐，
  /// 标记定义从标记盒取。
  @override
  Future<Map<String, dynamic>> jsonData() async {
    if (_data != null) return _data();
    final tagsBox = await Hive.openBox<TagData>(HiveBoxName.tags);
    return {
      BackupItemId.browseHistory: _boxRecords(webBrowseHistoryBox),
      BackupItemId.postHistory: _boxRecords(webPostHistoryBox),
      BackupItemId.replyHistory: _boxRecords(webReplyHistoryBox),
      BackupItemId.tags: {
        'tags': [
          for (final tag in tagsBox.values)
            {
              'id': tag.id,
              'name': tag.name,
              'backgroundColorValue': tag.backgroundColorValue,
              'textColorValue': tag.textColorValue,
              'pinnedPosts': List<int>.of(tag.pinnedPosts),
            },
        ],
        'taggedPosts': _boxRecords(webTaggedPostsBox),
      },
      BackupItemId.references: _boxRecords(webReferencesBox),
    };
  }

  @override
  Future<void> backup(String dir) async {
    progress = 1.0;
  }
}

class IsarRestoreOperator implements CommonRestoreOperator {
  static Future<void> openIsar() async {}

  static Future<bool> backupIsarExist(String dir) async => false;

  static Future<void> openBackupIsar() async {}

  const IsarRestoreOperator();

  @override
  Future<void> beforeRestore(String dir) async {}

  @override
  Future<void> afterRestore(String dir) async {}
}

/// 网页端历史项来源：只认 JSON 段，只有原生格式时标不兼容。
({ValidatedRecords? data, String? error}) webHistorySource(
  BackupPackage pkg,
  String itemId,
  Map<String, dynamic>? Function(Map<String, dynamic>) validate,
) {
  final section = backupJsonSection(pkg,
      itemId: itemId,
      parentItemId: BackupItemId.history,
      sectionKey: itemId);
  if (section.present && !section.corrupt) {
    final data = validateRecordSection(section.section, validate);
    if (data != null) return (data: data, error: null);
    return (data: null, error: corruptBackupItemReason);
  }
  if (section.corrupt) {
    return (data: null, error: corruptBackupItemReason);
  }
  final hasNative =
      pkg.entryBytes(itemId, BackupEncoding.isar) != null ||
          pkg.entryBytes(BackupItemId.history, BackupEncoding.isar) != null ||
          pkg.entryBytes(itemId, BackupEncoding.hive) != null;
  return (
    data: null,
    error: hasNative ? nativeOnlyBackupItemReason : missingBackupItemReason
  );
}

RestorePreflight webHistoryPreflight(
  String itemId,
  String title,
  ({ValidatedRecords? data, String? error}) source,
) {
  return RestorePreflight(
    itemId: itemId,
    title: title,
    importableCount: source.data?.records.length ?? 0,
    skippedCount: source.data?.skipped ?? 0,
    incompatibleReason: source.error,
  );
}
