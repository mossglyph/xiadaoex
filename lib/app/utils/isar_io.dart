import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:isar_community/isar.dart';
import 'package:path/path.dart';

import '../data/models/isar_io/history.dart';
import '../data/models/isar_io/post.dart';
import '../data/models/isar_io/reference.dart';
import '../data/models/isar_io/reply.dart';
import '../data/models/isar_io/tagged_post.dart';
import '../data/services/tag_io.dart';
import 'backup.dart';
import 'directory.dart';
import 'file_io.dart';

/// 由于兼容原因，isar 数据库名字为`history`
const String _databaseName = 'history';

const String _databaseBackupName = '${_databaseName}_backup';

const List<CollectionSchema<dynamic>> _isarSchemas = [
  BrowseHistorySchema,
  PostDataSchema,
  ReplyDataSchema,
  ReferenceDataSchema,
  TaggedPostSchema,
];

/// [Isar] 实例只能同时存在一个
late Isar isar;

String _isarDatabaseFilePath() =>
    join(databaseDirectory, '$_databaseName.isar');

File _isarDatabaseFile() => File(_isarDatabaseFilePath());

String _isarDatabaseBackupFilePath() =>
    join(databaseDirectory, '$_databaseBackupName.isar');

File _isarDatabaseBackupFile() => File(_isarDatabaseBackupFilePath());

File _isarDatabaseBackupLockFile() =>
    File(join(databaseDirectory, '$_databaseBackupName.isar.lock'));

String _isarDatabaseBackupFilePathInDir(String dir) =>
    join(dir, '$_databaseBackupName.isar');

File _isarDatabaseBackupFileInDir(String dir) =>
    File(_isarDatabaseBackupFilePathInDir(dir));

/// 注意 iOS 设备可能内存不足
Future<Isar> _openIsar(String name, [int? extraSizeMiB]) async {
  final file = File(join(databaseDirectory, '$name.isar'));
  // 默认 256MB 大小，保留至少 100MB 左右的空间
  final maxSizeMiB = await file.exists()
      ? ((await file.length() / (1024 * 1024)).floor() + 100)
      : 256;

  return Isar.open(_isarSchemas,
      directory: databaseDirectory,
      name: name,
      maxSizeMiB: max(maxSizeMiB + (extraSizeMiB ?? 0), 256),
      inspector: false);
}

Future<void> initIsar([int? extraSizeMiB]) async =>
    isar = await _openIsar(_databaseName, extraSizeMiB);


// ---------------------------------------------------------------------------
// Isar 记录与 JSON 记录互转，字段与网页端 isar_web 模型 toMap 对齐。
// ---------------------------------------------------------------------------

Map<String, dynamic> browseHistoryToRecord(BrowseHistory history) => {
      'id': history.id,
      'forumId': history.forumId,
      'replyCount': history.replyCount,
      'postTime': history.postTime.millisecondsSinceEpoch,
      'userHash': history.userHash,
      'name': history.name,
      'title': history.title,
      'content': history.content,
      'isSage': history.isSage,
      'isAdmin': history.isAdmin,
      'isHidden': history.isHidden,
      'browseTime': history.browseTime.millisecondsSinceEpoch,
      'browsePage': history.browsePage,
      'browsePostId': history.browsePostId,
      'onlyPoBrowsePage': history.onlyPoBrowsePage,
      'onlyPoBrowsePostId': history.onlyPoBrowsePostId,
      'hasImage': history.hasImage,
    };

