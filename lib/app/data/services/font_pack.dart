import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;

import '../../utils/system_proxy.dart';
import 'font_pack_store.dart';

/// 字体包清单。两个镜像放同一份字节，换源续传才成立。
abstract class FontPackManifest {
  static const String version = 'fonts-v1';

  static const String fileName = 'xiadaoex-fonts-v1.zip';

  /// 字体包字节数，发布字体包时与校验和一起更新。
  static const int sizeBytes = 20354831;

  /// 字体包 SHA-256，发布字体包时与字节数一起更新。
  static const String sha256 =
      '5f5277408f633ce91dd78e95573e009f520d8148a88c07d73de09ebf1edd6b99';

  static const List<String> mirrors = [
    'https://gitee.com/mossglyph/xiadaoex/releases/download/fonts-v1/'
        'xiadaoex-fonts-v1.zip',
    'https://github.com/mossglyph/xiadaoex/releases/download/fonts-v1/'
        'xiadaoex-fonts-v1.zip',
  ];

  /// 包内字体文件与注册的字体族名。
  static const Map<String, String> fontFiles = {
    'NotoSansSC.ttf': 'Noto Sans SC',
    'GoNotoCJKCore.ttf': 'Go Noto CJKCore',
  };
}

enum FontPackStatus { notDownloaded, downloading, ready, failed }

class FontPackState {
  const FontPackState(this.status, {this.progress = 0, this.error});

  final FontPackStatus status;

  /// 下载进度 0 到 1，仅 downloading 时有意义。
  final double progress;

  final String? error;
}

/// 内置字体改为按需下载的字体包：双源竞速探测选快源，
/// 下载中速度持续过低自动换源，Range 断点续传，
/// 下载完成校验 SHA-256 后解压并注册字体族。
class FontPackService {
  FontPackService({
    http.Client Function()? clientFactory,
    FontPackStore? store,
    List<String>? mirrors,
    int? expectedSize,
    String? expectedSha256,
    this.probeBytes = 512 * 1024,
    this.slowSpeedBytesPerSecond = 50 * 1024,
    this.slowWindow = const Duration(seconds: 5),
    this.maxAttempts = 4,
    this.probeTimeout = const Duration(seconds: 10),
    this.streamIdleTimeout = const Duration(seconds: 20),
  }) : _clientFactory = clientFactory ?? createSystemProxyClient,
       _store = store ?? createFontPackStore(),
       mirrors = mirrors ?? FontPackManifest.mirrors,
       expectedSize = expectedSize ?? FontPackManifest.sizeBytes,
       expectedSha256 = expectedSha256 ?? FontPackManifest.sha256;

  static final FontPackService instance = FontPackService();

  final http.Client Function() _clientFactory;
  final FontPackStore _store;
  final List<String> mirrors;
  final int expectedSize;
  final String expectedSha256;
  final int probeBytes;
  final int slowSpeedBytesPerSecond;
  final Duration slowWindow;
  final int maxAttempts;

  /// 单个镜像测速的总时限，响应头和探测字节都算在内，
  /// 一个源卡住不能拖住另一个源的测速结果。
  final Duration probeTimeout;

  /// 下载流多久没有新数据就判定卡死，抛错换源，
  /// 不能无限等下去。
  final Duration streamIdleTimeout;

  final ValueNotifier<FontPackState> state = ValueNotifier(
    const FontPackState(FontPackStatus.notDownloaded),
  );

  /// 字体是否已注册。应用根部只监听它重建主题，
  /// 不能监听带进度的 state，否则下载每收到一块数据
  /// 就重建整个应用，下载会被界面重建拖慢。
  final ValueNotifier<bool> loadedListenable = ValueNotifier(false);

  bool _loaded = false;

  /// 字体包字体是否已注册进引擎，主题据此决定字体族。
  bool get isLoaded => _loaded;

  @visibleForTesting
  set debugLoaded(bool value) {
    _loaded = value;
    loadedListenable.value = value;
  }

  bool get isReady => state.value.status == FontPackStatus.ready;

  Future<bool>? _downloading;

  /// 探测到的各镜像是否支持 Range。Gitee 附件不支持 Range，
  /// 请求带 Range 也返回 200 全量，换到它只能整包重下。
  final Map<int, bool> _rangeSupported = {};

