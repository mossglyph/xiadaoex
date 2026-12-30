import 'dart:collection';
import 'dart:math';

import 'package:isar_community/isar.dart';
import 'package:xdnmb_api/xdnmb_api.dart';

import '../data/models/isar_io/reference.dart';
import 'backup.dart';
import 'isar_io.dart';

abstract class ReferenceDatabase {
  static IsarCollection<ReferenceData> get _referenceData =>
      isar.referenceDatas;

  static Future<HashMap<int, ReferenceData>> _getReferenceMap(
      Iterable<ReferenceData> references) async {
    final postIds = references.map((reference) => reference.id);
    final posts = await _referenceData
        .where()
        .anyOf(postIds, (query, postId) => query.idEqualTo(postId))
        .findAll();

    return HashMap.fromEntries(posts.map((post) => MapEntry(post.id, post)));
  }

  static Future<void> _addReferences(Iterable<ReferenceData> references,
      [List<ReferenceData>? cacheList]) async {
    if (references.isEmpty) {
      return;
    }

    await isar.writeTxn(() async {
      final map = await _getReferenceMap(references);

      final toAdd = cacheList ?? <ReferenceData>[];
      for (final reference in references) {
        final stored = map[reference.id];
        if (stored != null) {
          if (!stored.isComplete) {
            stored.update(reference);
            toAdd.add(stored);
          }
        } else {
          toAdd.add(reference);
        }
      }

      await _referenceData.putAll(toAdd);
    });
  }

  static Future<ReferenceData?> getReference(int postId) =>
      _referenceData.get(postId);

  static Future<ReferenceData> addPost(
      {required PostBase post,
      int? mainPostId,
      int? accuratePage,
      int? fuzzyPage}) async {
    final reference = ReferenceData.fromPost(
        post: post,
        mainPostId: mainPostId,
        accuratePage: accuratePage,
        fuzzyPage: fuzzyPage);

    return isar.writeTxn(() async {
      final stored = await _referenceData.get(post.id);
      if (stored != null) {
        if (!stored.isComplete) {
          stored.update(reference);
          await _referenceData.put(stored);
        }
      } else {
        await _referenceData.put(reference);
      }

      return stored ?? reference;
    });
  }

  static Future<void> addForumThreads(Iterable<ForumThread> threads) =>
      _addReferences(ReferenceData.fromForumThreads(threads));

  static Future<void> addThread(Thread thread, int page) =>
      _addReferences(ReferenceData.fromThread(thread, page));

  static Future<void> addFeeds(Iterable<Feed> feeds) =>
      _addReferences(ReferenceData.fromFeeds(feeds));

  static Future<void> addHtmlFeeds(Iterable<HtmlFeed> feeds) =>
      _addReferences(ReferenceData.fromHtmlFeeds(feeds));
}

class ReferencesRestoreData extends RestoreData {
  final RestoreFixture? _fixture;

  static const int _stepNum = 10000;

  static IsarCollection<ReferenceData> get _referenceData =>
      IsarRestoreOperator.backupIsar.referenceDatas;

  @override
  String get title => '其他数据';

  @override
  String get subTitle => '恢复较慢，非重装/清数据不建议选';

  @override
  String get itemId => BackupItemId.references;

  @override
  CommonRestoreOperator? get commonOperator => const IsarRestoreOperator();

  ReferencesRestoreData({RestoreFixture? fixture}) : _fixture = fixture;

  @override
  Future<RestorePreflight> preflight(BackupPackage pkg,
      {RestorePreflightContext? context}) async {
    final reason = pkg.incompatibilityReason(itemId) ??
        pkg.incompatibilityReason(BackupItemId.history);
    if (reason != null) {
      return RestorePreflight(
          itemId: itemId, title: title, incompatibleReason: reason);
    }
    return historyPreflightForItem(itemId, title,
        await historySourceForItem(pkg, itemId, validateReferenceRecord));
  }

