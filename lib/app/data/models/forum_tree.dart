import 'forum.dart';

/// 版块在树中的唯一键（版块与时间线 ID 可能重叠，必须带类型）。
class ForumKey {
  final int id;

  final bool isTimeline;

  const ForumKey(this.id, this.isTimeline);

  ForumKey.fromForumData(ForumData forum) : this(forum.id, forum.isTimeline);

  String get storageKey => '${isTimeline ? 't' : 'f'}:$id';

  static ForumKey? tryParse(String value) {
    final parts = value.split(':');
    if (parts.length != 2) return null;
    final id = int.tryParse(parts[1]);
    if (id == null) return null;
    if (parts[0] == 't') return ForumKey(id, true);
    if (parts[0] == 'f') return ForumKey(id, false);
    return null;
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is ForumKey && id == other.id && isTimeline == other.isTimeline);

  @override
  int get hashCode => Object.hash(id, isTimeline);

  @override
  String toString() => storageKey;
}

/// 树节点。根不显示，分组与版块都可以直接挂在根下，最多两层。
sealed class ForumTreeNode {
  const ForumTreeNode();

  /// 节点在整棵树里的唯一标识，拖放落点用它定位。
  String get nodeId;
}

class ForumTreeGroup extends ForumTreeNode {
  /// 分组标识。服务器分组形如 `g:4`，时间线 `g:-1`，自建分组 `c:1`。
  final String id;

  String name;

  bool expanded;

  /// 对应的服务器分组 ID，自建分组为 null。
  final int? serverGroupId;

  /// 名字是否被改过。没改过的分组在服务器改名时跟随服务器。
  bool customName;

  ForumTreeGroup({
    required this.id,
    required this.name,
    this.expanded = true,
    this.serverGroupId,
    this.customName = false,
  });

  bool get isTimelineGroup => serverGroupId == ForumGroupData.timelineGroupId;

  @override
  String get nodeId => 'group:$id';

  ForumTreeGroup copy() => ForumTreeGroup(
    id: id,
    name: name,
    expanded: expanded,
    serverGroupId: serverGroupId,
    customName: customName,
  );

  Map<String, dynamic> toJson() => {
    'kind': 'group',
    'id': id,
    'name': name,
    'expanded': expanded,
    'serverGroupId': serverGroupId,
    'customName': customName,
  };

  static ForumTreeGroup fromJson(Map<String, dynamic> json) => ForumTreeGroup(
    id: json['id'] as String,
    name: json['name'] as String? ?? '',
    expanded: json['expanded'] as bool? ?? true,
    serverGroupId: (json['serverGroupId'] as num?)?.toInt(),
    customName: json['customName'] as bool? ?? false,
  );
}

class ForumTreeLeaf extends ForumTreeNode {
  final ForumKey key;

  /// 所属分组标识，null 表示直接挂在根下。
  String? parentGroupId;

  ForumTreeLeaf({required this.key, this.parentGroupId});

  @override
  String get nodeId => 'leaf:${key.storageKey}';

  ForumTreeLeaf copy() => ForumTreeLeaf(key: key, parentGroupId: parentGroupId);

  Map<String, dynamic> toJson() => {
    'kind': 'leaf',
    'key': key.storageKey,
    'parent': parentGroupId,
  };

  static ForumTreeLeaf? fromJson(Map<String, dynamic> json) {
    final key = ForumKey.tryParse(json['key'] as String? ?? '');
    if (key == null) return null;
    return ForumTreeLeaf(key: key, parentGroupId: json['parent'] as String?);
  }
}

/// 显示版块的树状态：节点顺序、父子关系与收藏。
///
/// 节点是一张扁平有序表，语义与原型一致：根下顺序是表中
/// 分组与 parent 为 null 的版块的相对顺序，组内顺序是表中
/// parent 指向该分组的版块的相对顺序。显隐与改名仍存在
/// [ForumData] 上，收藏只存在这里，与显隐互不影响。
class ForumTreeState {
  final List<ForumTreeNode> nodes;

  /// 收藏的版块，按收藏先后排列。
  final List<ForumKey> favorites;

