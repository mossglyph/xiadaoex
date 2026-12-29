import 'dart:collection';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:get/get.dart';
import 'package:hive_ce_flutter/hive_flutter.dart';
import 'package:xdnmb_api/xdnmb_api.dart';

import '../../utils/backup.dart';
import '../../utils/toast.dart';
import '../../widgets/listenable.dart';
import '../models/forum.dart';
import '../models/forum_tree.dart';
import '../models/hive.dart';
import 'xdnmb_client.dart';

class _ForumKey {
  final int id;

  final bool isTimeline;

  bool get isForum => !isTimeline;

  const _ForumKey(this.id, this.isTimeline);

  _ForumKey.fromTimeline(Timeline timeline) : this(timeline.id, true);

  _ForumKey.fromForum(Forum forum) : this(forum.id, false);

  _ForumKey.fromForumData(ForumData forum) : this(forum.id, forum.isTimeline);

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is _ForumKey && id == other.id && isTimeline == other.isTimeline);

  @override
  int get hashCode => Object.hash(id, isTimeline);
}

class _ForumValue {
  final String name;

  final String displayName;

  final int maxPage;

  final bool isDeprecated;

  const _ForumValue(
      this.name, this.displayName, this.maxPage, this.isDeprecated);

  _ForumValue.fromForum(ForumData forum)
      : this(forum.forumName, forum.forumDisplayName, forum.maxPage,
            forum.isDeprecated);

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is _ForumValue &&
          name == other.name &&
          displayName == other.displayName &&
          maxPage == other.maxPage &&
          isDeprecated == other.isDeprecated);

  @override
  int get hashCode => Object.hash(name, displayName, maxPage, isDeprecated);
}

/// 单个分组及其下属版块列表
class ForumGroupSection {
  final ForumGroupData group;

  final List<ForumData> forums;

  const ForumGroupSection({required this.group, required this.forums});

  bool containsForum(int? forumId, bool isTimeline) =>
      forumId != null &&
      forums.any((f) => f.id == forumId && f.isTimeline == isTimeline);
}

/// 树中一个分组及其下属版块（侧栏与选版块共用）
class ForumTreeSection {
  final ForumTreeGroup group;

  final List<ForumData> forums;

  const ForumTreeSection({required this.group, required this.forums});

  bool containsForum(int? forumId, bool isTimeline) =>
      forumId != null &&
      forums.any((f) => f.id == forumId && f.isTimeline == isTimeline);
}

/// 选版块列表的渲染项：分组段，或直接挂在根下的版块。
sealed class ForumTreeEntry {
  const ForumTreeEntry();
}

class ForumTreeGroupEntry extends ForumTreeEntry {
  final ForumTreeSection section;

  const ForumTreeGroupEntry(this.section);
}

class ForumTreeRootEntry extends ForumTreeEntry {
  final ForumData forum;

  const ForumTreeRootEntry(this.forum);
}

/// 选版块列表最上方的收藏段，子项是已收藏版块的引用，
/// 同一版块也会出现在它所属的分组里。
class ForumTreeFavoritesEntry extends ForumTreeEntry {
  final List<ForumData> forums;

  const ForumTreeFavoritesEntry(this.forums);
}

/// 侧边栏版块列表渲染项（扁平化供 `ListView.builder` 懒加载并保持滚动位置）
sealed class ForumSidebarItem {
  const ForumSidebarItem();
}

/// 侧栏最上方的收藏节点，和分组一样可展开收起，
/// 展开后子项是已收藏版块，隐藏的也照样出现。
class ForumSidebarFavoritesHeader extends ForumSidebarItem {
  final int count;

  final bool expanded;

  const ForumSidebarFavoritesHeader({
    required this.count,
    required this.expanded,
  });
}

class ForumSidebarGroupHeader extends ForumSidebarItem {
  final ForumTreeSection section;

  final bool isGuideTarget;

  const ForumSidebarGroupHeader({
    required this.section,
    this.isGuideTarget = false,
  });
}

class ForumSidebarForumTile extends ForumSidebarItem {
  final ForumData forum;

  /// 组内版块缩进，根下版块与分组齐平。
  final bool indent;

  final bool isGuideTarget;

  /// 是否是收藏节点下的子项。同一版块可同时出现在收藏与
  /// 所属分组，靠它区分两处条目。
  final bool inFavorites;

  const ForumSidebarForumTile({
    required this.forum,
    this.indent = true,
    this.isGuideTarget = false,
    this.inFavorites = false,
  });
}

class ForumListService extends GetxService {
  static final ForumListService to = Get.find<ForumListService>();

  late final Box<ForumData> _forumBox;

  late final Box<ForumGroupData> _forumGroupBox;

  late final Box<dynamic> _forumTreeBox;

  /// 显示版块的树状态（结构、顺序、收藏），见 [ForumTreeState]。
  ForumTreeState _tree = ForumTreeState();

  final RxBool isReady = false.obs;

  final Notifier updateForumNameNotifier = Notifier();

  late final ValueListenable<Box<ForumData>> forumsListenable;

  /// key 为顺序，value 为 [_forumBox] 里的 index
  final HashMap<int, int> _displayedForumIndexMap = HashMap();

  final List<ForumTreeSection> _displayedGroupSections = <ForumTreeSection>[];

  final List<ForumSidebarItem> _sidebarItems = <ForumSidebarItem>[];

  final Notifier displayedForumIndexNotifier = Notifier();

  final HashMap<_ForumKey, _ForumValue> _forumMap = HashMap();

  /// 应用本次运行期间新增加的废弃版块 ID，防止短时间内多次重复请求 [_getHtmlForum]
  final HashSet<int> _deprecatedForumId = HashSet();

  int get displayedForumsCount => _displayedForumIndexMap.length;

  bool get hasPersistedForumGroups => _forumGroupBox.values
      .any((g) => !g.isTimelineGroup && !g.isOtherGroup);