BrowseHistory browseHistoryFromRecord(Map<String, dynamic> record) =>
    BrowseHistory(
      id: record['id'] as int,
      forumId: record['forumId'] as int,
      replyCount: record['replyCount'] as int,
      postTime: DateTime.fromMillisecondsSinceEpoch(record['postTime'] as int,
          isUtc: true),
      userHash: record['userHash'] as String,
      name: record['name'] as String? ?? '',
      title: record['title'] as String? ?? '',
      content: record['content'] as String? ?? '',
      isSage: record['isSage'] as bool? ?? false,
      isAdmin: record['isAdmin'] as bool? ?? false,
      isHidden: record['isHidden'] as bool? ?? false,
      browseTime: DateTime.fromMillisecondsSinceEpoch(
          record['browseTime'] as int,
          isUtc: true),
      browsePage: record['browsePage'] as int?,
      browsePostId: record['browsePostId'] as int?,
      onlyPoBrowsePage: record['onlyPoBrowsePage'] as int?,
      onlyPoBrowsePostId: record['onlyPoBrowsePostId'] as int?,
      hasImage: record['hasImage'] as bool? ?? false,
    );

Map<String, dynamic> postDataToRecord(PostData post) => {
      'id': post.id,
      'postId': post.postId,
      'forumId': post.forumId,
      'postTime': post.postTime.millisecondsSinceEpoch,
      'userHash': post.userHash,
      'name': post.name,
      'title': post.title,
      'content': post.content,
      'isAdmin': post.isAdmin,
      'hasImage': post.hasImage,
    };

/// [preserveId] 为 true 时保留记录 id（回滚恢复用），
/// 导入新记录时不保留，交给 Isar 自增分配。
PostData postDataFromRecord(Map<String, dynamic> record,
    {bool preserveId = false}) {
  final post = PostData(
    postId: record['postId'] as int?,
    forumId: record['forumId'] as int,
    postTime: DateTime.fromMillisecondsSinceEpoch(record['postTime'] as int,
        isUtc: true),
    userHash: record['userHash'] as String,
    name: record['name'] as String?,
    title: record['title'] as String?,
    content: record['content'] as String? ?? '',
    isAdmin: record['isAdmin'] as bool? ?? false,
    hasImage: record['hasImage'] as bool? ?? false,
  );
  if (preserveId) post.id = record['id'] as int;
  return post;
}

Map<String, dynamic> replyDataToRecord(ReplyData reply) => {
      'id': reply.id,
      'mainPostId': reply.mainPostId,
      'postId': reply.postId,
      'forumId': reply.forumId,
      'postTime': reply.postTime.millisecondsSinceEpoch,
      'userHash': reply.userHash,
      'name': reply.name,
      'title': reply.title,
      'content': reply.content,
      'isAdmin': reply.isAdmin,
      'page': reply.page,
      'hasImage': reply.hasImage,
    };

ReplyData replyDataFromRecord(Map<String, dynamic> record,
    {bool preserveId = false}) {
  final reply = ReplyData(
    mainPostId: record['mainPostId'] as int,
    postId: record['postId'] as int?,
    forumId: record['forumId'] as int,
    postTime: DateTime.fromMillisecondsSinceEpoch(record['postTime'] as int,
        isUtc: true),
    userHash: record['userHash'] as String,
    name: record['name'] as String?,
    title: record['title'] as String?,
    content: record['content'] as String? ?? '',
    isAdmin: record['isAdmin'] as bool? ?? false,
    page: record['page'] as int?,
    hasImage: record['hasImage'] as bool? ?? false,
  );
  if (preserveId) reply.id = record['id'] as int;
  return reply;
}

Map<String, dynamic> taggedPostToRecord(TaggedPost post) => {
      'id': post.id,
      'forumId': post.forumId,
      'postTime': post.postTime.millisecondsSinceEpoch,
      'userHash': post.userHash,
      'name': post.name,
      'title': post.title,
      'content': post.content,
      'isAdmin': post.isAdmin,
      'hasImage': post.hasImage,
      'taggedTime': post.taggedTime.millisecondsSinceEpoch,
      'tags': List<int>.of(post.tags),
    };

TaggedPost taggedPostFromRecord(Map<String, dynamic> record) => TaggedPost(
      id: record['id'] as int,
      forumId: record['forumId'] as int?,
      postTime: DateTime.fromMillisecondsSinceEpoch(record['postTime'] as int,
          isUtc: true),
      userHash: record['userHash'] as String,
      name: record['name'] as String? ?? '',
      title: record['title'] as String? ?? '',
      content: record['content'] as String? ?? '',
      isAdmin: record['isAdmin'] as bool? ?? false,
      hasImage: record['hasImage'] as bool? ?? false,
      taggedTime: DateTime.fromMillisecondsSinceEpoch(
          record['taggedTime'] as int,
          isUtc: true),
      tags: List<int>.of((record['tags'] as List).cast<int>()),
    );

