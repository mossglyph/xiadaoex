import 'dart:collection';

import 'package:flutter/foundation.dart';
import 'package:get/get.dart';
import 'package:hive_ce/hive.dart';

import '../../utils/backup.dart';
import '../../widgets/listenable.dart';
import '../models/forum.dart';
import '../models/hive.dart';

class BlacklistService extends GetxService {
  static final BlacklistService to = Get.find<BlacklistService>();

  late final Box<BlockForumData> _forumBlacklistBox;

  late final Box<int> _postBlacklistBox;

  late final Box<String> _userBlacklistBox;

  late final HashSet<BlockForumData> _forumBlacklist;

  late final HashSet<int> _postBlacklist;

  late final HashSet<String> _userBlacklist;

  final Notifier forumBlacklistNotifier = Notifier();

  final Notifier postAndUserBlacklistNotifier = Notifier();

  final RxBool isReady = false.obs;

  int get forumBlacklistLength => _forumBlacklistBox.length;

  bool hasForum({required int forumId, required int timelineId}) =>
      _forumBlacklist
          .contains(BlockForumData(forumId: forumId, timelineId: timelineId));

  Future<void> clearForumBlacklist() async {
    await _forumBlacklistBox.clear();
    _forumBlacklist.clear();
    forumBlacklistNotifier.notify();
  }

  BlockForumData? blockedForum(int index) => _forumBlacklistBox.getAt(index);

  Future<void> blockForum(
      {required int forumId, required int timelineId}) async {
    final forum = BlockForumData(forumId: forumId, timelineId: timelineId);
    if (!_forumBlacklist.contains(forum)) {
      await _forumBlacklistBox.add(forum);
      _forumBlacklist.add(forum);
      forumBlacklistNotifier.notify();
    }
  }

  Future<void> unblockForum(BlockForumData forum) async {
    if (_forumBlacklist.contains(forum)) {
      await forum.delete();
      _forumBlacklist.remove(forum);
      forumBlacklistNotifier.notify();
    }
  }

  int get postBlacklistLength => _postBlacklistBox.length;

  bool hasPost(int postId) => _postBlacklist.contains(postId);

  Future<void> clearPostBlacklist() async {
    await _postBlacklistBox.clear();
    _postBlacklist.clear();
    postAndUserBlacklistNotifier.notify();
  }

  int? blockedPost(int index) => _postBlacklistBox.getAt(index);

  Future<void> blockPost(int postId) async {
    if (!hasPost(postId)) {
      await _postBlacklistBox.put(postId, postId);
      _postBlacklist.add(postId);
      postAndUserBlacklistNotifier.notify();
    }
  }

  Future<void> unblockPost(int postId) async {
    if (hasPost(postId)) {
      await _postBlacklistBox.delete(postId);
      _postBlacklist.remove(postId);
      postAndUserBlacklistNotifier.notify();
    }
  }

  int get userBlacklistLength => _userBlacklistBox.length;

  bool hasUser(String userHash) => _userBlacklist.contains(userHash);

  Future<void> clearUserBlacklist() async {
    await _userBlacklistBox.clear();
    _userBlacklist.clear();
    postAndUserBlacklistNotifier.notify();
  }

  String? blockedUser(int index) => _userBlacklistBox.getAt(index);

  Future<void> blockUser(String userHash) async {
    if (!hasUser(userHash)) {
      await _userBlacklistBox.put(userHash, userHash);
      _userBlacklist.add(userHash);
      postAndUserBlacklistNotifier.notify();
    }
  }

  Future<void> unblockUser(String userHash) async {
    if (hasUser(userHash)) {
      await _userBlacklistBox.delete(userHash);
      _userBlacklist.remove(userHash);
      postAndUserBlacklistNotifier.notify();
    }
  }

  @override
  void onInit() async {
    super.onInit();

    _forumBlacklistBox =
        await Hive.openBox<BlockForumData>(HiveBoxName.forumBlacklist);
    _postBlacklistBox = await Hive.openBox<int>(HiveBoxName.postBlacklist);
    _userBlacklistBox = await Hive.openBox<String>(HiveBoxName.userBlacklist);

    _forumBlacklist = HashSet.of(_forumBlacklistBox.values);
    _postBlacklist = HashSet.of(_postBlacklistBox.values);
    _userBlacklist = HashSet.of(_userBlacklistBox.values);

    isReady.value = true;
    debugPrint('读取黑名单列表成功');
  }

