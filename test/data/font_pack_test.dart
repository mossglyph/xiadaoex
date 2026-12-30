import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:http/http.dart' as http;
import 'package:nmbxd/app/data/services/font_pack.dart';
import 'package:nmbxd/app/data/services/font_pack_store.dart';
import 'package:nmbxd/app/data/services/settings.dart';
import 'package:nmbxd/app/utils/theme.dart';

class _MemoryStore implements FontPackStore {
  final BytesBuilder part = BytesBuilder(copy: false);
  final Map<String, Uint8List> fonts = {};

  @override
  int cachedMirrorIndex = 0;

  @override
  Future<int> partLength() async => part.length;

  @override
  Future<void> appendPart(List<int> bytes) async => part.add(bytes);

  @override
  Future<Uint8List> readPart() async => part.toBytes();

  @override
  Future<void> clearPart() async => part.clear();

  @override
  Future<bool> hasFonts(List<String> names) async =>
      names.every((name) => (fonts[name]?.isNotEmpty ?? false));

  @override
  Future<void> writeFont(String name, List<int> bytes) async =>
      fonts[name] = Uint8List.fromList(bytes);

  @override
  Future<Uint8List?> readFont(String name) async => fonts[name];

  @override
  Future<int> fontsBytes(List<String> names) async =>
      names.fold<int>(0, (sum, name) => sum + (fonts[name]?.length ?? 0));

  @override
  Future<void> clearAll() async {
    part.clear();
    fonts.clear();
  }
}

/// 按镜像下标模拟下载行为的假 HTTP 客户端，支持 Range。
class _FakeClient extends http.BaseClient {
  _FakeClient(this.data, this.behavior, this.requests);

  final Uint8List data;

  /// mirror 下标 -> 行为：delay 响应延迟，failAfterBytes 传输到该字节数后断流，
  /// chunkDelay 每块延迟（模拟慢速）。
  final Map<int, ({Duration delay, int? failAfterBytes, Duration chunkDelay})>
  behavior;

  /// 记录每次请求的 (mirror, range 起始偏移)。
  final List<(int, int)> requests;

  static int mirrorOf(Uri url) => url.host.contains('gitee') ? 0 : 1;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final mirror = mirrorOf(request.url);
    final range = request.headers['Range'];
    var start = 0;
    var end = data.length - 1;
    if (range != null) {
      final match = RegExp(r'bytes=(\d+)-(\d*)').firstMatch(range)!;
      start = int.parse(match.group(1)!);
      if (match.group(2)!.isNotEmpty) {
        end = int.parse(match.group(2)!);
      }
    }
    requests.add((mirror, start));
    final config =
        behavior[mirror] ??
        (delay: Duration.zero, failAfterBytes: null, chunkDelay: Duration.zero);
    if (config.delay > Duration.zero) {
      await Future<void>.delayed(config.delay);
    }
    final slice = data.sublist(start, end + 1);
    Stream<List<int>> body() async* {
      var sent = 0;
      const chunkSize = 4096;
      while (sent < slice.length) {
        if (config.chunkDelay > Duration.zero) {
          await Future<void>.delayed(config.chunkDelay);
        }
        final next = (sent + chunkSize).clamp(0, slice.length);
        yield slice.sublist(sent, next);
        sent = next;
        if (config.failAfterBytes != null &&
            start + sent >= config.failAfterBytes!) {
          throw const SocketException('模拟断流');
        }
      }
    }

    return http.StreamedResponse(
      body(),
      range == null ? 200 : 206,
      contentLength: slice.length,
      headers: {
        if (range != null) 'content-range': 'bytes $start-$end/${data.length}',
      },
    );
  }
}

/// Gitee 源返回 200 JSON 错误页、GitHub 源正常的假客户端。
class _JsonErrorClient extends _FakeClient {
  _JsonErrorClient(Uint8List data, List<(int, int)> requests)
    : super(data, const {}, requests);

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    if (_FakeClient.mirrorOf(request.url) == 0) {
      requests.add((0, 0));
      return http.StreamedResponse(
        Stream.value('{"message":"空仓库不允许进行的操作","status":200}'.codeUnits),
        200,
        headers: {'content-type': 'application/json; charset=utf-8'},
      );
    }
    return super.send(request);
  }
}

/// Gitee 源不支持 Range：带 Range 请求也返回 200 全量。
class _NoRangeClient extends _FakeClient {
  _NoRangeClient(Uint8List data, List<(int, int)> requests)
    : super(data, {
        1: (
          delay: const Duration(milliseconds: 300),
          failAfterBytes: null,
          chunkDelay: Duration.zero,
        ),
      }, requests);

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    if (_FakeClient.mirrorOf(request.url) == 0) {
      requests.add((0, 0));
      return http.StreamedResponse(
        Stream.fromIterable([
          for (var i = 0; i < data.length; i += 4096)
            data.sublist(i, (i + 4096).clamp(0, data.length)),
        ]),
        200,
        contentLength: data.length,
        headers: {'content-type': 'application/zip'},
      );
    }
    return super.send(request);
  }
}