  Iterable<ForumGroupData> get forumGroups => _forumGroupBox.values;

  List<ForumTreeSection> get displayedGroupSections =>
      List.unmodifiable(_displayedGroupSections);

  /// 当前树状态。只读使用，改动走本服务的各个方法。
  ForumTreeState get tree => _tree;

  /// 已收藏的版块，按收藏先后排列。隐藏的版块也算在内。
  List<ForumData> get favoriteForums {
    final byKey = {
      for (final f in forums) ForumKey.fromForumData(f): f,
    };
    return [
      for (final key in _tree.favorites) ?byKey[key],
    ];
  }

  int get favoriteCount => favoriteForums.length;

  bool isFavorite(ForumData forum) =>
      _tree.isFavorite(ForumKey.fromForumData(forum));

  List<ForumSidebarItem> get sidebarItems => List.unmodifiable(_sidebarItems);

  bool get hasAnyCollapsedGroup =>
      !_tree.favoritesExpanded || _tree.groups.any((g) => !g.expanded);

  Iterable<ForumData> get forums => _forumBox.values;

  Iterable<ForumData> get displayedForums =>
      forums.where((forum) => forum.isDisplayed);

  Iterable<ForumData> get hiddenForums =>
      forums.where((forum) => forum.isHidden);

  /// 将版块按网页版 / API 分组结构归类（纯函数，便于复用与单元测试）
  @visibleForTesting
  static List<ForumGroupSection> buildGroupSections({
    required Iterable<ForumGroupData> persistedGroups,
    required Iterable<ForumData> forums,
    bool onlyForum = false,
    bool includeEmptyGroups = false,
  }) {
    final filteredForums =
        (onlyForum ? forums.where((f) => f.isForum) : forums).toList();
    final groupList = persistedGroups.toList();

    ForumGroupData? timelineGroup;
    ForumGroupData? otherGroup;
    final regularGroups = <ForumGroupData>[];
    for (final g in groupList) {
      if (g.isTimelineGroup) {
        timelineGroup = g;
      } else if (g.isOtherGroup) {
        otherGroup = g;
      } else {
        regularGroups.add(g);
      }
    }

    final orderedGroups = <ForumGroupData>[];
    if (regularGroups.isNotEmpty) {
      bool addedTimeline = false;
      for (final g in groupList) {
        if (g.isOtherGroup) continue;
        if (g.isTimelineGroup) {
          if (!onlyForum) {
            orderedGroups.add(g);
          }
          addedTimeline = true;
        } else {
          orderedGroups.add(g);
        }
      }
      if (!addedTimeline && !onlyForum) {
        orderedGroups.insert(0, timelineGroup ?? ForumGroupData.timeline());
      }
    } else {
      if (!onlyForum) {
        orderedGroups.add(timelineGroup ?? ForumGroupData.timeline());
      }
      final seenGroupIds = <int>{};
      final synthesized = <ForumGroupData>[];
      for (final f in filteredForums) {
        if (!f.isTimeline &&
            f.forumGroupId != null &&
            seenGroupIds.add(f.forumGroupId!)) {
          synthesized.add(ForumGroupData.fallback(f.forumGroupId!));
        }
      }
      synthesized.sort((a, b) {
        final cmp = a.sort.compareTo(b.sort);
        return cmp != 0 ? cmp : a.id.compareTo(b.id);
      });
      orderedGroups.addAll(synthesized);
    }

    final knownRegularIds = {
      for (final g in orderedGroups)
        if (!g.isTimelineGroup && !g.isOtherGroup) g.id,
    };
    final buckets = <int, List<ForumData>>{};
    for (final f in filteredForums) {
      final int bucketId;
      if (f.isTimeline) {
        bucketId = ForumGroupData.timelineGroupId;
      } else if (f.forumGroupId != null &&
          knownRegularIds.contains(f.forumGroupId)) {
        bucketId = f.forumGroupId!;
      } else {
        bucketId = ForumGroupData.otherGroupId;
      }
      (buckets[bucketId] ??= <ForumData>[]).add(f);
    }

    final sections = <ForumGroupSection>[];
    for (final group in orderedGroups) {
      if (onlyForum && group.isTimelineGroup) continue;
      final items = buckets[group.id] ?? const <ForumData>[];
      if (items.isNotEmpty || includeEmptyGroups) {
        sections.add(ForumGroupSection(group: group, forums: items));
      }
    }

    final otherItems = buckets[ForumGroupData.otherGroupId];
    if (otherItems != null && otherItems.isNotEmpty) {
      sections.add(ForumGroupSection(
        group: otherGroup ?? ForumGroupData.other(),
        forums: otherItems,
      ));
    }

    return sections;
  }

  /// 构建分组列表（用于发串选版块弹窗、启动默认版块弹窗、版块管理等场景）
  List<ForumGroupSection> groupSectionsFor(
    Iterable<ForumData> sourceForums, {
    bool onlyForum = false,
    bool includeEmptyGroups = false,
  }) =>
      buildGroupSections(
        persistedGroups: _forumGroupBox.values,
        forums: sourceForums,
        onlyForum: onlyForum,
        includeEmptyGroups: includeEmptyGroups,
      );

  ForumData? _forumByKey(ForumKey key) {
    for (final f in forums) {
      if (f.id == key.id && f.isTimeline == key.isTimeline) return f;
    }
    return null;
  }