  /// 收藏节点是否展开，与分组的展开状态一样持久化。
  bool favoritesExpanded;

  int _nextCustomGroupSeq;

  ForumTreeState({
    List<ForumTreeNode>? nodes,
    List<ForumKey>? favorites,
    this.favoritesExpanded = true,
    int nextCustomGroupSeq = 1,
  }) : nodes = nodes ?? <ForumTreeNode>[],
       favorites = favorites ?? <ForumKey>[],
       _nextCustomGroupSeq = nextCustomGroupSeq;

  bool get isEmpty => nodes.isEmpty;

  List<ForumTreeGroup> get groups => [
    for (final n in nodes)
      if (n is ForumTreeGroup) n,
  ];

  List<ForumTreeLeaf> get leaves => [
    for (final n in nodes)
      if (n is ForumTreeLeaf) n,
  ];

  /// 根下的节点（分组与未入组的版块），按显示顺序。
  List<ForumTreeNode> get topLevel => [
    for (final n in nodes)
      if (n is ForumTreeGroup ||
          (n is ForumTreeLeaf && n.parentGroupId == null))
        n,
  ];

  ForumTreeGroup? groupById(String id) {
    for (final n in nodes) {
      if (n is ForumTreeGroup && n.id == id) return n;
    }
    return null;
  }

  ForumTreeGroup? groupByServerId(int serverGroupId) {
    for (final n in nodes) {
      if (n is ForumTreeGroup && n.serverGroupId == serverGroupId) return n;
    }
    return null;
  }

  ForumTreeLeaf? leafOf(ForumKey key) {
    for (final n in nodes) {
      if (n is ForumTreeLeaf && n.key == key) return n;
    }
    return null;
  }

  ForumTreeNode? nodeById(String nodeId) {
    for (final n in nodes) {
      if (n.nodeId == nodeId) return n;
    }
    return null;
  }

  List<ForumTreeLeaf> childrenOf(String groupId) => [
    for (final n in nodes)
      if (n is ForumTreeLeaf && n.parentGroupId == groupId) n,
  ];

  bool isFavorite(ForumKey key) => favorites.contains(key);

  /// 点星切换收藏，返回切换后是否已收藏。
  /// 新收藏的排在收藏末尾。
  bool toggleFavorite(ForumKey key) {
    if (favorites.remove(key)) return false;
    favorites.add(key);
    return true;
  }

  /// 在收藏内部换序。[beforeKey] 给出时插到它之前，
  /// 不给时排到收藏末尾。成员资格只由点星控制，拖动不进出收藏。
  void moveFavorite(ForumKey key, {ForumKey? beforeKey}) {
    if (!favorites.contains(key) || beforeKey == key) return;
    favorites.remove(key);
    final index = beforeKey == null ? -1 : favorites.indexOf(beforeKey);
    if (index >= 0) {
      favorites.insert(index, key);
    } else {
      favorites.add(key);
    }
  }

  /// 新建分组，插到最上方。
  ForumTreeGroup addGroup(String name) {
    final group = ForumTreeGroup(
      id: 'c:${_nextCustomGroupSeq++}',
      name: name,
      expanded: true,
      customName: true,
    );
    nodes.insert(0, group);
    return group;
  }

  void renameGroup(String groupId, String name) {
    final group = groupById(groupId);
    if (group == null || name.trim().isEmpty) return;
    group.name = name.trim();
    group.customName = true;
  }

  /// 删除分组，组里版块全部移出分组，返回被移出的版块键。
  /// 调用方负责把它们设为隐藏。
  List<ForumKey> deleteGroup(String groupId) {
    final moved = <ForumKey>[];
    for (final leaf in childrenOf(groupId)) {
      leaf.parentGroupId = null;
      moved.add(leaf.key);
    }
    nodes.removeWhere((n) => n is ForumTreeGroup && n.id == groupId);
    return moved;
  }

