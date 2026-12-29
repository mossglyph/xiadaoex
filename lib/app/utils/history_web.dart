import 'dart:collection';

import 'package:flutter/material.dart';
import 'package:hive_ce/hive.dart';
import 'package:xdnmb_api/xdnmb_api.dart';

import '../data/models/controller.dart';
import '../data/models/isar_web/history.dart';
import '../data/models/isar_web/post.dart';
import '../data/models/isar_web/reply.dart';
import 'backup.dart';
import 'extensions.dart';
import 'isar_web.dart';

bool _matchSearch(String content, Search? search) {
  if (search == null) return true;
  if (search.useWildcard) {
    final escaped = RegExp.escape(search.text)
        .replaceAll(r'\*', '.*')
        .replaceAll(r'\?', '.');
    return RegExp(escaped, caseSensitive: search.caseSensitive, dotAll: true)
        .hasMatch(content);
  }
  if (search.caseSensitive) {
    return content.contains(search.text);
  }
  return content.toLowerCase().contains(search.text.toLowerCase());
}

bool _inDateRange(DateTime utcTime, DateTimeRange? range) {
  if (range == null) return true;
  final start = range.start.toUtc();
  final end = range.end.addOneDay().toUtc();
  return !utcTime.isBefore(start) && utcTime.isBefore(end);
}

String _keyOf(int id) => '$id';

abstract class BrowseDataHistory {
  static Future<BrowseHistory?> getBrowseData(int postId) async {
    final raw = webBrowseHistoryBox.get(_keyOf(postId));
    return raw != null ? BrowseHistory.fromMap(raw) : null;
  }

  static Future<int> browseDataCount([DateTimeRange? range]) async {
    if (range == null) return webBrowseHistoryBox.length;
    var count = 0;
    for (final raw in webBrowseHistoryBox.values) {
      final item = BrowseHistory.fromMap(raw);
      if (_inDateRange(item.browseTime, range)) count++;
    }
    return count;
  }

  static Future<int> saveBrowseData(BrowseHistory history) async {
    history
      ..image = ''
      ..imageExtension = '';
    await webBrowseHistoryBox.put(_keyOf(history.id), history.toMap());
    return history.id;
  }

  static Future<bool> deleteBrowseData(int postId) async {
    final key = _keyOf(postId);
    final existed = webBrowseHistoryBox.containsKey(key);
    if (existed) {
      await webBrowseHistoryBox.delete(key);
    }
    return existed;
  }

  static Future<void> clearBrowseData(
      {DateTimeRange? range, Search? search}) async {
    if (range == null && search == null) {
      await webBrowseHistoryBox.clear();
      return;
    }
    final keysToDelete = <String>[];
    for (final entry in webBrowseHistoryBox.toMap().entries) {
      final item = BrowseHistory.fromMap(entry.value);
      if (_inDateRange(item.browseTime, range) &&
          _matchSearch(item.content, search)) {
        keysToDelete.add(entry.key.toString());
      }
    }
    await webBrowseHistoryBox.deleteAll(keysToDelete);
  }

  static Future<List<BrowseHistory>> browseDataList({
    int? start,
    int? end,
    DateTimeRange? range,
    Search? search,
  }) async {
    final list = <BrowseHistory>[];
    for (final raw in webBrowseHistoryBox.values) {
      final item = BrowseHistory.fromMap(raw);
      if (_inDateRange(item.browseTime, range) &&
          _matchSearch(item.content, search)) {
        list.add(item);
      }
    }
    list.sort((a, b) => b.browseTime.compareTo(a.browseTime));
    if (search != null) return list;
    final s = (start ?? 0).clamp(0, list.length);
    final e = (end ?? list.length).clamp(s, list.length);
    return list.sublist(s, e);
  }
}

abstract class PostHistory {
  static int _nextAutoId() {
    var maxId = 0;
    for (final raw in webPostHistoryBox.values) {
      final id = (raw['id'] as int?) ?? 0;
      if (id > maxId) maxId = id;
    }
    return maxId + 1;
  }

