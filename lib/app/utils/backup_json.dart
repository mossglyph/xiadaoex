import 'dart:convert';

import 'backup_package.dart';

/// 各数据项 JSON 编码的纯逻辑校验与合并计划，网页端与原生端共用。
///
/// 这里只处理 Map / List 形态的记录，不碰 Hive、Isar 和服务单例，
/// 这样原生导出网页导入、网页导出原生导入的往返可以在测试夹具上
/// 直接验证。校验口径统一：关键字段类型不对整条跳过并计数，
/// 可选字段类型不对用默认值，未知字段忽略。

/// 一批记录的校验结果。
class ValidatedRecords {
  final List<Map<String, dynamic>> records;
  final int skipped;

  const ValidatedRecords(this.records, this.skipped);
}

/// 从包里取某个备份项的 JSON 段。
///
/// 先看该项自己的 `<itemId>.json`，没有再看父项 JSON 里的
/// [sectionKey] 段（例如黑名单三项都在 blacklist.json 里，
/// 历史、标签、引用都在 history.json 里，订阅 ID 在
/// settings.json 里）。[present] 为 false 表示包里没有这一段；
/// [corrupt] 为 true 表示条目在但解不出来。
class BackupJsonSection {
  final Object? section;
  final bool present;
  final bool corrupt;

  const BackupJsonSection({
    this.section,
    this.present = false,
    this.corrupt = false,
  });
}

BackupJsonSection backupJsonSection(
  BackupPackage pkg, {
  required String itemId,
  String? parentItemId,
  String? sectionKey,
}) {
  final own = pkg.jsonEntryState(itemId);
  if (own.corrupt) {
    return const BackupJsonSection(present: true, corrupt: true);
  }
  if (own.present) {
    final value = own.value;
    if (sectionKey != null && value is Map && value.containsKey(sectionKey)) {
      return BackupJsonSection(section: value[sectionKey], present: true);
    }
    return BackupJsonSection(section: value, present: true);
  }
  if (parentItemId != null && sectionKey != null) {
    final parent = pkg.jsonEntryState(parentItemId);
    if (parent.corrupt) {
      return const BackupJsonSection(present: true, corrupt: true);
    }
    if (parent.present && parent.value is Map) {
      final map = (parent.value as Map).cast<String, dynamic>();
      if (map.containsKey(sectionKey)) {
        return BackupJsonSection(section: map[sectionKey], present: true);
      }
    }
  }
  return const BackupJsonSection();
}

/// 把一段 JSON 拆成记录列表。
///
/// 接受三种形态：记录数组、`{records: [...]}` 包裹，
/// 以及旧网页端以 id 为键的记录表。形态不对返回 null，
/// 表示这一段整体不可用。
List<dynamic>? jsonRecordList(Object? section) {
  if (section is List) return section;
  if (section is Map) {
    final map = section.cast<String, dynamic>();
    final records = map['records'] ?? map['items'];
    if (records is List) return records;
    if (records != null) return null;
    if (map.values.every((v) => v is Map)) {
      return map.values.toList();
    }
    return null;
  }
  return null;
}

/// 按 [validate] 逐条校验一段 JSON，返回可用记录与跳过数。
/// 段形态整体不对时返回 null。
ValidatedRecords? validateRecordSection(
  Object? section,
  Map<String, dynamic>? Function(Map<String, dynamic> raw) validate,
) {
  final list = jsonRecordList(section);
  if (list == null) return null;
  final records = <Map<String, dynamic>>[];
  var skipped = 0;
  for (final raw in list) {
    if (raw is! Map) {
      skipped++;
      continue;
    }
    final record = validate(raw.cast<String, dynamic>());
    if (record == null) {
      skipped++;
    } else {
      records.add(record);
    }
  }
  return ValidatedRecords(records, skipped);
}

/// 时间字段：接受毫秒整数，也接受 ISO 字符串，统一成毫秒整数。
int? asEpochMillis(Object? value) {
  final millis = asInt(value);
  if (millis != null) return millis;
  if (value is String) {
    return DateTime.tryParse(value)?.millisecondsSinceEpoch;
  }
  return null;
}

String? _optionalString(Map<String, dynamic> raw, String key) =>
    asString(raw[key]);

