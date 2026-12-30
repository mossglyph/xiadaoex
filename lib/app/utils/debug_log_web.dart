import 'dart:typed_data';

/// 网页版没有本地文件系统，调试日志为空实现。
class DebugLog {
  static bool enabled = false;

  static String? folderPath;

  static Future<void> switchFolder(String? path) async {
    folderPath = path;
  }

  static void log(String message) {}

  static Future<Uint8List?> exportBytes() async => null;
}