  static Future<PostData?> _getPostData(int id) async {
    final raw = webPostHistoryBox.get(_keyOf(id));
    return raw != null ? PostData.fromMap(raw) : null;
  }

  static Future<int> postDataCount([DateTimeRange? range]) async {
    if (range == null) return webPostHistoryBox.length;
    var count = 0;
    for (final raw in webPostHistoryBox.values) {
      final item = PostData.fromMap(raw);
      if (_inDateRange(item.postTime, range)) count++;
    }
    return count;
  }

  static Future<int> savePostData(PostData post) async {
    if (post.id <= 0) {
      post.id = _nextAutoId();
    }
    post
      ..image = null
      ..imageExtension = null;
    await webPostHistoryBox.put(_keyOf(post.id), post.toMap());
    return post.id;
  }

  static Future<bool> deletePostData(int id) async {
    final key = _keyOf(id);
    final existed = webPostHistoryBox.containsKey(key);
    if (existed) {
      await webPostHistoryBox.delete(key);
    }
    return existed;
  }

  static Future<void> updatePostData(int id, PostBase post) async {
    final postData = await _getPostData(id);
    if (postData != null) {
      postData.update(post);
      await savePostData(postData);
    }
  }

  static Future<void> clearPostData(
      {DateTimeRange? range, Search? search}) async {
    if (range == null && search == null) {
      await webPostHistoryBox.clear();
      return;
    }
    final keysToDelete = <String>[];
    for (final entry in webPostHistoryBox.toMap().entries) {
      final item = PostData.fromMap(entry.value);
      if (_inDateRange(item.postTime, range) &&
          _matchSearch(item.content, search)) {
        keysToDelete.add(entry.key.toString());
      }
    }
    await webPostHistoryBox.deleteAll(keysToDelete);
  }

  static Future<List<PostData>> postDataList({
    int? start,
    int? end,
    DateTimeRange? range,
    Search? search,
  }) async {
    final list = <PostData>[];
    for (final raw in webPostHistoryBox.values) {
      final item = PostData.fromMap(raw);
      if (_inDateRange(item.postTime, range) &&
          _matchSearch(item.content, search)) {
        list.add(item);
      }
    }
    list.sort((a, b) => b.postTime.compareTo(a.postTime));
    if (search != null) return list;
    final s = (start ?? 0).clamp(0, list.length);
    final e = (end ?? list.length).clamp(s, list.length);
    return list.sublist(s, e);
  }
}

abstract class ReplyHistory {
  static int _nextAutoId() {
    var maxId = 0;
    for (final raw in webReplyHistoryBox.values) {
      final id = (raw['id'] as int?) ?? 0;
      if (id > maxId) maxId = id;
    }
    return maxId + 1;
  }

  static Future<ReplyData?> getReplyData(int id) async {
    final raw = webReplyHistoryBox.get(_keyOf(id));
    return raw != null ? ReplyData.fromMap(raw) : null;
  }

  static Future<int> replyDataCount([DateTimeRange? range]) async {
    if (range == null) return webReplyHistoryBox.length;
    var count = 0;
    for (final raw in webReplyHistoryBox.values) {
      final item = ReplyData.fromMap(raw);
      if (_inDateRange(item.postTime, range)) count++;
    }
    return count;
  }

  static Future<int> saveReplyData(ReplyData reply) async {
    if (reply.id <= 0) {
      reply.id = _nextAutoId();
    }
    reply
      ..image = null
      ..imageExtension = null;
    await webReplyHistoryBox.put(_keyOf(reply.id), reply.toMap());
    return reply.id;
  }

  static Future<bool> deleteReplyData(int id) async {
    final key = _keyOf(id);
    final existed = webReplyHistoryBox.containsKey(key);
    if (existed) {
      await webReplyHistoryBox.delete(key);
    }
    return existed;
  }

  static Future<bool> updateReplyData({
    required int id,
    required PostBase post,
    int? mainPostId,
    int? page,
  }) async {
    final replyData = await getReplyData(id);
    if (replyData != null) {
      replyData.update(post: post, mainPostId: mainPostId, page: page);
      await saveReplyData(replyData);
      return true;
    }
    return false;
  }