  /// 按当前树列出选版块条目：分组段与根下版块交错排列。
  ///
  /// 默认包含隐藏版块（与旧选版块行为一致），[onlyForum] 时
  /// 去掉时间线。空分组不出现。
  List<ForumTreeEntry> treeEntriesFor({
    bool onlyForum = false,
    bool includeHidden = true,
  }) {
    bool include(ForumData f) =>
        (!onlyForum || f.isForum) && (includeHidden || f.isDisplayed);
    final entries = <ForumTreeEntry>[];
    // 收藏固定最上方，和分组一样展开列出子项；隐藏的收藏版块
    // 默认也出现，与收藏不受隐藏限制一致。
    final favoriteChildren = [
      for (final key in _tree.favorites)
        if (_forumByKey(key) case final f? when include(f)) f,
    ];
    if (favoriteChildren.isNotEmpty) {
      entries.add(ForumTreeFavoritesEntry(favoriteChildren));
    }
    for (final node in _tree.topLevel) {
      switch (node) {
        case ForumTreeGroup group:
          final children = <ForumData>[];
          for (final leaf in _tree.childrenOf(group.id)) {
            final f = _forumByKey(leaf.key);
            if (f != null && include(f)) children.add(f);
          }
          if (children.isNotEmpty) {
            entries.add(ForumTreeGroupEntry(
                ForumTreeSection(group: group, forums: children)));
          }
        case ForumTreeLeaf leaf:
          final f = _forumByKey(leaf.key);
          if (f != null && include(f)) entries.add(ForumTreeRootEntry(f));
      }
    }
    return entries;
  }

  /// 由树状态构建侧栏条目：收藏节点置顶并可展开，根下版块与
  /// 分组齐平，分组里的隐藏版块不出现，收藏子项不受隐藏限制，
  /// 空分组不出现。
  @visibleForTesting
  static List<ForumSidebarItem> buildSidebarItemsFromTree({
    required ForumTreeState tree,
    required ForumData? Function(ForumKey key) forumByKey,
  }) {
    final favoriteForums = [
      for (final key in tree.favorites) ?forumByKey(key),
    ];
    final items = <ForumSidebarItem>[
      ForumSidebarFavoritesHeader(
        count: favoriteForums.length,
        expanded: tree.favoritesExpanded,
      ),
      if (tree.favoritesExpanded)
        for (final forum in favoriteForums)
          ForumSidebarForumTile(
            forum: forum,
            indent: true,
            inFavorites: true,
          ),
    ];

    // 先算出每个分组的可见版块，决定引导目标落在哪一项上。
    final visibleChildren = <String, List<ForumData>>{};
    for (final group in tree.groups) {
      visibleChildren[group.id] = [
        for (final leaf in tree.childrenOf(group.id))
          if (forumByKey(leaf.key) case final f? when f.isDisplayed) f,
      ];
    }
    final hasExpandedForum = tree.groups.any(
        (g) => g.expanded && (visibleChildren[g.id]?.isNotEmpty ?? false));
    var assignedGuide = false;

    for (final node in tree.topLevel) {
      switch (node) {
        case ForumTreeGroup group:
          final children = visibleChildren[group.id] ?? const <ForumData>[];
          if (children.isEmpty) continue;
          final headerGuide = !hasExpandedForum && !assignedGuide;
          if (headerGuide) assignedGuide = true;
          items.add(ForumSidebarGroupHeader(
            section: ForumTreeSection(group: group, forums: children),
            isGuideTarget: headerGuide,
          ));
          if (group.expanded) {
            for (final forum in children) {
              final tileGuide = hasExpandedForum && !assignedGuide;
              if (tileGuide) assignedGuide = true;
              items.add(ForumSidebarForumTile(
                forum: forum,
                indent: true,
                isGuideTarget: tileGuide,
              ));
            }
          }
        case ForumTreeLeaf leaf:
          final forum = forumByKey(leaf.key);
          if (forum == null || forum.isHidden) continue;
          final tileGuide = hasExpandedForum && !assignedGuide;
          if (tileGuide) assignedGuide = true;
          items.add(ForumSidebarForumTile(
            forum: forum,
            indent: false,
            isGuideTarget: tileGuide,
          ));
      }
    }
    return items;
  }

  void _updateDisplayedForumIndexNotifier() {
    final boxIndex = <ForumKey, int>{
      for (final (i, f) in forums.indexed) ForumKey.fromForumData(f): i,
    };
    _displayedForumIndexMap.clear();
    var index = 0;
    void addVisible(ForumKey key) {
      final forum = _forumByKey(key);
      if (forum != null && forum.isDisplayed) {
        _displayedForumIndexMap[index++] = boxIndex[key]!;
      }
    }

    for (final node in _tree.topLevel) {
      switch (node) {
        case ForumTreeGroup group:
          for (final leaf in _tree.childrenOf(group.id)) {
            addVisible(leaf.key);
          }
        case ForumTreeLeaf leaf:
          addVisible(leaf.key);
      }
    }

    _displayedGroupSections
      ..clear()
      ..addAll([
        for (final group in _tree.groups)
          if (_tree
              .childrenOf(group.id)
              .any((leaf) => _forumByKey(leaf.key)?.isDisplayed ?? false))
            ForumTreeSection(
              group: group,
              forums: [
                for (final leaf in _tree.childrenOf(group.id))
                  if (_forumByKey(leaf.key) case final f?
                      when f.isDisplayed)
                    f,
              ],
            ),
      ]);
    _sidebarItems
      ..clear()
      ..addAll(buildSidebarItemsFromTree(
        tree: _tree,
        forumByKey: _forumByKey,
      ));

    displayedForumIndexNotifier.notify();
  }

  Future<void> _saveTree() async {
    await _forumTreeBox.put('state', jsonEncode(_tree.toJson()));
  }

  /// 树改动后统一落盘并刷新侧栏。
  Future<void> _commitTree() async {
    await _saveTree();
    _updateDisplayedForumIndexNotifier();
  }

  void _updateForumMap() {
    _forumMap.clear();
    _forumMap.addEntries(forums.map((forum) => MapEntry(
        _ForumKey.fromForumData(forum), _ForumValue.fromForum(forum))));
  }

  void _notifyUpdateForumName() => updateForumNameNotifier.notify();

