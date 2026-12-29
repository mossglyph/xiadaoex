import 'dart:convert';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nmbxd/app/data/services/settings.dart';
import 'package:nmbxd/app/utils/backup_package.dart';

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
    test('缺键不产生值', () {
      final result = validateSettings({'showImage': false});
      expect(result.accepted, {'showImage': false});
      expect(result.skipped, 0);
      expect(result.unknown, 0);
    });

    test('未知键与 isDarkMode 按未知忽略', () {
      final result = validateSettings({
        'isDarkMode': true,
        'noSuchKey': 1,
        'showImage': true,
      });
      expect(result.accepted, {'showImage': true});
      expect(result.unknown, 2);
      expect(result.skipped, 0);
    });

    test('类型错误与超范围跳过', () {
      final result = validateSettings({
        'showImage': 'yes',
        'connectionTimeout': 0,
        'splitPaneRatio': 0.9,
        'cacheImageCount': 100,
      });
      expect(result.accepted, {'cacheImageCount': 100});
      expect(result.skipped, 3);
    });

    test('整数与小数安全转换', () {
      final result = validateSettings({
        'connectionTimeout': 20.0,
        'postContentFontSize': 15,
        'cacheImageCount': 1.5,
      });
      expect(result.accepted['connectionTimeout'], 20);
      expect(result.accepted['connectionTimeout'], isA<int>());
      expect(result.accepted['postContentFontSize'], 15.0);
      expect(result.accepted['postContentFontSize'], isA<double>());
      expect(result.accepted.containsKey('cacheImageCount'), isFalse);
      expect(result.skipped, 1);
    });

    test('枚举不认识时跳过，认识时接受', () {
      final result = validateSettings({'themeMode': 'sepia'});
      expect(result.accepted, isEmpty);
      expect(result.skipped, 1);
      expect(validateSettings({'themeMode': 'dark'}).accepted, {
        'themeMode': 'dark',
      });
    });

    test('feedId 与 initialForum 可校验', () {
      final result = validateSettings({
        'feedId': 'abc',
        'initialForum': {
          'id': 1,
          'name': '综合线',
          'maxPage': 20,
          'isTimeline': true,
        },
      });
      expect(result.accepted['feedId'], 'abc');
      expect((result.accepted['initialForum'] as Map)['name'], '综合线');
      expect(result.skipped, 0);
    });

    test('字重按应用内档位刻度导出再预检不跳过', () {
      for (var weight = SettingsService.minFontWeight;
          weight <= SettingsService.maxFontWeight;
          weight++) {
        final exported = filteredSettingsValues({
          'postHeaderFontWeight': weight,
          'postContentFontWeight': weight,
        });
        final result = validateSettings(exported);
        expect(result.accepted, exported);
        expect(result.skipped, 0);
      }
      final defaults = validateSettings(filteredSettingsValues({
        'postHeaderFontWeight': SettingsService.defaultFontWeight,
        'postContentFontWeight': SettingsService.defaultFontWeight,
      }));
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
}