bool _optionalBool(
  Map<String, dynamic> raw,
  String key, [
  bool defaultValue = false,
]) => asBool(raw[key]) ?? defaultValue;

int? _optionalInt(Map<String, dynamic> raw, String key) => asInt(raw[key]);

// ---------------------------------------------------------------------------
// 黑名单
// ---------------------------------------------------------------------------

Map<String, dynamic>? validateForumBlacklistRecord(Map<String, dynamic> raw) {
  final forumId = asInt(raw['forumId']);
  final timelineId = asInt(raw['timelineId']);
  if (forumId == null || timelineId == null) return null;
  return {'forumId': forumId, 'timelineId': timelineId};
}

/// 串号黑名单记录就是串号本身，也接受 `{postId: n}` 包裹。
int? validatePostBlacklistRecord(Object? raw) {
  final direct = asInt(raw);
  if (direct != null) return direct;
  if (raw is Map) {
    return asInt(raw['postId']) ?? asInt(raw['id']);
  }
  return null;
}

/// 饼干黑名单记录就是饼干名，也接受 `{userHash: s}` 包裹。
String? validateUserBlacklistRecord(Object? raw) {
  final direct = asString(raw);
  if (direct != null && direct.isNotEmpty) return direct;
  if (raw is Map) {
    final hash = asString(raw['userHash']) ?? asString(raw['name']);
    if (hash != null && hash.isNotEmpty) return hash;
  }
  return null;
}

/// 校验标量记录段（串号、饼干黑名单），返回记录与跳过数。
({List<T> records, int skipped})? validateScalarSection<T>(
  Object? section,
  T? Function(Object? raw) validate,
) {
  final list = jsonRecordList(section);
  if (list == null) return null;
  final records = <T>[];
  var skipped = 0;
  for (final raw in list) {
    final record = validate(raw);
    if (record == null) {
      skipped++;
    } else {
      records.add(record);
    }
  }
  return (records: records, skipped: skipped);
}

// ---------------------------------------------------------------------------
// 草稿、颜文字
// ---------------------------------------------------------------------------

/// 草稿记录：只留文字三字段，图片和水印标记一律不带。
/// 三个字段都空（例如只有图片的旧草稿）时返回 null 跳过。
Map<String, dynamic>? validateDraftRecord(Map<String, dynamic> raw) {
  String? text(String key) {
    final value = asString(raw[key]);
    return (value?.isEmpty ?? true) ? null : value;
  }

  final title = text('title');
  final name = text('name');
  final content = text('content');
  if (title == null && name == null && content == null) return null;
  return {'title': title, 'name': name, 'content': content};
}

Map<String, dynamic>? validateEmoticonRecord(Map<String, dynamic> raw) {
  final name = asString(raw['name']);
  final text = asString(raw['text']);
  if (name == null || name.isEmpty || text == null || text.isEmpty) {
    return null;
  }
  return {'name': name, 'text': text, 'offset': _optionalInt(raw, 'offset')};
}

// ---------------------------------------------------------------------------
// 版块、分组、树状态
// ---------------------------------------------------------------------------

/// 版块记录，字段与 ForumData 对齐；id、name、maxPage 是关键字段。
Map<String, dynamic>? validateForumRecord(Map<String, dynamic> raw) {
  final id = asInt(raw['id']);
  final name = asString(raw['name']);
  final maxPage = asInt(raw['maxPage']);
  if (id == null || name == null || maxPage == null) return null;
  return {
    'id': id,
    'name': name,
    'displayName': _optionalString(raw, 'displayName') ?? '',
    'message': _optionalString(raw, 'message') ?? '',
    'maxPage': maxPage,
    'isTimeline': _optionalBool(raw, 'isTimeline'),
    'forumGroupId': _optionalInt(raw, 'forumGroupId'),
    'isDeprecated': _optionalBool(raw, 'isDeprecated'),
    'userDefinedName': _optionalString(raw, 'userDefinedName'),
    'isHidden': _optionalBool(raw, 'isHidden'),
    'sort': _optionalInt(raw, 'sort') ?? 0,
  };
}

Map<String, dynamic>? validateForumGroupRecord(Map<String, dynamic> raw) {
  final id = asInt(raw['id']);
  final name = asString(raw['name']);
  if (id == null || name == null) return null;
  return {
    'id': id,
    'sort': _optionalInt(raw, 'sort') ?? 1,
    'name': name,
    'status': _optionalString(raw, 'status') ?? 'n',
    'isExpanded': _optionalBool(raw, 'isExpanded', true),
  };
}