  Future<void> _getHtmlForum(int forumId) async {
    if (_forumMap.isNotEmpty &&
        !_forumMap.containsKey(_ForumKey(forumId, false)) &&
        !_deprecatedForumId.contains(forumId)) {
      _deprecatedForumId.add(forumId);

      try {
        final forum =
            await XdnmbClientService.to.client.getHtmlForumInfo(forumId);
        await addForum(ForumData.fromHtmlForum(forum));
        debugPrint('增加废弃版块：${forum.name}');
      } catch (e) {
        debugPrint('获取 HtmlForum 失败：$e');
      }
    }
  }

  /// 返回 [ForumData]，不会自动请求未知版块的信息
  ForumData? forum(int forumId, {bool isTimeline = false}) {
    try {
      return forums.firstWhere(
          (forum) => forum.id == forumId && forum.isTimeline == isTimeline);
    } catch (e) {
      debugPrint('ForumListService 里没有 ID 为$forumId 的版块/时间线');

      return null;
    }
  }

  Future<void> _syncForumGroups(List<ForumGroup> apiGroups) async {
    final indexed = apiGroups.indexed.toList()
      ..sort((a, b) {
        final cmp = a.$2.sort.compareTo(b.$2.sort);
        return cmp != 0 ? cmp : a.$1.compareTo(b.$1);
      });
    final sortedApiGroups = [for (final entry in indexed) entry.$2];

    if (_forumGroupBox.isEmpty) {
      await _forumGroupBox.addAll([
        ForumGroupData.timeline(),
        for (final g in sortedApiGroups) ForumGroupData.fromForumGroup(g),
      ]);
      _followServerGroupNames(sortedApiGroups);
      return;
    }

    final apiById = {for (final g in sortedApiGroups) g.id: g};
    final updated = <ForumGroupData>[];
    final seenIds = <int>{};
    ForumGroupData? existingOther;

    for (final existing in _forumGroupBox.values) {
      if (existing.isTimelineGroup) {
        updated.add(ForumGroupData.timeline(isExpanded: existing.isExpanded));
        seenIds.add(existing.id);
      } else if (existing.isOtherGroup) {
        existingOther = ForumGroupData.other(isExpanded: existing.isExpanded);
        seenIds.add(existing.id);
      } else {
        final apiGroup = apiById[existing.id];
        if (apiGroup != null) {
          updated.add(ForumGroupData.fromForumGroup(
            apiGroup,
            isExpanded: existing.isExpanded,
          ));
          seenIds.add(existing.id);
        }
      }
    }

    if (!seenIds.contains(ForumGroupData.timelineGroupId)) {
      updated.insert(0, ForumGroupData.timeline());
    }
    for (final apiGroup in sortedApiGroups) {
      if (!seenIds.contains(apiGroup.id)) {
        updated.add(ForumGroupData.fromForumGroup(apiGroup));
      }
    }
    if (existingOther != null) {
      updated.add(existingOther);
    }

    await _forumGroupBox.clear();
    await _forumGroupBox.addAll(updated);
    _followServerGroupNames(sortedApiGroups);
  }

  /// 服务器分组改名时，没被改过名的树分组跟随新名字；
  /// 改过名的、已删除的和自建分组都不动。
  void _followServerGroupNames(List<ForumGroup> apiGroups) {
    for (final apiGroup in apiGroups) {
      final group = _tree.groupByServerId(apiGroup.id);
      if (group != null && !group.customName) {
        group.name = apiGroup.name;
      }
    }
  }

  Future<void> toggleGroupExpanded(String groupId) async {
    final group = _tree.groupById(groupId);
    if (group == null) return;
    group.expanded = !group.expanded;
    await _commitTree();
  }

  Future<void> setAllGroupsExpanded(bool expanded) async {
    _tree.favoritesExpanded = expanded;
    for (final group in _tree.groups) {
      group.expanded = expanded;
    }
    await _commitTree();
  }

  /// 展开/收起收藏节点，状态随树一起持久化。
  Future<void> toggleFavoritesExpanded() async {
    _tree.favoritesExpanded = !_tree.favoritesExpanded;
    await _commitTree();
  }

  /// 收藏内部拖动换序并持久化，不改变成员资格。
  Future<void> moveFavorite(ForumData forum, {ForumData? beforeForum}) async {
    _tree.moveFavorite(
      ForumKey.fromForumData(forum),
      beforeKey:
          beforeForum == null ? null : ForumKey.fromForumData(beforeForum),
    );
    await _commitTree();
  }

  /// 点星切换收藏。收藏与显隐互不影响，隐藏版块照样能收藏。
  Future<bool> toggleFavorite(ForumData forum) async {
    final result = _tree.toggleFavorite(ForumKey.fromForumData(forum));
    await _commitTree();
    return result;
  }

  /// 新建分组，插到最上方，返回新分组。
  /// 调用方先拿到用户确认的名称再调用，没确认就不添加。
  Future<ForumTreeGroup> addGroup(String name) async {
    final group = _tree.addGroup(name);
    await _commitTree();
    return group;
  }

  Future<void> renameGroup(String groupId, String name) async {
    _tree.renameGroup(groupId, name);
    await _commitTree();
  }

  /// 删除分组，组里版块全部进隐藏区，收藏不受影响。
  /// 返回被移进隐藏区的版块（按组内原顺序）。
  Future<List<ForumData>> deleteGroup(String groupId) async {
    final movedKeys = _tree.deleteGroup(groupId);
    final moved = <ForumData>[];
    for (final key in movedKeys) {
      final forum = _forumByKey(key);
      if (forum != null) {
        forum.isHidden = true;
        await forum.save();
        moved.add(forum);
      }
    }
    await _commitTree();
    return moved;
  }

  /// 拖动版块落位。[parentGroupId] 为 null 表示移到根下，
  /// [beforeNodeId] 为落点节点，不给则排到目标末尾。
  /// [visible] 给出时同时改显隐（拖进隐藏区、从隐藏区拖出等）。
  Future<void> moveForum(
    ForumData forum, {
    required String? parentGroupId,
    String? beforeNodeId,
    bool? visible,
  }) async {
    _tree.moveLeaf(
      ForumKey.fromForumData(forum),
      parentGroupId: parentGroupId,
      beforeNodeId: beforeNodeId,
    );
    if (visible != null && forum.isHidden == visible) {
      forum.isHidden = !visible;
      await forum.save();
    }
    await _commitTree();
  }