  /// 把版块移到 [parentGroupId] 下（null 为根下）。
  ///
  /// [beforeNodeId] 给出时插到该节点之前；不给时入组则排到组内
  /// 末尾并展开分组，移到根下则排到整表末尾（即根下最后）。
  void moveLeaf(
    ForumKey key, {
    required String? parentGroupId,
    String? beforeNodeId,
  }) {
    final leaf = leafOf(key);
    if (leaf == null) return;
    if (parentGroupId != null && groupById(parentGroupId) == null) return;
    nodes.remove(leaf);
    leaf.parentGroupId = parentGroupId;
    if (beforeNodeId != null && beforeNodeId != leaf.nodeId) {
      final index = nodes.indexWhere((n) => n.nodeId == beforeNodeId);
      if (index >= 0) {
        nodes.insert(index, leaf);
        if (parentGroupId != null) {
          groupById(parentGroupId)?.expanded = true;
        }
        return;
      }
    }
    if (parentGroupId != null) {
      var insertAt = nodes.indexWhere(
        (n) => n is ForumTreeGroup && n.id == parentGroupId,
      );
      for (var i = 0; i < nodes.length; i++) {
        final n = nodes[i];
        if (n is ForumTreeLeaf && n.parentGroupId == parentGroupId) {
          insertAt = i;
        }
      }
      nodes.insert(insertAt + 1, leaf);
      groupById(parentGroupId)?.expanded = true;
    } else {
      nodes.add(leaf);
    }
  }

  /// 分组只在根下换序。[beforeNodeId] 必须是根下节点，
  /// 不给时移到根下最后。
  void moveGroup(String groupId, {String? beforeNodeId}) {
    final group = groupById(groupId);
    if (group == null) return;
    nodes.remove(group);
    if (beforeNodeId != null && beforeNodeId != group.nodeId) {
      final index = nodes.indexWhere((n) => n.nodeId == beforeNodeId);
      if (index >= 0) {
        nodes.insert(index, group);
        return;
      }
    }
    nodes.add(group);
  }

  /// 加入一个新版块节点，排到目标位置末尾。
  void addLeaf(ForumKey key, {String? parentGroupId}) {
    if (leafOf(key) != null) return;
    final leaf = ForumTreeLeaf(key: key, parentGroupId: parentGroupId);
    if (parentGroupId != null && groupById(parentGroupId) != null) {
      var insertAt = nodes.indexWhere(
        (n) => n is ForumTreeGroup && n.id == parentGroupId,
      );
      for (var i = 0; i < nodes.length; i++) {
        final n = nodes[i];
        if (n is ForumTreeLeaf && n.parentGroupId == parentGroupId) {
          insertAt = i;
        }
      }
      nodes.insert(insertAt + 1, leaf);
    } else {
      leaf.parentGroupId = null;
      nodes.add(leaf);
    }
  }

  /// 与现有版块表对齐：删掉已不存在的版块节点与收藏，
  /// 修正指向不存在分组的父引用。返回是否有改动。
  bool reconcile(Set<ForumKey> existingKeys) {
    var changed = false;
    final groupIds = {for (final g in groups) g.id};
    nodes.removeWhere((n) {
      if (n is ForumTreeLeaf && !existingKeys.contains(n.key)) {
        changed = true;
        return true;
      }
      return false;
    });
    for (final leaf in leaves) {
      if (leaf.parentGroupId != null &&
          !groupIds.contains(leaf.parentGroupId)) {
        leaf.parentGroupId = null;
        changed = true;
      }
    }
    final before = favorites.length;
    favorites.removeWhere((k) => !existingKeys.contains(k));
    if (favorites.length != before) changed = true;
    return changed;
  }

  ForumTreeState copy() => ForumTreeState(
    nodes: [
      for (final n in nodes)
        switch (n) {
          ForumTreeGroup g => g.copy(),
          ForumTreeLeaf l => l.copy(),
        },
    ],
    favorites: [...favorites],
    favoritesExpanded: favoritesExpanded,
    nextCustomGroupSeq: _nextCustomGroupSeq,
  );

