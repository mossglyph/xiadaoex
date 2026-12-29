import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:hive_ce/hive.dart';
import 'package:nmbxd/app/data/models/draft.dart';
import 'package:nmbxd/app/data/models/emoticon.dart';
import 'package:nmbxd/app/data/models/tag.dart';
import 'package:nmbxd/app/data/services/blacklist.dart';
import 'package:nmbxd/app/data/services/draft.dart';
import 'package:nmbxd/app/data/services/emoticon.dart';
import 'package:nmbxd/app/data/services/forum.dart';
import 'package:nmbxd/app/data/services/settings.dart';
import 'package:nmbxd/app/data/services/tag_web.dart' as tag_web;
import 'package:nmbxd/app/data/services/user.dart';
import 'package:nmbxd/app/utils/backup.dart';
import 'package:nmbxd/app/utils/history_web.dart' as history_web;
import 'package:nmbxd/app/utils/isar_web.dart' as isar_web;
import 'package:nmbxd/app/utils/reference_web.dart' as reference_web;

/// 用条目和清单拼一个新格式备份包。
BackupPackage makePackage(Map<String, Object?> jsonEntries) {
  final entries = <String, List<int>>{
    for (final e in jsonEntries.entries)
      '${e.key}.json': utf8.encode(jsonEncode(e.value)),
  };
  final manifest = buildBackupManifest([
    for (final id in jsonEntries.keys)
      BackupManifestItem(
        id: id,
        encodings: const [BackupEncoding.json],
        files: {BackupEncoding.json: '$id.json'},
      ),
  ]);
  return decodeBackupPackage(encodeBackupPackage(entries, manifest));
}

/// 捕获规范化数据的夹具，顺带验证 snapshot / rollback 通道。
class Capture {
  Object? normalized;
  Object? snapshotValue;
  Object? rolledBack;

  RestoreFixture get fixture => RestoreFixture(
    snapshot: () async => snapshotValue = 'before',
    apply: (data) async {
      normalized = data;
      return const RestoreOutcome(itemId: 'fixture', importedCount: 1);
    },
    rollback: (snapshot) async => rolledBack = snapshot,
  );
}

Map<String, dynamic> browseRecord(int id, int browseTime) => {
  'id': id,
  'forumId': 4,
  'replyCount': 3,
  'postTime': 1700000000000,
  'userHash': 'hash$id',
  'name': '',
  'title': '标题$id',
  'content': '正文$id',
  'isSage': false,
  'isAdmin': false,
  'isHidden': false,
  'browseTime': browseTime,
  'browsePage': 1,
  'browsePostId': id,
  'onlyPoBrowsePage': null,
  'onlyPoBrowsePostId': null,
  'hasImage': false,
};

Map<String, dynamic> postRecord(int id, int? postId) => {
  'id': id,
  'postId': postId,
  'forumId': 4,
  'postTime': 1700000000000,
  'userHash': 'hash',
  'name': null,
  'title': null,
  'content': '发串$id',
  'isAdmin': false,
  'hasImage': false,
};

Map<String, dynamic> replyRecord(int id, int? postId) => {
  'id': id,
  'mainPostId': 100,
  'postId': postId,
  'forumId': 4,
  'postTime': 1700000001000,
  'userHash': 'hash',
  'name': null,
  'title': null,
  'content': '回串$id',
  'isAdmin': false,
  'page': 1,
  'hasImage': false,
};