  /// 分组只在根下换序。
  Future<void> moveGroup(String groupId, {String? beforeNodeId}) async {
    _tree.moveGroup(groupId, beforeNodeId: beforeNodeId);
    await _commitTree();
  }

  /// 恢复默认：分组、顺序、显隐、改名全部回到服务器默认，
  /// 收藏保留。
  Future<void> restoreDefault() async {
    final (tree, hiddenByDefault) = ForumTreeState.buildDefault(
      serverGroups: _forumGroupBox.values.toList(),
      forums: forums.toList(),
      favorites: _tree.favorites,
      favoritesExpanded: _tree.favoritesExpanded,
    );
    _tree = tree;
    for (final forum in forums) {
      forum.userDefinedName = null;
      forum.isHidden =
          hiddenByDefault.contains(ForumKey.fromForumData(forum));
      await forum.save();
    }
    await _commitTree();
    _updateForumMap();
    _notifyUpdateForumName();
  }

  Future<void> updateForums(
    Map<int, Timeline> timelineMap,
    Map<int, Forum> forumMap, [
    List<ForumGroup>? forumGroupList,
  ]) async {
    if (forumGroupList != null && forumGroupList.isNotEmpty) {
      await _syncForumGroups(forumGroupList);
    }
    final timelineSort = <int, int>{
      for (final (i, t) in timelineMap.values.indexed) t.id: i,
    };
    if (_forumBox.isEmpty) {
      await _forumBox.addAll(timelineMap.values
          .map((timeline) => ForumData.fromTimeline(timeline,
              sort: timelineSort[timeline.id] ?? 0))
          .followedBy(
              forumMap.values.map((forum) => ForumData.fromForum(forum))));
      // 首次同步按服务器默认结构建树。
      final (tree, hiddenByDefault) = ForumTreeState.buildDefault(
        serverGroups: _forumGroupBox.values.toList(),
        forums: forums.toList(),
        favorites: _tree.favorites,
        favoritesExpanded: _tree.favoritesExpanded,
      );
      _tree = tree;
      for (final forum in forums) {
        final hidden =
            hiddenByDefault.contains(ForumKey.fromForumData(forum));
        if (forum.isHidden != hidden) {
          forum.isHidden = hidden;
          await forum.save();
        }
      }
    } else {
      for (final entry in forums.toList().asMap().entries) {
        if (entry.value.isTimeline) {
          final timeline = timelineMap[entry.value.id];
          await _forumBox.putAt(
              entry.key,
              timeline != null
                  ? ForumData.fromTimeline(timeline,
                      userDefinedName: entry.value.userDefinedName,
                      isHidden: entry.value.isHidden,
                      sort: timelineSort[timeline.id] ?? entry.value.sort)
                  : entry.value.deprecate());
        } else {
          final forum = forumMap[entry.value.id];
          await _forumBox.putAt(
              entry.key,
              forum != null
                  ? ForumData.fromForum(forum,
                      userDefinedName: entry.value.userDefinedName,
                      isHidden: entry.value.isHidden)
                  : entry.value.deprecate());
        }
      }

      _updateForumMap();
      final newForums = <ForumData>[];
      for (final timeline in timelineMap.values) {
        if (!_forumMap.containsKey(_ForumKey.fromTimeline(timeline))) {
          newForums.add(ForumData.fromTimeline(timeline,
              sort: timelineSort[timeline.id] ?? 0));
        }
      }
      for (final forum in forumMap.values) {
        if (!_forumMap.containsKey(_ForumKey.fromForum(forum))) {
          newForums.add(ForumData.fromForum(forum));
        }
      }

      if (newForums.isNotEmpty) {
        final newForumString =
            newForums.map((forum) => forum.forumDisplayName).join(' ');
        showToast('新版块：$newForumString');

        // 新版块优先进它的默认分组；默认分组已被删掉时进隐藏区，
        // 不自动把分组建回来。已有版块的位置一律不动。
        for (final forum in newForums) {
          final defaultGroupId = forum.isTimeline
              ? ForumGroupData.timelineGroupId
              : forum.forumGroupId;
          final group = defaultGroupId == null
              ? null
              : _tree.groupByServerId(defaultGroupId);
          if (group != null) {
            forum.isHidden = false;
            _tree.addLeaf(ForumKey.fromForumData(forum),
                parentGroupId: group.id);
          } else {
            forum.isHidden = true;
            _tree.addLeaf(ForumKey.fromForumData(forum));
          }
        }
        await _forumBox.addAll(newForums);
      }
    }

    // 树里若还有没挂上的版块（例如旧备份恢复后），按默认分组补挂；
    // 默认分组不存在的进隐藏区。收藏只清理已不存在的版块。
    final existingKeys = {
      for (final f in forums) ForumKey.fromForumData(f),
    };
    _tree.reconcile(existingKeys);
    for (final forum in forums) {
      final key = ForumKey.fromForumData(forum);
      if (_tree.leafOf(key) == null) {
        final defaultGroupId = forum.isTimeline
            ? ForumGroupData.timelineGroupId
            : forum.forumGroupId;
        final group = defaultGroupId == null
            ? null
            : _tree.groupByServerId(defaultGroupId);
        if (group != null && !forum.isDeprecated) {
          _tree.addLeaf(key, parentGroupId: group.id);
        } else {
          forum.isHidden = true;
          await forum.save();
          _tree.addLeaf(key);
        }
      }
    }

    await _saveTree();
    _updateDisplayedForumIndexNotifier();
    _updateForumMap();
    _notifyUpdateForumName();
  }

  ForumData? displayedForum(int index) {
    final index_ = _displayedForumIndexMap[index];

    return index_ != null ? _forumBox.getAt(index_) : null;
  }

