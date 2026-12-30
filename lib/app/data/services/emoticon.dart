import 'dart:collection';

import 'package:flutter/foundation.dart';
import 'package:get/get.dart';
import 'package:hive_ce_flutter/hive_flutter.dart';

import '../../utils/backup.dart';
import '../models/emoticon.dart';
import '../models/hive.dart';

class EmoticonListService extends GetxService {
  static final EmoticonListService to = Get.find<EmoticonListService>();

  late final Box<EmoticonData> _emoticonBox;

  final RxBool isReady = false.obs;

  late final ValueListenable<Box<EmoticonData>> emoticonsListenable;

  Iterable<EmoticonData> get emoticons => _emoticonBox.values;

  Future<int> addEmoticon(EmoticonData emoticon) => _emoticonBox.add(emoticon);

  @override
  void onInit() async {
    super.onInit();

    _emoticonBox = await Hive.openBox<EmoticonData>(HiveBoxName.emoticon);

    emoticonsListenable = _emoticonBox.listenable();

    isReady.value = true;
    debugPrint('读取颜文字数据成功');
  }

  @override
  void onClose() async {
    await _emoticonBox.close();
    isReady.value = false;

    super.onClose();
  }
}


class EmoticonListBackupData extends BackupData {
  final List<EmoticonData> Function()? _emoticons;

  @override
  String get title => '自定义颜文字';

  @override
  String get itemId => BackupItemId.emoticon;

  @override
  List<String> get encodings => backupEncodings();

  EmoticonListBackupData({List<EmoticonData> Function()? emoticons})
      : _emoticons = emoticons;

  @override
  Future<Map<String, dynamic>> jsonData() async => {
        'records': [
          for (final emoticon
              in _emoticons?.call() ?? EmoticonListService.to.emoticons)
            {
              'name': emoticon.name,
              'text': emoticon.text,
              'offset': emoticon.offset,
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
    await EmoticonListService.to._emoticonBox.close();

    await copyHiveFileToBackupDir(dir, HiveBoxName.emoticon);
    progress = 1.0;
  }
}

class EmoticonListRestoreData extends RestoreData {
  final RestoreFixture? _fixture;

  @override
  String get title => '自定义颜文字';

  @override
  String get itemId => BackupItemId.emoticon;

  EmoticonListRestoreData({RestoreFixture? fixture}) : _fixture = fixture;

  Future<({ValidatedRecords? data, String? error, String? note})> _source(
      BackupPackage pkg) async {
    final section = backupJsonSection(pkg, itemId: itemId);
    String? note;
    if (section.present && !section.corrupt) {
      final data =
          validateRecordSection(section.section, validateEmoticonRecord);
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
      return (data: await _readHiveEmoticons(dir), error: null, note: note);
    } catch (_) {
      return (data: null, error: corruptBackupItemReason, note: null);
    }
  }

  Future<ValidatedRecords> _readHiveEmoticons(String dir) async {
    final box = await Hive.openBox<EmoticonData>(
        hiveBackupName(HiveBoxName.emoticon),
        path: dir);
    try {
      return validateRecordSection([
        for (final emoticon in box.values)
          {
            'name': emoticon.name,
            'text': emoticon.text,
            'offset': emoticon.offset,
          },
      ], validateEmoticonRecord)!;
    } finally {
      await box.close();
      await deleteHiveBackupLockFileInDir(dir, HiveBoxName.emoticon);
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
    final emoticons = [
      for (final record in data.records)
        EmoticonData(
          name: record['name'] as String,
          text: record['text'] as String,
          offset: record['offset'] as int?,
        ),
    ];
    if (_fixture != null) return _fixture.apply(emoticons);
    final service = EmoticonListService.to;
    final set = HashSet.of(service._emoticonBox.values);
    final toAdd = <EmoticonData>[];
    var skipped = data.skipped;
    for (final emoticon in emoticons) {
      if (set.contains(emoticon) || toAdd.contains(emoticon)) {
        skipped++;
      } else {
        toAdd.add(emoticon);
      }
    }
    await service._emoticonBox.addAll(toAdd);
    progress = 1.0;
    return RestoreOutcome(
      itemId: itemId,
      importedCount: toAdd.length,
      skippedCount: skipped,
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
      for (final e in EmoticonListService.to._emoticonBox.toMap().entries)
        e.key: e.value.copy(),
    };
  }

  @override
  Future<void> rollback(Object? snapshot) async {
    if (_fixture != null) {
      await _fixture.rollback?.call(snapshot);
      return;
    }
    if (snapshot is Map<dynamic, EmoticonData>) {
      final box = EmoticonListService.to._emoticonBox;
      await box.clear();
      await box.putAll(snapshot);
    }
  }

  @override
  Future<bool> canRestore(String dir) =>
      hiveBackupFileInDir(dir, HiveBoxName.emoticon).exists();

  @override
  Future<void> restore(String dir) async {
    final data = await _readHiveEmoticons(dir);
    await _apply(data);
  }
}
