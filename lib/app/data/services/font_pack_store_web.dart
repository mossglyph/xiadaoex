import 'dart:typed_data';

import 'font_pack_store.dart';

/// Web 端字体包只放内存，本次会话内有效，刷新后需重新下载。
class _WebFontPackStore implements FontPackStore {
  final BytesBuilder _part = BytesBuilder(copy: false);
  final Map<String, Uint8List> _fonts = {};

  @override
  int cachedMirrorIndex = 0;

  @override
  Future<int> partLength() async => _part.length;

  @override
  Future<void> appendPart(List<int> bytes) async => _part.add(bytes);

  @override
  Future<Uint8List> readPart() async => _part.toBytes();

  @override
  Future<void> clearPart() async => _part.clear();

  @override
  Future<bool> hasFonts(List<String> names) async =>
      names.every((name) => (_fonts[name]?.isNotEmpty ?? false));

  @override
  Future<void> writeFont(String name, List<int> bytes) async =>
      _fonts[name] = Uint8List.fromList(bytes);

  @override
  Future<Uint8List?> readFont(String name) async => _fonts[name];

  @override
  Future<int> fontsBytes(List<String> names) async =>
      names.fold<int>(0, (sum, name) => sum + (_fonts[name]?.length ?? 0));

  @override
  Future<void> clearAll() async {
    _part.clear();
    _fonts.clear();
  }
}

FontPackStore createFontPackStore() => _WebFontPackStore();