  /// 启动时调用：字体包已在本地就直接注册字体族。
  Future<void> init() async {
    if (await _store.hasFonts(FontPackManifest.fontFiles.keys.toList())) {
      await _registerFonts();
      state.value = const FontPackState(FontPackStatus.ready, progress: 1);
    }
  }

  /// 确保字体包可用：已就绪直接返回，正在下载则等同一份下载，
  /// 未下载则开始下载。返回是否就绪。
  Future<bool> ensureDownloaded() {
    if (isReady) {
      return Future.value(true);
    }
    return _downloading ??= _download().whenComplete(() {
      _downloading = null;
    });
  }

  Future<bool> _download() async {
    state.value = const FontPackState(FontPackStatus.downloading);
    try {
      final winner = await _probeMirrors();
      await _downloadWithResume(winner);
      final bytes = await _store.readPart();
      if (expectedSize > 0 && bytes.length != expectedSize) {
        throw StateError('字体包大小不符：${bytes.length}');
      }
      if (expectedSha256.isNotEmpty &&
          sha256.convert(bytes).toString() != expectedSha256) {
        await _store.clearPart();
        throw StateError('字体包校验失败');
      }
      await _extract(bytes);
      await _store.clearPart();
      await _registerFonts();
      state.value = const FontPackState(FontPackStatus.ready, progress: 1);
      return true;
    } catch (e) {
      debugPrint('字体包下载失败：$e');
      state.value = FontPackState(FontPackStatus.failed, error: e.toString());
      return false;
    }
  }

  /// 双源竞速：各下文件头一段量速，快的胜出，
  /// 胜出源的探测字节直接作为正文开头复用。
  /// 返回胜出镜像下标；探测全失败时返回 0 走顺序硬下。
  Future<int> _probeMirrors() async {
    if (await _store.partLength() > 0) {
      // 已有断点时不探测，直接按缓存顺序续传。
      return _store.cachedMirrorIndex.clamp(0, mirrors.length - 1);
    }
    final results = await Future.wait([
      for (var i = 0; i < mirrors.length; i++) _probeOne(i),
    ]);
    var winner = -1;
    var bestSpeed = -1.0;
    for (var i = 0; i < results.length; i++) {
      final result = results[i];
      if (result != null && result.$1 > bestSpeed) {
        bestSpeed = result.$1;
        winner = i;
      }
    }
    if (winner < 0) {
      return 0;
    }
    // 胜出源不支持 Range 时，若有支持 Range 的源速度不低于它的一半，
    // 优先选能续传的源，下载中断不用整包重来。
    if (_rangeSupported[winner] == false) {
      for (var i = 0; i < results.length; i++) {
        final result = results[i];
        if (result != null &&
            _rangeSupported[i] == true &&
            result.$1 >= bestSpeed * 0.5) {
          winner = i;
          break;
        }
      }
    }
    _store.cachedMirrorIndex = winner;
    if (_rangeSupported[winner] == false) {
      // 不支持 Range 的源没法从探测字节续传，探测字节不落盘，
      // 直接整包下载，进度从 0 开始算。
      return winner;
    }
    // 胜出源的探测字节作为正文开头复用，续传从这里接着下。
    final probe = results[winner]!.$2;
    await _store.appendPart(probe);
    _reportProgress(probe.length);
    return winner;
  }

