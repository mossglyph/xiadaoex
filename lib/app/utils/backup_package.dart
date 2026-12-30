import 'dart:convert';

import 'package:archive/archive.dart';

/// 备份包核心格式，纯 Dart 实现，网页端与原生端共用。
///
/// 新包是 zip，根目录带 manifest.json；旧包没有清单时按旧文件名识别；
/// 旧网页端 JSON 备份也能识别并转成同样的 entries 结构，后续各数据项
/// 只面对 [BackupPackage]，不再关心来源是哪一种包。

/// 备份项 id，与现有 BackupData / RestoreData 子类一一对应。
abstract final class BackupItemId {
  static const String settings = 'settings';
  static const String feedId = 'feedId';
  static const String blacklist = 'blacklist';
  static const String forumBlacklist = 'forumBlacklist';
  static const String postBlacklist = 'postBlacklist';
  static const String userBlacklist = 'userBlacklist';
  static const String draft = 'draft';
  static const String emoticon = 'emoticon';
  static const String forums = 'forums';
  static const String cookies = 'cookies';
  static const String history = 'history';
  static const String browseHistory = 'browseHistory';
  static const String postHistory = 'postHistory';
  static const String replyHistory = 'replyHistory';
  static const String tags = 'tags';
  static const String references = 'references';
}

/// 备份项在包内的编码方式。
abstract final class BackupEncoding {
  static const String hive = 'hive';
  static const String isar = 'isar';
  static const String json = 'json';
}

const String backupManifestEntryName = 'manifest.json';

/// 当前写出的清单格式版本。
const int backupFormatVersion = 1;

/// 本版本能读的清单格式上限，高于它的项标记为不兼容。
const int maxSupportedBackupFormatVersion = 1;

/// 备份包损坏或无法识别时抛出，文案可直接给用户看。
/// 抛出时没有改动任何现有数据。
class BackupPackageException implements Exception {
  final String message;

  const BackupPackageException(this.message);

  @override
  String toString() => message;
}

/// 清单里的一项：id、包内有的编码，以及每种编码对应的条目名。
class BackupManifestItem {
  final String id;
  final List<String> encodings;

  /// 编码到 zip 条目名的映射；旧包识别时也填这里。
  final Map<String, String> files;

  const BackupManifestItem({
    required this.id,
    required this.encodings,
    this.files = const {},
  });

  Map<String, dynamic> toJson() => {
    'id': id,
    'encodings': encodings,
    if (files.isNotEmpty) 'files': files,
  };

  factory BackupManifestItem.fromJson(Map<String, dynamic> json) {
    final files = <String, String>{};
    final rawFiles = json['files'];
    if (rawFiles is Map) {
      for (final e in rawFiles.entries) {
        if (e.value is String) files[e.key.toString()] = e.value as String;
      }
    }
    return BackupManifestItem(
      id: json['id']?.toString() ?? '',
      encodings: [
        if (json['encodings'] is List)
          for (final e in json['encodings'] as List) e.toString(),
      ],
      files: files,
    );
  }
}

/// manifest.json 的内容。
class BackupManifest {
  final int formatVersion;
  final DateTime? exportedAt;
  final List<BackupManifestItem> items;

  const BackupManifest({
    this.formatVersion = backupFormatVersion,
    this.exportedAt,
    this.items = const [],
  });

  BackupManifestItem? itemById(String id) {
    for (final item in items) {
      if (item.id == id) return item;
    }
    return null;
  }

  bool get isNewerThanSupported =>
      formatVersion > maxSupportedBackupFormatVersion;

  Map<String, dynamic> toJson() => {
    'formatVersion': formatVersion,
    'exportedAt': (exportedAt ?? DateTime.now().toUtc()).toIso8601String(),
    'items': [for (final item in items) item.toJson()],
  };

