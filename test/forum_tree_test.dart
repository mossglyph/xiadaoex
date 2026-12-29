import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nmbxd/app/data/models/forum.dart';
import 'package:nmbxd/app/data/models/forum_tree.dart';
import 'package:nmbxd/app/data/services/forum.dart';
import 'package:nmbxd/app/modules/reorder_forums.dart';
import 'package:nmbxd/app/routes/routes.dart';

ForumData forum(
  int id,
  String name, {
  int? groupId,
  bool isTimeline = false,
  bool isHidden = false,
  bool isDeprecated = false,
  String? userDefinedName,
  int sort = 0,
}) {
  return ForumData(
    id: id,
    name: name,
    maxPage: 100,
    isTimeline: isTimeline,
    forumGroupId: groupId,
    isHidden: isHidden,
    isDeprecated: isDeprecated,
    userDefinedName: userDefinedName,
    sort: sort,
  );
}

ForumTreeGroup treeGroup(String id, String name, {int? serverGroupId}) {
  return ForumTreeGroup(id: id, name: name, serverGroupId: serverGroupId);
}

ForumTreeLeaf leaf(int id, {String? parent, bool isTimeline = false}) {
  return ForumTreeLeaf(key: ForumKey(id, isTimeline), parentGroupId: parent);
}

Finder richText(String text) => find.byWidgetPredicate(
  (widget) => widget is RichText && widget.text.toPlainText() == text,
);