Map<String, dynamic> referenceDataToRecord(ReferenceData reference) => {
      'id': reference.id,
      'postTime': reference.postTime?.millisecondsSinceEpoch,
      'mainPostId': reference.mainPostId,
      'accuratePage': reference.accuratePage,
      'fuzzyPage': reference.fuzzyPage,
    };

ReferenceData referenceDataFromRecord(Map<String, dynamic> record) =>
    ReferenceData(
      id: record['id'] as int,
      postTime: record['postTime'] == null
          ? null
          : DateTime.fromMillisecondsSinceEpoch(record['postTime'] as int,
              isUtc: true),
      mainPostId: record['mainPostId'] as int?,
      accuratePage: record['accuratePage'] as int?,
      fuzzyPage: record['fuzzyPage'] as int?,
    );

class IsarBackupData extends BackupData {
  final Map<String, dynamic> Function()? _data;

  @override
  String get title => '历史记录、标签及其他数据';

  @override
  String get itemId => BackupItemId.history;

  @override
  List<String> get encodings => backupEncodings(isar: true);

  IsarBackupData({Map<String, dynamic> Function()? data}) : _data = data;

  /// 从 Isar 集合导出 JSON，标签定义从标签 Hive 盒取，
  /// 字段与网页端 isar_web 模型 toMap 对齐。
  @override
  Future<Map<String, dynamic>> jsonData() async {
    if (_data != null) return _data();
    return {
      BackupItemId.browseHistory: [
        for (final history in await isar.browseHistorys.where().findAll())
          browseHistoryToRecord(history),
      ],
      BackupItemId.postHistory: [
        for (final post in await isar.postDatas.where().findAll())
          postDataToRecord(post),
      ],
      BackupItemId.replyHistory: [
        for (final reply in await isar.replyDatas.where().findAll())
          replyDataToRecord(reply),
      ],
      BackupItemId.tags: {
        'tags': [
          for (final tag in TagService.to.allTagsData)
            {
              'id': tag.id,
              'name': tag.name,
              'backgroundColorValue': tag.backgroundColorValue,
              'textColorValue': tag.textColorValue,
              'pinnedPosts': List<int>.of(tag.pinnedPosts),
            },
        ],
        'taggedPosts': [
          for (final post in await isar.taggedPosts.where().findAll())
            taggedPostToRecord(post),
        ],
      },
      BackupItemId.references: [
        for (final reference in await isar.referenceDatas.where().findAll())
          referenceDataToRecord(reference),
      ],
    };
  }

  @override
  Future<void> backup(String dir) async {
    await writeBackupJsonFile(dir, itemId, await jsonData());
    // 要同时备份标签的 hive 数据
    await TagBackupRestore.backupHiveTagData(dir);
    progress = 0.5;

    if (!await isar.close()) {
      debugPrint('未能成功关闭 isar 数据库');
    }

    final isarFile = _isarDatabaseFile();
    await isarFile.copy(_isarDatabaseBackupFilePathInDir(dir));
    progress = 1.0;
  }
}

class IsarRestoreOperator implements CommonRestoreOperator {
  static late Isar backupIsar;

  static int? _backupFileSizeMib;

  static bool _backupIsarIsOpen = false;

  static Future<void> openIsar() async {
    if (!isar.isOpen) {
      await _closeBackupIsar();

      if (_backupFileSizeMib == null) {
        final backupFile = _isarDatabaseBackupFile();
        if (await backupFile.exists()) {
          _backupFileSizeMib =
              (await backupFile.length() / (1024 * 1024)).floor();
        } else {
          throw 'Isar 数据库备份文件不存在';
        }
      }

      await initIsar(_backupFileSizeMib);
    }
  }