  factory BackupManifest.fromJson(Map<String, dynamic> json) {
    final version = asInt(json['formatVersion']);
    if (version == null) {
      throw const BackupPackageException('备份清单损坏，无法读取这个备份包，未改动现有数据。');
    }
    return BackupManifest(
      formatVersion: version,
      exportedAt: DateTime.tryParse(json['exportedAt']?.toString() ?? ''),
      items: [
        if (json['items'] is List)
          for (final e in json['items'] as List)
            if (e is Map)
              BackupManifestItem.fromJson(e.cast<String, dynamic>()),
      ],
    );
  }
}

/// 解码后的备份包：条目字节、清单，以及不兼容项标记。
class BackupPackage {
  /// zip 条目名到字节；旧网页端 JSON 转成的条目也放这里。
  final Map<String, List<int>> entries;
  final BackupManifest manifest;

  /// 旧包解压到的目录，旧 restore(dir) 路径从这里取；纯字节包为空。
  final String? extractedDir;

  /// 是否来自没有清单的旧包或旧网页端 JSON。
  final bool isLegacy;

  const BackupPackage({
    required this.entries,
    required this.manifest,
    this.extractedDir,
    this.isLegacy = false,
  });

  BackupPackage withExtractedDir(String? dir) => BackupPackage(
    entries: entries,
    manifest: manifest,
    extractedDir: dir,
    isLegacy: isLegacy,
  );

  BackupManifestItem? item(String itemId) => manifest.itemById(itemId);

  bool hasItem(String itemId) => item(itemId) != null;

  /// 清单版本高于支持上限时，清单里的项全部不兼容。
  bool isIncompatible(String itemId) =>
      manifest.isNewerThanSupported && hasItem(itemId);

  String? incompatibilityReason(String itemId) => isIncompatible(itemId)
      ? '备份包格式版本 ${manifest.formatVersion} 高于当前支持的 '
            '$maxSupportedBackupFormatVersion，请升级应用后再导入这一项。'
      : null;

  /// 取某项某种编码的条目字节，先按清单 files，再按约定文件名兜底。
  List<int>? entryBytes(String itemId, String encoding) {
    final name =
        item(itemId)?.files[encoding] ?? defaultEntryName(itemId, encoding);
    return name == null ? null : entries[name];
  }

  /// 取某项 JSON 编码并解码，缺失或不是对象时返回 null。
  Map<String, dynamic>? jsonEntry(String itemId) {
    final state = jsonEntryState(itemId);
    final value = state.value;
    return value is Map ? value.cast<String, dynamic>() : null;
  }

  /// 某项 JSON 条目的状态：不在包里、在但损坏、或解码后的值。
  /// 内层文件损坏时只标这一项，不影响其他项继续导入。
  ({bool present, Object? value, bool corrupt}) jsonEntryState(String itemId) {
    final bytes = entryBytes(itemId, BackupEncoding.json);
    if (bytes == null) {
      return (present: false, value: null, corrupt: false);
    }
    try {
      return (
        present: true,
        value: jsonDecode(utf8.decode(bytes)),
        corrupt: false,
      );
    } catch (_) {
      return (present: true, value: null, corrupt: true);
    }
  }
}

/// 约定条目名：JSON 编码用 `<itemId>.json`，其余编码沿用旧文件名。
String? defaultEntryName(String itemId, String encoding) {
  if (encoding == BackupEncoding.json) return '$itemId.json';
  return _legacyFileItems.entries
      .where((e) => e.value.contains((itemId, encoding)))
      .map((e) => e.key)
      .firstOrNull;
}