  Future<(double, Uint8List)?> _probeOne(int index) async {
    final client = _clientFactory();
    try {
      final request = http.Request('GET', Uri.parse(mirrors[index]))
        ..headers['Range'] = 'bytes=0-${probeBytes - 1}';
      final stopwatch = Stopwatch()..start();
      final response = await client.send(request).timeout(probeTimeout);
      if (response.statusCode != 206 && response.statusCode != 200) {
        return null;
      }
      if (_isErrorPage(response.headers)) {
        // 镜像未发布时可能返回 200 的 JSON/HTML 错误页，不能当字体包。
        return null;
      }
      _rangeSupported[index] = response.statusCode == 206;
      final builder = BytesBuilder(copy: false);
      await for (final chunk in response.stream.timeout(probeTimeout)) {
        if (stopwatch.elapsed > probeTimeout) {
          // 探测字节迟迟读不满的源直接放弃，
          // 不能让测速一直等它。
          return null;
        }
        builder.add(chunk);
        if (builder.length >= probeBytes) {
          // 读满探测字节就断开，不支持 Range 的源返回全量时
          // 也不会把整包读完。
          break;
        }
      }
      stopwatch.stop();
      var bytes = builder.takeBytes();
      if (bytes.length > probeBytes) {
        bytes = Uint8List.sublistView(bytes, 0, probeBytes);
      }
      if (bytes.length < 4 ||
          bytes[0] != 0x50 ||
          bytes[1] != 0x4B ||
          bytes[2] != 0x03 ||
          bytes[3] != 0x04) {
        // 字体包是 zip，开头必须是 PK 签名。
        return null;
      }
      final seconds = stopwatch.elapsedMilliseconds / 1000;
      final speed = seconds <= 0 ? double.infinity : bytes.length / seconds;
      return (speed, bytes);
    } catch (_) {
      return null;
    } finally {
      client.close();
    }
  }

  Future<void> _downloadWithResume(int startMirror) async {
    var mirror = startMirror;
    var attempt = 0;
    // 已经因为太慢被换掉的源不再换回去，两个源都慢时
    // 留在当前源下完，来回换只会反复重连和清断点。
    final slowMirrors = <int>{};
    while (true) {
      attempt++;
      try {
        final next = (mirror + 1) % mirrors.length;
        final part = await _store.partLength();
        // 下一个源不支持 Range 且已下过半时，换源要整包重下，
        // 不如留在当前源慢慢下完；下一个源已经慢过也不再换。
        final allowSlowSwitch = !slowMirrors.contains(next) &&
            !(_rangeSupported[next] == false &&
                expectedSize > 0 &&
                part > expectedSize ~/ 2);
        final done =
            await _downloadFrom(mirror, allowSlowSwitch: allowSlowSwitch);
        if (done) {
          _store.cachedMirrorIndex = mirror;
          return;
        }
        // 速度过低主动断开，换另一个源续传。
        slowMirrors.add(mirror);
        mirror = next;
      } catch (e) {
        if (attempt >= maxAttempts) {
          rethrow;
        }
        mirror = (mirror + 1) % mirrors.length;
      }
      if (attempt >= maxAttempts) {
        throw StateError('字体包下载失败');
      }
    }
  }

  /// 从指定镜像续传。返回 true 表示下完，
  /// 返回 false 表示速度持续过低，建议换源。
  Future<bool> _downloadFrom(int mirror,
      {bool allowSlowSwitch = true}) async {
    final client = _clientFactory();
    try {
      final offset = await _store.partLength();
      final request = http.Request('GET', Uri.parse(mirrors[mirror]));
      if (offset > 0) {
        request.headers['Range'] = 'bytes=$offset-';
      }
      final response = await client
          .send(request)
          .timeout(const Duration(seconds: 15));
      if (offset > 0 && response.statusCode == 200) {
        _rangeSupported[mirror] = false;
        // 已下超过四分之一且有支持 Range 的源时，换源续传，
        // 不清断点整包重下。
        final other = (mirror + 1) % mirrors.length;
        if (mirrors.length > 1 && _rangeSupported[other] == true) {
          // 有能续传的源就换回去续传，清断点整包重下
          // 只会让进度归零来回跳。
          return false;
        }
        // 源不支持 Range，整文件重下，进度从 0 重新算。
        await _store.clearPart();
        _reportProgress(0);
        return await _downloadFrom(mirror);
      }
      if (response.statusCode != 200 && response.statusCode != 206) {
        throw StateError('下载失败：HTTP ${response.statusCode}');
      }
      if (_isErrorPage(response.headers)) {
        throw StateError('镜像返回错误页，字体包可能尚未发布');
      }
      if (offset > 0 && response.statusCode == 206) {
        final range = response.headers['content-range'];
        final total = _parseContentRangeTotal(range);
        if (expectedSize > 0 && total != null && total != expectedSize) {
          throw StateError('镜像文件大小不符');
        }
      }
      var received = offset;
      var windowBytes = 0;
      var windowStart = DateTime.now();
      var lastReport = DateTime.fromMillisecondsSinceEpoch(0);
      // 先攒够一块再落盘，每收到一小块就开文件刷盘
      // 会把下载速度拖到远低于网络本身。
      final buffer = BytesBuilder(copy: false);
      Future<void> flushBuffer() async {
        if (buffer.isNotEmpty) {
          await _store.appendPart(buffer.takeBytes());
        }
      }

      try {
        await for (final chunk in response.stream.timeout(streamIdleTimeout)) {
          buffer.add(chunk);
          received += chunk.length;
          windowBytes += chunk.length;
          if (buffer.length >= 256 * 1024) {
            await flushBuffer();
          }
          final now = DateTime.now();
          if (now.difference(lastReport) >=
              const Duration(milliseconds: 200)) {
            lastReport = now;
            _reportProgress(received);
          }
          final elapsed = now.difference(windowStart);
          if (elapsed >= slowWindow) {
            final speed = windowBytes / (elapsed.inMilliseconds / 1000);
            if (allowSlowSwitch &&
                speed < slowSpeedBytesPerSecond &&
                mirrors.length > 1 &&
                (expectedSize <= 0 || received < expectedSize)) {
              await flushBuffer();
              return false;
            }
            windowBytes = 0;
            windowStart = now;
          }
        }
      } finally {
        await flushBuffer();
      }
      _reportProgress(received);
      if (expectedSize > 0 && received < expectedSize) {
        throw StateError('下载中断：$received/$expectedSize');
      }
      return true;
    } finally {
      client.close();
    }
  }

