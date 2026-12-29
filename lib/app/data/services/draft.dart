import 'package:flutter/foundation.dart';
import 'package:get/get.dart';
import 'package:hive_ce_flutter/hive_flutter.dart';

import '../../utils/backup.dart';
import '../models/draft.dart';
import '../models/hive.dart';

class PostDraftListService extends GetxService {
  static final PostDraftListService to = Get.find<PostDraftListService>();

  late final Box<PostDraftData> _draftBox;

  final RxBool isReady = false.obs;

  late final ValueListenable<Box<PostDraftData>> draftListListenable;

  int get length => _draftBox.length;

  PostDraftData? draft(int index) => _draftBox.getAt(index);

  int? draftKey(int index) => _draftBox.keyAt(index);

  Future<int> addDraft(PostDraftData draft) => _draftBox.add(draft);

  List<PostDraftData> get drafts => _draftBox.values.toList();

  Future<void> addDrafts(Iterable<PostDraftData> drafts) =>
      _draftBox.addAll(drafts);

  Future<int> clear() => _draftBox.clear();

  @override
  void onInit() async {
    super.onInit();

    _draftBox = await Hive.openBox<PostDraftData>(HiveBoxName.draft);

    draftListListenable = _draftBox.listenable();

    isReady.value = true;
    debugPrint('读取草稿数据成功');
  }

  @override
  void onClose() async {
    await _draftBox.close();
    isReady.value = false;

    super.onClose();
  }
}

/// 备份往返用的草稿清单：剥掉图片和水印标记，
/// 只有图片、没有文字的草稿跳过。
List<PostDraftData> draftsWithoutImages(Iterable<PostDraftData> drafts) =>
    drafts.map((draft) => draft.copyWithoutImage()).nonNulls.toList();


/// 草稿备份不带图片。沿用旧备份格式，往备份目录写一份
/// 剥掉图片的 draft_backup.hive，恢复入口不变；
/// 同时写 draft.json，网页端与原生端靠它往返。
class PostDraftListBackupData extends BackupData {
  final List<PostDraftData> Function()? _drafts;

  @override
  String get title => '草稿';

  @override
  String get subTitle => '不带图片';

  @override
  String get itemId => BackupItemId.draft;

  @override
  List<String> get encodings => backupEncodings();

  PostDraftListBackupData({List<PostDraftData> Function()? drafts})
      : _drafts = drafts;

  List<PostDraftData> get _strippedDrafts => draftsWithoutImages(
      _drafts?.call() ?? PostDraftListService.to.drafts);

  @override
  Future<Map<String, dynamic>> jsonData() async => {
        'records': [
          for (final draft in _strippedDrafts)
            {
              'title': draft.title,
              'name': draft.name,
              'content': draft.content,
            },
        ],
      };

  @override
  Future<void> backup(String dir) async {
    await writeBackupJsonFile(dir, itemId, await jsonData());
    if (kIsWeb) {
      progress = 1.0;
      return;
    }
    final box = await Hive.openBox<PostDraftData>(
      hiveBackupName(HiveBoxName.draft),
      path: dir,
    );
    try {
      await box.clear();
      await box.addAll(_strippedDrafts);
    } finally {
      await box.close();
      await deleteHiveBackupLockFileInDir(dir, HiveBoxName.draft);
    }
    progress = 1.0;
  }
}

class PostDraftListRestoreData extends RestoreData {
  final RestoreFixture? _fixture;

  @override
  String get title => '草稿';

  @override
  String get subTitle => '不带图片，不会覆盖现有草稿';

  @override
  String get itemId => BackupItemId.draft;

  PostDraftListRestoreData({RestoreFixture? fixture}) : _fixture = fixture;

  Future<({ValidatedRecords? data, String? error, String? note})> _source(
      BackupPackage pkg) async {
    final section = backupJsonSection(pkg, itemId: itemId);
    String? note;
    if (section.present && !section.corrupt) {
      final data = validateRecordSection(section.section, validateDraftRecord);
      if (data != null) return (data: data, error: null, note: null);
      return (data: null, error: corruptBackupItemReason, note: null);
    }
    if (section.corrupt) {
      note = 'JSON 数据损坏，已改用原生格式数据。';
    }
    if (pkg.entryBytes(itemId, BackupEncoding.hive) == null) {
      return (
        data: null,
        error:
            section.corrupt ? corruptBackupItemReason : missingBackupItemReason,
        note: null
      );
    }
    if (kIsWeb) {
      return (data: null, error: nativeOnlyBackupItemReason, note: null);
    }
    final dir = pkg.extractedDir;
    if (dir == null) {
      return (data: null, error: '备份包还没有解压，无法读取原生格式数据。', note: null);
    }
    try {
      return (data: await _readHiveDrafts(dir), error: null, note: note);
    } catch (_) {
      return (data: null, error: corruptBackupItemReason, note: null);
    }
  }

  /// 读旧 Hive 草稿并剥掉图片：只有图片的跳过计数。
  Future<ValidatedRecords> _readHiveDrafts(String dir) async {
    final box = await Hive.openBox<PostDraftData>(
        hiveBackupName(HiveBoxName.draft),
        path: dir);
    try {
      final records = <Map<String, dynamic>>[];
      var skipped = 0;
      for (final draft in box.values) {
        final stripped = draft.copyWithoutImage();
        if (stripped == null) {
          skipped++;
        } else {
          records.add({
            'title': stripped.title,
            'name': stripped.name,
            'content': stripped.content,
          });
        }
      }
      return ValidatedRecords(records, skipped);
    } finally {
      await box.close();
      await deleteHiveBackupLockFileInDir(dir, HiveBoxName.draft);
    }
  }

  @override
  Future<RestorePreflight> preflight(BackupPackage pkg,
      {RestorePreflightContext? context}) async {
    final reason = pkg.incompatibilityReason(itemId);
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
    final drafts = [
      for (final record in data.records)
        PostDraftData(
          title: record['title'] as String?,
          name: record['name'] as String?,
          content: record['content'] as String?,
        ),
    ];
    if (_fixture != null) return _fixture.apply(drafts);
    await PostDraftListService.to.addDrafts(drafts);
    progress = 1.0;
    return RestoreOutcome(
      itemId: itemId,
      importedCount: drafts.length,
      skippedCount: data.skipped,
    );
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
      for (final e in PostDraftListService.to._draftBox.toMap().entries)
        e.key: e.value.copy(),
    };
  }

  @override
  Future<void> rollback(Object? snapshot) async {
    if (_fixture != null) {
      await _fixture.rollback?.call(snapshot);
      return;
    }
    if (snapshot is Map<dynamic, PostDraftData>) {
      final box = PostDraftListService.to._draftBox;
      await box.clear();
      await box.putAll(snapshot);
    }
  }

  @override
  Future<bool> canRestore(String dir) =>
      hiveBackupFileInDir(dir, HiveBoxName.draft).exists();

  @override
  Future<void> restore(String dir) async {
    // 先把备份里的草稿全部读出来并剥掉图片，读坏了就抛错，
    // 已有草稿一条都不动；读好后追加，不覆盖现有草稿。
    final data = await _readHiveDrafts(dir);
    await _apply(data);
  }
}