/// 旧包文件名到（项 id，编码）的映射。
///
/// Hive 旧名来自 hiveBackupName：盒名小写加 `_backup.hive`；
/// Isar 旧名是数据库名 history 加 `_backup.isar`，一个文件含浏览、
/// 发串、回串、标记和引用数据，所以对应多项。
const Map<String, List<(String, String)>> _legacyFileItems = {
  'settings_backup.hive': [
    (BackupItemId.settings, BackupEncoding.hive),
    (BackupItemId.feedId, BackupEncoding.hive),
  ],
  'forumblacklist_backup.hive': [
    (BackupItemId.blacklist, BackupEncoding.hive),
    (BackupItemId.forumBlacklist, BackupEncoding.hive),
  ],
  'postblacklist_backup.hive': [
    (BackupItemId.blacklist, BackupEncoding.hive),
    (BackupItemId.postBlacklist, BackupEncoding.hive),
  ],
  'userblacklist_backup.hive': [
    (BackupItemId.blacklist, BackupEncoding.hive),
    (BackupItemId.userBlacklist, BackupEncoding.hive),
  ],
  'draft_backup.hive': [(BackupItemId.draft, BackupEncoding.hive)],
  'emoticon_backup.hive': [(BackupItemId.emoticon, BackupEncoding.hive)],
  'forums_backup.hive': [(BackupItemId.forums, BackupEncoding.hive)],
  'forumgroups_backup.hive': [(BackupItemId.forums, BackupEncoding.hive)],
  'forumtree_backup.hive': [(BackupItemId.forums, BackupEncoding.hive)],
  'cookies_backup.hive': [(BackupItemId.cookies, BackupEncoding.hive)],
  'deletedcookies_backup.hive': [(BackupItemId.cookies, BackupEncoding.hive)],
  'tags_backup.hive': [(BackupItemId.tags, BackupEncoding.hive)],
  'history_backup.isar': [
    (BackupItemId.history, BackupEncoding.isar),
    (BackupItemId.browseHistory, BackupEncoding.isar),
    (BackupItemId.postHistory, BackupEncoding.isar),
    (BackupItemId.replyHistory, BackupEncoding.isar),
    (BackupItemId.tags, BackupEncoding.isar),
    (BackupItemId.references, BackupEncoding.isar),
  ],
};

/// 构建清单：条目名到字节的 entries 加上每项的编码，生成 manifest。
BackupManifest buildBackupManifest(
  List<BackupManifestItem> items, {
  DateTime? exportedAt,
  int formatVersion = backupFormatVersion,
}) => BackupManifest(
  formatVersion: formatVersion,
  exportedAt: exportedAt ?? DateTime.now().toUtc(),
  items: items,
);

/// 把 entries 和清单编码成 zip 字节，清单固定写在根目录 manifest.json。
List<int> encodeBackupPackage(
  Map<String, List<int>> entries,
  BackupManifest manifest,
) {
  final archive = Archive();
  final manifestBytes = utf8.encode(jsonEncode(manifest.toJson()));
  archive.addFile(
    ArchiveFile(backupManifestEntryName, manifestBytes.length, manifestBytes),
  );
  for (final e in entries.entries) {
    if (e.key == backupManifestEntryName) continue;
    archive.addFile(ArchiveFile(e.key, e.value.length, e.value));
  }
  return ZipEncoder().encode(archive);
}

/// 解码备份包字节：新 zip、旧 zip、旧网页端 JSON 都能读。
///
/// zip 损坏或内容无法识别时抛 [BackupPackageException]，
/// 文案可直接给用户看，且没有改动任何现有数据。
BackupPackage decodeBackupPackage(List<int> bytes) {
  final webJson = tryDecodeLegacyWebJson(bytes);
  if (webJson != null) return webJson;

  final Archive archive;
  try {
    archive = ZipDecoder().decodeBytes(bytes, verify: true);
  } catch (_) {
    throw const BackupPackageException('备份包已损坏或不是有效的备份文件，未改动现有数据。');
  }

  final entries = <String, List<int>>{};
  for (final file in archive.files) {
    if (!file.isFile) continue;
    final name = file.name.replaceAll('\\', '/').replaceFirst('./', '');
    entries[name] = file.content as List<int>;
  }
  if (entries.isEmpty) {
    throw const BackupPackageException('备份包是空的，未改动现有数据。');
  }

  final manifestBytes = entries[backupManifestEntryName];
  if (manifestBytes != null) {
    final BackupManifest manifest;
    try {
      final decoded = jsonDecode(utf8.decode(manifestBytes));
      if (decoded is! Map) throw const FormatException('manifest');
      manifest = BackupManifest.fromJson(decoded.cast<String, dynamic>());
    } on BackupPackageException {
      rethrow;
    } catch (_) {
      throw const BackupPackageException('备份清单损坏，无法读取这个备份包，未改动现有数据。');
    }
    return BackupPackage(entries: entries, manifest: manifest);
  }

  return BackupPackage(
    entries: entries,
    manifest: BackupManifest(items: _inferLegacyItems(entries.keys)),
    isLegacy: true,
  );
}

