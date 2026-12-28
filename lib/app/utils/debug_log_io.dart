import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// 调试日志，默认关闭，开关在高级设置里。
///
/// 打开后写入应用支持目录下的 logs/debug.log，超过 2MB 时轮转到
/// debug.old.log。关闭时 log 直接返回，不写任何文件。
class DebugLog {
  static bool enabled = false;

  static const int _maxBytes = 2 * 1024 * 1024;

  static Future<void> _queue = Future.value();
  static File? _file;

  static Future<File> _logFile() async {
    if (_file != null) return _file!;
    final support = await getApplicationSupportDirectory();
    final dir = Directory(p.join(support.path, 'logs'));
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return _file = File(p.join(dir.path, 'debug.log'));
  }

  static Future<String?> logFilePath() async => (await _logFile()).path;

  static void log(String message) {
    if (!enabled) return;
    final line = '${DateTime.now().toIso8601String()} $message\n';
    _queue = _queue.then((_) async {
      try {
        final file = await _logFile();
        if (await file.exists() && await file.length() > _maxBytes) {
          final old = File(p.join(file.parent.path, 'debug.old.log'));
          if (await old.exists()) await old.delete();
          await file.rename(old.path);
          _file = File(file.path);
        }
        await _file!.writeAsString(line, mode: FileMode.append, flush: true);
      } catch (_) {
        // 日志写失败不影响应用使用。
      }
    });
  }

  /// 在文件管理器里打开日志所在文件夹（桌面平台）。
  static Future<void> openLogFolder() async {
    final file = await _logFile();
    if (!await file.exists()) {
      await file.writeAsString('');
    }
    if (Platform.isWindows) {
      await Process.run('explorer.exe', ['/select,${file.path}']);
    } else if (Platform.isMacOS) {
      await Process.run('open', ['-R', file.path]);
    } else if (Platform.isLinux) {
      await Process.run('xdg-open', [file.parent.path]);
    }
  }
}
