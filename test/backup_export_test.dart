import 'package:flutter_test/flutter_test.dart';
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