  Future<void> displayForum(ForumData forum) async {
    await forum.setIsHidden(false);

    _updateDisplayedForumIndexNotifier();
  }

  Future<void> hideForum(ForumData forum) async {
    await forum.setIsHidden(true);

    _updateDisplayedForumIndexNotifier();
  }

  /// 隐藏区「全部显示」：只改显隐，分组与顺序不动。
  Future<void> showAllHiddenForums() async {
    for (final forum in forums) {
      if (forum.isHidden) {
        forum.isHidden = false;
        await forum.save();
      }
    }
    _updateDisplayedForumIndexNotifier();
  }

  Future<void> setForumName(ForumData forum, String? name) async {
    await forum.setUserDefinedName(name);

    _updateForumMap();
    _notifyUpdateForumName();
  }

  /// 返回版块名字，会自动请求未知版块的信息
  String? forumName(int forumId,
      {bool isTimeline = false, bool isDisplay = true}) {
    final name = isDisplay
        ? _forumMap[_ForumKey(forumId, isTimeline)]?.displayName
        : _forumMap[_ForumKey(forumId, isTimeline)]?.name;
    if (name != null) {
      return name;
    }

    if (isTimeline) {
      return '时间线';
    }
    _getHtmlForum(forumId);

    return null;
  }

  int maxPage(int forumId, {bool isTimeline = false}) =>
      _forumMap[_ForumKey(forumId, isTimeline)]?.maxPage ??
      (isTimeline ? 20 : 100);

  Future<void> addForum(ForumData forum) async {
    await _forumBox.add(forum);
    _tree.addLeaf(ForumKey.fromForumData(forum));
    await _saveTree();

    _updateDisplayedForumIndexNotifier();
    _updateForumMap();
    _notifyUpdateForumName();
  }

  ForumData? findForum(String name) {
    try {
      return forums.firstWhere((forum) => forum.isForum && forum.name == name);
    } catch (e) {
      return null;
    }
  }

  Future<void> updateForum(int index, ForumData forum) =>
      _forumBox.putAt(index, forum);

  /// 读取树状态。没有存过时按旧分组、顺序、显隐迁移一份；
  /// 版块表还是空的（首次同步前）则先空着，等同步时按默认建树。
  Future<void> _loadTree() async {
    final raw = _forumTreeBox.get('state');
    ForumTreeState? loaded;
    if (raw is String && raw.isNotEmpty) {
      try {
        loaded = ForumTreeState.fromJson(
            Map<String, dynamic>.from(jsonDecode(raw) as Map));
      } catch (e) {
        debugPrint('读取版块树状态失败，按旧数据重新迁移：$e');
      }
    }
    if (loaded != null) {
      _tree = loaded;
      final existingKeys = {
        for (final f in forums) ForumKey.fromForumData(f),
      };
      if (_tree.reconcile(existingKeys)) {
        await _saveTree();
      }
    } else if (_forumBox.isNotEmpty) {
      _tree = ForumTreeState.migrateFromLegacy(
        persistedGroups: _forumGroupBox.values.toList(),
        forumsInBoxOrder: forums.toList(),
      );
      await _saveTree();
    } else {
      _tree = ForumTreeState();
    }
  }

  /// 备份恢复后重新对齐树：备份里有树状态就用备份的，
  /// 没有就按恢复后的旧数据重新迁移，收藏保留。
  Future<void> _reloadTreeAfterRestore({required bool treeRestored}) async {
    if (treeRestored) {
      await _loadTree();
    } else {
      final favorites = _tree.favorites;
      final favoritesExpanded = _tree.favoritesExpanded;
      _tree = ForumTreeState.migrateFromLegacy(
        persistedGroups: _forumGroupBox.values.toList(),
        forumsInBoxOrder: forums.toList(),
      );
      _tree.favorites.addAll(favorites);
      _tree.favoritesExpanded = favoritesExpanded;
      _tree.reconcile({
        for (final f in forums) ForumKey.fromForumData(f),
      });
      await _saveTree();
    }
    _updateDisplayedForumIndexNotifier();
    _updateForumMap();
    _notifyUpdateForumName();
  }

  @override
  void onInit() async {
    super.onInit();

    _forumBox = await Hive.openBox<ForumData>(HiveBoxName.forums);
    _forumGroupBox =
        await Hive.openBox<ForumGroupData>(HiveBoxName.forumGroups);
    _forumTreeBox = await Hive.openBox<dynamic>(HiveBoxName.forumTree);

    forumsListenable = _forumBox.listenable();

    await _loadTree();

    _updateDisplayedForumIndexNotifier();
    _updateForumMap();

    isReady.value = true;
    debugPrint('读取版块列表成功');
  }

  @override
  void onClose() async {
    updateForumNameNotifier.dispose();
    await _forumBox.close();
    await _forumGroupBox.close();
    await _forumTreeBox.close();
    isReady.value = false;

    super.onClose();
  }
}


/// 版块 JSON 数据的校验结果：版块、分组、树状态与跳过数。
class _ForumBackupRecords {
  final List<Map<String, dynamic>> forums;
  final List<Map<String, dynamic>> groups;
  final Map<String, dynamic>? tree;
  final int skipped;

  const _ForumBackupRecords({
    required this.forums,
    required this.groups,
    required this.tree,
    required this.skipped,
  });

  Map<String, dynamic> toJson() => {
        'forums': forums,
        'groups': groups,
        if (tree != null) 'tree': tree,
      };
}