  bool _isErrorPage(Map<String, String> headers) {
    final type = headers['content-type']?.toLowerCase() ?? '';
    return type.contains('application/json') || type.contains('text/html');
  }

  int? _parseContentRangeTotal(String? range) {
    if (range == null) {
      return null;
    }
    final match = RegExp(r'/(\d+)\s*$').firstMatch(range);
    return match == null ? null : int.tryParse(match.group(1)!);
  }

  void _reportProgress(int received) {
    final progress = expectedSize > 0
        ? (received / expectedSize).clamp(0.0, 1.0)
        : 0.0;
    state.value = FontPackState(FontPackStatus.downloading, progress: progress);
  }

  Future<void> _extract(Uint8List zipBytes) async {
    final archive = ZipDecoder().decodeBytes(zipBytes);
    for (final entry in archive.files) {
      final name = entry.name.split('/').last;
      if (!FontPackManifest.fontFiles.containsKey(name) || !entry.isFile) {
        continue;
      }
      await _store.writeFont(name, entry.content as List<int>);
    }
    if (!await _store.hasFonts(FontPackManifest.fontFiles.keys.toList())) {
      throw StateError('字体包内容不完整');
    }
  }

  Future<void> _registerFonts() async {
    for (final entry in FontPackManifest.fontFiles.entries) {
      final bytes = await _store.readFont(entry.key);
      if (bytes == null) {
        continue;
      }
      final loader = FontLoader(entry.value)
        ..addFont(Future.value(ByteData.sublistView(bytes)));
      await loader.load();
    }
    _loaded = true;
    loadedListenable.value = true;
  }

  /// 删除字体包。引擎里已注册的字体族本会话内仍在，
  /// 但主题不再引用它，重启后彻底消失。
  Future<void> delete() async {
    await _store.clearAll();
    _loaded = false;
    loadedListenable.value = false;
    state.value = const FontPackState(FontPackStatus.notDownloaded);
  }

  /// 字体包占用字节数，设置界面展示用。
  Future<int> downloadedBytes() =>
      _store.fontsBytes(FontPackManifest.fontFiles.keys.toList());
}

/// 把字体包清单拼成可读大小，设置界面展示用。
String formatFontPackSize(int bytes) {
  if (bytes <= 0) {
    return '';
  }
  final mb = bytes / 1024 / 1024;
  return '${mb.toStringAsFixed(1)} MB';
}

String fontPackManifestJson() => jsonEncode({
  'version': FontPackManifest.version,
  'fileName': FontPackManifest.fileName,
  'sizeBytes': FontPackManifest.sizeBytes,
  'sha256': FontPackManifest.sha256,
  'mirrors': FontPackManifest.mirrors,
});