/// 没有清单时按旧文件名推断包内有哪些项，files 记下实际条目名。
List<BackupManifestItem> _inferLegacyItems(Iterable<String> entryNames) {
  final byId = <String, ({Set<String> encodings, Map<String, String> files})>{};
  for (final name in entryNames) {
    final base = name.split('/').last.toLowerCase();
    for (final (itemId, encoding)
        in _legacyFileItems[base] ?? const <(String, String)>[]) {
      final slot = byId.putIfAbsent(
        itemId,
        () => (encodings: <String>{}, files: <String, String>{}),
      );
      slot.encodings.add(encoding);
      slot.files.putIfAbsent(encoding, () => name);
    }
  }
  return [
    for (final e in byId.entries)
      BackupManifestItem(
        id: e.key,
        encodings: e.value.encodings.toList(),
        files: e.value.files,
      ),
  ];
}

/// 旧网页端 JSON 备份的四个顶层键到备份项的映射。
const Map<String, String> _legacyWebJsonKeys = {
  'webBrowseHistory': BackupItemId.browseHistory,
  'webPostHistory': BackupItemId.postHistory,
  'webReplyHistory': BackupItemId.replyHistory,
  'webTaggedPosts': BackupItemId.tags,
};

/// 识别旧网页端 JSON 备份（version / exportedAt 加四个历史键），
/// 转成 entries 结构；不是这种格式时返回 null。
BackupPackage? tryDecodeLegacyWebJson(List<int> bytes) {
  final Object? decoded;
  try {
    decoded = jsonDecode(utf8.decode(bytes));
  } catch (_) {
    return null;
  }
  if (decoded is! Map) return null;
  final map = decoded.cast<String, dynamic>();
  final present = _legacyWebJsonKeys.keys.where(map.containsKey).toList();
  if (present.isEmpty || !map.containsKey('version')) return null;

  final entries = <String, List<int>>{};
  final items = <BackupManifestItem>[];
  for (final key in present) {
    final itemId = _legacyWebJsonKeys[key]!;
    final entryName = '$itemId.json';
    entries[entryName] = utf8.encode(jsonEncode(map[key]));
    items.add(
      BackupManifestItem(
        id: itemId,
        encodings: const [BackupEncoding.json],
        files: {BackupEncoding.json: entryName},
      ),
    );
  }
  return BackupPackage(
    entries: entries,
    manifest: BackupManifest(
      exportedAt: DateTime.tryParse(map['exportedAt']?.toString() ?? ''),
      items: items,
    ),
    isLegacy: true,
  );
}

// ---------------------------------------------------------------------------
// JSON 记录校验小工具：类型不对返回 null，不抛错。
// ---------------------------------------------------------------------------

/// 整数安全转换：int 原样，整数值 double 转 int，其余返回 null。
int? asInt(Object? value) => switch (value) {
  int v => v,
  double v when v.isFinite && v == v.truncateToDouble() => v.toInt(),
  _ => null,
};

/// 小数安全转换：int 和 double 都转 double，其余返回 null。
double? asDouble(Object? value) => switch (value) {
  int v => v.toDouble(),
  double v when v.isFinite => v,
  _ => null,
};

