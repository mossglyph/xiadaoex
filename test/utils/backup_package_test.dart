import 'dart:convert';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nmbxd/app/data/services/settings.dart';
import 'package:nmbxd/app/utils/backup.dart';

class _FakeBackupData extends BackupData {
  @override
  final String itemId;

  final Map<String, dynamic> data;

  _FakeBackupData(this.itemId, this.data);

  @override
  String get title => itemId;

  @override
  List<String> get encodings => const [BackupEncoding.json];

  @override
  Future<Map<String, dynamic>> jsonData() async => data;

  @override
  Future<void> backup(String dir) async {
    progress = 1.0;
  }
}

void main() {
  group('manifest 往返', () {
    test('编码再解码保留清单与条目', () {
      final manifest = buildBackupManifest([
        const BackupManifestItem(
          id: BackupItemId.settings,
          encodings: [BackupEncoding.json, BackupEncoding.hive],
          files: {
            BackupEncoding.json: 'settings.json',
            BackupEncoding.hive: 'settings_backup.hive',
          },
        ),
        const BackupManifestItem(
          id: BackupItemId.draft,
          encodings: [BackupEncoding.hive],
        ),
      ], exportedAt: DateTime.utc(2026, 12, 29, 7));
      final bytes = encodeBackupPackage({
        'settings.json': utf8.encode('{"showImage":true}'),
        'settings_backup.hive': [1, 2, 3],
        'draft_backup.hive': [4, 5],
      }, manifest);

      final pkg = decodeBackupPackage(bytes);
      expect(pkg.isLegacy, isFalse);
      expect(pkg.manifest.formatVersion, backupFormatVersion);
      expect(pkg.manifest.exportedAt, DateTime.utc(2026, 12, 29, 7));
      expect(pkg.manifest.items.map((e) => e.id), [
        BackupItemId.settings,
        BackupItemId.draft,
      ]);
      expect(pkg.item(BackupItemId.settings)?.encodings, [
        BackupEncoding.json,
        BackupEncoding.hive,
      ]);
      expect(pkg.jsonEntry(BackupItemId.settings), {'showImage': true});
      expect(pkg.entryBytes(BackupItemId.draft, BackupEncoding.hive), [4, 5]);
      expect(pkg.isIncompatible(BackupItemId.settings), isFalse);
    });
  });

  group('旧包识别', () {
    test('无 manifest 时按旧文件名识别', () {
      final archive = Archive()
        ..addFile(ArchiveFile('settings_backup.hive', 2, [1, 2]))
        ..addFile(ArchiveFile('draft_backup.hive', 2, [3, 4]))
        ..addFile(ArchiveFile('history_backup.isar', 2, [5, 6]))
        ..addFile(ArchiveFile('forumblacklist_backup.hive', 1, [7]))
        ..addFile(ArchiveFile('tags_backup.hive', 1, [8]));
      final pkg = decodeBackupPackage(ZipEncoder().encode(archive));

      expect(pkg.isLegacy, isTrue);
      expect(pkg.hasItem(BackupItemId.settings), isTrue);
      expect(pkg.hasItem(BackupItemId.feedId), isTrue);
      expect(pkg.hasItem(BackupItemId.draft), isTrue);
      expect(pkg.hasItem(BackupItemId.forumBlacklist), isTrue);
      expect(pkg.hasItem(BackupItemId.browseHistory), isTrue);
      expect(pkg.hasItem(BackupItemId.references), isTrue);
      expect(
        pkg.item(BackupItemId.tags)?.encodings,
        containsAll([BackupEncoding.hive, BackupEncoding.isar]),
      );
      expect(pkg.entryBytes(BackupItemId.draft, BackupEncoding.hive), [3, 4]);
    });

    test('旧网页端 JSON 转成 entries', () {
      final bytes = utf8.encode(
        jsonEncode({
          'version': 1,
          'exportedAt': '2026-12-29T00:00:00.000Z',
          'webBrowseHistory': {
            '1': {'id': 1},
          },
          'webPostHistory': <String, dynamic>{},
          'webReplyHistory': <String, dynamic>{},
          'webTaggedPosts': {
            '2': {'id': 2},
          },
        }),
      );
      final pkg = decodeBackupPackage(bytes);

      expect(pkg.isLegacy, isTrue);
      expect(pkg.hasItem(BackupItemId.browseHistory), isTrue);
      expect(pkg.hasItem(BackupItemId.tags), isTrue);
      expect(pkg.jsonEntry(BackupItemId.browseHistory), {
        '1': {'id': 1},
      });
      expect(pkg.manifest.exportedAt, DateTime.utc(2026, 12, 29));
    });
  });

  test('zip 损坏抛带中文文案的异常', () {
    expect(
      () => decodeBackupPackage([1, 2, 3, 4, 5]),
      throwsA(
        isA<BackupPackageException>().having(
          (e) => e.message,
          'message',
          contains('未改动现有数据'),
        ),
      ),
    );
  });

  test('清单版本过高时相关项标记不兼容', () {
    final manifest = buildBackupManifest([
      const BackupManifestItem(
        id: BackupItemId.settings,
        encodings: [BackupEncoding.json],
      ),
    ], formatVersion: maxSupportedBackupFormatVersion + 1);
    final pkg = decodeBackupPackage(encodeBackupPackage({}, manifest));

    expect(pkg.isIncompatible(BackupItemId.settings), isTrue);
    expect(pkg.incompatibilityReason(BackupItemId.settings), contains('请升级应用'));
    expect(pkg.isIncompatible(BackupItemId.draft), isFalse);
  });

  group('设置校验', () {
    test('设置校验按表逐项核对接受、跳过与未知计数', () {
      final cases =
          <
            ({
              String name,
              Map<String, dynamic> input,
              Map<String, dynamic> accepted,
              int skipped,
              int unknown,
            })
          >[
            (
              name: '缺键不产生值',
              input: {'showImage': false},
              accepted: {'showImage': false},
              skipped: 0,
              unknown: 0,
            ),
            (
              name: '未知键与 isDarkMode 按未知忽略',
              input: {'isDarkMode': true, 'noSuchKey': 1, 'showImage': true},
              accepted: {'showImage': true},
              skipped: 0,
              unknown: 2,
            ),
            (
              name: '类型错误与超范围跳过',
              input: {
                'showImage': 'yes',
                'connectionTimeout': 0,
                'splitPaneRatio': 0.9,
                'cacheImageCount': 100,
              },
              accepted: {'cacheImageCount': 100},
              skipped: 3,
              unknown: 0,
            ),
            (
              name: '枚举不认识时跳过',
              input: {'themeMode': 'sepia'},
              accepted: {},
              skipped: 1,
              unknown: 0,
            ),
            (
              name: '枚举认识时接受',
              input: {'themeMode': 'dark'},
              accepted: {'themeMode': 'dark'},
              skipped: 0,
              unknown: 0,
            ),
          ];
      for (final c in cases) {
        final result = validateSettings(c.input);
        expect(result.accepted, c.accepted, reason: c.name);
        expect(result.skipped, c.skipped, reason: c.name);
        expect(result.unknown, c.unknown, reason: c.name);
      }

      // 整数与小数安全转换，类型也要对。
      final converted = validateSettings({
        'connectionTimeout': 20.0,
        'postContentFontSize': 15,
        'cacheImageCount': 1.5,
      });
      expect(converted.accepted['connectionTimeout'], 20);
      expect(converted.accepted['connectionTimeout'], isA<int>());
      expect(converted.accepted['postContentFontSize'], 15.0);
      expect(converted.accepted['postContentFontSize'], isA<double>());
      expect(converted.accepted.containsKey('cacheImageCount'), isFalse);
      expect(converted.skipped, 1);

      // feedId 与 initialForum 可校验。
      final forum = validateSettings({
        'feedId': 'abc',
        'initialForum': {
          'id': 1,
          'name': '综合线',
          'maxPage': 20,
          'isTimeline': true,
        },
      });
      expect(forum.accepted['feedId'], 'abc');
      expect((forum.accepted['initialForum'] as Map)['name'], '综合线');
      expect(forum.skipped, 0);
    });

    test('字重按应用内档位刻度导出再预检不跳过', () {
      for (
        var weight = SettingsService.minFontWeight;
        weight <= SettingsService.maxFontWeight;
        weight++
      ) {
        final exported = filteredSettingsValues({
          'postHeaderFontWeight': weight,
          'postContentFontWeight': weight,
        });
        final result = validateSettings(exported);
        expect(result.accepted, exported);
        expect(result.skipped, 0);
      }
      final defaults = validateSettings(
        filteredSettingsValues({
          'postHeaderFontWeight': SettingsService.defaultFontWeight,
          'postContentFontWeight': SettingsService.defaultFontWeight,
        }),
      );
      expect(defaults.skipped, 0);
    });

    test('键表默认值全部能通过自身校验', () {
      final input = <String, dynamic>{
        for (final spec in settingSpecs)
          if (spec.defaultValue != null) spec.key: spec.defaultValue,
      };
      final result = validateSettings(input);
      expect(result.skipped, 0);
      expect(result.unknown, 0);
      expect(result.accepted.length, input.length);
    });
  });

  test('写入失败只回滚该项，其余项继续', () async {
    final state = <String, String>{'a': 'old-a', 'b': 'old-b', 'c': 'old-c'};
    RestoreApplyStep step(String id, {bool fail = false}) => RestoreApplyStep(
      itemId: id,
      snapshot: () async => state[id],
      apply: () async {
        state[id] = 'new-$id';
        if (fail) throw StateError('写入失败');
        return RestoreOutcome(itemId: id, importedCount: 1);
      },
      rollback: (snapshot) async => state[id] = snapshot as String,
    );

    final outcomes = await applyWithRollback([
      step('a'),
      step('b', fail: true),
      step('c'),
    ]);

    expect(state, {'a': 'new-a', 'b': 'old-b', 'c': 'new-c'});
    expect(outcomes.map((e) => e.isSuccess), [true, false, true]);
    expect(outcomes[1].failureReason, contains('写入失败'));
  });

  group('统一 zip 导出', () {
    test('清单列明父项与子项，子项指向父项 JSON', () {
      final items = backupManifestItems([
        _FakeBackupData(BackupItemId.settings, const {}),
        _FakeBackupData(BackupItemId.blacklist, const {}),
        _FakeBackupData(BackupItemId.history, const {}),
        _FakeBackupData(BackupItemId.draft, const {}),
      ]);

      expect(items.map((e) => e.id), [
        BackupItemId.settings,
        BackupItemId.feedId,
        BackupItemId.blacklist,
        BackupItemId.forumBlacklist,
        BackupItemId.postBlacklist,
        BackupItemId.userBlacklist,
        BackupItemId.history,
        BackupItemId.browseHistory,
        BackupItemId.postHistory,
        BackupItemId.replyHistory,
        BackupItemId.tags,
        BackupItemId.references,
        BackupItemId.draft,
      ]);
      final feedId = items.firstWhere((e) => e.id == BackupItemId.feedId);
      expect(feedId.files[BackupEncoding.json], 'settings.json');
      final tags = items.firstWhere((e) => e.id == BackupItemId.tags);
      expect(tags.files[BackupEncoding.json], 'history.json');
    });

    test('勾选的项写 JSON 条目并附 manifest，未勾选的不进包', () async {
      final bytes = await encodeJsonBackupPackage([
        _FakeBackupData(BackupItemId.settings, {'feedId': 'abc'}),
        _FakeBackupData(BackupItemId.history, {
          BackupItemId.tags: {'tags': [], 'taggedPosts': []},
        }),
      ], (_) {});

      final pkg = decodeBackupPackage(bytes);
      expect(pkg.isLegacy, isFalse);
      expect(pkg.entries.keys, contains(backupManifestEntryName));
      expect(pkg.entries.keys, contains('settings.json'));
      expect(pkg.entries.keys, contains('history.json'));
      expect(pkg.hasItem(BackupItemId.draft), isFalse);
      expect(pkg.hasItem(BackupItemId.feedId), isTrue);
      expect(pkg.hasItem(BackupItemId.tags), isTrue);
      expect(pkg.jsonEntry(BackupItemId.settings), {'feedId': 'abc'});
      final section = backupJsonSection(
        pkg,
        itemId: BackupItemId.tags,
        parentItemId: BackupItemId.history,
        sectionKey: BackupItemId.tags,
      );
      expect(section.present, isTrue);
      expect(section.corrupt, isFalse);
    });

    test('子项父项查找', () {
      expect(backupParentItemId(BackupItemId.feedId), BackupItemId.settings);
      expect(
        backupParentItemId(BackupItemId.userBlacklist),
        BackupItemId.blacklist,
      );
      expect(backupParentItemId(BackupItemId.references), BackupItemId.history);
      expect(backupParentItemId(BackupItemId.draft), isNull);
    });
  });
}
