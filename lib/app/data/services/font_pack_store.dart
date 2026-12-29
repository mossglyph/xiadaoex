import 'dart:typed_data';

import 'font_pack_store_stub.dart'
    if (dart.library.io) 'font_pack_store_io.dart'
    if (dart.library.js_interop) 'font_pack_store_web.dart'
    as impl;

/// 字体包本地存储：断点文件、解压后的字体文件、上次胜出的镜像下标。
abstract class FontPackStore {
  int get cachedMirrorIndex;
  set cachedMirrorIndex(int index);

  Future<int> partLength();
  Future<void> appendPart(List<int> bytes);
  Future<Uint8List> readPart();
  Future<void> clearPart();

  Future<bool> hasFonts(List<String> names);
  Future<void> writeFont(String name, List<int> bytes);
  Future<Uint8List?> readFont(String name);
  Future<int> fontsBytes(List<String> names);

  Future<void> clearAll();
}

FontPackStore createFontPackStore() => impl.createFontPackStore();
