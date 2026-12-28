import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:get/get.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:version/version.dart';

import '../../utils/http_client.dart';
import '../../utils/toast.dart';
import '../../utils/url.dart';
import '../../widgets/dialog.dart';
import 'version_arch.dart';

class CheckAppVersionService extends GetxService {
  static final CheckAppVersionService to = Get.find<CheckAppVersionService>();

  static const Duration _checkUpdatePeriod = Duration(seconds: 10);

  String? _latestVersion;

  String? _updateMessage;

  DateTime? _lastCheckUpdate;

  /// 上一次检查是否失败（网络错误、接口限流、返回内容不合法等）。
  ///
  /// 仓库暂无正式 Release（404）不算失败，视为没有新版本。
  /// 手动检查时靠这个标记区分“检查失败”和“没有新版本”，
  /// 避免把失败误报成没有新版本。
  bool _lastCheckFailed = false;

  bool isReady = false;

  /// 把 Release 的 tag 解析成合法版本号，解析不出来就返回 null。
  ///
  /// 处理 `v` 前缀、`+build` 后缀和首尾空白；空字符串、只有 `v`
  /// 或者乱码都返回 null，调用方据此把这次检查视为失败，
  /// 而不是拿空字符串去和当前版本比较并抛异常。
  static String? parseReleaseTag(String? tag) {
    if (tag == null) {
      return null;
    }
    var version = tag.trim();
    if (version.startsWith('v') || version.startsWith('V')) {
      version = version.substring(1).trim();
    }
    version = version.split('+').first.trim();
    if (version.isEmpty) {
      return null;
    }
    try {
      Version.parse(version);
    } catch (_) {
      return null;
    }
    return version;
  }

  Future<void> _getLatestVersion() async {
    if (!kIsWeb && !GetPlatform.isIOS) {
      try {
        final response = await XdnmbHttpClient().get(
          Uri.parse(Urls.appLatestVersion),
        );
        if (response.statusCode == 404) {
          // 仓库还没有正式 Release，视为没有新版本，不报错。
          _latestVersion = null;
          _lastCheckFailed = false;
          debugPrint('仓库暂无正式 Release，跳过更新检查');
          return;
        }
        if (response.statusCode != 200) {
          // 例如 GitHub API 限流时返回 403，body 里没有 tag_name，
          // 这种响应不能当成版本信息解析，直接视为检查失败。
          _latestVersion = null;
          _lastCheckFailed = true;
          debugPrint('获取应用最新版本失败，接口返回状态码 ${response.statusCode}，本次跳过更新检查');
          return;
        }
        final Map<String, dynamic> data = json.decode(
          utf8.decode(response.bodyBytes),
        );
        final latestVersion = parseReleaseTag(data['tag_name'] as String?);
        if (latestVersion == null) {
          _latestVersion = null;
          _lastCheckFailed = true;
          debugPrint('获取应用最新版本失败，Release 的 tag 不合法，本次跳过更新检查');
          return;
        }
        _latestVersion = latestVersion;
        _lastCheckFailed = false;
        _updateMessage = data['body'] as String?;
        debugPrint('成功获取应用最新版本：$_latestVersion');
      } catch (e) {
        // 自动检查失败只记录原因，不弹错误提示打扰用户；
        // 手动检查时由 checkUpdate 根据 _lastCheckFailed 给出提示。
        _latestVersion = null;
        _lastCheckFailed = true;
        debugPrint('获取应用最新版本失败：$e');
      }
    }
  }

  void _showUpdateDialog(String url) => Get.dialog(
    NewVersionDialog(
      url: url,
      latestVersion: _latestVersion,
      updateMessage: _updateMessage,
    ),
  );

  Future<bool> _hasNewVersion() async {
    final latestVersion = parseReleaseTag(_latestVersion);
    if (latestVersion == null) {
      return false;
    }
    final info = await PackageInfo.fromPlatform();
    final currentVersion = parseReleaseTag(info.version);
    if (currentVersion == null) {
      return false;
    }

    return Version.parse(latestVersion) > Version.parse(currentVersion);
  }

  Future<void> checkAppVersion() async {
    if (!kIsWeb && !GetPlatform.isIOS) {
      while (!isReady) {
        debugPrint('正在等待获取应用最新版本');
        await Future.delayed(const Duration(milliseconds: 500));
      }

      try {
        if (await _hasNewVersion()) {
          final updateUrl = resolvePlatformUpdateUrl();
          if (updateUrl != null) {
            _showUpdateDialog(updateUrl);
          }
        }
      } catch (e) {
        // 启动时的自动检查失败只记录原因，不弹错误提示打扰用户。
        debugPrint('检查应用新版本失败：$e');
      }
    }
  }

  Future<void> checkUpdate() async {
    if (kIsWeb) {
      showToast('网页端无需手动检查安装包更新，刷新页面即可加载部署的新版本');
      return;
    }
    if (!GetPlatform.isIOS &&
        (_lastCheckUpdate == null ||
            DateTime.now().difference(_lastCheckUpdate!) >=
                _checkUpdatePeriod)) {
      try {
        await _getLatestVersion();
        if (_lastCheckFailed) {
          showToast('检查更新失败，请稍后再试。');
        } else if (await _hasNewVersion()) {
          await checkAppVersion();
        } else {
          showToast('没有新版本');
        }
      } catch (e) {
        debugPrint('手动检查更新失败：$e');
        showToast('检查更新失败，请稍后再试。');
      } finally {
        _lastCheckUpdate = DateTime.now();
      }
    }
  }

  @override
  void onReady() async {
    super.onReady();

    await _getLatestVersion();

    debugPrint('获取应用最新版本完成');
    isReady = true;
  }

  @override
  void onClose() {
    isReady = false;

    super.onClose();
  }
}