  static Future<void> clearReplyData(
      {DateTimeRange? range, Search? search}) async {
    if (range == null && search == null) {
      await webReplyHistoryBox.clear();
      return;
    }
    final keysToDelete = <String>[];
    for (final entry in webReplyHistoryBox.toMap().entries) {
      final item = ReplyData.fromMap(entry.value);
      if (_inDateRange(item.postTime, range) &&
          _matchSearch(item.content, search)) {
        keysToDelete.add(entry.key.toString());
      }
    }
    await webReplyHistoryBox.deleteAll(keysToDelete);
  }

  static Future<List<ReplyData>> replyDataList({
    int? start,
    int? end,
    DateTimeRange? range,
    Search? search,
  }) async {
    final list = <ReplyData>[];
    for (final raw in webReplyHistoryBox.values) {
      final item = ReplyData.fromMap(raw);
      if (_inDateRange(item.postTime, range) &&
          _matchSearch(item.content, search)) {
        list.add(item);
      }
    }
    list.sort((a, b) => b.postTime.compareTo(a.postTime));
    if (search != null) return list;
    final s = (start ?? 0).clamp(0, list.length);
    final e = (end ?? list.length).clamp(s, list.length);
    return list.sublist(s, e);
  }

  static Future<HashMap<String, int>> getReplyCount(int mainPostId) async {
    final map = HashMap<String, int>();
    for (final raw in webReplyHistoryBox.values) {
      if (raw['mainPostId'] == mainPostId) {
        final userHash = raw['userHash'] as String?;
        if (userHash != null) {
          map.update(userHash, (v) => v + 1, ifAbsent: () => 1);
        }
      }
    }
    return map;
  }
}


Map<dynamic, Map> _snapshotWebBox(Box<Map> box) => {
      for (final e in box.toMap().entries)
        e.key: Map<String, dynamic>.of(e.value.cast<String, dynamic>()),
    };

Future<void> _rollbackWebBox(Box<Map> box, Object? snapshot) async {
  if (snapshot is Map<dynamic, Map>) {
    await box.clear();
    await box.putAll(snapshot);
  }
}

class BrowseDataHistoryRestoreData extends RestoreData {
  final RestoreFixture? _fixture;

  @override
  String get title => '浏览历史';

  @override
  String get itemId => BackupItemId.browseHistory;

  BrowseDataHistoryRestoreData({RestoreFixture? fixture})
      : _fixture = fixture;

  @override
  Future<RestorePreflight> preflight(BackupPackage pkg,
      {RestorePreflightContext? context}) async {
    final reason = pkg.incompatibilityReason(itemId) ??
        pkg.incompatibilityReason(BackupItemId.history);
    if (reason != null) {
      return RestorePreflight(
          itemId: itemId, title: title, incompatibleReason: reason);
    }
    return webHistoryPreflight(itemId, title,
        webHistorySource(pkg, itemId, validateBrowseHistoryRecord));
  }

  @override
  Future<RestoreOutcome> applyPackage(BackupPackage pkg,
      {RestorePreflightContext? context}) async {
    final source = webHistorySource(pkg, itemId, validateBrowseHistoryRecord);
    if (source.data == null) {
      return RestoreOutcome(itemId: itemId, failureReason: source.error);
    }
    final data = source.data!;
    if (_fixture != null) return _fixture.apply(data.records);
    final existing = <int, int>{};
    for (final raw in webBrowseHistoryBox.values) {
      final id = asInt(raw['id']);
      final browseTime = asEpochMillis(raw['browseTime']);
      if (id != null && browseTime != null) existing[id] = browseTime;
    }
    final plan = planBrowseHistoryMerge(existing, data.records);
    await webBrowseHistoryBox.putAll({
      for (final record in plan.toPut) _keyOf(record['id'] as int): record,
    });
    progress = 1.0;
    return RestoreOutcome(
      itemId: itemId,
      importedCount: plan.toPut.length,
      skippedCount: data.skipped + plan.skipped,
    );
  }