/// 树状态校验：版本不对整段不用；节点和收藏逐个过滤坏条目。
/// 返回规范化后的树状态 Map 与被过滤掉的节点数。
({Map<String, dynamic> tree, int skipped})? validateForumTree(Object? raw) {
  if (raw is! Map) return null;
  final map = raw.cast<String, dynamic>();
  if (asInt(map['version']) != 1) return null;
  final rawNodes = map['nodes'];
  if (rawNodes is! List) return null;
  final nodes = <Map<String, dynamic>>[];
  var skipped = 0;
  for (final node in rawNodes) {
    if (node is! Map) {
      skipped++;
      continue;
    }
    final n = node.cast<String, dynamic>();
    if (n['kind'] == 'group') {
      final id = asString(n['id']);
      if (id == null || id.isEmpty) {
        skipped++;
        continue;
      }
      nodes.add({
        'kind': 'group',
        'id': id,
        'name': asString(n['name']) ?? '',
        'expanded': asBool(n['expanded']) ?? true,
        'serverGroupId': asInt(n['serverGroupId']),
        'customName': asBool(n['customName']) ?? false,
      });
    } else if (n['kind'] == 'leaf') {
      final key = asString(n['key']);
      if (key == null || !RegExp(r'^[tf]:-?\d+$').hasMatch(key)) {
        skipped++;
        continue;
      }
      nodes.add({'kind': 'leaf', 'key': key, 'parent': asString(n['parent'])});
    } else {
      skipped++;
    }
  }
  final favorites = <String>[];
  final rawFavorites = map['favorites'];
  if (rawFavorites is List) {
    for (final fav in rawFavorites) {
      final key = asString(fav);
      if (key != null &&
          RegExp(r'^[tf]:-?\d+$').hasMatch(key) &&
          !favorites.contains(key)) {
        favorites.add(key);
      } else {
        skipped++;
      }
    }
  }
  return (
    tree: {
      'version': 1,
      'nextCustomGroupSeq': asInt(map['nextCustomGroupSeq']) ?? 1,
      'favorites': favorites,
      'favoritesExpanded': asBool(map['favoritesExpanded']) ?? true,
      'nodes': nodes,
    },
    skipped: skipped,
  );
}

// ---------------------------------------------------------------------------
// 饼干备注与颜色
// ---------------------------------------------------------------------------

/// 饼干默认颜色，与 CookieData.defaultColor 一致。
const int cookieDefaultColorValue = 0xff2196f3;

/// 饼干记录只留备注、颜色和已删除标记，不带 userHash 等凭据本体。
/// 旧包里即使带了凭据字段，校验后也只剩这几项。
Map<String, dynamic>? validateCookieRecord(Map<String, dynamic> raw) {
  final name = asString(raw['name']);
  if (name == null || name.isEmpty) return null;
  final color = asInt(raw['colorValue']) ?? asInt(raw['color']);
  return {
    'name': name,
    'note': _optionalString(raw, 'note'),
    'colorValue': (color != null && color >= 0 && color <= 0xffffffff)
        ? color
        : cookieDefaultColorValue,
    'isDeprecated': _optionalBool(raw, 'isDeprecated'),
    'deleted': _optionalBool(raw, 'deleted'),
  };
}

// ---------------------------------------------------------------------------
// 历史、标签、引用
// 字段与网页端 isar_web 模型的 toMap 对齐，时间是毫秒整数。
// ---------------------------------------------------------------------------