String? asString(Object? value) => value is String ? value : null;

bool? asBool(Object? value) => value is bool ? value : null;

// ---------------------------------------------------------------------------
// 设置键表
// ---------------------------------------------------------------------------

enum SettingValueType { boolean, integer, decimal, text, enumeration, forum }

/// 一个设置键的类型、取值范围和默认值。
///
/// 默认值以 SettingsService 实际读取时的 defaultValue 为准逐个核对；
/// 随设备或平台变化的默认值写在 [defaultDescription]，[defaultValue]
/// 给小屏或原生端的取值。
class SettingSpec {
  final String key;
  final SettingValueType type;
  final Object? defaultValue;
  final String? defaultDescription;
  final num? min;
  final num? max;
  final List<String>? allowedValues;

  const SettingSpec(
    this.key,
    this.type, {
    this.defaultValue,
    this.defaultDescription,
    this.min,
    this.max,
    this.allowedValues,
  });
}

/// 固定设置键表：现有 SettingsRestoreData 的键加 feedId、initialForum。
///
/// 不在表里的键一律按未知键忽略，包括旧版 isDarkMode。
const List<SettingSpec> settingSpecs = [
  SettingSpec('isRestoreTabs', SettingValueType.boolean, defaultValue: true),
  SettingSpec('showImage', SettingValueType.boolean, defaultValue: true),
  SettingSpec(
    'showLargeImageInPost',
    SettingValueType.boolean,
    defaultValue: false,
  ),
  SettingSpec('isWatermark', SettingValueType.boolean, defaultValue: false),
  SettingSpec(
    'isJumpToLastBrowsePage',
    SettingValueType.boolean,
    defaultValue: true,
  ),
  SettingSpec(
    'isJumpToLastBrowsePosition',
    SettingValueType.boolean,
    defaultValue: true,
  ),
  SettingSpec(
    'isAfterPostRefresh',
    SettingValueType.boolean,
    defaultValue: true,
  ),
  SettingSpec('dismissibleTab', SettingValueType.boolean, defaultValue: false),
  SettingSpec(
    'selectCookieBeforePost',
    SettingValueType.boolean,
    defaultValue: false,
  ),
  SettingSpec(
    'forbidDuplicatedPosts',
    SettingValueType.boolean,
    defaultValue: true,
  ),
  SettingSpec(
    'feedId',
    SettingValueType.text,
    defaultDescription: '无固定默认值，首次启动生成订阅 ID',
  ),
  SettingSpec(
    'initialForum',
    SettingValueType.forum,
    defaultValue: {
      'id': 1,
      'name': '综合线',
      'displayName': '综合线',
      'message': '主时间线',
      'maxPage': 20,
      'isTimeline': true,
    },
  ),
  SettingSpec('useHtmlFeed', SettingValueType.boolean, defaultValue: false),
  SettingSpec('useBackupApi', SettingValueType.boolean, defaultValue: false),
  SettingSpec(
    'connectionTimeout',
    SettingValueType.integer,
    defaultValue: 15,
    min: 1,
  ),
  SettingSpec(
    'cacheImageCount',
    SettingValueType.integer,
    defaultValue: 200,
    min: 0,
  ),
  SettingSpec(
    'themeMode',
    SettingValueType.enumeration,
    defaultValue: 'system',
    allowedValues: ['light', 'dark', 'system'],
  ),
  SettingSpec(
    'addBlueIslandEmoticons',
    SettingValueType.boolean,
    defaultValue: true,
  ),
  SettingSpec(
    'restoreForumPage',
    SettingValueType.boolean,
    defaultValue: false,
  ),
  SettingSpec(
    'addDeleteFeedInThread',
    SettingValueType.boolean,
    defaultValue: false,
  ),
  SettingSpec(
    'longPressButtonToOpenNewTab',
    SettingValueType.boolean,
    defaultValue: false,
  ),
  SettingSpec(
    'maxPagesEachTab',
    SettingValueType.integer,
    defaultValue: 0,
    min: 0,
  ),
  SettingSpec(
    'imageDisposeDistance',
    SettingValueType.integer,
    defaultValue: 120,
    min: 0,
  ),
  SettingSpec(
    'fixedImageDisposeRatio',
    SettingValueType.decimal,
    defaultValue: 0.35,
    min: 0.0,
    max: 1.0,
  ),
  SettingSpec(
    'endDrawerContent',
    SettingValueType.integer,
    defaultValue: 1,
    min: 1,
    max: 2,
  ),
  SettingSpec('autoHideAppBar', SettingValueType.boolean, defaultValue: false),
  SettingSpec(
    'hideFloatingButton',
    SettingValueType.boolean,
    defaultValue: false,
  ),
  SettingSpec(
    'autoHideFloatingButton',
    SettingValueType.boolean,
    defaultValue: false,
  ),
  SettingSpec(
    'drawerEdgeDragWidthRatio',
    SettingValueType.decimal,
    defaultValue: 0.25,
    min: 0.1,
    max: 0.5,
  ),
  SettingSpec(
    'transparentSystemNavigationBar',
    SettingValueType.boolean,
    defaultValue: true,
    defaultDescription: '允许透明导航栏的平台默认 true，否则固定 false',
  ),
  SettingSpec('showPoCookieTag', SettingValueType.boolean, defaultValue: false),
  SettingSpec(
    'poCookieColor',
    SettingValueType.integer,
    defaultValue: 0xff0097a7,
    min: 0,
    max: 0xffffffff,
  ),
  SettingSpec(
    'showUserCookieNote',
    SettingValueType.boolean,
    defaultValue: false,
  ),
  SettingSpec(
    'showUserCookieColor',
    SettingValueType.boolean,
    defaultValue: true,
  ),
  SettingSpec(
    'showRelativeTime',
    SettingValueType.boolean,
    defaultValue: false,
  ),
  SettingSpec(
    'showLatestPostTimeInFeed',
    SettingValueType.integer,
    defaultValue: 0,
    min: 0,
    max: 2,
  ),
  SettingSpec(
    'postHeaderFontSize',
    SettingValueType.decimal,
    defaultValue: 12.0,
    defaultDescription: '小屏 12.0，大屏 14.0',
    min: 10.0,
    max: 30.0,
  ),
  SettingSpec(
    'postHeaderFontWeight',
    SettingValueType.integer,
    defaultValue: 4,
    min: 1,
    max: 9,
  ),
  SettingSpec(
    'postHeaderLineHeight',
    SettingValueType.decimal,
    defaultValue: 1.2,
    min: 1.0,
    max: 3.0,
  ),
  SettingSpec(
    'postHeaderLetterSpacing',
    SettingValueType.decimal,
    defaultValue: 0.25,
    min: -3.0,
    max: 30.0,
  ),
  SettingSpec(
    'postContentFontSize',
    SettingValueType.decimal,
    defaultValue: 14.0,
    defaultDescription: '小屏 14.0，大屏 16.0',
    min: 10.0,
    max: 30.0,
  ),
  SettingSpec(
    'postContentFontWeight',
    SettingValueType.integer,
    defaultValue: 4,
    min: 1,
    max: 9,
  ),
  SettingSpec(
    'postContentLineHeight',
    SettingValueType.decimal,
    defaultValue: 1.2,
    defaultDescription: '小屏 1.2，大屏 1.4',
    min: 1.0,
    max: 3.0,
  ),
  SettingSpec(
    'postContentLetterSpacing',
    SettingValueType.decimal,
    defaultValue: 0.25,
    min: -3.0,
    max: 30.0,
  ),
  SettingSpec(
    'webProxyUrl',
    SettingValueType.text,
    defaultValue: '',
    defaultDescription: '原生端为空，网页端按当前站点推导',
  ),
  SettingSpec(
    'proxyImages',
    SettingValueType.boolean,
    defaultValue: false,
    defaultDescription: '原生端 false，网页端 true',
  ),
  SettingSpec(
    'wideLayoutMode',
    SettingValueType.integer,
    defaultValue: 0,
    min: 0,
    max: 1,
  ),
  SettingSpec(
    'splitPaneRatio',
    SettingValueType.decimal,
    defaultValue: 0.42,
    min: 0.28,
    max: 0.68,
  ),
  SettingSpec(
    'wideSidebarExpanded',
    SettingValueType.boolean,
    defaultValue: true,
  ),
  SettingSpec('showWideTabBar', SettingValueType.boolean, defaultValue: true),
  SettingSpec(
    'waterfallMaxCardWidth',
    SettingValueType.decimal,
    defaultValue: 440.0,
    min: 260.0,
    max: 640.0,
  ),
  SettingSpec(
    'waterfallMaxLines',
    SettingValueType.integer,
    defaultValue: 4,
    min: 2,
    max: 12,
  ),
  SettingSpec(
    'enableDesktopHover',
    SettingValueType.boolean,
    defaultValue: true,
  ),
  SettingSpec(
    'referenceExpandDepth',
    SettingValueType.integer,
    defaultValue: 5,
    min: 1,
    max: 5,
  ),
];

