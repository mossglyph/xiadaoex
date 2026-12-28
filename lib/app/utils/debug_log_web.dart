/// 网页版没有本地文件系统，调试日志为空实现。
class DebugLog {
  static bool enabled = false;

  static void log(String message) {}

  static Future<String?> logFilePath() async => null;

  static Future<void> openLogFolder() async {}
}