Map<String, dynamic>? validateBrowseHistoryRecord(Map<String, dynamic> raw) {
  final id = asInt(raw['id']);
  final forumId = asInt(raw['forumId']);
  final replyCount = asInt(raw['replyCount']);
  final postTime = asEpochMillis(raw['postTime']);
  final userHash = asString(raw['userHash']);
  final browseTime = asEpochMillis(raw['browseTime']);
  if (id == null ||
      forumId == null ||
      replyCount == null ||
      postTime == null ||
      userHash == null ||
      browseTime == null) {
    return null;
  }
  final browsePage = _optionalInt(raw, 'browsePage');
  final browsePostId = _optionalInt(raw, 'browsePostId');
  final onlyPoBrowsePage = _optionalInt(raw, 'onlyPoBrowsePage');
  final onlyPoBrowsePostId = _optionalInt(raw, 'onlyPoBrowsePostId');
  final hasBrowse = browsePage != null && browsePostId != null;
  final hasOnlyPo = onlyPoBrowsePage != null && onlyPoBrowsePostId != null;
  if (!hasBrowse && !hasOnlyPo) return null;
  return {
    'id': id,
    'forumId': forumId,
    'replyCount': replyCount,
    'postTime': postTime,
    'userHash': userHash,
    'name': _optionalString(raw, 'name') ?? '',
    'title': _optionalString(raw, 'title') ?? '',
    'content': _optionalString(raw, 'content') ?? '',
    'isSage': _optionalBool(raw, 'isSage'),
    'isAdmin': _optionalBool(raw, 'isAdmin'),
    'isHidden': _optionalBool(raw, 'isHidden'),
    'browseTime': browseTime,
    'browsePage': hasBrowse ? browsePage : null,
    'browsePostId': hasBrowse ? browsePostId : null,
    'onlyPoBrowsePage': hasOnlyPo ? onlyPoBrowsePage : null,
    'onlyPoBrowsePostId': hasOnlyPo ? onlyPoBrowsePostId : null,
    'hasImage': _optionalBool(raw, 'hasImage'),
  };
}

Map<String, dynamic>? validatePostHistoryRecord(Map<String, dynamic> raw) {
  final id = asInt(raw['id']);
  final forumId = asInt(raw['forumId']);
  final postTime = asEpochMillis(raw['postTime']);
  final userHash = asString(raw['userHash']);
  if (id == null || forumId == null || postTime == null || userHash == null) {
    return null;
  }
  return {
    'id': id,
    'postId': _optionalInt(raw, 'postId'),
    'forumId': forumId,
    'postTime': postTime,
    'userHash': userHash,
    'name': _optionalString(raw, 'name'),
    'title': _optionalString(raw, 'title'),
    'content': _optionalString(raw, 'content') ?? '',
    'isAdmin': _optionalBool(raw, 'isAdmin'),
    'hasImage': _optionalBool(raw, 'hasImage'),
  };
}

Map<String, dynamic>? validateReplyHistoryRecord(Map<String, dynamic> raw) {
  final id = asInt(raw['id']);
  final mainPostId = asInt(raw['mainPostId']);
  final forumId = asInt(raw['forumId']);
  final postTime = asEpochMillis(raw['postTime']);
  final userHash = asString(raw['userHash']);
  if (id == null ||
      mainPostId == null ||
      forumId == null ||
      postTime == null ||
      userHash == null) {
    return null;
  }
  return {
    'id': id,
    'mainPostId': mainPostId,
    'postId': _optionalInt(raw, 'postId'),
    'forumId': forumId,
    'postTime': postTime,
    'userHash': userHash,
    'name': _optionalString(raw, 'name'),
    'title': _optionalString(raw, 'title'),
    'content': _optionalString(raw, 'content') ?? '',
    'isAdmin': _optionalBool(raw, 'isAdmin'),
    'page': _optionalInt(raw, 'page'),
    'hasImage': _optionalBool(raw, 'hasImage'),
  };
}

/// 标签定义记录，字段与 TagData 对齐。
Map<String, dynamic>? validateTagRecord(Map<String, dynamic> raw) {
  final id = asInt(raw['id']);
  final name = asString(raw['name']);
  if (id == null || name == null || name.isEmpty) return null;
  final pinned = <int>[];
  final rawPinned = raw['pinnedPosts'];
  if (rawPinned is List) {
    for (final postId in rawPinned) {
      final value = asInt(postId);
      if (value != null && !pinned.contains(value)) pinned.add(value);
    }
  }
  return {
    'id': id,
    'name': name,
    'backgroundColorValue': _optionalInt(raw, 'backgroundColorValue'),
    'textColorValue': _optionalInt(raw, 'textColorValue'),
    'pinnedPosts': pinned,
  };
}

