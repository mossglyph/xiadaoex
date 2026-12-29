import 'package:flutter_test/flutter_test.dart';
import 'package:nmbxd/app/utils/system_proxy_io.dart';

void main() {
  test('解析 Windows 单个代理地址和绕过列表', () {
    final config = parseWindowsProxy(
      enabled: true,
      server: '127.0.0.1:7890',
      override: '*zhihu.com;localhost;127.*;192.168.*',
    );
    expect(config.proxyForScheme('https'), '127.0.0.1:7890');
    expect(config.proxyForScheme('http'), '127.0.0.1:7890');
    expect(shouldBypassProxy('www.zhihu.com', config.bypass), isTrue);
    expect(shouldBypassProxy('localhost', config.bypass), isTrue);
    expect(shouldBypassProxy('127.0.0.1', config.bypass), isTrue);
    expect(shouldBypassProxy('192.168.1.1', config.bypass), isTrue);
    expect(shouldBypassProxy('gitee.com', config.bypass), isFalse);
  });

  test('Windows 代理关闭或分协议写法', () {
    expect(
      parseWindowsProxy(enabled: false, server: '127.0.0.1:7890')
          .proxyForScheme('https'),
      isNull,
    );
    final config = parseWindowsProxy(
      enabled: true,
      server: 'http=127.0.0.1:8080;https=127.0.0.1:8443;socks=127.0.0.1:1080',
    );
    expect(config.proxyForScheme('http'), '127.0.0.1:8080');
    expect(config.proxyForScheme('https'), '127.0.0.1:8443');
  });

  test('解析 reg query 输出', () {
    const output = '''
HKEY_CURRENT_USER\\Software\\Microsoft\\Windows\\CurrentVersion\\Internet Settings
    ProxyEnable    REG_DWORD    0x1
    ProxyServer    REG_SZ    127.0.0.1:7890
    ProxyOverride    REG_SZ    localhost;127.*
''';
    expect(parseRegQueryValue(output, 'ProxyEnable'), '0x1');
    expect(parseRegQueryValue(output, 'ProxyServer'), '127.0.0.1:7890');
    expect(parseRegQueryValue(output, 'ProxyOverride'), 'localhost;127.*');
    expect(parseRegQueryValue(output, 'AutoConfigURL'), isNull);
  });

  test('解析 macOS scutil 输出', () {
    const output = '''
<dictionary> {
  ExceptionsList : <array> {
    0 : *.local
    1 : 169.254/16
  }
  HTTPEnable : 1
  HTTPPort : 7890
  HTTPProxy : 127.0.0.1
  HTTPSEnable : 1
  HTTPSPort : 7890
  HTTPSProxy : 127.0.0.1
}
''';
    final config = parseMacProxy(output);
    expect(config.proxyForScheme('http'), '127.0.0.1:7890');
    expect(config.proxyForScheme('https'), '127.0.0.1:7890');
  });
}
