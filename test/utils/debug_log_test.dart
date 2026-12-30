import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nmbxd/app/data/services/settings.dart';
import 'package:nmbxd/app/utils/debug_log.dart';
import 'package:path/path.dart' as p;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory support;

  setUpAll(() async {
    support = await Directory.systemTemp.createTemp('xiadaoex_debug_log_');
    const channel = MethodChannel('plugins.flutter.io/path_provider');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          if (call.method == 'getApplicationSupportDirectory') {
            return support.path;
          }
          return null;
        });
  });

  tearDownAll(() async {
    DebugLog.enabled = false;
    DebugLog.folderPath = null;
    if (await support.exists()) {
      await support.delete(recursive: true);
    }
  });

  test('没选日志文件夹时打开开关必须先选文件夹', () {
    bool needsFolder(bool turningOn, bool isWeb, String? folderPath) =>
        SettingsService.debugLogNeedsFolder(
          turningOn: turningOn,
          isWeb: isWeb,
          folderPath: folderPath,
        );

    // 没选文件夹打开开关：先弹选文件夹，取消或失败开关保持关闭。
    expect(needsFolder(true, false, null), isTrue);
    // 已经选过文件夹：打开开关直接生效。
    expect(needsFolder(true, false, '/storage/emulated/0/logs'), isFalse);
    // 关闭开关不拦，也不清除已选文件夹。
    expect(needsFolder(false, false, null), isFalse);
    // 网页版没有本地文件系统，不受限制。
    expect(needsFolder(true, true, null), isFalse);
  });

  test('没有日志时导出返回 null', () async {
    expect(await DebugLog.exportBytes(), isNull);
  });

  test('导出时旧日志在前、当前日志在后合并', () async {
    final logs = Directory(p.join(support.path, 'logs'));
    await File(p.join(logs.path, 'debug.old.log')).writeAsString('old line\n');
    await File(p.join(logs.path, 'debug.log')).writeAsString('new line\n');

    final bytes = await DebugLog.exportBytes();

    expect(bytes, isNotNull);
    expect(utf8.decode(bytes!), 'old line\nnew line\n');
  });

  test('导出前等写入队列落盘，最近一行不丢', () async {
    DebugLog.enabled = true;
    DebugLog.log('queued line');
    DebugLog.enabled = false;

    final bytes = await DebugLog.exportBytes();

    expect(bytes, isNotNull);
    expect(utf8.decode(bytes!), contains('queued line'));
  });

  test('提前选好日志文件夹后日志写到那里，旧日志带过去', () async {
    final folder = await Directory.systemTemp.createTemp(
      'xiadaoex_debug_log_folder_',
    );
    addTearDown(() async {
      if (await folder.exists()) {
        await folder.delete(recursive: true);
      }
    });

    await DebugLog.switchFolder(folder.path);

    expect(DebugLog.folderPath, folder.path);
    final exported = await DebugLog.exportBytes();
    expect(exported, isNotNull);
    expect(utf8.decode(exported!), contains('queued line'));

    DebugLog.enabled = true;
    DebugLog.log('folder line');
    DebugLog.enabled = false;

    await DebugLog.exportBytes();
    final file = File(p.join(folder.path, 'debug.log'));
    expect(await file.readAsString(), contains('folder line'));
  });
}