final Map<String, SettingSpec> _settingSpecByKey = {
  for (final spec in settingSpecs) spec.key: spec,
};

/// 设置校验结果：接受的键值、跳过数和未知键数。
class SettingsValidation {
  final Map<String, dynamic> accepted;
  final int skipped;
  final int unknown;

  const SettingsValidation(this.accepted, this.skipped, this.unknown);
}

/// 按固定键表校验设置：类型不对、枚举不认识、超范围的键跳过；
/// 未知键只计数忽略；缺键不产生值，导入时保留当前设置。
SettingsValidation validateSettings(Map<String, dynamic> input) {
  final accepted = <String, dynamic>{};
  var skipped = 0;
  var unknown = 0;
  for (final e in input.entries) {
    final spec = _settingSpecByKey[e.key];
    if (spec == null) {
      unknown++;
      continue;
    }
    final value = _validateSettingValue(spec, e.value);
    if (value == null) {
      skipped++;
    } else {
      accepted[e.key] = value;
    }
  }
  return SettingsValidation(accepted, skipped, unknown);
}

Object? _validateSettingValue(SettingSpec spec, Object? raw) {
  switch (spec.type) {
    case SettingValueType.boolean:
      return asBool(raw);
    case SettingValueType.text:
      return asString(raw);
    case SettingValueType.enumeration:
      final value = asString(raw);
      return value != null && (spec.allowedValues?.contains(value) ?? false)
          ? value
          : null;
    case SettingValueType.integer:
      final value = asInt(raw);
      return value != null && _inRange(spec, value) ? value : null;
    case SettingValueType.decimal:
      final value = asDouble(raw);
      return value != null && _inRange(spec, value) ? value : null;
    case SettingValueType.forum:
      return _validateForumValue(raw);
  }
}

