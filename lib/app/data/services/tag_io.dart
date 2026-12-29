import 'dart:collection';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:hive_ce_flutter/hive_flutter.dart';
import 'package:isar_community/isar.dart';
import 'package:xdnmb_api/xdnmb_api.dart';

import '../../utils/backup.dart';
import '../../utils/extensions.dart';
import '../../utils/history_io.dart';
import '../../utils/isar_io.dart';
import '../../utils/post.dart';
import '../models/controller.dart';
import '../models/hive.dart';
import '../models/tag.dart';
import '../models/isar_io/tagged_post.dart';
import 'persistent.dart';

class TagService extends GetxService {
  static final TagService to = Get.find<TagService>();

  static IsarCollection<TaggedPost> get _taggedPostData => isar.taggedPosts;

  static late final HashSet<int> _taggedPostIdSet;

  late final Box<TagData> _tagsBox;

  late int _nextTagId;

  late final HashMap<String, int> _tagsMap;

  final RxBool isReady = false.obs;

  static QueryBuilder<TaggedPost, TaggedPost, dynamic> _buildQuery(
      {required int tagId, Search? search}) {
    QueryBuilder<TaggedPost, TaggedPost, dynamic> query =
        _taggedPostData.where().tagsElementEqualTo(tagId);

    if (search != null) {
      if (search.useWildcard) {
        query = (query as QueryBuilder<TaggedPost, TaggedPost, QFilter>)
            .filter()
            .contentMatches('*${search.text}*',
                caseSensitive: search.caseSensitive);
      } else {
        query = (query as QueryBuilder<TaggedPost, TaggedPost, QFilter>)
            .filter()
            .contentContains(search.text, caseSensitive: search.caseSensitive);
      }
    }

    return query;
  }

  static Stream<List<List<int>>> getPostTagsIdStream(int postId) =>
      _taggedPostData
          .where()
          .idEqualTo(postId)
          .tagsProperty()
          .watch(fireImmediately: true);

  static Future<int> getTaggedPostCount(int tagId) =>
      _taggedPostData.where().tagsElementEqualTo(tagId).count();

  /// 删除拥有标记 [tagId] 的所有的串的标记 [tagId]
  ///
  /// 串数据没有任何标记时会被删除
  static Future<void> deleteTagInPosts({required int tagId, Search? search}) =>
      isar.writeTxn(() async {
        final list = await (_buildQuery(tagId: tagId, search: search)
                as QueryBuilder<TaggedPost, TaggedPost, QQueryOperations>)
            .findAll();

        if (list.isNotEmpty) {
          final retained = <TaggedPost>[];
          final removed = <int>[];

          for (final post in list) {
            if (post.deleteTag(tagId)) {
              retained.add(post.removeImage());
            } else {
              removed.add(post.id);
            }
          }

          await _taggedPostData.putAll(retained);
          await _taggedPostData.deleteAll(removed);
          _taggedPostIdSet.removeAll(removed);
        }
      });

  static Future<List<TaggedPost>> taggedPostList(
          {required int tagId, Search? search}) =>
      (_buildQuery(tagId: tagId, search: search)
              as QueryBuilder<TaggedPost, TaggedPost, QSortBy>)
          .sortByTaggedTimeDesc()
          .findAll();

  static Future<void> updatePosts(Iterable<PostBase> posts,
      [int? forumId]) async {
    final postMap = HashMap<int, PostBase>.fromEntries(posts
        .where((post) => _taggedPostIdSet.contains(post.id))
        .map((post) => MapEntry(post.id, post)));

    if (postMap.isNotEmpty) {
      await isar.writeTxn(() async {
        final list = await _taggedPostData
            .where()
            .anyOf(postMap.keys, (query, postId) => query.idEqualTo(postId))
            .findAll();

        for (final data in list) {
          final post = postMap[data.id];
          if (post != null) {
            data.update(post, forumId);
          } else {
            debugPrint('不存在串 ${data.toPostNumber()} 的数据');
          }
        }

        await _taggedPostData.putAll(list);
      });
    }
  }

  static Future<void> addForumThreads(Iterable<ForumThread> threads) =>
      updatePosts(threads.fold(
          <PostBase>[],
          (iter, thread) => iter.followedBy(<PostBase>[thread.mainPost]
              .followedBy(thread.recentReplies.map((post) =>
                  PostOverideForumId(post, thread.mainPost.forumId))))));