_ForumBackupRecords? _validateForumBackup(Object? section) {
  if (section is! Map) return null;
  final map = section.cast<String, dynamic>();
  final forums = validateRecordSection(map['forums'], validateForumRecord);
  if (forums == null) return null;
  var skipped = forums.skipped;
  var groups = const ValidatedRecords([], 0);
  if (map.containsKey('groups') && map['groups'] != null) {
    final validated =
        validateRecordSection(map['groups'], validateForumGroupRecord);
    if (validated == null) return null;
    groups = validated;
    skipped += groups.skipped;
  }
  Map<String, dynamic>? tree;
  if (map.containsKey('tree') && map['tree'] != null) {
    final validated = validateForumTree(map['tree']);
    if (validated == null) {
      skipped++;
    } else {
      tree = validated.tree;
      skipped += validated.skipped;
    }
  }
  return _ForumBackupRecords(
    forums: forums.records,
    groups: groups.records,
    tree: tree,
    skipped: skipped,
  );
}

Map<String, dynamic> _forumGroupToRecord(ForumGroupData group) => {
      'id': group.id,
      'sort': group.sort,
      'name': group.name,
      'status': group.status,
      'isExpanded': group.isExpanded,
    };

class ForumListBackupData extends BackupData {
  final Map<String, dynamic> Function()? _data;

  @override
  String get title => '时间线和版块';

  @override
  String get itemId => BackupItemId.forums;

  @override
  List<String> get encodings => backupEncodings();

  ForumListBackupData({Map<String, dynamic> Function()? data}) : _data = data;

  @override
  Future<Map<String, dynamic>> jsonData() async {
    if (_data != null) return _data();
    final service = ForumListService.to;
    return {
      'forums': [
        for (final forum in service._forumBox.values)
          {
            'id': forum.id,
            'name': forum.name,
            'displayName': forum.displayName,
            'message': forum.message,
            'maxPage': forum.maxPage,
            'isTimeline': forum.isTimeline,
            'forumGroupId': forum.forumGroupId,
            'isDeprecated': forum.isDeprecated,
            'userDefinedName': forum.userDefinedName,
            'isHidden': forum.isHidden,
            'sort': forum.sort,
          },
      ],
      'groups': [
        for (final group in service._forumGroupBox.values)
          _forumGroupToRecord(group),
      ],
      'tree': service._tree.toJson(),
    };
  }

  @override
  Future<void> backup(String dir) async {
    await writeBackupJsonFile(dir, itemId, await jsonData());
    if (kIsWeb) {
      progress = 1.0;
      return;
    }
    await ForumListService.to._forumBox.close();
    await ForumListService.to._forumGroupBox.close();
    await ForumListService.to._forumTreeBox.close();

    await copyHiveFileToBackupDir(dir, HiveBoxName.forums);
    if (await hiveFile(HiveBoxName.forumGroups).exists()) {
      await copyHiveFileToBackupDir(dir, HiveBoxName.forumGroups);
    }
    if (await hiveFile(HiveBoxName.forumTree).exists()) {
      await copyHiveFileToBackupDir(dir, HiveBoxName.forumTree);
    }
    progress = 1.0;
  }
}

class ForumListRestoreData extends RestoreData {
  final RestoreFixture? _fixture;

  @override
  String get title => '时间线和版块';

  @override
  String get subTitle => '会覆盖自定义名字、顺序和显隐';

  @override
  String get itemId => BackupItemId.forums;

  ForumListRestoreData({RestoreFixture? fixture}) : _fixture = fixture;

  Future<({ _ForumBackupRecords? data, String? error, String? note})> _source(
      BackupPackage pkg) async {
    final section = backupJsonSection(pkg, itemId: itemId);
    String? note;
    if (section.present && !section.corrupt) {
      final data = _validateForumBackup(section.section);
      if (data != null) return (data: data, error: null, note: null);
      return (data: null, error: corruptBackupItemReason, note: null);
    }
    if (section.corrupt) {
      note = 'JSON 数据损坏，已改用原生格式数据。';
    }
    if (pkg.entryBytes(itemId, BackupEncoding.hive) == null) {
      return (
        data: null,
        error:
            section.corrupt ? corruptBackupItemReason : missingBackupItemReason,
        note: null
      );
    }
    if (kIsWeb) {
      return (data: null, error: nativeOnlyBackupItemReason, note: null);
    }
    final dir = pkg.extractedDir;
    if (dir == null) {
      return (data: null, error: '备份包还没有解压，无法读取原生格式数据。', note: null);
    }
    try {
      return (data: await _readHiveForums(dir), error: null, note: note);
    } catch (_) {
      return (data: null, error: corruptBackupItemReason, note: null);
    }
  }

  /// 读旧 Hive 版块、分组与树状态，统一成 JSON 记录形态再校验。
  Future<_ForumBackupRecords> _readHiveForums(String dir) async {
    final forumBox = await Hive.openBox<ForumData>(
        hiveBackupName(HiveBoxName.forums),
        path: dir);
    final List<Map<String, dynamic>> forums;
    try {
      forums = [
        for (final forum in forumBox.values)
          {
            'id': forum.id,
            'name': forum.name,
            'displayName': forum.displayName,
            'message': forum.message,
            'maxPage': forum.maxPage,
            'isTimeline': forum.isTimeline,
            'forumGroupId': forum.forumGroupId,
            'isDeprecated': forum.isDeprecated,
            'userDefinedName': forum.userDefinedName,
            'isHidden': forum.isHidden,
            'sort': forum.sort,
          },
      ];
    } finally {
      await forumBox.close();
      await deleteHiveBackupLockFileInDir(dir, HiveBoxName.forums);
    }

    var groups = <Map<String, dynamic>>[];
    if (await hiveBackupFileInDir(dir, HiveBoxName.forumGroups).exists()) {
      final groupBox = await Hive.openBox<ForumGroupData>(
          hiveBackupName(HiveBoxName.forumGroups),
          path: dir);
      try {
        groups = [
          for (final group in groupBox.values) _forumGroupToRecord(group),
        ];
      } finally {
        await groupBox.close();
        await deleteHiveBackupLockFileInDir(dir, HiveBoxName.forumGroups);
      }
    }

    Object? tree;
    if (await hiveBackupFileInDir(dir, HiveBoxName.forumTree).exists()) {
      final treeBox = await Hive.openBox<dynamic>(
          hiveBackupName(HiveBoxName.forumTree),
          path: dir);
      try {
        final state = treeBox.get('state');
        if (state is String && state.isNotEmpty) {
          tree = jsonDecode(state);
        }
      } finally {
        await treeBox.close();
        await deleteHiveBackupLockFileInDir(dir, HiveBoxName.forumTree);
      }
    }

    return _validateForumBackup(
        {'forums': forums, 'groups': groups, 'tree': tree})!;
  }