Map<String, dynamic>? validateTaggedPostRecord(Map<String, dynamic> raw) {
  final id = asInt(raw['id']);
  final postTime = asEpochMillis(raw['postTime']);
  final userHash = asString(raw['userHash']);
  final taggedTime = asEpochMillis(raw['taggedTime']);
  if (id == null ||
      postTime == null ||
      userHash == null ||
      taggedTime == null) {
    return null;
  }
  final tags = <int>[];
  final rawTags = raw['tags'];
  if (rawTags is List) {
    for (final tagId in rawTags) {
      final value = asInt(tagId);
      if (value != null && !tags.contains(value)) tags.add(value);
    }
  }
  if (tags.isEmpty) return null;
  return {
    'id': id,
    'forumId': _optionalInt(raw, 'forumId'),
    'postTime': postTime,
    'userHash': userHash,
    'name': _optionalString(raw, 'name') ?? '',
    'title': _optionalString(raw, 'title') ?? '',
    'content': _optionalString(raw, 'content') ?? '',
    'isAdmin': _optionalBool(raw, 'isAdmin'),
    'hasImage': _optionalBool(raw, 'hasImage'),
    'taggedTime': taggedTime,
    'tags': tags,
  };
}

/// 引用记录：串号不存在或整条为空时跳过。
Map<String, dynamic>? validateReferenceRecord(Map<String, dynamic> raw) {
  final id = asInt(raw['id']);
  if (id == null || id <= 0) return null;
  final postTime = asEpochMillis(raw['postTime']);
  final mainPostId = _optionalInt(raw, 'mainPostId');
  final accuratePage = _optionalInt(raw, 'accuratePage');
  final fuzzyPage = _optionalInt(raw, 'fuzzyPage');
  if (postTime == null &&
      mainPostId == null &&
      accuratePage == null &&
      fuzzyPage == null) {
    return null;
  }
  return {
    'id': id,
    'postTime': postTime,
    'mainPostId': mainPostId,
    'accuratePage': accuratePage,
    'fuzzyPage': fuzzyPage,
  };
}

// ---------------------------------------------------------------------------
// 历史合并计划（与现有 Isar 合并语义一致，纯逻辑可测）
// ---------------------------------------------------------------------------

const int _twoPow32 = 4294967296;

/// 浏览历史合并：同串号保留 browseTime 更新的一条。
({List<Map<String, dynamic>> toPut, int skipped}) planBrowseHistoryMerge(
  Map<int, int> existingBrowseTimes,
  List<Map<String, dynamic>> incoming,
) {
  final toPut = <Map<String, dynamic>>[];
  var skipped = 0;
  final seen = Map<int, int>.of(existingBrowseTimes);
  for (final record in incoming) {
    final id = record['id'] as int;
    final browseTime = record['browseTime'] as int;
    final existing = seen[id];
    if (existing != null && existing >= browseTime) {
      skipped++;
    } else {
      toPut.add(record);
      seen[id] = browseTime;
    }
  }
  return (toPut: toPut, skipped: skipped);
}

/// 发串 / 回串的异常记录去重键：没有串号时靠内容字段认同一条。
String abnormalHistoryKey(
  Map<String, dynamic> record, {
  required bool isReply,
}) {
  return [
    if (isReply) record['mainPostId'],
    record['forumId'],
    record['postTime'],
    record['userHash'],
    record['name'],
    record['title'],
    record['content'],
  ].join('|');
}

/// 发串 / 回串合并计划。
///
/// 有串号的按 postId 去重；没有串号的按内容键去重，
/// 命中的现有记录 id 记进 [convertEntries]，新加的异常记录
/// 按顺序记在 [toAddAbnormalSourceIds]，落盘拿到新 id 后
/// 再补 convertMap，供标签转换串号。
class HistoryMergePlan {
  final List<Map<String, dynamic>> toAddNormal;
  final List<Map<String, dynamic>> toAddAbnormal;
  final List<int> toAddAbnormalSourceIds;

  /// 来源异常记录 id 到现有记录 id 的转换。
  final Map<int, int> convertEntries;

  /// 同一批里重复的异常记录：重复来源 id 到首条来源 id。
  final Map<int, int> duplicateAbnormalSourceIds;
  final int skipped;

  const HistoryMergePlan({
    required this.toAddNormal,
    required this.toAddAbnormal,
    required this.toAddAbnormalSourceIds,
    required this.convertEntries,
    required this.duplicateAbnormalSourceIds,
    required this.skipped,
  });