  static Future<void> addThread(Thread thread, [bool isFirstPage = false]) =>
      updatePosts(
          isFirstPage
              ? [thread.mainPost].followedBy(thread.replies)
              : thread.replies,
          thread.mainPost.forumId);

  static Future<void> addFeeds(Iterable<FeedBase> feeds) => updatePosts(feeds);

  Iterable<int> get allTagsId => _tagsBox.keys.cast<int>();

  Iterable<TagData> get allTagsData => _tagsBox.values;

  int get tagsCount => _tagsBox.length;

  bool tagIdExists(int tagId) => _tagsBox.containsKey(tagId);

  bool tagNameExists(String tagName) => _tagsMap.containsKey(tagName);

  ValueListenable<Box<TagData>> tagListenable(List<int>? tagsId) =>
      _tagsBox.listenable(keys: tagsId);

  TagData? getTagData(int tagId) => _tagsBox.get(tagId);

  TagData? getTagDataFromName(String tagName) {
    final tagId = _tagsMap[tagName];

    return tagId != null ? _tagsBox.get(tagId) : null;
  }

  Iterable<TagData> getTagsData(Iterable<int> tagsId) =>
      tagsId.map((tagId) => _tagsBox.get(tagId)).whereType<TagData>();

  /// 返回标记 ID，标记不存在则新建标记，已有的标记不做任何改动
  Future<int> getTagIdOrAddNewTag(
      {required String tagName,
      Color? backgroundColor,
      Color? textColor,
      List<int>? pinnedPosts}) async {
    int? tagId = _tagsMap[tagName];
    if (tagId == null) {
      tagId = _nextTagId;
      await _tagsBox.put(
          tagId,
          TagData(
              id: tagId,
              name: tagName,
              backgroundColorValue: backgroundColor?.toARGB32(),
              textColorValue: textColor?.toARGB32(),
              pinnedPosts: pinnedPosts ?? <int>[]));
      _tagsMap[tagName] = tagId;
      _nextTagId++;
      PersistentDataService.to.addRecentTag(tagId);
    }

    return tagId;
  }

  /// 修改成功返回`true`，修改失败返回`false`，失败原因通常是标记名重复
  Future<bool> editTag(TagData tag) async {
    final oldTagName = _tagsBox.get(tag.id)?.name;

    if (oldTagName != null) {
      if (tag.name != oldTagName && tagNameExists(tag.name)) {
        return false;
      }

      await _tagsBox.put(tag.id, tag);
      if (tag.name != oldTagName) {
        _tagsMap.remove(oldTagName);
        _tagsMap[tag.name] = tag.id;
      }
      PersistentDataService.to.addRecentTag(tag.id);

      return true;
    } else {
      debugPrint('不存在标记 ID：${tag.id}');
    }

    return false;
  }

  /// 删除标记
  ///
  /// 串数据没有任何标记时会被删除
  Future<void> deleteTag(int tagId) async {
    await deleteTagInPosts(tagId: tagId);

    final tag = _tagsBox.get(tagId);
    if (tag != null) {
      await _tagsBox.delete(tagId);
      _tagsMap.remove(tag.name);
      PersistentDataService.to.deleteRecentTag(tagId);
    } else {
      debugPrint('不存在标记 ID：$tagId');
    }
  }

  /// 添加串的标记
  ///
  /// 数据库里没有 [post] 的数据时会新建数据
  Future<void> addPostTag(PostBase post, int tagId, [int? forumId]) async {
    if (tagIdExists(tagId)) {
      await isar.writeTxn(() async {
        TaggedPost? data = await _taggedPostData.get(post.id);
        if (data != null) {
          data.update(post, forumId);
          data.addTag(tagId);
        } else {
          data =
              TaggedPost.fromPost(post: post, forumId: forumId, tags: [tagId]);
        }

        await _taggedPostData.put(data.removeImage());
        _taggedPostIdSet.add(post.id);
      });

      PersistentDataService.to.addRecentTag(tagId);
    } else {
      debugPrint('不存在标记 ID：$tagId');
    }
  }

  /// 删除串的标记
  ///
  /// 串数据没有任何标记时会被删除
  Future<void> deletePostTag({required int postId, required int tagId}) async {
    await isar.writeTxn(() async {
      final data = await _taggedPostData.get(postId);
      if (data != null) {
        if (data.deleteTag(tagId)) {
          await _taggedPostData.put(data.removeImage());
        } else {
          await _taggedPostData.delete(postId);
          _taggedPostIdSet.remove(postId);
        }
      } else {
        debugPrint('要删除标记的串 ${postId.toPostNumber()} 的数据不存在');
      }
    });

    await unpinPost(postId: postId, tagId: tagId);
  }