  static Future<void> _closeIsar() async {
    if (isar.isOpen && !await isar.close()) {
      throw '未能成功关闭 Isar 数据库';
    }
  }

  static Future<bool> backupIsarExist(String dir) =>
      _isarDatabaseBackupFileInDir(dir).exists();

  static Future<void> openBackupIsar() async {
    if (!_backupIsarIsOpen) {
      await _closeIsar();
      backupIsar = await _openIsar(_databaseBackupName);
      _backupIsarIsOpen = true;
    }
  }

  static Future<void> _closeBackupIsar() async {
    if (_backupIsarIsOpen && !await backupIsar.close()) {
      throw '未能成功关闭 Isar 备份数据库';
    }
    _backupIsarIsOpen = false;
  }

  static final Expando<Future<({Map<String, int>? counts, String? error})>>
      _probeCache = Expando();

  /// 预检旧 Isar 文件：打开备份数据库读各集合计数，
  /// 结构不兼容或文件损坏时返回错误，只标相关项不兼容。
  /// 同一个包只探一次，结果缓存；探完恢复主数据库打开状态。
  static Future<({Map<String, int>? counts, String? error})>
      probeBackupCounts(BackupPackage pkg) {
    return _probeCache[pkg] ??= _probeBackupCounts(pkg);
  }

  static Future<({Map<String, int>? counts, String? error})>
      _probeBackupCounts(BackupPackage pkg) async {
    final bytes =
        pkg.entryBytes(BackupItemId.history, BackupEncoding.isar) ??
            pkg.entryBytes(BackupItemId.browseHistory, BackupEncoding.isar);
    if (bytes == null) {
      return (counts: null, error: missingBackupItemReason);
    }
    var mainWasOpen = false;
    try {
      mainWasOpen = isar.isOpen;
    } catch (_) {
      mainWasOpen = false;
    }
    try {
      await _isarDatabaseBackupFile().deleteIfExist();
      await _isarDatabaseBackupLockFile().deleteIfExist();
      await _isarDatabaseBackupFile().writeAsBytes(bytes);
      _backupFileSizeMib = (bytes.length / (1024 * 1024)).floor();
      await openBackupIsar();
      final counts = <String, int>{
        BackupItemId.browseHistory: await backupIsar.browseHistorys.count(),
        BackupItemId.postHistory: await backupIsar.postDatas.count(),
        BackupItemId.replyHistory: await backupIsar.replyDatas.count(),
        BackupItemId.tags: await backupIsar.taggedPosts.count(),
        BackupItemId.references: await backupIsar.referenceDatas.count(),
      };
      await _closeBackupIsar();
      await _isarDatabaseBackupFile().deleteIfExist();
      await _isarDatabaseBackupLockFile().deleteIfExist();
      if (mainWasOpen) await openIsar();
      return (counts: counts, error: null);
    } catch (_) {
      try {
        await _closeBackupIsar();
      } catch (_) {}
      try {
        await _isarDatabaseBackupFile().deleteIfExist();
        await _isarDatabaseBackupLockFile().deleteIfExist();
        if (mainWasOpen && !isar.isOpen) await openIsar();
      } catch (_) {}
      return (counts: null, error: corruptBackupItemReason);
    }
  }

  /// 把包里的 Isar 条目写到备份数据库位置，供没有解压目录时导入。
  static Future<bool> writeBackupIsarFromPackage(BackupPackage pkg) async {
    final bytes =
        pkg.entryBytes(BackupItemId.history, BackupEncoding.isar) ??
            pkg.entryBytes(BackupItemId.browseHistory, BackupEncoding.isar);
    if (bytes == null) return false;
    await _isarDatabaseBackupFile().deleteIfExist();
    await _isarDatabaseBackupLockFile().deleteIfExist();
    await _isarDatabaseBackupFile().writeAsBytes(bytes);
    _backupFileSizeMib = (bytes.length / (1024 * 1024)).floor();
    return true;
  }