  int get toAddCount => toAddNormal.length + toAddAbnormal.length;
}

HistoryMergePlan planPostReplyHistoryMerge({
  required Set<int> existingNormalPostIds,
  required Map<String, int> existingAbnormalKeys,
  required List<Map<String, dynamic>> incoming,
  required bool isReply,
}) {
  final normalIds = Set<int>.of(existingNormalPostIds);
  final abnormalKeys = Map<String, int>.of(existingAbnormalKeys);
  final toAddNormal = <Map<String, dynamic>>[];
  final toAddAbnormal = <Map<String, dynamic>>[];
  final toAddAbnormalSourceIds = <int>[];
  final convertEntries = <int, int>{};
  final duplicateAbnormalSourceIds = <int, int>{};
  var skipped = 0;
  for (final record in incoming) {
    final postId = record['postId'] as int?;
    if (postId != null) {
      if (normalIds.contains(postId)) {
        skipped++;
      } else {
        normalIds.add(postId);
        toAddNormal.add(record);
      }
    } else {
      final key = abnormalHistoryKey(record, isReply: isReply);
      final existId = abnormalKeys[key];
      if (existId != null && existId >= 0) {
        convertEntries[record['id'] as int] = existId;
        skipped++;
      } else if (existId != null) {
        duplicateAbnormalSourceIds[record['id'] as int] = -existId - 1;
        skipped++;
      } else {
        abnormalKeys[key] = -(record['id'] as int) - 1;
        toAddAbnormal.add(record);
        toAddAbnormalSourceIds.add(record['id'] as int);
      }
    }
  }
  return HistoryMergePlan(
    toAddNormal: toAddNormal,
    toAddAbnormal: toAddAbnormal,
    toAddAbnormalSourceIds: toAddAbnormalSourceIds,
    convertEntries: convertEntries,
    duplicateAbnormalSourceIds: duplicateAbnormalSourceIds,
    skipped: skipped,
  );
}

/// 把标签里引用的串号转换成导入后的串号。
///
/// 普通串号原样保留；发串 / 回串历史的异常串号靠
/// [postConvertMap] / [replyConvertMap] 转换，转换不了
/// （历史没选、没导入成功或对不上）返回 null，调用方跳过计数。
int? convertTaggedPostId(
  int postId, {
  required Map<int, int> postConvertMap,
  required Map<int, int> replyConvertMap,
}) {
  final prefix = postId ~/ _twoPow32;
  if (prefix == 0) return postId;
  if (prefix == 1) {
    final newId = postConvertMap[postId % _twoPow32];
    return newId == null ? null : _twoPow32 + newId;
  }
  if (prefix == 2) {
    final newId = replyConvertMap[postId % _twoPow32];
    return newId == null ? null : 2 * _twoPow32 + newId;
  }
  return null;
}

/// 串号引用的是哪类历史：0 普通、1 发串、2 回串、其他未知。
int taggedPostIdKind(int postId) => postId ~/ _twoPow32;

/// 把 JSON 数据编码成包条目字节。
List<int> encodeJsonEntry(Map<String, dynamic> data) =>
    utf8.encode(jsonEncode(data));

/// 内层文件损坏时这一项的统一文案，其他项继续导入。
const String corruptBackupItemReason = '这一项数据损坏，无法导入，其他项不受影响。';

/// 包里没有这一项时的统一文案。
const String missingBackupItemReason = '备份包里没有这一项数据。';

/// 只有原生格式、当前平台读不了时的统一文案。
const String nativeOnlyBackupItemReason =
    '这一项只有原生格式数据，当前平台无法导入，请使用带 JSON 的备份包。';

/// 标签段规范化：接受 `{tags: [...], taggedPosts: [...]}`，
/// 也接受旧网页端只有已标记串记录表的形态（没有标签定义）。
({Object? tags, Object? taggedPosts}) normalizeTagsSection(Object? section) {
  if (section is Map) {
    final map = section.cast<String, dynamic>();
    if (map.containsKey('tags') || map.containsKey('taggedPosts')) {
      return (tags: map['tags'], taggedPosts: map['taggedPosts']);
    }
  }
  return (tags: null, taggedPosts: section);
}