  Future<void> replacePostTag(
      {required int postId,
      required int oldTagId,
      required int newTagId}) async {
    if (oldTagId != newTagId) {
      if (tagIdExists(newTagId)) {
        await isar.writeTxn(() async {
          final data = await _taggedPostData.get(postId);
          if (data != null) {
            if (data.replaceTag(oldTagId, newTagId)) {
              await _taggedPostData.put(data.removeImage());
              PersistentDataService.to.addRecentTag(newTagId);
            }
          } else {
            debugPrint('要替换标记的串 ${postId.toPostNumber()} 的数据不存在');
          }
        });

        await unpinPost(postId: postId, tagId: oldTagId);
      } else {
        debugPrint('不存在要替换的标记 ID： $newTagId');
      }
    }
  }

  Future<void> pinPost({required int postId, required int tagId}) async =>
      await getTagData(tagId)?.pinPost(postId);

  Future<void> unpinPost({required int postId, required int tagId}) async =>
      await getTagData(tagId)?.unpinPost(postId);

  @override
  void onInit() async {
    super.onInit();

    _tagsBox = await Hive.openBox<TagData>(HiveBoxName.tags);
    _nextTagId = _tagsBox.isNotEmpty
        ? _tagsBox.keys.reduce((value, element) => max<int>(value, element)) + 1
        : 0;
    _tagsMap = HashMap.fromEntries(
        _tagsBox.values.map((tag) => MapEntry(tag.name, tag.id)));
    _taggedPostIdSet =
        HashSet.of(await _taggedPostData.where().idProperty().findAll());

    isReady.value = true;
    debugPrint('读取标记数据成功');
  }

  @override
  void onClose() async {
    await _tagsBox.close();
    isReady.value = false;

    super.onClose();
  }
}


abstract class TagBackupRestore {
  static final HashMap<int, int> _tagIdConvertMap = HashMap();

  static Future<void> backupHiveTagData(String dir) async {
    await TagService.to._tagsBox.close();

    await copyHiveFileToBackupDir(dir, HiveBoxName.tags);
  }

  // 需要考虑 convertMap 由于发串和回复记录没恢复的情况
  static int? _convertPostId(int postId) {
    return convertTaggedPostId(
      postId,
      postConvertMap: PostHistoryRestoreData.convertMap,
      replyConvertMap: ReplyHistoryRestoreData.convertMap,
    );
  }

  static List<int> _convertPostIds(List<int> postIds) {
    final list = <int>[];
    for (final postId in postIds) {
      final newId = _convertPostId(postId);
      if (newId != null) {
        list.add(newId);
      } else {
        debugPrint('无法获取新的 taggedPostId');
      }
    }

    return list;
  }

  /// 合并标记定义，返回导入数与因串号转换不了跳过的置顶引用数。
  static Future<({int imported, int skippedPinned})> _applyTagDefinitions(
      List<TagData> tags) async {
    final tagService = TagService.to;
    var skippedPinned = 0;
    for (final tag in tags) {
      final convertedPinned = _convertPostIds(tag.pinnedPosts);
      skippedPinned += tag.pinnedPosts.length - convertedPinned.length;
      final tagData = tagService.getTagDataFromName(tag.name);
      if (tagData != null) {
        final newTagData = tagData.copyWith(
            backgroundColorValue: tag.backgroundColorValue,
            textColorValue: tag.textColorValue,
            pinnedPosts: List<int>.of(tagData.pinnedPosts));
        for (final postId in convertedPinned) {
          await newTagData.pinPost(postId, false);
        }
        if (!await tagService.editTag(newTagData)) {
          throw '保存新的 TagData 失败';
        }
        _tagIdConvertMap[tag.id] = newTagData.id;
      } else {
        final newTagId = await tagService.getTagIdOrAddNewTag(
            tagName: tag.name,
            backgroundColor: tag.backgroundColor,
            textColor: tag.textColor,
            pinnedPosts: convertedPinned);
        _tagIdConvertMap[tag.id] = newTagId;
      }
    }
    return (imported: tags.length, skippedPinned: skippedPinned);
  }

