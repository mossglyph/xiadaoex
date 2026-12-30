import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as p;

import '../../utils/directory.dart';
import 'font_pack_store.dart';

class _IoFontPackStore implements FontPackStore {
  Directory get _dir => Directory(p.join(databaseDirectory, 'fonts'));

  File get _partFile => File(p.join(_dir.path, 'font-pack.part'));

  File _fontFile(String name) => File(p.join(_dir.path, name));

  File get _mirrorFile => File(p.join(_dir.path, 'mirror.txt'));

  Future<void> _ensureDir() async {
    if (!await _dir.exists()) {
      await _dir.create(recursive: true);
    }
  }

  @override
  int get cachedMirrorIndex {
    try {
      if (_mirrorFile.existsSync()) {
        return int.tryParse(_mirrorFile.readAsStringSync().trim()) ?? 0;
      }
    } catch (_) {
      // 读不到就按默认顺序。
    }
    return 0;
  }

  @override
  set cachedMirrorIndex(int index) {
    _ensureDir().then((_) => _mirrorFile.writeAsString('$index'));
  }

  @override
  Future<int> partLength() async =>
      await _partFile.exists() ? await _partFile.length() : 0;

  @override
  Future<void> appendPart(List<int> bytes) async {
    await _ensureDir();
    await _partFile.writeAsBytes(bytes, mode: FileMode.append, flush: true);
  }

  @override
  Future<Uint8List> readPart() => _partFile.readAsBytes();

  @override
  Future<void> clearPart() async {
    if (await _partFile.exists()) {
      await _partFile.delete();
    }
  }

  @override
  Future<bool> hasFonts(List<String> names) async {
    for (final name in names) {
      final file = _fontFile(name);
      if (!await file.exists() || await file.length() == 0) {
        return false;
      }
    }
    return true;
  }

  @override
  Future<void> writeFont(String name, List<int> bytes) async {
    await _ensureDir();
    await _fontFile(name).writeAsBytes(bytes, flush: true);
  }

  @override
  Future<Uint8List?> readFont(String name) async {
    final file = _fontFile(name);
    return await file.exists() ? file.readAsBytes() : null;
  }

  @override
  Future<int> fontsBytes(List<String> names) async {
    var total = 0;
    for (final name in names) {
      final file = _fontFile(name);
      if (await file.exists()) {
        total += await file.length();
      }
    }
    return total;
  }

  @override
  Future<void> clearAll() async {
    if (await _dir.exists()) {
      await _dir.delete(recursive: true);
    }
  }
}

FontPackStore createFontPackStore() => _IoFontPackStore();