void main() {
  group('ForumTreeState operations', () {
    test('moves a leaf across groups and out to the root', () {
      final tree = ForumTreeState(
        nodes: [
          treeGroup('g:4', '综合', serverGroupId: 4),
          leaf(1, parent: 'g:4'),
          leaf(2, parent: 'g:4'),
          treeGroup('c:1', '自建'),
          leaf(3, parent: 'c:1'),
          leaf(9),
        ],
      );

      tree.moveLeaf(const ForumKey(1, false), parentGroupId: 'c:1');
      expect(tree.childrenOf('c:1').map((l) => l.key.id), [3, 1]);
      expect(tree.childrenOf('g:4').map((l) => l.key.id), [2]);

      tree.moveLeaf(
        const ForumKey(1, false),
        parentGroupId: null,
        beforeNodeId: 'group:g:4',
      );
      expect(tree.leafOf(const ForumKey(1, false))!.parentGroupId, isNull);
      expect(tree.topLevel.map((n) => n.nodeId), [
        'leaf:f:1',
        'group:g:4',
        'group:c:1',
        'leaf:f:9',
      ]);
    });

    test('groups only reorder at the top level', () {
      final tree = ForumTreeState(
        nodes: [
          treeGroup('g:4', '综合', serverGroupId: 4),
          leaf(1, parent: 'g:4'),
          leaf(9),
          treeGroup('c:1', '自建'),
        ],
      );

      tree.moveGroup('c:1', beforeNodeId: 'leaf:f:9');
      expect(tree.topLevel.map((n) => n.nodeId), [
        'group:g:4',
        'group:c:1',
        'leaf:f:9',
      ]);
      expect(tree.childrenOf('g:4').single.key.id, 1);
    });

    test('deleting a group moves its leaves out and keeps favorites', () {
      final tree = ForumTreeState(
        nodes: [
          treeGroup('c:1', '自建'),
          leaf(1, parent: 'c:1'),
          leaf(2, parent: 'c:1'),
          leaf(9),
        ],
        favorites: [const ForumKey(1, false)],
      );

      final moved = tree.deleteGroup('c:1');

      expect(moved, [const ForumKey(1, false), const ForumKey(2, false)]);
      expect(tree.groupById('c:1'), isNull);
      expect(tree.leafOf(const ForumKey(1, false))!.parentGroupId, isNull);
      expect(tree.isFavorite(const ForumKey(1, false)), isTrue);
    });

    test('new group is inserted at the top', () {
      final tree = ForumTreeState(nodes: [leaf(9)]);
      final added = tree.addGroup('新分组');
      expect(tree.topLevel.first.nodeId, added.nodeId);
      expect(added.expanded, isTrue);
    });

    test('json round trip keeps structure and favorites', () {
      final tree = ForumTreeState(
        nodes: [
          treeGroup('g:4', '综合', serverGroupId: 4),
          leaf(1, parent: 'g:4'),
          leaf(9),
        ],
        favorites: [const ForumKey(9, false)],
      );
      tree.renameGroup('g:4', '改过的');
      tree.favoritesExpanded = false;

      final restored = ForumTreeState.fromJson(tree.toJson())!;

      expect(
        restored.topLevel.map((n) => n.nodeId),
        tree.topLevel.map((n) => n.nodeId),
      );
      expect(restored.groupById('g:4')!.name, '改过的');
      expect(restored.groupById('g:4')!.customName, isTrue);
      expect(restored.favorites, [const ForumKey(9, false)]);
      expect(restored.favoritesExpanded, isFalse);
    });

    test('moveFavorite reorders inside favorites only', () {
      final tree = ForumTreeState(
        favorites: [
          const ForumKey(1, false),
          const ForumKey(2, false),
          const ForumKey(3, false),
        ],
      );

      tree.moveFavorite(
        const ForumKey(3, false),
        beforeKey: const ForumKey(1, false),
      );
      expect(tree.favorites.map((k) => k.id), [3, 1, 2]);

      tree.moveFavorite(const ForumKey(3, false));
      expect(tree.favorites.map((k) => k.id), [1, 2, 3]);

      // 新收藏排末尾，点灭只移除自己。
      tree.toggleFavorite(const ForumKey(9, false));
      expect(tree.favorites.map((k) => k.id), [1, 2, 3, 9]);
      tree.toggleFavorite(const ForumKey(2, false));
      expect(tree.favorites.map((k) => k.id), [1, 3, 9]);
    });
  });

  group('migration and defaults', () {
    test('migration preserves group order, leaf order and empty groups', () {
      final persisted = [
        ForumGroupData.timeline(isExpanded: false),
        ForumGroupData(id: 1, sort: 2, name: '亚文化', isExpanded: true),
        ForumGroupData(id: 4, sort: 1, name: '综合', isExpanded: true),
        ForumGroupData(id: 6, sort: 6, name: '管理', isExpanded: true),
      ];
      // 旧表顺序：显示在前（用户排过的顺序），隐藏在后。
      final forums = [
        forum(2, '乙', groupId: 4),
        forum(1, '甲', groupId: 4, userDefinedName: '甲改名'),
        forum(3, '丙', groupId: 1),
        forum(7, '综合线', isTimeline: true),
        forum(4, '丁', groupId: 4, isHidden: true),
        forum(999, '旧版块', isDeprecated: true, isHidden: true),
      ];

      final tree = ForumTreeState.migrateFromLegacy(
        persistedGroups: persisted,
        forumsInBoxOrder: forums,
      );

      expect(tree.groups.map((g) => g.name), ['时间线', '亚文化', '综合', '管理', '其他']);
      expect(tree.groupById('g:-1')!.expanded, isFalse);
      expect(tree.childrenOf('g:4').map((l) => l.key.id), [2, 1, 4]);
      expect(tree.childrenOf('g:-2').map((l) => l.key.id), [999]);
      expect(tree.favorites, isEmpty);
    });

    test('buildDefault hides forums without a default group and '
        'keeps favorites', () {
      final serverGroups = [
        ForumGroupData.timeline(),
        ForumGroupData(id: 4, sort: 1, name: '综合'),
      ];
      final forums = [
        forum(2, '乙', groupId: 4, sort: 2),
        forum(1, '甲', groupId: 4, sort: 1),
        forum(7, '综合线', isTimeline: true),
        forum(8, '无组版块', groupId: 42),
        forum(999, '旧版块', groupId: 4, isDeprecated: true),
      ];

      final (tree, hiddenByDefault) = ForumTreeState.buildDefault(
        serverGroups: serverGroups,
        forums: forums,
        favorites: [const ForumKey(8, false)],
      );

      expect(tree.childrenOf('g:4').map((l) => l.key.id), [1, 2]);
      expect(hiddenByDefault, {
        const ForumKey(8, false),
        const ForumKey(999, false),
      });
      expect(tree.leafOf(const ForumKey(8, false))!.parentGroupId, isNull);
      expect(tree.favorites, [const ForumKey(8, false)]);
    });
  });

  group('sidebar items', () {
    test('favorites node first with hidden child, root leaves flush', () {
      final forums = {
        const ForumKey(1, false): forum(1, '甲', groupId: 4),
        const ForumKey(2, false): forum(2, '乙', groupId: 4, isHidden: true),
        const ForumKey(9, false): forum(9, '体育'),
      };
      final tree = ForumTreeState(
        nodes: [
          treeGroup('g:4', '综合', serverGroupId: 4),
          leaf(1, parent: 'g:4'),
          leaf(2, parent: 'g:4'),
          leaf(9),
        ],
        favorites: [const ForumKey(2, false)],
      );

      final items = ForumListService.buildSidebarItemsFromTree(
        tree: tree,
        forumByKey: (key) => forums[key],
      );

      expect(items[0], isA<ForumSidebarFavoritesHeader>());
      final header = items[0] as ForumSidebarFavoritesHeader;
      expect(header.expanded, isTrue);
      // 隐藏的收藏版块照样出现在收藏节点下。
      final favoriteTile = items[1] as ForumSidebarForumTile;
      expect(favoriteTile.forum.id, 2);
      expect(favoriteTile.inFavorites, isTrue);
      expect(favoriteTile.indent, isTrue);
      expect(items[2], isA<ForumSidebarGroupHeader>());
      final childTile = items[3] as ForumSidebarForumTile;
      expect(childTile.forum.id, 1);
      expect(childTile.indent, isTrue);
      expect(childTile.inFavorites, isFalse);
      final rootTile = items[4] as ForumSidebarForumTile;
      expect(rootTile.forum.id, 9);
      expect(rootTile.indent, isFalse);
      expect(items.length, 5);

      // 收起收藏节点后子项不出现。
      tree.favoritesExpanded = false;
      final collapsed = ForumListService.buildSidebarItemsFromTree(
        tree: tree,
        forumByKey: (key) => forums[key],
      );
      expect(
        (collapsed[0] as ForumSidebarFavoritesHeader).expanded,
        isFalse,
      );
      expect(
        collapsed.whereType<ForumSidebarForumTile>().any(
          (t) => t.inFavorites,
        ),
        isFalse,
      );
      expect(collapsed.length, 4);
    });
  });

  group('routes', () {
    test('old favorites page route is gone', () {
      expect(
        () => onGenerateRoute(
          const RouteSettings(name: '/favoriteForums'),
        ),
        throwsA(anything),
      );
      expect(
        onGenerateRoute(
          const RouteSettings(name: AppRoutes.reorderForums),
        ),
        isNotNull,
      );
    });
  });

  group('editor widgets', () {
    testWidgets('star toggles favorite including hidden forums and '
        'header shows no count', (tester) async {
      final harness = _Harness();
      await tester.pumpWidget(harness.app());
      await tester.pumpAndSettle();

      // 收藏里有一个隐藏版块，标题只显示收藏、不带条数。
      expect(find.text('收藏'), findsOneWidget);
      expect(find.textContaining(RegExp(r'收藏 \(\d+\)')), findsNothing);
      expect(find.text('隐藏版块 (1)'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('star-1-false')));
      await tester.pumpAndSettle();
      expect(find.text('收藏'), findsOneWidget);
      expect(harness.tree.isFavorite(const ForumKey(1, false)), isTrue);

      // 隐藏区里点星取消收藏。
      await tester.tap(find.byKey(const ValueKey('star-2-false')));
      await tester.pumpAndSettle();
      expect(find.text('收藏'), findsOneWidget);
      expect(harness.tree.isFavorite(const ForumKey(2, false)), isFalse);
    });

    testWidgets('eye hides and restores, hidden row shows group tag, '
        'root row has no tag', (tester) async {
      final harness = _Harness();
      await tester.pumpWidget(harness.app());
      await tester.pumpAndSettle();

      expect(richText('体育'), findsOneWidget);
      // 根下版块不加标签；隐藏版块带组名标签（组名本身另有一处）。
      expect(richText('综合'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('eye-1-false')));
      await tester.pumpAndSettle();
      expect(find.text('隐藏版块 (2)'), findsOneWidget);
      expect(harness.forums[const ForumKey(1, false)]!.isHidden, isTrue);
      // 隐藏不动收藏与所属分组。
      expect(
        harness.tree.leafOf(const ForumKey(1, false))!.parentGroupId,
        'g:4',
      );

      await tester.tap(find.text('全部显示'));
      await tester.pumpAndSettle();
      expect(find.text('隐藏版块 (0)'), findsOneWidget);
    });

    testWidgets('forum edit dialog renames immediately and moves group', (
      tester,
    ) async {
      final harness = _Harness();
      await tester.pumpWidget(harness.app());
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('edit-1-false')));
      await tester.pumpAndSettle();

      expect(find.text('显示名称'), findsOneWidget);
      expect(find.text('所属分组'), findsOneWidget);
      final noneText = tester.widget<Text>(find.text('无'));
      expect(noneText.style!.fontStyle, FontStyle.italic);

      await tester.enterText(
        find.byKey(const ValueKey('forum-name-field')),
        '甲改名',
      );
      await tester.pumpAndSettle();
      expect(harness.forums[const ForumKey(1, false)]!.userDefinedName, '甲改名');

      await tester.tap(find.byKey(const ValueKey('group-choice-none')));
      await tester.pumpAndSettle();
      expect(
        harness.tree.leafOf(const ForumKey(1, false))!.parentGroupId,
        isNull,
      );

      await tester.tap(find.text('完成'));
      await tester.pumpAndSettle();
      expect(richText('甲改名'), findsOneWidget);
    });

    testWidgets('group edit dialog delete confirm cancels back to edit '
        'and delete moves leaves to hidden', (tester) async {
      final harness = _Harness();
      await tester.pumpWidget(harness.app());
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('edit-group-g:4')));
      await tester.pumpAndSettle();
      expect(find.text('分组名称'), findsOneWidget);
      expect(find.text('从隐藏版块添加'), findsOneWidget);

      await tester.tap(find.text('删除分组'));
      await tester.pumpAndSettle();
      expect(find.textContaining('个菜单会移到隐藏区'), findsOneWidget);

      await tester.tap(find.text('取消'));
      await tester.pumpAndSettle();
      expect(find.text('分组名称'), findsOneWidget);

      await tester.tap(find.text('删除分组'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('delete-group-confirm')));
      await tester.pumpAndSettle();

      expect(harness.tree.groupById('g:4'), isNull);
      expect(harness.forums[const ForumKey(1, false)]!.isHidden, isTrue);
      expect(harness.forums[const ForumKey(2, false)]!.isHidden, isTrue);
      // 删组不动收藏。
      expect(harness.tree.isFavorite(const ForumKey(2, false)), isTrue);
      expect(find.text('收藏'), findsOneWidget);
    });

    testWidgets('restore dialog confirm is disabled during countdown', (
      tester,
    ) async {
      var confirmed = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showDialog<void>(
                  context: context,
                  builder: (context) =>
                      RestoreDefaultDialog(onConfirm: () async => confirmed++),
                ),
                child: const Text('打开'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('打开'));
      await tester.pumpAndSettle();
      expect(find.text('恢复默认 (5)'), findsOneWidget);
      final button = tester.widget<ElevatedButton>(
        find.byKey(const ValueKey('restore-confirm')),
      );
      expect(button.onPressed, isNull);

      await tester.pump(const Duration(seconds: 3));
      expect(find.text('恢复默认 (2)'), findsOneWidget);

      await tester.pump(const Duration(seconds: 2));
      expect(find.text('恢复默认'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('restore-confirm')));
      await tester.pumpAndSettle();
      expect(confirmed, 1);

      // 重开重新倒数。
      await tester.tap(find.text('打开'));
      await tester.pumpAndSettle();
      expect(find.text('恢复默认 (5)'), findsOneWidget);
      await tester.tap(find.text('取消'));
      await tester.pumpAndSettle();
      expect(confirmed, 1);
    });

    testWidgets('dragging a root leaf into a group middle joins it', (
      tester,
    ) async {
      final harness = _Harness();
      await tester.pumpWidget(harness.app());
      await tester.pumpAndSettle();

      final handle = find.byKey(const ValueKey('drag-leaf:f:9'));
      final groupRow = richText('综合 (1)');
      final gesture = await tester.startGesture(tester.getCenter(handle));
      await tester.pump();
      await gesture.moveTo(tester.getCenter(groupRow));
      await tester.pump();
      await gesture.up();
      await tester.pumpAndSettle();

      expect(
        harness.tree.leafOf(const ForumKey(9, false))!.parentGroupId,
        'g:4',
      );
    });

    testWidgets('dragging a leaf onto the hidden header hides it', (
      tester,
    ) async {
      final harness = _Harness();
      await tester.pumpWidget(harness.app());
      await tester.pumpAndSettle();

      final handle = find.byKey(const ValueKey('drag-leaf:f:1'));
      final gesture = await tester.startGesture(tester.getCenter(handle));
      await tester.pump();
      await gesture.moveTo(
        tester.getCenter(find.byKey(const ValueKey('hidden-header'))),
      );
      await tester.pump();
      await gesture.up();
      await tester.pumpAndSettle();

      expect(harness.forums[const ForumKey(1, false)]!.isHidden, isTrue);
      expect(
        harness.tree.leafOf(const ForumKey(1, false))!.parentGroupId,
        'g:4',
      );
    });

    testWidgets('favorites node expands inline, hidden child shows, '
        'unstar in favorites removes it', (tester) async {
      final harness = _Harness();
      await tester.pumpWidget(harness.app());
      await tester.pumpAndSettle();

      // 收藏默认展开，隐藏的乙同时出现在收藏与隐藏区。
      expect(find.byKey(const ValueKey('fav-star-2-false')), findsOneWidget);
      expect(richText('乙'), findsNWidgets(2));

      // 点收藏节点收起，子项消失；再点展开回来。
      await tester.tap(find.byKey(const ValueKey('favorites-row')));
      await tester.pumpAndSettle();
      expect(harness.tree.favoritesExpanded, isFalse);
      expect(find.byKey(const ValueKey('fav-star-2-false')), findsNothing);
      expect(richText('乙'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('favorites-row')));
      await tester.pumpAndSettle();
      expect(harness.tree.favoritesExpanded, isTrue);
      expect(find.byKey(const ValueKey('fav-star-2-false')), findsOneWidget);

      // 在收藏子项上点灭星即移出收藏，隐藏区那行还在。
      await tester.tap(find.byKey(const ValueKey('fav-star-2-false')));
      await tester.pumpAndSettle();
      expect(harness.tree.favorites, isEmpty);
      expect(find.text('收藏'), findsOneWidget);
      expect(richText('乙'), findsOneWidget);
    });

    testWidgets('dragging inside favorites reorders favorites only', (
      tester,
    ) async {
      final harness = _Harness(
        favorites: [const ForumKey(1, false), const ForumKey(9, false)],
      );
      await tester.pumpWidget(harness.app());
      await tester.pumpAndSettle();

      final handle = find.byKey(const ValueKey('drag-favorite:f:9'));
      final target = find.byKey(const ValueKey('fav-star-1-false'));
      final gesture = await tester.startGesture(tester.getCenter(handle));
      await tester.pump();
      // 落到收藏第一项的上半部，即排到它前面。
      await gesture.moveTo(
        tester.getCenter(target) + const Offset(-200.0, -12.0),
      );
      await tester.pump();
      await gesture.up();
      await tester.pumpAndSettle();

      expect(harness.tree.favorites.map((k) => k.id), [9, 1]);
      // 树结构本身不动。
      expect(
        harness.tree.leafOf(const ForumKey(9, false))!.parentGroupId,
        isNull,
      );
      expect(
        harness.tree.leafOf(const ForumKey(1, false))!.parentGroupId,
        'g:4',
      );
    });
    testWidgets('favorites, group and hidden headers share one style',
        (tester) async {
      final harness = _Harness();
      await tester.pumpWidget(harness.app());
      await tester.pumpAndSettle();

      Finder headerMaterial(Finder title) => find
          .ancestor(of: title, matching: find.byType(Material))
          .first;
      final favorites = headerMaterial(find.text('收藏'));
      final group = headerMaterial(richText('综合 (1)'));
      final hidden = headerMaterial(find.text('隐藏版块 (1)'));

      final colors = [favorites, group, hidden]
          .map((finder) => tester.widget<Material>(finder).color)
          .toSet();
      expect(colors, hasLength(1));

      final heights = [favorites, group, hidden]
          .map((finder) => tester.getSize(finder).height)
          .toSet();
      expect(heights, hasLength(1));

      final favoritesColor =
          tester.widget<Text>(find.text('收藏')).style!.color;
      final hiddenColor =
          tester.widget<Text>(find.text('隐藏版块 (1)')).style!.color;
      final groupColor =
          tester.widget<RichText>(richText('综合 (1)')).text.style!.color;
      expect(favoritesColor, groupColor);
      expect(hiddenColor, groupColor);
    });

    testWidgets('new group dialog only returns a name on confirm',
        (tester) async {
      String? result = 'untouched';
      Future<void> open() async {
        result = await showDialog<String>(
          context: tester.element(find.byType(Scaffold)),
          builder: (context) => const NewGroupDialog(),
        );
      }

      await tester.pumpWidget(
        const MaterialApp(home: Scaffold(body: SizedBox())),
      );

      // 取消不返回名称，调用方不会添加分组。
      final cancelled = open();
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('new-group-name-field')),
        '随手打的',
      );
      await tester.tap(find.text('取消'));
      await tester.pumpAndSettle();
      await cancelled;
      expect(result, isNull);

      // 名称为空时确认按钮禁用，填了名称点确认才返回。
      final confirmed = open();
      await tester.pumpAndSettle();
      final confirmButton = tester.widget<ElevatedButton>(
        find.byKey(const ValueKey('new-group-confirm')),
      );
      expect(confirmButton.onPressed, isNull);
      await tester.enterText(
        find.byKey(const ValueKey('new-group-name-field')),
        '  新组  ',
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('new-group-confirm')));
      await tester.pumpAndSettle();
      await confirmed;
      expect(result, '新组');
    });

  });
}

