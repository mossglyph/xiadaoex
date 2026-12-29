import 'package:flutter_test/flutter_test.dart';
import 'package:nmbxd/app/data/services/settings.dart';
import 'package:nmbxd/app/utils/http_client.dart';
import 'package:nmbxd/app/utils/system_proxy_io.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:xdnmb_api/xdnmb_api.dart';

void main() {
  test('解析 Windows 代理地址、绕过列表与分协议写法', () {
    {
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
    }
    {
      expect(
        parseWindowsProxy(
          enabled: false,
          server: '127.0.0.1:7890',
        ).proxyForScheme('https'),
        isNull,
      );
      final config = parseWindowsProxy(
        enabled: true,
        server: 'http=127.0.0.1:8080;https=127.0.0.1:8443;socks=127.0.0.1:1080',
      );
      expect(config.proxyForScheme('http'), '127.0.0.1:8080');
      expect(config.proxyForScheme('https'), '127.0.0.1:8443');
    }
  });

  test('解析 reg query 与 macOS scutil 输出', () {
    {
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
    }
    {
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
    }
  });

  group('HttpCookie & XdnmbProxy', () {
    test('parses Set-Cookie header and preserves attributes', () {
      const raw =
          'memberUserspapapa=abc123xyz; Expires=Wed, 21 Oct 2026 07:28:00 GMT; Path=/; HttpOnly';
      final cookie = HttpCookie.fromSetCookieValue(raw);
      expect(cookie.name, 'memberUserspapapa');
      expect(cookie.value, 'abc123xyz');
      expect(cookie.toCookie, 'memberUserspapapa=abc123xyz');
      expect(cookie.expires, DateTime.utc(2026, 10, 21, 7, 28, 0));

      final roundTrip = HttpCookie.fromSetCookieValue(cookie.toString());
      expect(roundTrip.name, 'memberUserspapapa');
      expect(roundTrip.value, 'abc123xyz');
      expect(roundTrip.expires, cookie.expires);
    });

    test('wraps and unwraps target URLs cleanly', () {
      XdnmbProxy.proxyUrl = 'http://127.0.0.1:8787/proxy';
      XdnmbProxy.proxyImages = true;

      final target = Uri.parse('https://api.nmb.best/Api/showf?id=4&page=1');
      final wrapped = XdnmbProxy.wrapUri(target);
      expect(wrapped.host, '127.0.0.1');
      expect(wrapped.port, 8787);
      expect(wrapped.path, '/proxy');
      expect(XdnmbProxy.unwrapUri(wrapped), target);

      final imgWrapped = XdnmbProxy.wrapImageUrl(
        'https://image.nmb.best/thumb/2026.jpg',
      );
      expect(imgWrapped, contains('127.0.0.1:8787/proxy'));

      XdnmbProxy.proxyUrl = '';
      expect(XdnmbProxy.wrapUri(target), target);
    });

    test(
      'XdnmbHttpClient.setUserAgent succeeds before SettingsService.getSettings',
      () async {
        PackageInfo.setMockInitialValues(
          appName: 'nmbxd',
          packageName: 'dev.mossglyph.nmbxd',
          version: '0.5.2',
          buildNumber: '13',
          buildSignature: '',
        );

        await XdnmbHttpClient.setUserAgent();
        expect(XdnmbHttpClient.userAgent, 'xdnmb-0.5.2');
        expect(
          SettingsService.connectionTimeoutSecond,
          const Duration(seconds: SettingsService.defaultConnectionTimeout),
        );
      },
    );
  });
}