  Map<String, dynamic> toJson() => {
    'version': 1,
    'nextCustomGroupSeq': _nextCustomGroupSeq,
    'favorites': [for (final k in favorites) k.storageKey],
    'favoritesExpanded': favoritesExpanded,
    'nodes': [
      for (final n in nodes)
        switch (n) {
          ForumTreeGroup g => g.toJson(),
          ForumTreeLeaf l => l.toJson(),
        },
    ],
  };

  static ForumTreeState? fromJson(Map<String, dynamic> json) {
    if (json['version'] != 1) return null;
    final nodes = <ForumTreeNode>[];
    final rawNodes = json['nodes'];
    if (rawNodes is List) {
      for (final raw in rawNodes) {
        if (raw is! Map) continue;
        final map = Map<String, dynamic>.from(raw);
        if (map['kind'] == 'group') {
          nodes.add(ForumTreeGroup.fromJson(map));
        } else if (map['kind'] == 'leaf') {
          final leaf = ForumTreeLeaf.fromJson(map);
          if (leaf != null) nodes.add(leaf);
        }
      }
    }
    final favorites = <ForumKey>[];
    final rawFavorites = json['favorites'];
    if (rawFavorites is List) {
      for (final raw in rawFavorites) {
        final key = ForumKey.tryParse(raw.toString());
        if (key != null && !favorites.contains(key)) favorites.add(key);
      }
    }
    return ForumTreeState(
      nodes: nodes,
      favorites: favorites,
      favoritesExpanded: json['favoritesExpanded'] as bool? ?? true,
      nextCustomGroupSeq: (json['nextCustomGroupSeq'] as num?)?.toInt() ?? 1,
    );
  }

  static String serverGroupNodeId(int serverGroupId) => 'g:$serverGroupId';

  /// 旧数据迁移：把现有分组顺序、组内顺序、显隐与改名原样搬进新树。
  ///
  /// [forumsInBoxOrder] 是旧版块表的顺序（显示在前、隐藏在后），
  /// 组内相对顺序按它保留。空分组也保留，只有空的「其他」
  /// 兜底分组不建。收藏从空开始。
  static ForumTreeState migrateFromLegacy({
    required List<ForumGroupData> persistedGroups,
    required List<ForumData> forumsInBoxOrder,
  }) {
    final orderedGroups = _legacyOrderedGroups(
      persistedGroups: persistedGroups,
      forums: forumsInBoxOrder,
    );
    final knownIds = {
      for (final g in orderedGroups)
        if (!g.isTimelineGroup && !g.isOtherGroup) g.id,
    };

    final buckets = <int, List<ForumData>>{};
    for (final forum in forumsInBoxOrder) {
      final int bucketId;
      if (forum.isTimeline) {
        bucketId = ForumGroupData.timelineGroupId;
      } else if (forum.forumGroupId != null &&
          knownIds.contains(forum.forumGroupId)) {
        bucketId = forum.forumGroupId!;
      } else {
        bucketId = ForumGroupData.otherGroupId;
      }
      (buckets[bucketId] ??= <ForumData>[]).add(forum);
    }

    final nodes = <ForumTreeNode>[];
    for (final group in orderedGroups) {
      final children = buckets[group.id] ?? const <ForumData>[];
      if (group.isOtherGroup && children.isEmpty) continue;
      final nodeId = serverGroupNodeId(group.id);
      nodes.add(
        ForumTreeGroup(
          id: nodeId,
          name: group.name,
          expanded: group.isExpanded,
          serverGroupId: group.id,
        ),
      );
      for (final forum in children) {
        nodes.add(
          ForumTreeLeaf(
            key: ForumKey.fromForumData(forum),
            parentGroupId: nodeId,
          ),
        );
      }
    }
    return ForumTreeState(nodes: nodes);
  }