bool _inRange(SettingSpec spec, num value) =>
    (spec.min == null || value >= spec.min!) &&
    (spec.max == null || value <= spec.max!);

/// initialForum 按 ForumData 字段校验，缺省字段补 ForumData 构造默认值。
Map<String, dynamic>? _validateForumValue(Object? raw) {
  if (raw is! Map) return null;
  final map = raw.cast<String, dynamic>();
  final id = asInt(map['id']);
  final name = asString(map['name']);
  final maxPage = asInt(map['maxPage']);
  if (id == null || name == null || maxPage == null) return null;
  final displayName = map['displayName'];
  final message = map['message'];
  final isTimeline = map['isTimeline'];
  final forumGroupId = map['forumGroupId'];
  final isDeprecated = map['isDeprecated'];
  final userDefinedName = map['userDefinedName'];
  final isHidden = map['isHidden'];
  final sort = map['sort'];
  if ((displayName != null && displayName is! String) ||
      (message != null && message is! String) ||
      (isTimeline != null && isTimeline is! bool) ||
      (forumGroupId != null && asInt(forumGroupId) == null) ||
      (isDeprecated != null && isDeprecated is! bool) ||
      (userDefinedName != null && userDefinedName is! String) ||
      (isHidden != null && isHidden is! bool) ||
      (sort != null && asInt(sort) == null)) {
    return null;
  }
  return {
    'id': id,
    'name': name,
    'displayName': displayName ?? '',
    'message': message ?? '',
    'maxPage': maxPage,
    'isTimeline': isTimeline ?? false,
    'forumGroupId': forumGroupId == null ? null : asInt(forumGroupId),
    'isDeprecated': isDeprecated ?? false,
    'userDefinedName': userDefinedName,
    'isHidden': isHidden ?? false,
    'sort': sort == null ? 0 : asInt(sort),
  };
}