  @override
  Future<Object?> snapshot() async {
    if (_fixture != null) return _fixture.snapshot?.call();
    return _snapshotWebBox(webBrowseHistoryBox);
  }

  @override
  Future<void> rollback(Object? snapshot) async {
    if (_fixture != null) {
      await _fixture.rollback?.call(snapshot);
      return;
    }
    await _rollbackWebBox(webBrowseHistoryBox, snapshot);
  }

  @override
  Future<bool> canRestore(String dir) async => false;

  @override
  Future<void> restore(String dir) async {
    progress = 1.0;
  }
}

class PostHistoryRestoreData extends RestoreData {
  final RestoreFixture? _fixture;

  static final HashMap<int, int> convertMap = HashMap();

  @override
  String get title => '发串历史';

  @override
  String get itemId => BackupItemId.postHistory;

  PostHistoryRestoreData({RestoreFixture? fixture}) : _fixture = fixture;

  @override
  Future<RestorePreflight> preflight(BackupPackage pkg,
      {RestorePreflightContext? context}) async {
    final reason = pkg.incompatibilityReason(itemId) ??
        pkg.incompatibilityReason(BackupItemId.history);
    if (reason != null) {
      return RestorePreflight(
          itemId: itemId, title: title, incompatibleReason: reason);
    }
    return webHistoryPreflight(itemId, title,
        webHistorySource(pkg, itemId, validatePostHistoryRecord));
  }

  @override
  Future<RestoreOutcome> applyPackage(BackupPackage pkg,
      {RestorePreflightContext? context}) async {
    final source = webHistorySource(pkg, itemId, validatePostHistoryRecord);
    if (source.data == null) {
      return RestoreOutcome(itemId: itemId, failureReason: source.error);
    }
    final data = source.data!;
    convertMap.clear();
    if (_fixture != null) return _fixture.apply(data.records);
    final normalIds = <int>{};
    final abnormalKeys = <String, int>{};
    var nextId = 1;
    for (final raw in webPostHistoryBox.values) {
      final record = validatePostHistoryRecord(raw.cast<String, dynamic>());
      if (record == null) continue;
      if (record['id'] as int >= nextId) nextId = (record['id'] as int) + 1;
      if (record['postId'] != null) {
        normalIds.add(record['postId'] as int);
      } else {
        abnormalKeys[abnormalHistoryKey(record, isReply: false)] =
            record['id'] as int;
      }
    }
    final plan = planPostReplyHistoryMerge(
      existingNormalPostIds: normalIds,
      existingAbnormalKeys: abnormalKeys,
      incoming: data.records,
      isReply: false,
    );
    final updates = <String, Map<String, dynamic>>{};
    for (final record in plan.toAddNormal) {
      final newRecord = {...record, 'id': nextId++};
      updates[_keyOf(newRecord['id'] as int)] = newRecord;
    }
    final abnormalNewIds = <int>[];
    for (final record in plan.toAddAbnormal) {
      final newId = nextId++;
      abnormalNewIds.add(newId);
      updates[_keyOf(newId)] = {...record, 'id': newId};
    }
    await webPostHistoryBox.putAll(updates);
    convertMap.addAll(plan.convertEntries);
    for (var i = 0; i < plan.toAddAbnormalSourceIds.length; i++) {
      convertMap[plan.toAddAbnormalSourceIds[i]] = abnormalNewIds[i];
    }
    plan.duplicateAbnormalSourceIds.forEach((duplicate, first) {
      final newId = convertMap[first];
      if (newId != null) convertMap[duplicate] = newId;
    });
    progress = 1.0;
    return RestoreOutcome(
      itemId: itemId,
      importedCount: plan.toAddCount,
      skippedCount: data.skipped + plan.skipped,
    );
  }

  @override
  Future<Object?> snapshot() async {
    if (_fixture != null) return _fixture.snapshot?.call();
    return _snapshotWebBox(webPostHistoryBox);
  }

  @override
  Future<void> rollback(Object? snapshot) async {
    if (_fixture != null) {
      await _fixture.rollback?.call(snapshot);
      return;
    }
    await _rollbackWebBox(webPostHistoryBox, snapshot);
    convertMap.clear();
  }