  static Future<void> _restoreHiveTagData(String dir) async {
    final file = await copyHiveBackupFile(dir, HiveBoxName.tags);
    final box = await Hive.openBox<TagData>(hiveBackupName(HiveBoxName.tags));
    try {
      await _applyTagDefinitions(box.values.toList());
    } finally {
      await box.close();
      await file.delete();
      await deleteHiveBackupLockFile(HiveBoxName.tags);
    }
  }
}

/// 标记 JSON 段校验结果。
class _TagBackupRecords {
  final List<Map<String, dynamic>> tags;
  final List<Map<String, dynamic>> taggedPosts;
  final int skipped;

  const _TagBackupRecords({
    required this.tags,
    required this.taggedPosts,
    required this.skipped,
  });

  Map<String, dynamic> toJson() => {'tags': tags, 'taggedPosts': taggedPosts};
}

_TagBackupRecords? _validateTagBackup(Object? section) {
  final normalized = normalizeTagsSection(section);
  var skipped = 0;
  var tags = const ValidatedRecords([], 0);
  if (normalized.tags != null) {
    final validated = validateRecordSection(normalized.tags, validateTagRecord);
    if (validated == null) return null;
    tags = validated;
    skipped += tags.skipped;
  }
  var taggedPosts = const ValidatedRecords([], 0);
  if (normalized.taggedPosts != null) {
    final validated =
        validateRecordSection(normalized.taggedPosts, validateTaggedPostRecord);
    if (validated == null) return null;
    taggedPosts = validated;
    skipped += taggedPosts.skipped;
  }
  return _TagBackupRecords(
    tags: tags.records,
    taggedPosts: taggedPosts.records,
    skipped: skipped,
  );
}

class TagRestoreData extends RestoreData {
  final RestoreFixture? _fixture;

  static const int _stepNum = 1000;

  static IsarCollection<TaggedPost> get _taggedPostData =>
      IsarRestoreOperator.backupIsar.taggedPosts;

  @override
  String get title => '标记';

  @override
  String get subTitle => '会覆盖和合并现有标记';

  @override
  String get itemId => BackupItemId.tags;

  @override
  CommonRestoreOperator? get commonOperator => const IsarRestoreOperator();

  TagRestoreData({RestoreFixture? fixture}) : _fixture = fixture;

  TaggedPost _convertTags(TaggedPost post) {
    final newTags = <int>[];
    for (final tagId in post.tags) {
      final newTagId = TagBackupRestore._tagIdConvertMap[tagId];
      if (newTagId != null) {
        newTags.add(newTagId);
      } else {
        debugPrint('无法获取新的标记 ID');
      }
    }

    return post..tags = newTags;
  }

  /// 来源判断：JSON 段优先给记录计数；只有旧 Hive/Isar 时探 Isar 计数。
  /// 两者都有时原生端走旧格式，JSON 损坏时回退旧格式。
  Future<
      ({
        _TagBackupRecords? data,
        Map<String, int>? isarCounts,
        String? error,
        String? note
      })> _source(BackupPackage pkg) async {
    final section = backupJsonSection(pkg,
        itemId: itemId,
        parentItemId: BackupItemId.history,
        sectionKey: BackupItemId.tags);
    _TagBackupRecords? jsonData;
    if (section.present && !section.corrupt) {
      jsonData = _validateTagBackup(section.section);
    }
    final hasIsar = pkg.entryBytes(itemId, BackupEncoding.isar) != null ||
        pkg.entryBytes(BackupItemId.history, BackupEncoding.isar) != null;
    final hasHive = pkg.entryBytes(itemId, BackupEncoding.hive) != null;
    if (hasIsar && hasHive) {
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
      error: section.present
          ? corruptBackupItemReason
          : missingBackupItemReason,
      note: null
    );
  }

  /// 依赖历史的跳过计数：没选或不兼容的历史项，
  /// 其异常串号引用在预检时标跳过。
  int _dependencySkipped(
      BackupPackage pkg, RestorePreflightContext? context, _TagBackupRecords data) {
    bool historyAvailable(String historyItemId) {
      if (context != null) {
        return context.isSelected(historyItemId) &&
            !context.isIncompatible(historyItemId);
      }
      return pkg.hasItem(historyItemId) &&
          !pkg.isIncompatible(historyItemId);
    }

    final postAvailable = historyAvailable(BackupItemId.postHistory);
    final replyAvailable = historyAvailable(BackupItemId.replyHistory);
    if (postAvailable && replyAvailable) return 0;
    var skipped = 0;
    bool unconvertible(int postId) {
      final kind = taggedPostIdKind(postId);
      return (kind == 1 && !postAvailable) ||
          (kind == 2 && !replyAvailable) ||
          kind > 2;
    }

    for (final post in data.taggedPosts) {
      if (unconvertible(post['id'] as int)) skipped++;
    }
    for (final tag in data.tags) {
      for (final postId in (tag['pinnedPosts'] as List).cast<int>()) {
        if (unconvertible(postId)) skipped++;
      }
    }
    return skipped;
  }