  @override
  Future<RestoreOutcome> applyPackage(BackupPackage pkg,
      {RestorePreflightContext? context}) async {
    final source =
        await historySourceForItem(pkg, itemId, validateReferenceRecord);
    if (source.error != null) {
      return RestoreOutcome(itemId: itemId, failureReason: source.error);
    }
    if (source.data != null) {
      final data = source.data!;
      if (_fixture != null) return _fixture.apply(data.records);
      await IsarRestoreOperator.openIsar();
      // 单事务合并：失败整批回滚，不留半截；已完整的跳过计数。
      var imported = 0;
      var skipped = data.skipped;
      await isar.writeTxn(() async {
        final references = [
          for (final record in data.records)
            referenceDataFromRecord(record),
        ];
        final map = await ReferenceDatabase._getReferenceMap(references);
        final toAdd = <ReferenceData>[];
        for (final reference in references) {
          final stored = map[reference.id];
          if (stored != null) {
            if (!stored.isComplete) {
              stored.update(reference);
              toAdd.add(stored);
              imported++;
            } else {
              skipped++;
            }
          } else {
            toAdd.add(reference);
            imported++;
          }
        }
        await ReferenceDatabase._referenceData.putAll(toAdd);
      });
      progress = 1.0;
      return RestoreOutcome(
          itemId: itemId, importedCount: imported, skippedCount: skipped);
    }
    await applyIsarHistoryItem(pkg, restore);
    return RestoreOutcome(
        itemId: itemId, importedCount: source.isarCounts?[itemId] ?? 0);
  }

  @override
  Future<Object?> snapshot() async {
    if (_fixture != null) return _fixture.snapshot?.call();
    await IsarRestoreOperator.openIsar();
    // 引用量可能很大，快照只记现有串号；合并本身是单事务，
    // 回滚删掉本次新增即可，已完整记录不会被覆盖。
    return HashSet.of(
        await ReferenceDatabase._referenceData.where().idProperty().findAll());
  }

  @override
  Future<void> rollback(Object? snapshot) async {
    if (_fixture != null) {
      await _fixture.rollback?.call(snapshot);
      return;
    }
    if (snapshot is Set<int>) {
      await IsarRestoreOperator.openIsar();
      final currentIds =
          await ReferenceDatabase._referenceData.where().idProperty().findAll();
      await isar.writeTxn(() => ReferenceDatabase._referenceData
          .deleteAll(currentIds.where((id) => !snapshot.contains(id)).toList()));
    }
  }

  @override
  Future<bool> canRestore(String dir) =>
      IsarRestoreOperator.backupIsarExist(dir);

  @override
  Future<void> restore(String dir) async {
    await IsarRestoreOperator.openIsar();
    int count = await ReferenceDatabase._referenceData.count();
    int n = (count / _stepNum).ceil();
    final completedReferences = HashSet<int>();

    for (var i = 0; i < n; i++) {
      final references = await ReferenceDatabase._referenceData
          .where()
          .anyId()
          .offset(i * _stepNum)
          .limit(_stepNum)
          .findAll();
      completedReferences.addAll(references
          .where((reference) => reference.isComplete)
          .map((reference) => reference.id));
    }

    await IsarRestoreOperator.openBackupIsar();
    count = await _referenceData.count();
    n = (count / _stepNum).ceil();
    final cacheList = <ReferenceData>[];

    for (var i = 0; i < n; i++) {
      await IsarRestoreOperator.openBackupIsar();
      final references = await _referenceData
          .where()
          .anyId()
          .offset(i * _stepNum)
          .limit(_stepNum)
          .findAll();
      await IsarRestoreOperator.openIsar();
      await ReferenceDatabase._addReferences(
          references.where(
              (reference) => !completedReferences.contains(reference.id)),
          cacheList);

      cacheList.clear();
      progress = min((i + 1) * _stepNum, count) / count;
    }
  }
}