  static List<ForumGroupData> _legacyOrderedGroups({
    required List<ForumGroupData> persistedGroups,
    required List<ForumData> forums,
  }) {
    ForumGroupData? timelineGroup;
    ForumGroupData? otherGroup;
    final regular = <ForumGroupData>[];
    for (final g in persistedGroups) {
      if (g.isTimelineGroup) {
        timelineGroup = g;
      } else if (g.isOtherGroup) {
        otherGroup = g;
      } else {
        regular.add(g);
      }
    }

    final ordered = <ForumGroupData>[];
    if (regular.isNotEmpty) {
      var addedTimeline = false;
      for (final g in persistedGroups) {
        if (g.isOtherGroup) continue;
        if (g.isTimelineGroup) addedTimeline = true;
        ordered.add(g);
      }
      if (!addedTimeline) {
        ordered.insert(0, timelineGroup ?? ForumGroupData.timeline());
      }
    } else {
      ordered.add(timelineGroup ?? ForumGroupData.timeline());
      final seen = <int>{};
      final synthesized = <ForumGroupData>[];
      for (final f in forums) {
        if (!f.isTimeline &&
            f.forumGroupId != null &&
            seen.add(f.forumGroupId!)) {
          synthesized.add(ForumGroupData.fallback(f.forumGroupId!));
        }
      }
      synthesized.sort((a, b) {
        final cmp = a.sort.compareTo(b.sort);
        return cmp != 0 ? cmp : a.id.compareTo(b.id);
      });
      ordered.addAll(synthesized);
    }
    ordered.add(otherGroup ?? ForumGroupData.other());
    return ordered;
  }

  /// 按服务器默认结构建树，供首次同步与恢复默认使用。
  ///
  /// 返回新树与默认应隐藏的版块键：不在任何默认分组里的版块
  /// （含已废弃、手动添加的）默认隐藏并挂在根下。收藏原样保留。
  static (ForumTreeState, Set<ForumKey>) buildDefault({
    required List<ForumGroupData> serverGroups,
    required List<ForumData> forums,
    List<ForumKey> favorites = const [],
    bool favoritesExpanded = true,
  }) {
    final groups = <ForumGroupData>[];
    var hasTimeline = false;
    for (final g in serverGroups) {
      if (g.isOtherGroup) continue;
      if (g.isTimelineGroup) hasTimeline = true;
      groups.add(g);
    }
    if (!hasTimeline) groups.add(ForumGroupData.timeline());
    groups.sort((a, b) {
      final cmp = a.sort.compareTo(b.sort);
      return cmp != 0 ? cmp : a.id.compareTo(b.id);
    });

    final groupNodeIds = {
      for (final g in groups) g.id: serverGroupNodeId(g.id),
    };

    final children = <int, List<ForumData>>{};
    final hiddenByDefault = <ForumKey>{};
    final rootLeaves = <ForumData>[];
    for (final forum in forums) {
      final int? targetId = forum.isTimeline
          ? ForumGroupData.timelineGroupId
          : forum.forumGroupId;
      if (!forum.isDeprecated &&
          targetId != null &&
          groupNodeIds.containsKey(targetId)) {
        (children[targetId] ??= <ForumData>[]).add(forum);
      } else {
        hiddenByDefault.add(ForumKey.fromForumData(forum));
        rootLeaves.add(forum);
      }
    }

    int bySortThenId(ForumData a, ForumData b) {
      final cmp = a.sort.compareTo(b.sort);
      return cmp != 0 ? cmp : a.id.compareTo(b.id);
    }

    final nodes = <ForumTreeNode>[];
    for (final group in groups) {
      final nodeId = groupNodeIds[group.id]!;
      nodes.add(
        ForumTreeGroup(
          id: nodeId,
          name: group.name,
          expanded: true,
          serverGroupId: group.id,
        ),
      );
      final list = [...(children[group.id] ?? const <ForumData>[])]
        ..sort(bySortThenId);
      for (final forum in list) {
        nodes.add(
          ForumTreeLeaf(
            key: ForumKey.fromForumData(forum),
            parentGroupId: nodeId,
          ),
        );
      }
    }
    rootLeaves.sort(bySortThenId);
    for (final forum in rootLeaves) {
      nodes.add(ForumTreeLeaf(key: ForumKey.fromForumData(forum)));
    }

    return (
      ForumTreeState(
        nodes: nodes,
        favorites: [...favorites],
        favoritesExpanded: favoritesExpanded,
      ),
      hiddenByDefault,
    );
  }
}