/// Gitee 源测速时响应头正常但正文永远不来，GitHub 源正常。
class _StallClient extends _FakeClient {
  _StallClient(Uint8List data, List<(int, int)> requests)
    : super(data, const {}, requests);

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    if (_FakeClient.mirrorOf(request.url) == 0) {
      requests.add((0, 0));
      return http.StreamedResponse(
        StreamController<List<int>>().stream,
        206,
        headers: {'content-range': 'bytes 0-8191/${data.length}'},
      );
    }
    return super.send(request);
  }
}

/// 根部与 main.dart 同构：字体包状态监听包住 Obx，
/// Obx 读字体选择后用 AppTheme 建主题。
class _Root extends StatelessWidget {
  const _Root();

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<bool>(
    valueListenable: FontPackService.instance.loadedListenable,
    builder: (context, fontPackLoaded, child) => Obx(() {
      SettingsService.fontChoiceRx.value;
      return GetMaterialApp(
        theme: AppTheme.theme,
        home: Scaffold(
          body: Builder(
            builder: (context) =>
                Text('字体', style: Theme.of(context).textTheme.bodyMedium),
          ),
        ),
      );
    }),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Uint8List zipBytes;
  late String zipSha;

  setUpAll(() {
    // 用包内真实小字体充当字体包内容，FontLoader 能正常注册。
    final fontBytes = File(
      'assets/fonts/NotoSansBatak-Regular.ttf',
    ).readAsBytesSync();
    final archive = Archive()
      ..addFile(ArchiveFile('NotoSansSC.ttf', fontBytes.length, fontBytes))
      ..addFile(ArchiveFile('GoNotoCJKCore.ttf', fontBytes.length, fontBytes));
    zipBytes = Uint8List.fromList(ZipEncoder().encode(archive));
    zipSha = sha256.convert(zipBytes).toString();
  });

  FontPackService makeService(
    _MemoryStore store,
    List<(int, int)> requests,
    Map<int, ({Duration delay, int? failAfterBytes, Duration chunkDelay})>
    behavior, {
    String? sha,
    Duration slowWindow = const Duration(seconds: 5),
    int slowSpeed = 200 * 1024,
  }) {
    return FontPackService(
      clientFactory: () => _FakeClient(zipBytes, behavior, requests),
      store: store,
      mirrors: const [
        'https://gitee.example/fonts.zip',
        'https://github.example/fonts.zip',
      ],
      expectedSize: zipBytes.length,
      expectedSha256: sha ?? zipSha,
      probeBytes: 8192,
      slowWindow: slowWindow,
      slowSpeedBytesPerSecond: slowSpeed,
    );
  }

  test('竞速探测选快源，探测字节复用续传', () async {
    final store = _MemoryStore();
    final requests = <(int, int)>[];
    final service = makeService(store, requests, {
      0: (
        delay: const Duration(milliseconds: 300),
        failAfterBytes: null,
        chunkDelay: Duration.zero,
      ),
    });

    expect(await service.ensureDownloaded(), isTrue);
    expect(service.state.value.status, FontPackStatus.ready);
    // GitHub 源胜出，全量下载从探测字节数处续传。
    expect(requests, contains((1, 8192)));
    expect(
      store.fonts.keys,
      containsAll(['NotoSansSC.ttf', 'GoNotoCJKCore.ttf']),
    );
  });

  test('下载中断流后换源断点续传', () async {
    final store = _MemoryStore();
    final requests = <(int, int)>[];
    final service = makeService(store, requests, {
      // Gitee 探测快但正文传到 20000 字节断流。
      0: (
        delay: Duration.zero,
        failAfterBytes: 20000,
        chunkDelay: Duration.zero,
      ),
      1: (
        delay: const Duration(milliseconds: 300),
        failAfterBytes: null,
        chunkDelay: Duration.zero,
      ),
    });

    expect(await service.ensureDownloaded(), isTrue);
    // 换到 GitHub 后带断点偏移续传，不是整文件重下。
    final resume = requests.where((r) => r.$1 == 1 && r.$2 > 8192);
    expect(resume, isNotEmpty);
  });

  test('速度持续过低自动换源', () async {
    final store = _MemoryStore();
    final requests = <(int, int)>[];
    final service = makeService(
      store,
      requests,
      {
        // Gitee 每块等 50ms，速度远低于阈值。
        0: (
          delay: Duration.zero,
          failAfterBytes: null,
          chunkDelay: const Duration(milliseconds: 50),
        ),
        1: (
          delay: const Duration(milliseconds: 300),
          failAfterBytes: null,
          chunkDelay: Duration.zero,
        ),
      },
      slowWindow: const Duration(milliseconds: 200),
      slowSpeed: 1024 * 1024,
    );

    expect(await service.ensureDownloaded(), isTrue);
    expect(requests.where((r) => r.$1 == 1 && r.$2 > 8192), isNotEmpty);
  });

  test('镜像返回 200 错误页时不误判为字体包', () async {
    final store = _MemoryStore();
    final requests = <(int, int)>[];
    final service = FontPackService(
      clientFactory: () => _JsonErrorClient(zipBytes, requests),
      store: store,
      mirrors: const [
        'https://gitee.example/fonts.zip',
        'https://github.example/fonts.zip',
      ],
      expectedSize: zipBytes.length,
      expectedSha256: zipSha,
      probeBytes: 8192,
    );

    expect(await service.ensureDownloaded(), isTrue);
    expect(service.state.value.status, FontPackStatus.ready);
  });

  test('不支持 Range 的源胜出时整包下载且进度正确', () async {
    final store = _MemoryStore();
    final requests = <(int, int)>[];
    final service = FontPackService(
      clientFactory: () => _NoRangeClient(zipBytes, requests),
      store: store,
      mirrors: const [
        'https://gitee.example/fonts.zip',
        'https://github.example/fonts.zip',
      ],
      expectedSize: zipBytes.length,
      expectedSha256: zipSha,
      probeBytes: 8192,
    );

    expect(await service.ensureDownloaded(), isTrue);
    expect(service.state.value.status, FontPackStatus.ready);
    expect(service.state.value.progress, 1);
    expect(
      store.fonts.keys,
      containsAll(['NotoSansSC.ttf', 'GoNotoCJKCore.ttf']),
    );
  });

  test('一个镜像测速卡死时不拖住选源', () async {
    final store = _MemoryStore();
    final requests = <(int, int)>[];
    final service = FontPackService(
      clientFactory: () => _StallClient(zipBytes, requests),
      store: store,
      mirrors: const [
        'https://gitee.example/fonts.zip',
        'https://github.example/fonts.zip',
      ],
      expectedSize: zipBytes.length,
      expectedSha256: zipSha,
      probeBytes: 8192,
      probeTimeout: const Duration(milliseconds: 300),
    );
    final ok = await service.ensureDownloaded().timeout(
      const Duration(seconds: 10),
    );
    expect(ok, isTrue);
    expect(service.isReady, isTrue);
  });

  test('校验和不符时失败并清掉断点', () async {
    final store = _MemoryStore();
    final requests = <(int, int)>[];
    final service = makeService(store, requests, {}, sha: '0' * 64);

    expect(await service.ensureDownloaded(), isFalse);
    expect(service.state.value.status, FontPackStatus.failed);
    expect(await store.partLength(), 0);
  });

  tearDown(() {
    SettingsService.isFixMissingFont = true;
    SettingsService.fontChoiceRx.value = true;
    FontPackService.instance.debugLoaded = false;
  });

  testWidgets('切换字体选择后界面立即换字体，不用退回主界面', (tester) async {
    FontPackService.instance.debugLoaded = true;
    SettingsService.isFixMissingFont = false;
    SettingsService.fontChoiceRx.value = false;

    await tester.pumpWidget(const _Root());
    await tester.pump();
    var text = tester.widget<Text>(find.text('字体'));
    expect(text.style?.fontFamily, isNot('Noto Sans SC'));

    SettingsService.isFixMissingFont = true;
    SettingsService.fontChoiceRx.value = true;
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    text = tester.widget<Text>(find.text('字体'));
    expect(text.style?.fontFamily, 'Noto Sans SC');

    SettingsService.isFixMissingFont = false;
    SettingsService.fontChoiceRx.value = false;
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    text = tester.widget<Text>(find.text('字体'));
    expect(text.style?.fontFamily, isNot('Noto Sans SC'));
  });

  group('内置字体按需下载字体包', () {
    test('字体包未下载时用系统字体，小字体回退链始终生效', () {
      expect(SettingsService.isFixMissingFont, isTrue);
      // 字体包未下载注册前不引用下载字体族，先用系统字体。
      expect(AppTheme.fontFamily, isNull);
      expect(
        AppTheme.fontFamilyFallback,
        containsAll(AppTheme.bundledFallbackFamilies),
      );
      expect(
        AppTheme.theme.textTheme.bodyMedium?.fontFamilyFallback,
        containsAll(AppTheme.bundledFallbackFamilies),
      );
      expect(
        AppTheme.darkTheme.textTheme.bodyMedium?.fontFamilyFallback,
        containsAll(AppTheme.bundledFallbackFamilies),
      );
    });
  });
}
