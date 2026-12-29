import 'package:flutter/foundation.dart';

import 'backup.dart';

Future<String> runNativeBackupData(
  String saveDir,
  List<BackupData> list,
  ValueSetter<int> setCompleteNum,
) {
  throw UnsupportedError('Web 端请使用统一 zip 备份导出');
}

Future<ExtractedBackupDir> unzipNativeBackupFile(String backupFile) {
  throw UnsupportedError('Web 端备份包不解压到目录');
}

Future<void> writeBackupJsonFile(
  String dir,
  String itemId,
  Map<String, dynamic> data,
) async {}