  @override
  void onClose() async {
    forumBlacklistNotifier.dispose();
    postAndUserBlacklistNotifier.dispose();
    await _forumBlacklistBox.close();
    await _postBlacklistBox.close();
    await _userBlacklistBox.close();
    isReady.value = false;

    super.onClose();
  }
}


/// 从包里取黑名单某一段：优先 JSON，损坏或没有时回退旧 Hive 条目。
Future<({Object? section, String? error, String? note})> _blacklistSection(
  BackupPackage pkg,
  String itemId,
  String boxName,
  Future<List<dynamic>> Function(String dir) readHive,
) async {
  final section = backupJsonSection(pkg,
      itemId: itemId,
      parentItemId: BackupItemId.blacklist,
      sectionKey: itemId);
  String? note;
  if (section.present && !section.corrupt) {
    return (section: section.section, error: null, note: null);
  }
  if (section.corrupt) {
    note = 'JSON 数据损坏，已改用原生格式数据。';
  }
  if (pkg.entryBytes(itemId, BackupEncoding.hive) == null) {
    return (
      section: null,
      error: section.corrupt ? corruptBackupItemReason : missingBackupItemReason,
      note: null
    );
  }
  if (kIsWeb) {
    return (section: null, error: nativeOnlyBackupItemReason, note: null);
  }
  final dir = pkg.extractedDir;
  if (dir == null) {
    return (section: null, error: '备份包还没有解压，无法读取原生格式数据。', note: null);
  }
  try {
    return (section: await readHive(dir), error: null, note: note);
  } catch (_) {
    return (section: null, error: corruptBackupItemReason, note: null);
  }
}

Future<List<dynamic>> _readBlacklistHiveBox<T>(
    String dir, String boxName, Object? Function(T value) convert) async {
  final box = await Hive.openBox<T>(hiveBackupName(boxName), path: dir);
  try {
    return box.values.map(convert).toList();
  } finally {
    await box.close();
    await deleteHiveBackupLockFileInDir(dir, boxName);
  }
}

class BlacklistBackupData extends BackupData {
  final Map<String, dynamic> Function()? _data;

  @override
  String get title => '黑名单';

  @override
  String get itemId => BackupItemId.blacklist;

  @override
  List<String> get encodings => backupEncodings();

  BlacklistBackupData({Map<String, dynamic> Function()? data}) : _data = data;

  @override
  Future<Map<String, dynamic>> jsonData() async {
    if (_data != null) return _data();
    final blacklist = BlacklistService.to;
    return {
      BackupItemId.forumBlacklist: [
        for (final forum in blacklist._forumBlacklistBox.values)
          {'forumId': forum.forumId, 'timelineId': forum.timelineId},
      ],
      BackupItemId.postBlacklist: blacklist._postBlacklistBox.values.toList(),
      BackupItemId.userBlacklist: blacklist._userBlacklistBox.values.toList(),
    };
  }

  @override
  Future<void> backup(String dir) async {
    await writeBackupJsonFile(dir, itemId, await jsonData());
    if (kIsWeb) {
      progress = 1.0;
      return;
    }
    final blacklist = BlacklistService.to;
    await blacklist._forumBlacklistBox.close();
    await blacklist._postBlacklistBox.close();
    await blacklist._userBlacklistBox.close();

    await copyHiveFileToBackupDir(dir, HiveBoxName.forumBlacklist);
    progress = 1.0 / 3.0;
    await copyHiveFileToBackupDir(dir, HiveBoxName.postBlacklist);
    progress = 2.0 / 3.0;
    await copyHiveFileToBackupDir(dir, HiveBoxName.userBlacklist);
    progress = 1.0;
  }
}

class ForumBlacklistRestoreData extends RestoreData {
  final RestoreFixture? _fixture;