  @override
  Future<RestorePreflight> preflight(BackupPackage pkg,
      {RestorePreflightContext? context}) async {
    final reason = pkg.incompatibilityReason(itemId) ??
        pkg.incompatibilityReason(BackupItemId.history);
    if (reason != null) {
      return RestorePreflight(
          itemId: itemId, title: title, incompatibleReason: reason);
    }
    final source = await _source(pkg);
    if (source.data != null) {
      final dependencySkipped =
          _dependencySkipped(pkg, context, source.data!);
      return RestorePreflight(
        itemId: itemId,
        title: title,
        importableCount:
            source.data!.tags.length + source.data!.taggedPosts.length,
        skippedCount: source.data!.skipped + dependencySkipped,
        note: dependencySkipped > 0
            ? '发串或回串历史没选或不兼容，相关标记引用会跳过。'
            : source.note,
      );
    }
    return RestorePreflight(
      itemId: itemId,
      title: title,
      importableCount: source.isarCounts?[itemId] ?? 0,
      incompatibleReason: source.error,
      note: source.note,
    );
  }

  Future<RestoreOutcome> _applyJson(_TagBackupRecords data) async {
    if (_fixture != null) return _fixture.apply(data.toJson());
    TagBackupRestore._tagIdConvertMap.clear();
    await IsarRestoreOperator.openIsar();
    final definitions = await TagBackupRestore._applyTagDefinitions([
      for (final record in data.tags)
        TagData(
          id: record['id'] as int,
          name: record['name'] as String,
          backgroundColorValue: record['backgroundColorValue'] as int?,
          textColorValue: record['textColorValue'] as int?,
          pinnedPosts: List<int>.of((record['pinnedPosts'] as List).cast<int>()),
        ),
    ]);

    var imported = definitions.imported;
    var skipped = data.skipped + definitions.skippedPinned;
    final toAddPosts = <TaggedPost>[];
    for (final record in data.taggedPosts) {
      final newId = TagBackupRestore._convertPostId(record['id'] as int);
      if (newId == null) {
        skipped++;
        continue;
      }
      final post = taggedPostFromRecord({...record, 'id': newId});
      final converted = _convertTags(post);
      if (converted.tags.isEmpty) {
        skipped++;
        continue;
      }
      toAddPosts.add(converted.removeImage());
    }

    final existIds = toAddPosts
        .where((post) => TagService._taggedPostIdSet.contains(post.id))
        .map((post) => post.id)
        .toList();
    final existPosts = await TagService._taggedPostData
        .where()
        .anyOf(existIds, (query, postId) => query.idEqualTo(postId))
        .findAll();
    final existPostsMap =
        HashMap.fromEntries(existPosts.map((post) => MapEntry(post.id, post)));
    final merged = [
      for (final post in toAddPosts)
        if (existPostsMap[post.id] != null)
          (existPostsMap[post.id]!..updateTags(post)).removeImage()
        else
          post,
    ];
    await isar.writeTxn(() => TagService._taggedPostData.putAll(merged));
    TagService._taggedPostIdSet.addAll(merged.map((post) => post.id));
    imported += merged.length;
    progress = 1.0;
    return RestoreOutcome(
        itemId: itemId, importedCount: imported, skippedCount: skipped);
  }

  @override
  Future<RestoreOutcome> applyPackage(BackupPackage pkg,
      {RestorePreflightContext? context}) async {
    final source = await _source(pkg);
    if (source.error != null) {
      return RestoreOutcome(itemId: itemId, failureReason: source.error);
    }
    if (source.data != null) {
      return _applyJson(source.data!);
    }
    TagBackupRestore._tagIdConvertMap.clear();
    await applyIsarHistoryItem(pkg, restore);
    return RestoreOutcome(
        itemId: itemId, importedCount: source.isarCounts?[itemId] ?? 0);
  }