/// 用本地状态模拟服务层语义的编辑器测试夹具。
class _Harness {
  _Harness({List<ForumKey>? favorites})
    : tree = ForumTreeState(
        nodes: [
          treeGroup('g:4', '综合', serverGroupId: 4),
          leaf(1, parent: 'g:4'),
          leaf(2, parent: 'g:4'),
          leaf(9),
        ],
        favorites: favorites ?? [const ForumKey(2, false)],
      );

  final ForumTreeState tree;

  final Map<ForumKey, ForumData> forums = {
    const ForumKey(1, false): forum(1, '甲', groupId: 4),
    const ForumKey(2, false): forum(2, '乙', groupId: 4, isHidden: true),
    const ForumKey(9, false): forum(9, '体育'),
  };

  Widget app() {
    return MaterialApp(
      home: Scaffold(body: _HarnessView(harness: this)),
    );
  }
}

class _HarnessView extends StatefulWidget {
  final _Harness harness;

  const _HarnessView({required this.harness});

  @override
  State<_HarnessView> createState() => _HarnessViewState();
}

class _HarnessViewState extends State<_HarnessView> {
  _Harness get harness => widget.harness;

  void _refresh() {
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    return ForumTreeEditor(
      tree: harness.tree,
      forums: harness.forums,
      onToggleFavorites: () async {
        harness.tree.favoritesExpanded = !harness.tree.favoritesExpanded;
        _refresh();
      },
      onMoveFavorite: (forum, {beforeForum}) async {
        harness.tree.moveFavorite(
          ForumKey.fromForumData(forum),
          beforeKey: beforeForum == null
              ? null
              : ForumKey.fromForumData(beforeForum),
        );
        _refresh();
      },
      onToggleFavorite: (forum) async {
        harness.tree.toggleFavorite(ForumKey.fromForumData(forum));
        _refresh();
      },
      onSetVisible: (forum, visible) async {
        forum.isHidden = !visible;
        _refresh();
      },
      onShowAllHidden: () async {
        for (final f in harness.forums.values) {
          f.isHidden = false;
        }
        _refresh();
      },
      onRenameForum: (forum, name) async {
        forum.userDefinedName = name;
        _refresh();
      },
      onRenameGroup: (groupId, name) async {
        harness.tree.renameGroup(groupId, name);
        _refresh();
      },
      onToggleGroup: (groupId) async {
        final g = harness.tree.groupById(groupId);
        if (g != null) g.expanded = !g.expanded;
        _refresh();
      },
      onMoveForum:
          (forum, {required parentGroupId, beforeNodeId, visible}) async {
            harness.tree.moveLeaf(
              ForumKey.fromForumData(forum),
              parentGroupId: parentGroupId,
              beforeNodeId: beforeNodeId,
            );
            if (visible != null) forum.isHidden = !visible;
            _refresh();
          },
      onMoveGroup: (groupId, {beforeNodeId}) async {
        harness.tree.moveGroup(groupId, beforeNodeId: beforeNodeId);
        _refresh();
      },
      onDeleteGroup: (groupId) async {
        final movedKeys = harness.tree.deleteGroup(groupId);
        final moved = <ForumData>[];
        for (final key in movedKeys) {
          final f = harness.forums[key];
          if (f != null) {
            f.isHidden = true;
            moved.add(f);
          }
        }
        _refresh();
        return moved;
      },
    );
  }
}