  @override
  String get title => '时间线里的版块黑名单';

  @override
  String get itemId => BackupItemId.forumBlacklist;

  ForumBlacklistRestoreData({RestoreFixture? fixture}) : _fixture = fixture;

  Future<({ValidatedRecords? data, String? error, String? note})> _source(
      BackupPackage pkg) async {
    final result = await _blacklistSection(
      pkg,
      itemId,
      HiveBoxName.forumBlacklist,
      (dir) => _readBlacklistHiveBox<BlockForumData>(
          dir,
          HiveBoxName.forumBlacklist,
          (forum) =>
              {'forumId': forum.forumId, 'timelineId': forum.timelineId}),
    );
    if (result.section == null) {
      return (data: null, error: result.error, note: null);
    }
    final data =
        validateRecordSection(result.section, validateForumBlacklistRecord);
    if (data == null) {
      return (data: null, error: corruptBackupItemReason, note: null);
    }
    return (data: data, error: null, note: result.note);
  }

  @override
  Future<RestorePreflight> preflight(BackupPackage pkg,
      {RestorePreflightContext? context}) async {
    final reason = pkg.incompatibilityReason(itemId) ??
        pkg.incompatibilityReason(BackupItemId.blacklist);
    if (reason != null) {
      return RestorePreflight(
          itemId: itemId, title: title, incompatibleReason: reason);
    }
    final source = await _source(pkg);
    return RestorePreflight(
      itemId: itemId,
      title: title,
      importableCount: source.data?.records.length ?? 0,
      skippedCount: source.data?.skipped ?? 0,
      incompatibleReason: source.error,
      note: source.note,
    );
  }

  Future<RestoreOutcome> _apply(ValidatedRecords data) async {
    if (_fixture != null) return _fixture.apply(data.records);
    final blacklist = BlacklistService.to;
    var added = 0;
    var skipped = data.skipped;
    final toAdd = <BlockForumData>[];
    for (final record in data.records) {
      final forum = BlockForumData(
          forumId: record['forumId'] as int,
          timelineId: record['timelineId'] as int);
      if (blacklist._forumBlacklist.contains(forum) ||
          toAdd.contains(forum)) {
        skipped++;
      } else {
        toAdd.add(forum);
        added++;
      }
    }
    await blacklist._forumBlacklistBox.addAll(toAdd);
    blacklist._forumBlacklist.addAll(toAdd);
    blacklist.forumBlacklistNotifier.notify();
    progress = 1.0;
    return RestoreOutcome(
        itemId: itemId, importedCount: added, skippedCount: skipped);
  }

  @override
  Future<RestoreOutcome> applyPackage(BackupPackage pkg,
      {RestorePreflightContext? context}) async {
    final source = await _source(pkg);
    if (source.data == null) {
      return RestoreOutcome(itemId: itemId, failureReason: source.error);
    }
    return _apply(source.data!);
  }

  @override
  Future<Object?> snapshot() async {
    if (_fixture != null) return _fixture.snapshot?.call();
    return {
      for (final e in BlacklistService.to._forumBlacklistBox.toMap().entries)
        e.key: e.value.copy(),
    };
  }

  @override
  Future<void> rollback(Object? snapshot) async {
    if (_fixture != null) {
      await _fixture.rollback?.call(snapshot);
      return;
    }
    if (snapshot is Map<dynamic, BlockForumData>) {
      final blacklist = BlacklistService.to;
      await blacklist._forumBlacklistBox.clear();
      await blacklist._forumBlacklistBox.putAll(snapshot);
      blacklist._forumBlacklist
        ..clear()
        ..addAll(snapshot.values);
      blacklist.forumBlacklistNotifier.notify();
    }
  }

  @override
  Future<bool> canRestore(String dir) =>
      hiveBackupFileInDir(dir, HiveBoxName.forumBlacklist).exists();

  @override
  Future<void> restore(String dir) async {
    final records = await _readBlacklistHiveBox<BlockForumData>(
        dir,
        HiveBoxName.forumBlacklist,
        (forum) => {'forumId': forum.forumId, 'timelineId': forum.timelineId});
    final data = validateRecordSection(records, validateForumBlacklistRecord);
    if (data != null) await _apply(data);
  }
}