  @override
  Future<bool> canRestore(String dir) async => false;

  @override
  Future<void> restore(String dir) async {
    progress = 1.0;
  }
}

class ReplyHistoryRestoreData extends RestoreData {
  final RestoreFixture? _fixture;

  static final HashMap<int, int> convertMap = HashMap();

  @override
  String get title => '回串历史';

  @override
  String get itemId => BackupItemId.replyHistory;

  ReplyHistoryRestoreData({RestoreFixture? fixture}) : _fixture = fixture;

  @override
  Future<RestorePreflight> preflight(BackupPackage pkg,
      {RestorePreflightContext? context}) async {
    final reason = pkg.incompatibilityReason(itemId) ??
        pkg.incompatibilityReason(BackupItemId.history);
    if (reason != null) {
      return RestorePreflight(
          itemId: itemId, title: title, incompatibleReason: reason);
    }
    return webHistoryPreflight(itemId, title,
        webHistorySource(pkg, itemId, validateReplyHistoryRecord));
  }

  @override
  Future<RestoreOutcome> applyPackage(BackupPackage pkg,
      {RestorePreflightContext? context}) async {
    final source = webHistorySource(pkg, itemId, validateReplyHistoryRecord);
    if (source.data == null) {
      return RestoreOutcome(itemId: itemId, failureReason: source.error);
    }
    final data = source.data!;
    convertMap.clear();
    if (_fixture != null) return _fixture.apply(data.records);
    final normalIds = <int>{};
    final abnormalKeys = <String, int>{};
    var nextId = 1;
    for (final raw in webReplyHistoryBox.values) {
      final record = validateReplyHistoryRecord(raw.cast<String, dynamic>());
      if (record == null) continue;
      if (record['id'] as int >= nextId) nextId = (record['id'] as int) + 1;
      if (record['postId'] != null) {
        normalIds.add(record['postId'] as int);
      } else {
        abnormalKeys[abnormalHistoryKey(record, isReply: true)] =
            record['id'] as int;
      }
    }
    final plan = planPostReplyHistoryMerge(
      existingNormalPostIds: normalIds,
      existingAbnormalKeys: abnormalKeys,
      incoming: data.records,
      isReply: true,
    );
    final updates = <String, Map<String, dynamic>>{};
    for (final record in plan.toAddNormal) {
      final newRecord = {...record, 'id': nextId++};
      updates[_keyOf(newRecord['id'] as int)] = newRecord;
    }
    final abnormalNewIds = <int>[];
    for (final record in plan.toAddAbnormal) {
      final newId = nextId++;
      abnormalNewIds.add(newId);
      updates[_keyOf(newId)] = {...record, 'id': newId};
    }
    await webReplyHistoryBox.putAll(updates);
    convertMap.addAll(plan.convertEntries);
    for (var i = 0; i < plan.toAddAbnormalSourceIds.length; i++) {
      convertMap[plan.toAddAbnormalSourceIds[i]] = abnormalNewIds[i];
    }
    plan.duplicateAbnormalSourceIds.forEach((duplicate, first) {
      final newId = convertMap[first];
      if (newId != null) convertMap[duplicate] = newId;
    });
    progress = 1.0;
    return RestoreOutcome(
      itemId: itemId,
      importedCount: plan.toAddCount,
      skippedCount: data.skipped + plan.skipped,
    );
  }

  @override
  Future<Object?> snapshot() async {
    if (_fixture != null) return _fixture.snapshot?.call();
    return _snapshotWebBox(webReplyHistoryBox);
  }

  @override
  Future<void> rollback(Object? snapshot) async {
    if (_fixture != null) {
      await _fixture.rollback?.call(snapshot);
      return;
    }
    await _rollbackWebBox(webReplyHistoryBox, snapshot);
    convertMap.clear();
  }

  @override
  Future<bool> canRestore(String dir) async => false;

  @override
  Future<void> restore(String dir) async {
    progress = 1.0;
  }
}