  static Future<void> deleteBackupIsarFile() async {
    await _closeBackupIsar();
    await _isarDatabaseBackupFile().deleteIfExist();
    await _isarDatabaseBackupLockFile().deleteIfExist();
  }

  const IsarRestoreOperator();

  @override
  Future<void> beforeRestore(String dir) async {
    await _isarDatabaseBackupFile().deleteIfExist();
    await _isarDatabaseBackupLockFile().deleteIfExist();

    await _isarDatabaseBackupFileInDir(dir).copy(_isarDatabaseBackupFilePath());
    final backupFile = _isarDatabaseBackupFile();
    _backupFileSizeMib =
        (await backupFile.length() / (1024 * 1024)).floor();
  }

  @override
  Future<void> afterRestore(String dir) async {
    await _isarDatabaseBackupFile().deleteIfExist();
    await _isarDatabaseBackupLockFile().deleteIfExist();
  }
}

/// 历史项来源：原生端优先旧 Isar 文件（预检先探结构计数），
/// 探不通或没有时用 JSON 段；JSON 损坏且 Isar 可用时用 Isar。
/// 历史、标签、引用共用的来源判断，。
Future<
    ({
      ValidatedRecords? data,
      Map<String, int>? isarCounts,
      String? error,
      String? note
    })> historySourceForItem(
  BackupPackage pkg,
  String itemId,
  Map<String, dynamic>? Function(Map<String, dynamic>) validate,
) async {
  final section = backupJsonSection(pkg,
      itemId: itemId,
      parentItemId: BackupItemId.history,
      sectionKey: itemId);
  ValidatedRecords? jsonData;
  if (section.present && !section.corrupt) {
    jsonData = validateRecordSection(section.section, validate);
  }
  final hasIsar =
      pkg.entryBytes(itemId, BackupEncoding.isar) != null ||
          pkg.entryBytes(BackupItemId.history, BackupEncoding.isar) != null;
  if (hasIsar) {
    final probe = await IsarRestoreOperator.probeBackupCounts(pkg);
    if (probe.counts != null) {
      return (
        data: null,
        isarCounts: probe.counts,
        error: null,
        note: section.corrupt ? 'JSON 数据损坏，已改用原生格式数据。' : null
      );
    }
    if (jsonData != null) {
      return (
        data: jsonData,
        isarCounts: null,
        error: null,
        note: '原生格式数据损坏，已改用 JSON 数据。'
      );
    }
    return (data: null, isarCounts: null, error: probe.error, note: null);
  }
  if (jsonData != null) {
    return (data: jsonData, isarCounts: null, error: null, note: null);
  }
  return (
    data: null,
    isarCounts: null,
    error: section.present ? corruptBackupItemReason : missingBackupItemReason,
    note: null
  );
}

RestorePreflight historyPreflightForItem(
  String itemId,
  String title,
  ({
    ValidatedRecords? data,
    Map<String, int>? isarCounts,
    String? error,
    String? note
  }) source,
) {
  return RestorePreflight(
    itemId: itemId,
    title: title,
    importableCount:
        source.data?.records.length ?? source.isarCounts?[itemId] ?? 0,
    skippedCount: source.data?.skipped ?? 0,
    incompatibleReason: source.error,
    note: source.note,
  );
}

/// 走旧 Isar 文件导入：有解压目录时经 operator 复制，
/// 没有时直接把包条目写到备份数据库位置。
Future<void> applyIsarHistoryItem(
    BackupPackage pkg, Future<void> Function(String dir) restore) async {
  final dir = pkg.extractedDir;
  const operator = IsarRestoreOperator();
  if (dir != null) {
    await operator.beforeRestore(dir);
    try {
      await restore(dir);
    } finally {
      await operator.afterRestore(dir);
    }
  } else {
    if (!await IsarRestoreOperator.writeBackupIsarFromPackage(pkg)) {
      throw StateError(missingBackupItemReason);
    }
    try {
      await restore('');
    } finally {
      await IsarRestoreOperator.deleteBackupIsarFile();
    }
  }
}