  @override
  Future<Object?> snapshot() async {
    if (_fixture != null) return _fixture.snapshot?.call();
    await IsarRestoreOperator.openIsar();
    final tagService = TagService.to;
    return (
      tags: {
        for (final e in tagService._tagsBox.toMap().entries)
          e.key: TagData(
            id: e.value.id,
            name: e.value.name,
            backgroundColorValue: e.value.backgroundColorValue,
            textColorValue: e.value.textColorValue,
            pinnedPosts: List<int>.of(e.value.pinnedPosts),
          ),
      },
      nextTagId: tagService._nextTagId,
      taggedPosts: [
        for (final post in await TagService._taggedPostData.where().findAll())
          taggedPostToRecord(post),
      ],
    );
  }

  @override
  Future<void> rollback(Object? snapshot) async {
    if (_fixture != null) {
      await _fixture.rollback?.call(snapshot);
      return;
    }
    if (snapshot
        is ({
          Map<dynamic, TagData> tags,
          int nextTagId,
          List<Map<String, dynamic>> taggedPosts
        })) {
      await IsarRestoreOperator.openIsar();
      final tagService = TagService.to;
      await tagService._tagsBox.clear();
      await tagService._tagsBox.putAll(snapshot.tags);
      tagService._nextTagId = snapshot.nextTagId;
      tagService._tagsMap
        ..clear()
        ..addEntries(snapshot.tags.values
            .map((tag) => MapEntry(tag.name, tag.id)));
      final keepIds = {
        for (final record in snapshot.taggedPosts) record['id'] as int,
      };
      final currentIds =
          await TagService._taggedPostData.where().idProperty().findAll();
      await isar.writeTxn(() async {
        await TagService._taggedPostData.deleteAll(
            currentIds.where((id) => !keepIds.contains(id)).toList());
        await TagService._taggedPostData.putAll([
          for (final record in snapshot.taggedPosts)
            taggedPostFromRecord(record),
        ]);
      });
      TagService._taggedPostIdSet
        ..clear()
        ..addAll(keepIds);
      TagBackupRestore._tagIdConvertMap.clear();
    }
  }

  @override
  Future<bool> canRestore(String dir) async =>
      await hiveBackupFileInDir(dir, HiveBoxName.tags).exists() &&
      await IsarRestoreOperator.backupIsarExist(dir);

  @override
  Future<void> restore(String dir) async {
    TagBackupRestore._tagIdConvertMap.clear();
    await TagBackupRestore._restoreHiveTagData(dir);

    await IsarRestoreOperator.openBackupIsar();
    final count = await _taggedPostData.count();
    final n = (count / _stepNum).ceil();
    final existPostIds = <int>[];
    final newPosts = <TaggedPost>[];

    for (var i = 0; i < n; i++) {
      await IsarRestoreOperator.openBackupIsar();
      final posts = await _taggedPostData
          .where()
          .anyId()
          .offset(i * _stepNum)
          .limit(_stepNum)
          .findAll();

      for (final post in posts) {
        if (post.id.isNormalPost) {
          if (TagService._taggedPostIdSet.contains(post.id)) {
            existPostIds.add(post.id);
          }
          newPosts.add(post);
        } else {
          final newId = TagBackupRestore._convertPostId(post.id);
          if (newId != null) {
            if (TagService._taggedPostIdSet.contains(newId)) {
              existPostIds.add(newId);
            }
            newPosts.add(post.copyWithId(newId));
          } else {
            debugPrint('无法获取新的 ID');
          }
        }
      }

      await IsarRestoreOperator.openIsar();
      final existPosts = await TagService._taggedPostData
          .where()
          .anyOf(existPostIds, (query, postId) => query.idEqualTo(postId))
          .findAll();
      final existPostsMap = HashMap.fromEntries(
          existPosts.map((post) => MapEntry(post.id, post)));

      final toAddPosts = newPosts.map((post) {
        post = _convertTags(post);
        final existPost = existPostsMap[post.id];
        if (existPost != null) {
          existPost.updateTags(post);

          return existPost.removeImage();
        } else {
          return post.removeImage();
        }
      }).toList();
      await isar.writeTxn(() => TagService._taggedPostData.putAll(toAddPosts));

      existPostIds.clear();
      newPosts.clear();
      progress = min((i + 1) * _stepNum, count) / count;
    }
  }
}