class PostBlacklistRestoreData extends RestoreData {
  final RestoreFixture? _fixture;

  @override
  String get title => '串号黑名单';

  @override
  String get itemId => BackupItemId.postBlacklist;

  PostBlacklistRestoreData({RestoreFixture? fixture}) : _fixture = fixture;

  Future<({List<int>? records, int skipped, String? error, String? note})>
      _source(BackupPackage pkg) async {
    final result = await _blacklistSection(
      pkg,
      itemId,
      HiveBoxName.postBlacklist,
      (dir) => _readBlacklistHiveBox<int>(
          dir, HiveBoxName.postBlacklist, (postId) => postId),
    );
    if (result.section == null) {
      return (records: null, skipped: 0, error: result.error, note: null);
    }
    final data =
        validateScalarSection(result.section, validatePostBlacklistRecord);
    if (data == null) {
      return (
        records: null,
        skipped: 0,
        error: corruptBackupItemReason,
        note: null
      );
    }
    return (
      records: data.records,
      skipped: data.skipped,
      error: null,
      note: result.note
    );
  }

  @override
  Future<RestorePreflight> preflight(BackupPackage pkg,
      {RestorePreflightContext? context}) async {
    final reason = pkg.incompatibilityReason(itemId) ??
        pkg.incompatibilityReason(BackupItemId.blacklist);
    if (reason != null) {
      return RestorePreflight(
          itemId: itemId, title: title, incompatibleReason: reason);
    }
    final source = await _source(pkg);
    return RestorePreflight(
      itemId: itemId,
      title: title,
      importableCount: source.records?.length ?? 0,
      skippedCount: source.skipped,
      incompatibleReason: source.error,
      note: source.note,
    );
  }

  Future<RestoreOutcome> _apply(List<int> records, int skipped) async {
    if (_fixture != null) return _fixture.apply(records);
    final blacklist = BlacklistService.to;
    final toAdd = <int, int>{};
    for (final postId in records) {
      if (blacklist._postBlacklist.contains(postId) ||
          toAdd.containsKey(postId)) {
        skipped++;
      } else {
        toAdd[postId] = postId;
      }
    }
    await blacklist._postBlacklistBox.putAll(toAdd);
    blacklist._postBlacklist.addAll(toAdd.keys);
    blacklist.postAndUserBlacklistNotifier.notify();
    progress = 1.0;
    return RestoreOutcome(
        itemId: itemId, importedCount: toAdd.length, skippedCount: skipped);
  }

  @override
  Future<RestoreOutcome> applyPackage(BackupPackage pkg,
      {RestorePreflightContext? context}) async {
    final source = await _source(pkg);
    if (source.records == null) {
      return RestoreOutcome(itemId: itemId, failureReason: source.error);
    }
    return _apply(source.records!, source.skipped);
  }

  @override
  Future<Object?> snapshot() async {
    if (_fixture != null) return _fixture.snapshot?.call();
    return Map<dynamic, int>.of(BlacklistService.to._postBlacklistBox.toMap());
  }

  @override
  Future<void> rollback(Object? snapshot) async {
    if (_fixture != null) {
      await _fixture.rollback?.call(snapshot);
      return;
    }
    if (snapshot is Map<dynamic, int>) {
      final blacklist = BlacklistService.to;
      await blacklist._postBlacklistBox.clear();
      await blacklist._postBlacklistBox.putAll(snapshot);
      blacklist._postBlacklist
        ..clear()
        ..addAll(snapshot.values);
      blacklist.postAndUserBlacklistNotifier.notify();
    }
  }

  @override
  Future<bool> canRestore(String dir) =>
      hiveBackupFileInDir(dir, HiveBoxName.postBlacklist).exists();

  @override
  Future<void> restore(String dir) async {
    final records = await _readBlacklistHiveBox<int>(
        dir, HiveBoxName.postBlacklist, (postId) => postId);
    final data = validateScalarSection(records, validatePostBlacklistRecord);
    if (data != null) await _apply(data.records, data.skipped);
  }
}