// ---------------------------------------------------------------------------
// 预检与落盘通用类型
// ---------------------------------------------------------------------------

/// 预检上下文：这次选中了哪些项、哪些项已确定不兼容。
///
/// 标记依赖发串 / 回串历史转换串号，预检时靠它判断
/// 异常串号引用要不要标跳过。没传上下文时按包里
/// 有没有对应历史项来判断。
class RestorePreflightContext {
  final Set<String> selectedItemIds;
  final Set<String> incompatibleItemIds;

  const RestorePreflightContext({
    this.selectedItemIds = const {},
    this.incompatibleItemIds = const {},
  });

  bool isSelected(String itemId) => selectedItemIds.contains(itemId);

  bool isIncompatible(String itemId) => incompatibleItemIds.contains(itemId);
}

/// 一项导入前的预检结果。
class RestorePreflight {
  final String itemId;
  final String title;
  final int importableCount;
  final int skippedCount;

  /// 不兼容原因，为空表示可以导入。
  final String? incompatibleReason;

  /// 补充说明，例如改用另一种编码、依赖项没选导致部分跳过。
  final String? note;

  const RestorePreflight({
    required this.itemId,
    required this.title,
    this.importableCount = 0,
    this.skippedCount = 0,
    this.incompatibleReason,
    this.note,
  });

  bool get isCompatible => incompatibleReason == null;
}

/// 一项落盘后的结果。
class RestoreOutcome {
  final String itemId;
  final int importedCount;
  final int skippedCount;

  /// 失败原因，为空表示成功。
  final String? failureReason;

  const RestoreOutcome({
    required this.itemId,
    this.importedCount = 0,
    this.skippedCount = 0,
    this.failureReason,
  });

  bool get isSuccess => failureReason == null;
}

/// 一项的落盘计划：先 snapshot 留底，再 apply，失败只回滚这一项。
class RestoreApplyStep {
  final String itemId;
  final Future<Object?> Function() snapshot;
  final Future<RestoreOutcome> Function() apply;
  final Future<void> Function(Object? snapshot) rollback;

  const RestoreApplyStep({
    required this.itemId,
    required this.snapshot,
    required this.apply,
    required this.rollback,
  });
}

/// 逐项落盘：某项失败只回滚该项并记下失败原因，其余项继续。
Future<List<RestoreOutcome>> applyWithRollback(
  List<RestoreApplyStep> steps,
) async {
  final outcomes = <RestoreOutcome>[];
  for (final step in steps) {
    Object? snapshot;
    try {
      snapshot = await step.snapshot();
      outcomes.add(await step.apply());
    } catch (e) {
      try {
        await step.rollback(snapshot);
      } catch (_) {
        // 回滚本身失败也只影响这一项，失败原因仍报原始错误。
      }
      outcomes.add(
        RestoreOutcome(itemId: step.itemId, failureReason: e.toString()),
      );
    }
  }
  return outcomes;
}
