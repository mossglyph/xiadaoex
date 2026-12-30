import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';

/// 系统代理配置。代理地址统一存 host:port 形式，
/// bypass 是不走代理的主机名模式列表。
class SystemProxyConfig {
  const SystemProxyConfig({
    this.httpProxy,
    this.httpsProxy,
    this.bypass = const [],
  });

  final String? httpProxy;
  final String? httpsProxy;
  final List<String> bypass;

  String? proxyForScheme(String scheme) =>
      scheme == 'https' ? (httpsProxy ?? httpProxy) : (httpProxy ?? httpsProxy);
}

/// 解析 Windows 注册表 Internet Settings 的代理设置。
/// ProxyServer 可能是单个 host:port，也可能是
/// http=host:port;https=host:port;socks=host:port 的分协议写法。
SystemProxyConfig parseWindowsProxy({
  required bool enabled,
  String? server,
  String? override,
}) {
  if (!enabled || server == null || server.trim().isEmpty) {
    return const SystemProxyConfig();
  }
  String? httpProxy;
  String? httpsProxy;
  final value = server.trim();
  if (value.contains('=')) {
    for (final part in value.split(';')) {
      final pair = part.split('=');
      if (pair.length != 2) {
        continue;
      }
      final address = _normalizeProxyAddress(pair[1]);
      switch (pair[0].trim().toLowerCase()) {
        case 'http':
          httpProxy = address;
        case 'https':
          httpsProxy = address;
      }
    }
  } else {
    httpProxy = httpsProxy = _normalizeProxyAddress(value);
  }
  return SystemProxyConfig(
    httpProxy: httpProxy,
    httpsProxy: httpsProxy,
    bypass: _splitBypass(override),
  );
}

/// 从 reg query 的输出里取某个值的字符串内容。
String? parseRegQueryValue(String output, String name) {
  for (final line in output.split('\n')) {
    final match = RegExp(
      r'^\s*' + RegExp.escape(name) + r'\s+REG_\w+\s+(.+?)\s*$',
    ).firstMatch(line);
    if (match != null) {
      return match.group(1);
    }
  }
  return null;
}

/// 解析 macOS scutil --proxy 的输出。
SystemProxyConfig parseMacProxy(String output) {
  final values = <String, String>{};
  for (final line in output.split('\n')) {
    final match = RegExp(r'^\s*(\w+)\s*:\s*(.+?)\s*$').firstMatch(line);
    if (match != null) {
      values[match.group(1)!] = match.group(2)!;
    }
  }

  String? address(String enableKey, String hostKey, String portKey) {
    if (values[enableKey] != '1') {
      return null;
    }
    final host = values[hostKey];
    final port = values[portKey];
    if (host == null || host.isEmpty) {
      return null;
    }
    return _normalizeProxyAddress(
      port == null || port.isEmpty ? host : '$host:$port',
    );
  }

  return SystemProxyConfig(
    httpProxy: address('HTTPEnable', 'HTTPProxy', 'HTTPPort'),
    httpsProxy: address('HTTPSEnable', 'HTTPSProxy', 'HTTPSPort'),
    bypass: _splitBypass(values['ExceptionsList']),
  );
}

/// 主机名是否命中不走代理的模式列表。模式支持
/// *zhihu.com、*.local、127.*、localhost 和本地主机标记。
bool shouldBypassProxy(String host, List<String> bypass) {
  final name = host.toLowerCase();
  for (final raw in bypass) {
    final pattern = raw.trim().toLowerCase();
    if (pattern.isEmpty) {
      continue;
    }
    if (pattern == '<local>') {
      if (!name.contains('.')) {
        return true;
      }
      continue;
    }
    final regex = RegExp(
      '^${pattern.split('*').map(RegExp.escape).join('.*')}\$',
    );
    if (regex.hasMatch(name)) {
      return true;
    }
  }
  return false;
}

String? _normalizeProxyAddress(String value) {
  var address = value.trim();
  if (address.isEmpty) {
    return null;
  }
  // 去掉可能带上的协议头，findProxy 只认 host:port。
  final schemeEnd = address.indexOf('://');
  if (schemeEnd >= 0) {
    address = address.substring(schemeEnd + 3);
  }
  address = address.split('/').first.trim();
  return address.isEmpty ? null : address;
}

List<String> _splitBypass(String? value) {
  if (value == null) {
    return const [];
  }
  return value
      .split(RegExp(r'[;,\s]+'))
      .map((part) => part.trim())
      .where((part) => part.isNotEmpty)
      .toList();
}

SystemProxyConfig? _cachedConfig;
DateTime? _cachedAt;

/// 读取当前系统代理配置，三十秒内复用缓存，
/// 系统里开关代理后不用重启应用就能跟上。
SystemProxyConfig readSystemProxyConfig() {
  final now = DateTime.now();
  final cached = _cachedConfig;
  final cachedAt = _cachedAt;
  if (cached != null &&
      cachedAt != null &&
      now.difference(cachedAt) < const Duration(seconds: 30)) {
    return cached;
  }
  var config = const SystemProxyConfig();
  try {
    if (Platform.isWindows) {
      const key =
          r'HKCU\Software\Microsoft\Windows\CurrentVersion\Internet Settings';
      final result = Process.runSync('reg', ['query', key]);
      if (result.exitCode == 0) {
        final output = result.stdout.toString();
        final enable = parseRegQueryValue(output, 'ProxyEnable');
        config = parseWindowsProxy(
          enabled: enable != null && int.tryParse(enable) != 0,
          server: parseRegQueryValue(output, 'ProxyServer'),
          override: parseRegQueryValue(output, 'ProxyOverride'),
        );
      }
    } else if (Platform.isMacOS) {
      final result = Process.runSync('scutil', ['--proxy']);
      if (result.exitCode == 0) {
        config = parseMacProxy(result.stdout.toString());
      }
    }
    // Linux 和移动端没有统一的系统代理读取方式，
    // 环境变量代理在 systemFindProxy 里先处理，
    // 移动端走 VPN 时流量本身就被系统接管。
  } catch (_) {
    config = const SystemProxyConfig();
  }
  _cachedConfig = config;
  _cachedAt = now;
  return config;
}

/// 默认走系统代理：环境变量里写了代理就先用它，
/// 没有就读系统代理设置，都没有才直连。
String systemFindProxy(Uri url) {
  final fromEnvironment = HttpClient.findProxyFromEnvironment(
    url,
    environment: Platform.environment,
  );
  if (fromEnvironment != 'DIRECT') {
    return fromEnvironment;
  }
  final config = readSystemProxyConfig();
  final proxy = config.proxyForScheme(url.scheme);
  if (proxy == null || shouldBypassProxy(url.host, config.bypass)) {
    return 'DIRECT';
  }
  return 'PROXY $proxy';
}

/// 创建默认走系统代理的 HTTP 客户端。
http.Client createSystemProxyClient() =>
    IOClient(HttpClient()..findProxy = systemFindProxy);