class UserBlacklistRestoreData extends RestoreData {
  final RestoreFixture? _fixture;

  @override
  String get title => '饼干黑名单';

  @override
  String get itemId => BackupItemId.userBlacklist;

  UserBlacklistRestoreData({RestoreFixture? fixture}) : _fixture = fixture;

  Future<({List<String>? records, int skipped, String? error, String? note})>
      _source(BackupPackage pkg) async {
    final result = await _blacklistSection(
      pkg,
      itemId,
      HiveBoxName.userBlacklist,
      (dir) => _readBlacklistHiveBox<String>(
          dir, HiveBoxName.userBlacklist, (userHash) => userHash),
    );
    if (result.section == null) {
      return (records: null, skipped: 0, error: result.error, note: null);
    }
    final data =
        validateScalarSection(result.section, validateUserBlacklistRecord);
    if (data == null) {
      return (
        records: null,
        skipped: 0,
        error: corruptBackupItemReason,
        note: null
      );
    }
    return (
      records: data.records,
      skipped: data.skipped,
      error: null,
      note: result.note
    );
  }

  @override
  Future<RestorePreflight> preflight(BackupPackage pkg,
      {RestorePreflightContext? context}) async {
    final reason = pkg.incompatibilityReason(itemId) ??
        pkg.incompatibilityReason(BackupItemId.blacklist);
    if (reason != null) {
      return RestorePreflight(
          itemId: itemId, title: title, incompatibleReason: reason);
    }
    final source = await _source(pkg);
    return RestorePreflight(
      itemId: itemId,
      title: title,
      importableCount: source.records?.length ?? 0,
      skippedCount: source.skipped,
      incompatibleReason: source.error,
      note: source.note,
    );
  }

  Future<RestoreOutcome> _apply(List<String> records, int skipped) async {
    if (_fixture != null) return _fixture.apply(records);
    final blacklist = BlacklistService.to;
    final toAdd = <String, String>{};
    for (final userHash in records) {
      if (blacklist._userBlacklist.contains(userHash) ||
          toAdd.containsKey(userHash)) {
        skipped++;
      } else {
        toAdd[userHash] = userHash;
      }
    }
    await blacklist._userBlacklistBox.putAll(toAdd);
    blacklist._userBlacklist.addAll(toAdd.keys);
    blacklist.postAndUserBlacklistNotifier.notify();
    progress = 1.0;
    return RestoreOutcome(
        itemId: itemId, importedCount: toAdd.length, skippedCount: skipped);
  }

  @override
  Future<RestoreOutcome> applyPackage(BackupPackage pkg,
      {RestorePreflightContext? context}) async {
    final source = await _source(pkg);
    if (source.records == null) {
      return RestoreOutcome(itemId: itemId, failureReason: source.error);
    }
    return _apply(source.records!, source.skipped);
  }

  @override
  Future<Object?> snapshot() async {
    if (_fixture != null) return _fixture.snapshot?.call();
    return Map<dynamic, String>.of(
        BlacklistService.to._userBlacklistBox.toMap());
  }

  @override
  Future<void> rollback(Object? snapshot) async {
    if (_fixture != null) {
      await _fixture.rollback?.call(snapshot);
      return;
    }
    if (snapshot is Map<dynamic, String>) {
      final blacklist = BlacklistService.to;
      await blacklist._userBlacklistBox.clear();
      await blacklist._userBlacklistBox.putAll(snapshot);
      blacklist._userBlacklist
        ..clear()
        ..addAll(snapshot.values);
      blacklist.postAndUserBlacklistNotifier.notify();
    }
  }

  @override
  Future<bool> canRestore(String dir) =>
      hiveBackupFileInDir(dir, HiveBoxName.userBlacklist).exists();

  @override
  Future<void> restore(String dir) async {
    final records = await _readBlacklistHiveBox<String>(
        dir, HiveBoxName.userBlacklist, (userHash) => userHash);
    final data = validateScalarSection(records, validateUserBlacklistRecord);
    if (data != null) await _apply(data.records, data.skipped);
  }
}