void main() {
  group('设置', () {
    test('导出只写键表内的键，路径键不导出，initialForum 转 map', () async {
      final backup = SettingsBackupData(
        values: () => {
          'showImage': false,
          'feedId': 'feed-1',
          'saveImagePath': r'D:\Pictures',
          'debugLogFolderPath': r'D:\Logs',
          'isDarkMode': true,
          'initialForum': {
            'id': 1,
            'name': '综合线',
            'maxPage': 20,
            'isTimeline': true,
          },
        },
      );
      expect(backup.itemId, BackupItemId.settings);
      final json = await backup.jsonData();
      expect(json.keys, containsAll(['showImage', 'feedId', 'initialForum']));
      expect(json.containsKey('saveImagePath'), isFalse);
      expect(json.containsKey('debugLogFolderPath'), isFalse);
      expect(json.containsKey('isDarkMode'), isFalse);
      expect((json['initialForum'] as Map)['name'], '综合线');
    });

    test('恢复校验：缺键保留、未知键与类型错误跳过、feedId 单独一项', () async {
      final pkg = makePackage({
        BackupItemId.settings: {
          'showImage': false,
          'connectionTimeout': '15',
          'noSuchKey': 1,
          'isDarkMode': true,
          'feedId': 'feed-2',
          'initialForum': {'id': 2, 'name': '欢乐恶搞', 'maxPage': 20},
        },
      });
      final capture = Capture();
      final restore = SettingsRestoreData(fixture: capture.fixture);
      final preflight = await restore.preflight(pkg);
      expect(preflight.importableCount, 2);
      expect(preflight.skippedCount, 3);
      await restore.applyPackage(pkg);
      final accepted = capture.normalized as Map<String, dynamic>;
      expect(accepted['showImage'], isFalse);
      expect(accepted.containsKey('feedId'), isFalse);
      expect((accepted['initialForum'] as Map)['id'], 2);

      final feedCapture = Capture();
      final feedRestore = FeedIdRestoreData(fixture: feedCapture.fixture);
      expect((await feedRestore.preflight(pkg)).importableCount, 1);
      await feedRestore.applyPackage(pkg);
      expect(feedCapture.normalized, 'feed-2');
    });
  });

  group('草稿', () {
    test('带图片草稿导出 JSON 无图片，只有图片的跳过', () async {
      final image = Uint8List.fromList([1, 2, 3, 4]);
      final backup = PostDraftListBackupData(
        drafts: () => [
          PostDraftData(
            title: '标题',
            content: '正文',
            imageData: image,
            isWatermark: true,
          ),
          PostDraftData(imageData: image),
        ],
      );
      final json = await backup.jsonData();
      final records = json['records'] as List;
      expect(records.length, 1);
      expect(jsonEncode(json).contains('image'), isFalse);
      expect(jsonEncode(json).contains('isWatermark'), isFalse);

      final pkg = makePackage({BackupItemId.draft: json});
      final capture = Capture();
      final restore = PostDraftListRestoreData(fixture: capture.fixture);
      expect((await restore.preflight(pkg)).importableCount, 1);
      await restore.applyPackage(pkg);
      final drafts = capture.normalized as List<PostDraftData>;
      expect(drafts.single.content, '正文');
      expect(drafts.single.imageData, isNull);
      expect(drafts.single.isWatermark, isNull);
    });

    test('导入带图片字段的旧 JSON 草稿剥离图片', () async {
      final pkg = makePackage({
        BackupItemId.draft: {
          'records': [
            {
              'title': '旧标题',
              'content': '旧正文',
              'imageData': [9, 9, 9],
              'isWatermark': true,
            },
            {
              'imageData': [1, 2],
            },
            {'content': 42},
          ],
        },
      });
      final capture = Capture();
      final restore = PostDraftListRestoreData(fixture: capture.fixture);
      final preflight = await restore.preflight(pkg);
      expect(preflight.importableCount, 1);
      expect(preflight.skippedCount, 2);
      await restore.applyPackage(pkg);
      final drafts = capture.normalized as List<PostDraftData>;
      expect(drafts.single.title, '旧标题');
      expect(drafts.single.imageData, isNull);
    });
  });

  group('黑名单、颜文字、版块、饼干', () {
    test('黑名单三项 JSON 往返，坏记录跳过', () async {
      final backup = BlacklistBackupData(
        data: () => {
          BackupItemId.forumBlacklist: [
            {'forumId': 4, 'timelineId': 1},
            {'forumId': 'x', 'timelineId': 1},
          ],
          BackupItemId.postBlacklist: [111, 'bad', 222],
          BackupItemId.userBlacklist: ['hash-a', '', 'hash-b'],
        },
      );
      final pkg = makePackage({
        BackupItemId.blacklist: await backup.jsonData(),
      });

      final forumCapture = Capture();
      final forumRestore = ForumBlacklistRestoreData(
        fixture: forumCapture.fixture,
      );
      final forumPreflight = await forumRestore.preflight(pkg);
      expect(forumPreflight.importableCount, 1);
      expect(forumPreflight.skippedCount, 1);
      await forumRestore.applyPackage(pkg);
      expect((forumCapture.normalized as List).length, 1);

      final postCapture = Capture();
      final postRestore = PostBlacklistRestoreData(
        fixture: postCapture.fixture,
      );
      expect((await postRestore.preflight(pkg)).skippedCount, 1);
      await postRestore.applyPackage(pkg);
      expect(postCapture.normalized, [111, 222]);

      final userCapture = Capture();
      final userRestore = UserBlacklistRestoreData(
        fixture: userCapture.fixture,
      );
      await userRestore.applyPackage(pkg);
      expect(userCapture.normalized, ['hash-a', 'hash-b']);
    });

    test('颜文字往返，关键字段坏的跳过', () async {
      final backup = EmoticonListBackupData(
        emoticons: () => [EmoticonData(name: '笑', text: '(^_^)')],
      );
      final json = await backup.jsonData();
      (json['records'] as List).add({'name': '', 'text': 'x'});
      final pkg = makePackage({BackupItemId.emoticon: json});
      final capture = Capture();
      final restore = EmoticonListRestoreData(fixture: capture.fixture);
      final preflight = await restore.preflight(pkg);
      expect(preflight.importableCount, 1);
      expect(preflight.skippedCount, 1);
      await restore.applyPackage(pkg);
      final emoticons = capture.normalized as List<EmoticonData>;
      expect(emoticons.single.text, '(^_^)');
    });

    test('旧版块夹具：没有分组和树也能导入，坏版块跳过', () async {
      final pkg = makePackage({
        BackupItemId.forums: {
          'forums': [
            {
              'id': 4,
              'name': '欢乐恶搞',
              'maxPage': 20,
              'userDefinedName': '恶搞',
              'isHidden': true,
            },
            {'id': 'x', 'name': '坏版块', 'maxPage': 20},
            {'id': 5, 'name': '漫画', 'maxPage': '20'},
          ],
        },
      });
      final capture = Capture();
      final restore = ForumListRestoreData(fixture: capture.fixture);
      final preflight = await restore.preflight(pkg);
      expect(preflight.importableCount, 1);
      expect(preflight.skippedCount, 2);
      await restore.applyPackage(pkg);
      final data = capture.normalized as Map<String, dynamic>;
      final forums = data['forums'] as List;
      expect(forums.length, 1);
      expect((forums.single as Map)['userDefinedName'], '恶搞');
      expect(data.containsKey('tree'), isFalse);
    });

    test('饼干只导备注颜色和已删除标记，凭据字段被剥掉', () async {
      final record = validateCookieRecord({
        'name': '饼干A',
        'userHash': 'secret-hash',
        'id': 123,
        'note': '备注',
        'colorValue': 0xff112233,
        'deleted': true,
      })!;
      expect(record.containsKey('userHash'), isFalse);
      expect(record.containsKey('id'), isFalse);
      expect(record['note'], '备注');
      expect(record['deleted'], isTrue);

      final backup = CookiesBackupData(records: () => [record]);
      final pkg = makePackage({BackupItemId.cookies: await backup.jsonData()});
      final capture = Capture();
      final restore = CookiesRestoreData(fixture: capture.fixture);
      expect((await restore.preflight(pkg)).importableCount, 1);
      await restore.applyPackage(pkg);
      final records = capture.normalized as List;
      expect((records.single as Map)['name'], '饼干A');
    });
  });

  group('记录校验与合并计划', () {
    test('引用不存在串号跳过', () {
      final result = validateRecordSection([
        {'id': 100, 'mainPostId': 100, 'accuratePage': 1},
        {'mainPostId': 100},
        {'id': 0, 'mainPostId': 100},
        {'id': 101},
        'bad',
      ], validateReferenceRecord)!;
      expect(result.records.length, 1);
      expect(result.skipped, 4);
    });

    test('浏览合并按 browseTime，发串异常键去重并给转换', () {
      final browsePlan = planBrowseHistoryMerge(
        {1: 2000},
        [browseRecord(1, 1000), browseRecord(1, 3000), browseRecord(2, 1000)],
      );
      expect(browsePlan.toPut.map((r) => r['id']), [1, 2]);
      expect(browsePlan.skipped, 1);

      final existingAbnormal = postRecord(7, null);
      final plan = planPostReplyHistoryMerge(
        existingNormalPostIds: {555},
        existingAbnormalKeys: {
          abnormalHistoryKey(existingAbnormal, isReply: false): 7,
        },
        incoming: [
          postRecord(1, 555),
          postRecord(2, 666),
          {...postRecord(3, null), 'content': '发串7'},
          postRecord(4, null),
          {...postRecord(5, null), 'content': '发串4'},
        ],
        isReply: false,
      );
      expect(plan.toAddNormal.length, 1);
      expect(plan.toAddAbnormal.length, 1);
      expect(plan.convertEntries[3], 7);
      expect(plan.duplicateAbnormalSourceIds[5], 4);
      expect(plan.skipped, 3);
    });

    test('标签串号转换：历史没导入时异常串号转换不了', () {
      const twoPow32 = 4294967296;
      expect(
        convertTaggedPostId(
          123,
          postConvertMap: const {},
          replyConvertMap: const {},
        ),
        123,
      );
      expect(
        convertTaggedPostId(
          twoPow32 + 7,
          postConvertMap: const {7: 9},
          replyConvertMap: const {},
        ),
        twoPow32 + 9,
      );
      expect(
        convertTaggedPostId(
          twoPow32 + 7,
          postConvertMap: const {},
          replyConvertMap: const {},
        ),
        isNull,
      );
      expect(
        convertTaggedPostId(
          2 * twoPow32 + 3,
          postConvertMap: const {},
          replyConvertMap: const {3: 4},
        ),
        2 * twoPow32 + 4,
      );
    });
  });

  group('内层文件损坏', () {
    test('一项 JSON 损坏标不兼容，其他项继续', () async {
      final entries = <String, List<int>>{
        'settings.json': utf8.encode('{not json'),
        'draft.json': utf8.encode(
          jsonEncode({
            'records': [
              {'content': '还能导入'},
            ],
          }),
        ),
      };
      final manifest = buildBackupManifest([
        const BackupManifestItem(
          id: BackupItemId.settings,
          encodings: [BackupEncoding.json],
          files: {BackupEncoding.json: 'settings.json'},
        ),
        const BackupManifestItem(
          id: BackupItemId.draft,
          encodings: [BackupEncoding.json],
          files: {BackupEncoding.json: 'draft.json'},
        ),
      ]);
      final pkg = decodeBackupPackage(encodeBackupPackage(entries, manifest));

      final settingsPreflight = await SettingsRestoreData().preflight(pkg);
      expect(settingsPreflight.isCompatible, isFalse);
      expect(settingsPreflight.incompatibleReason, contains('损坏'));

      final capture = Capture();
      final draftRestore = PostDraftListRestoreData(fixture: capture.fixture);
      final draftPreflight = await draftRestore.preflight(pkg);
      expect(draftPreflight.isCompatible, isTrue);
      expect(draftPreflight.importableCount, 1);
      await draftRestore.applyPackage(pkg);
      expect((capture.normalized as List).length, 1);
    });
  });

  group('网页端历史标签往返', () {
    late Directory root;
    late tag_web.TagService tagService;

    setUpAll(() async {
      root = await Directory.systemTemp.createTemp('backup_items_test');
      Hive.init(root.path);
      if (!Hive.isAdapterRegistered(11)) {
        Hive.registerAdapter(TagDataAdapter());
      }
      isar_web.webBrowseHistoryBox = await Hive.openBox<Map>(
        'webBrowseHistory',
      );
      isar_web.webPostHistoryBox = await Hive.openBox<Map>('webPostHistory');
      isar_web.webReplyHistoryBox = await Hive.openBox<Map>('webReplyHistory');
      isar_web.webReferencesBox = await Hive.openBox<Map>('webReferences');
      isar_web.webTaggedPostsBox = await Hive.openBox<Map>('webTaggedPosts');
      tagService = Get.put(tag_web.TagService());
      while (!tagService.isReady.value) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
    });

    tearDownAll(() async {
      await Hive.close();
      Get.reset();
      await root.delete(recursive: true);
    });

    test('原生形状 JSON 导入网页盒，网页导出再导入往返一致', () async {
      const twoPow32 = 4294967296;
      // 原生端导出的 history.json 形状（字段与网页 toMap 对齐）。
      final nativeJson = <String, dynamic>{
        BackupItemId.browseHistory: [browseRecord(100, 2000)],
        BackupItemId.postHistory: [postRecord(7, null), postRecord(8, 555)],
        BackupItemId.replyHistory: [replyRecord(9, null)],
        BackupItemId.tags: {
          'tags': [
            {
              'id': 0,
              'name': '收藏',
              'backgroundColorValue': null,
              'textColorValue': null,
              'pinnedPosts': [twoPow32 + 7, 100],
            },
          ],
          'taggedPosts': [
            {
              'id': twoPow32 + 7,
              'forumId': 4,
              'postTime': 1700000000000,
              'userHash': 'hash',
              'name': '',
              'title': '',
              'content': '发串7',
              'isAdmin': false,
              'hasImage': false,
              'taggedTime': 1700000002000,
              'tags': [0],
            },
            {
              'id': 100,
              'forumId': 4,
              'postTime': 1700000000000,
              'userHash': 'hash100',
              'name': '',
              'title': '标题100',
              'content': '正文100',
              'isAdmin': false,
              'hasImage': false,
              'taggedTime': 1700000002000,
              'tags': [0],
            },
          ],
        },
        BackupItemId.references: [
          {
            'id': 100,
            'postTime': 1700000000000,
            'mainPostId': 100,
            'accuratePage': 1,
            'fuzzyPage': null,
          },
          {'id': 0, 'mainPostId': 100},
        ],
      };
      final pkg = makePackage({BackupItemId.history: nativeJson});

      // 标签依赖历史：没选历史时异常引用标跳过，选了不跳。
      final tagRestore = tag_web.TagRestoreData();
      final withoutHistory = await tagRestore.preflight(
        pkg,
        context: const RestorePreflightContext(
          selectedItemIds: {BackupItemId.tags},
        ),
      );
      expect(withoutHistory.skippedCount, greaterThan(0));
      expect(withoutHistory.note, contains('没选'));
      final withHistory = await tagRestore.preflight(
        pkg,
        context: const RestorePreflightContext(
          selectedItemIds: {
            BackupItemId.postHistory,
            BackupItemId.replyHistory,
            BackupItemId.tags,
          },
        ),
      );
      expect(withHistory.skippedCount, 0);

      final browseOutcome = await history_web.BrowseDataHistoryRestoreData()
          .applyPackage(pkg);
      expect(browseOutcome.importedCount, 1);
      final postOutcome = await history_web.PostHistoryRestoreData()
          .applyPackage(pkg);
      expect(postOutcome.importedCount, 2);
      final replyOutcome = await history_web.ReplyHistoryRestoreData()
          .applyPackage(pkg);
      expect(replyOutcome.importedCount, 1);
      final tagOutcome = await tagRestore.applyPackage(pkg);
      expect(tagOutcome.importedCount, 3);
      expect(tagOutcome.skippedCount, 0);
      final referenceOutcome = await reference_web.ReferencesRestoreData()
          .applyPackage(pkg);
      expect(referenceOutcome.importedCount, 1);
      expect(referenceOutcome.skippedCount, 1);

      // 网页导出。
      final exported = await isar_web.IsarBackupData().jsonData();
      expect((exported[BackupItemId.browseHistory] as List).length, 1);
      expect((exported[BackupItemId.postHistory] as List).length, 2);
      final exportedTags = (exported[BackupItemId.tags] as Map)
          .cast<String, dynamic>();
      expect((exportedTags['tags'] as List).length, 1);
      expect((exportedTags['taggedPosts'] as List).length, 2);

      // 网页导出给原生端：纯合并计划能吃下导出的发串记录。
      final exportedPosts = validateRecordSection(
        exported[BackupItemId.postHistory],
        validatePostHistoryRecord,
      )!;
      final nativePlan = planPostReplyHistoryMerge(
        existingNormalPostIds: const {},
        existingAbnormalKeys: const {},
        incoming: exportedPosts.records,
        isReply: false,
      );
      expect(nativePlan.toAddCount, 2);

      // 清空后用网页导出的包再导入，数量一致。
      await isar_web.webBrowseHistoryBox.clear();
      await isar_web.webPostHistoryBox.clear();
      await isar_web.webReplyHistoryBox.clear();
      await isar_web.webTaggedPostsBox.clear();
      await isar_web.webReferencesBox.clear();
      final roundTripPkg = makePackage({BackupItemId.history: exported});
      expect(
        (await history_web.BrowseDataHistoryRestoreData().applyPackage(
          roundTripPkg,
        )).importedCount,
        1,
      );
      expect(
        (await history_web.PostHistoryRestoreData().applyPackage(
          roundTripPkg,
        )).importedCount,
        2,
      );
      expect(
        (await tag_web.TagRestoreData().applyPackage(
          roundTripPkg,
        )).skippedCount,
        0,
      );
      expect(isar_web.webTaggedPostsBox.length, 2);
      expect(tagService.tagsCount, 1);
    });

    test('网页盒快照回滚恢复原状', () async {
      final restore = history_web.BrowseDataHistoryRestoreData();
      final snapshot = await restore.snapshot();
      final before = isar_web.webBrowseHistoryBox.length;
      final pkg = makePackage({
        BackupItemId.history: {
          BackupItemId.browseHistory: [browseRecord(200, 3000)],
        },
      });
      await restore.applyPackage(pkg);
      expect(isar_web.webBrowseHistoryBox.length, before + 1);
      await restore.rollback(snapshot);
      expect(isar_web.webBrowseHistoryBox.length, before);
    });
  });
}
