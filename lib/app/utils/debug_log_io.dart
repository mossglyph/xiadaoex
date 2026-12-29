import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// 调试日志，默认关闭，开关在高级设置里。
///
/// 打开后写入用户选好的日志文件夹下的 debug.log，超过 2MB 时
/// 轮转到 debug.old.log。没选文件夹时设置层不打开开关，不写
/// 应用内部目录；旧版本写在内部目录的日志在选文件夹时迁移过去。
/// 关闭时 log 直接返回，不写任何文件。
class DebugLog {
  static bool enabled = false;

  static String? _folderPath;

  /// 用户提前选好的日志文件夹，null 表示用应用内部目录。
  static String? get folderPath => _folderPath;

  static set folderPath(String? path) {
    if (_folderPath == path) return;
    _folderPath = path;
    _file = null;
  }

  static const int _maxBytes = 2 * 1024 * 1024;

  static Future<void> _queue = Future.value();
  static File? _file;

  static Future<File> _logFile() async {
    if (_file != null) return _file!;
    final Directory dir;
    if (_folderPath != null) {
      dir = Directory(_folderPath!);
    } else {
      final support = await getApplicationSupportDirectory();
      dir = Directory(p.join(support.path, 'logs'));
    }
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return _file = File(p.join(dir.path, 'debug.log'));
  }

  /// 切换日志文件夹。先确认新文件夹能写，再把旧日志带过去，
  /// 新位置已有日志时不覆盖。写不了时抛错，位置保持不变。
  static Future<void> switchFolder(String? path) async {
    if (path != null) {
      final dir = Directory(path);
      if (!await dir.exists()) {
        await dir.create(recursive: true);
      }
      final probe = await File(p.join(path, 'debug.log'))
          .open(mode: FileMode.append);
      await probe.close();
    }
    final oldBytes = await exportBytes();
    folderPath = path;
    if (oldBytes != null) {
      final file = await _logFile();
      if (!await file.exists() || await file.length() == 0) {
        await file.writeAsBytes(oldBytes, flush: true);
      }
    }
  }

  /// 读取全部日志内容，轮转的旧日志在前、当前日志在后合并成一份，
  /// 供切换日志文件夹时把旧日志带到新位置。读取前先等写入队列
  /// 落盘，免得最近几行还没写进去。没有任何日志时返回 null。
  static Future<Uint8List?> exportBytes() async {
    await _queue;
    final file = await _logFile();
    final old = File(p.join(file.parent.path, 'debug.old.log'));
    final builder = BytesBuilder(copy: false);
    if (await old.exists()) {
      builder.add(await old.readAsBytes());
    }
    if (await file.exists()) {
      builder.add(await file.readAsBytes());
    }
    final bytes = builder.takeBytes();
    return bytes.isEmpty ? null : bytes;
  }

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
}