  @override
  Future<RestorePreflight> preflight(BackupPackage pkg,
      {RestorePreflightContext? context}) async {
    final reason = pkg.incompatibilityReason(itemId);
    if (reason != null) {
      return RestorePreflight(
          itemId: itemId, title: title, incompatibleReason: reason);
    }
    final source = await _source(pkg);
    return RestorePreflight(
      itemId: itemId,
      title: title,
      importableCount: source.data == null
          ? 0
          : source.data!.forums.length + source.data!.groups.length,
      skippedCount: source.data?.skipped ?? 0,
      incompatibleReason: source.error,
      note: source.note,
    );
  }

  Future<RestoreOutcome> _apply(_ForumBackupRecords data) async {
    if (_fixture != null) return _fixture.apply(data.toJson());
    final service = ForumListService.to;
    final backupForums = [
      for (final record in data.forums)
        ForumData(
          id: record['id'] as int,
          name: record['name'] as String,
          displayName: record['displayName'] as String,
          message: record['message'] as String,
          maxPage: record['maxPage'] as int,
          isTimeline: record['isTimeline'] as bool,
          forumGroupId: record['forumGroupId'] as int?,
          isDeprecated: record['isDeprecated'] as bool,
          userDefinedName: record['userDefinedName'] as String?,
          isHidden: record['isHidden'] as bool,
          sort: record['sort'] as int,
        ),
    ];
    final backupMap = HashMap.fromEntries(backupForums
        .map((forum) => MapEntry(_ForumKey.fromForumData(forum), forum)));
    final Map<_ForumKey, ForumData> map = {
      for (final forum in service._forumBox.values)
        _ForumKey.fromForumData(forum): forum,
    };

    // 覆盖版块的自定义名字
    for (final forum in map.values) {
      final backupForum = backupMap[_ForumKey.fromForumData(forum)];
      if (backupForum != null &&
          (backupForum.userDefinedName?.isNotEmpty ?? false) &&
          forum.userDefinedName != backupForum.userDefinedName) {
        forum.userDefinedName = backupForum.userDefinedName;
      }
    }

    // 添加本地没有的版块
    for (final forum in backupForums) {
      map.putIfAbsent(_ForumKey.fromForumData(forum), () => forum);
    }

    // 恢复版块排序和显示/隐藏
    await service._forumBox.clear();
    for (final backupForum in backupForums) {
      final key = _ForumKey.fromForumData(backupForum);
      final forum = map[key];
      if (forum != null) {
        forum.isHidden = backupForum.isHidden;
        await service._forumBox.add(forum.copy());
        map.remove(key);
      }
    }
    if (map.isNotEmpty) {
      await service._forumBox.addAll(map.values.map((forum) => forum.copy()));
    }

    if (data.groups.isNotEmpty) {
      await service._forumGroupBox.clear();
      await service._forumGroupBox.addAll([
        for (final record in data.groups)
          ForumGroupData(
            id: record['id'] as int,
            sort: record['sort'] as int,
            name: record['name'] as String,
            status: record['status'] as String,
            isExpanded: record['isExpanded'] as bool,
          ),
      ]);
    }

    var treeRestored = false;
    if (data.tree != null) {
      await service._forumTreeBox.put('state', jsonEncode(data.tree));
      treeRestored = true;
    }
    await service._reloadTreeAfterRestore(treeRestored: treeRestored);

    progress = 1.0;
    return RestoreOutcome(
      itemId: itemId,
      importedCount: data.forums.length + data.groups.length,
      skippedCount: data.skipped,
    );
  }

  @override
  Future<RestoreOutcome> applyPackage(BackupPackage pkg,
      {RestorePreflightContext? context}) async {
    final source = await _source(pkg);
    if (source.data == null) {
      return RestoreOutcome(itemId: itemId, failureReason: source.error);
    }
    return _apply(source.data!);
  }

  @override
  Future<Object?> snapshot() async {
    if (_fixture != null) return _fixture.snapshot?.call();
    final service = ForumListService.to;
    return (
      forums: {
        for (final e in service._forumBox.toMap().entries)
          e.key: e.value.copy(),
      },
      groups: {
        for (final e in service._forumGroupBox.toMap().entries)
          e.key: e.value.copy(),
      },
      treeState: service._forumTreeBox.get('state'),
      tree: service._tree.copy(),
    );
  }

  @override
  Future<void> rollback(Object? snapshot) async {
    if (_fixture != null) {
      await _fixture.rollback?.call(snapshot);
      return;
    }
    if (snapshot
        is ({
          Map<dynamic, ForumData> forums,
          Map<dynamic, ForumGroupData> groups,
          Object? treeState,
          ForumTreeState tree
        })) {
      final service = ForumListService.to;
      await service._forumBox.clear();
      await service._forumBox.putAll(snapshot.forums);
      await service._forumGroupBox.clear();
      await service._forumGroupBox.putAll(snapshot.groups);
      if (snapshot.treeState == null) {
        await service._forumTreeBox.delete('state');
      } else {
        await service._forumTreeBox.put('state', snapshot.treeState);
      }
      service._tree = snapshot.tree;
      service._updateForumMap();
      service._updateDisplayedForumIndexNotifier();
      service._notifyUpdateForumName();
    }
  }

  @override
  Future<bool> canRestore(String dir) =>
      hiveBackupFileInDir(dir, HiveBoxName.forums).exists();

  @override
  Future<void> restore(String dir) async {
    final data = await _readHiveForums(dir);
    await _apply(data);
  }
}
