import 'dart:async';

import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:loader_overlay/loader_overlay.dart';

import '../data/models/forum.dart';
import '../data/models/forum_tree.dart';
import '../data/services/forum.dart';
import '../data/services/xdnmb_client.dart';
import '../utils/exception.dart';
import '../utils/extensions.dart';
import '../utils/responsive.dart';
import '../utils/toast.dart';
import '../widgets/dialog.dart';
import '../widgets/forum_list.dart';
import '../widgets/forum_name.dart';
import '../widgets/listenable.dart';
import '../widgets/tag.dart';

class _AddForum extends StatelessWidget {
  final GlobalKey<FormFieldState<String>> _formKey =
      GlobalKey<FormFieldState<String>>();

  _AddForum();

  @override
  Widget build(BuildContext context) {
    final client = XdnmbClientService.to.client;
    final forums = ForumListService.to;
    String? id;

    return LoaderOverlay(
      child: InputDialog(
        content: TextFormField(
          key: _formKey,
          decoration: const InputDecoration(labelText: '版块ID'),
          autofocus: true,
          keyboardType: TextInputType.number,
          onSaved: (newValue) => id = newValue,
          validator: (value) => value.tryParseInt() == null
              ? '请输入版块ID数字'
              : (forums.forum(int.parse(value!)) != null ? '已有该版块ID' : null),
        ),
        actions: [
          ElevatedButton(
            onPressed: () async {
              if (_formKey.currentState!.validate()) {
                _formKey.currentState!.save();

                final overlay = context.loaderOverlay;
                try {
                  overlay.show();

                  final forumId = int.parse(id!);
                  final forum = ForumData.fromHtmlForum(
                    await client.getHtmlForumInfo(forumId),
                  );
                  await forums.addForum(forum);
                  Get.back();
                } catch (e) {
                  showToast('添加版块（id：$id）失败：${exceptionMessage(e)}');
                } finally {
                  if (overlay.visible) {
                    overlay.hide();
                  }
                }
              }
            },
            child: const Text('添加'),
          ),
        ],
      ),
    );
  }
}

/// 恢复默认确认弹窗。确认按钮先禁用倒数 5 秒并显示剩余秒数，
/// 取消随时可点；每次打开重新倒数。
class RestoreDefaultDialog extends StatefulWidget {
  final Future<void> Function() onConfirm;

  const RestoreDefaultDialog({super.key, required this.onConfirm});

  @override
  State<RestoreDefaultDialog> createState() => _RestoreDefaultDialogState();
}

class _RestoreDefaultDialogState extends State<RestoreDefaultDialog> {
  int _left = 5;

  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      setState(() => _left--);
      if (_left <= 0) {
        timer.cancel();
      }
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AlertDialog(
      contentPadding: const EdgeInsets.fromLTRB(20.0, 18.0, 20.0, 8.0),
      buttonPadding: const EdgeInsets.symmetric(horizontal: 4.0),
      content: const Text('恢复默认？自定义分组会被删除！'),
      actions: [
        OutlinedButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        ElevatedButton(
          key: const ValueKey<String>('restore-confirm'),
          style: ElevatedButton.styleFrom(
            backgroundColor: theme.colorScheme.error,
            foregroundColor: theme.colorScheme.onError,
          ),
          onPressed: _left > 0
              ? null
              : () async {
                  await widget.onConfirm();
                  if (context.mounted) {
                    Navigator.of(context).pop();
                  }
                },
          child: Text(_left > 0 ? '恢复默认 ($_left)' : '恢复默认'),
        ),
      ],
    );
  }
}

/// 版块编辑弹窗：显示名称与所属分组，改动即时生效。
class ForumEditDialog extends StatefulWidget {
  final ForumData forum;

  final List<ForumTreeGroup> groups;

  final String? parentGroupId;

  final Future<void> Function(String? name) onRename;

  final Future<void> Function(String? parentGroupId) onMoveToGroup;

  const ForumEditDialog({
    super.key,
    required this.forum,
    required this.groups,
    required this.parentGroupId,
    required this.onRename,
    required this.onMoveToGroup,
  });

  @override
  State<ForumEditDialog> createState() => _ForumEditDialogState();
}

class _ForumEditDialogState extends State<ForumEditDialog> {
  late final TextEditingController _controller;

  String? _parentGroupId;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.forum.forumDisplayName);
    _parentGroupId = widget.parentGroupId;
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final mutedStyle = (theme.textTheme.bodyMedium ?? const TextStyle())
        .copyWith(
          fontSize: 14.0,
          fontStyle: FontStyle.italic,
          color: theme.colorScheme.onSurfaceVariant,
        );
    return AlertDialog(
      contentPadding: const EdgeInsets.fromLTRB(20.0, 18.0, 20.0, 8.0),
      buttonPadding: const EdgeInsets.symmetric(horizontal: 4.0),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              key: const ValueKey<String>('forum-name-field'),
              controller: _controller,
              autofocus: true,
              decoration: const InputDecoration(labelText: '显示名称'),
              onChanged: (value) {
                final name = value.trim();
                widget.onRename(
                  name.isEmpty ||
                          name ==
                              (widget.forum.displayName.isNotEmpty
                                  ? widget.forum.displayName
                                  : widget.forum.name)
                      ? null
                      : name,
                );
              },
            ),
            const SizedBox(height: 16.0),
            Text('所属分组', style: theme.textTheme.bodySmall),
            const SizedBox(height: 8.0),
            Wrap(
              spacing: 8.0,
              runSpacing: 8.0,
              children: [
                ChoiceChip(
                  visualDensity: VisualDensity.compact,
                  materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  key: const ValueKey<String>('group-choice-none'),
                  selectedColor: theme.colorScheme.primary.withValues(
                    alpha: 0.28,
                  ),
                  label: Text('无', style: mutedStyle),
                  selected: _parentGroupId == null,
                  onSelected: (_) {
                    setState(() => _parentGroupId = null);
                    widget.onMoveToGroup(null);
                  },
                ),
                for (final group in widget.groups)
                  ChoiceChip(
                    visualDensity: VisualDensity.compact,
                    materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    key: ValueKey<String>('group-choice-${group.id}'),
                    selectedColor: theme.colorScheme.primary.withValues(
                      alpha: 0.28,
                    ),
                    label: Text(group.name),
                    selected: _parentGroupId == group.id,
                    onSelected: (_) {
                      setState(() => _parentGroupId = group.id);
                      widget.onMoveToGroup(group.id);
                    },
                  ),
              ],
            ),
          ],
        ),
      ),
      actions: [
        ElevatedButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('完成'),
        ),
      ],
    );
  }
}

/// 新建分组弹窗：先填名称，点确认才返回名称由调用方添加，
/// 取消或点弹窗外返回 null，不添加任何分组。
class NewGroupDialog extends StatefulWidget {
  const NewGroupDialog({super.key});

  @override
  State<NewGroupDialog> createState() => _NewGroupDialogState();
}

class _NewGroupDialogState extends State<NewGroupDialog> {
  final TextEditingController _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _confirm() {
    final name = _controller.text.trim();
    if (name.isEmpty) return;
    Navigator.of(context).pop(name);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      contentPadding: const EdgeInsets.fromLTRB(20.0, 18.0, 20.0, 8.0),
      buttonPadding: const EdgeInsets.symmetric(horizontal: 4.0),
      content: TextField(
        key: const ValueKey<String>('new-group-name-field'),
        controller: _controller,
        autofocus: true,
        decoration: const InputDecoration(labelText: '分组名称'),
        onChanged: (_) => setState(() {}),
        onSubmitted: (_) => _confirm(),
      ),
      actions: [
        OutlinedButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        ElevatedButton(
          key: const ValueKey<String>('new-group-confirm'),
          onPressed: _controller.text.trim().isEmpty ? null : _confirm,
          child: const Text('添加'),
        ),
      ],
    );
  }
}

/// 分组编辑弹窗：分组名称、从隐藏版块添加、删除分组。
/// 删除确认在同一弹窗内切换，取消回到编辑。
class GroupEditDialog extends StatefulWidget {
  final ForumTreeGroup group;

  final int childCount;

  final List<ForumData> hiddenForums;

  final bool selectAllName;

  final Future<void> Function(String name) onRename;

  final Future<void> Function(ForumData forum) onAddHidden;

  /// 返回被移进隐藏区的版块。
  final Future<List<ForumData>> Function() onDelete;

  const GroupEditDialog({
    super.key,
    required this.group,
    required this.childCount,
    required this.hiddenForums,
    this.selectAllName = false,
    required this.onRename,
    required this.onAddHidden,
    required this.onDelete,
  });

  @override
  State<GroupEditDialog> createState() => _GroupEditDialogState();
}

class _GroupEditDialogState extends State<GroupEditDialog> {
  late final TextEditingController _controller;

  bool _confirmingDelete = false;

  bool _pickerOpen = false;

  late List<ForumData> _hiddenForums;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.group.name);
    if (widget.selectAllName) {
      _controller.selection = TextSelection(
        baseOffset: 0,
        extentOffset: _controller.text.length,
      );
    }
    _hiddenForums = [...widget.hiddenForums];
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    if (_confirmingDelete) {
      return AlertDialog(
        contentPadding: const EdgeInsets.fromLTRB(20.0, 18.0, 20.0, 8.0),
        buttonPadding: const EdgeInsets.symmetric(horizontal: 4.0),
        content: Text(
          '删除分组「${widget.group.name}」？组里 ${widget.childCount} 个菜单会移到隐藏区。',
        ),
        actions: [
          OutlinedButton(
            onPressed: () => setState(() => _confirmingDelete = false),
            child: const Text('取消'),
          ),
          ElevatedButton(
            key: const ValueKey<String>('delete-group-confirm'),
            style: ElevatedButton.styleFrom(
              backgroundColor: theme.colorScheme.error,
              foregroundColor: theme.colorScheme.onError,
            ),
            onPressed: () async {
              final moved = await widget.onDelete();
              if (context.mounted) {
                Navigator.of(context).pop(moved);
              }
            },
            child: const Text('删除分组'),
          ),
        ],
      );
    }

    return AlertDialog(
      contentPadding: const EdgeInsets.fromLTRB(20.0, 18.0, 20.0, 8.0),
      buttonPadding: const EdgeInsets.symmetric(horizontal: 4.0),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              key: const ValueKey<String>('group-name-field'),
              controller: _controller,
              autofocus: true,
              decoration: const InputDecoration(labelText: '分组名称'),
              onChanged: (value) {
                if (value.trim().isNotEmpty) {
                  widget.onRename(value.trim());
                }
              },
            ),
            const SizedBox(height: 16.0),
            Wrap(
              spacing: 8.0,
              runSpacing: 8.0,
              children: [
                OutlinedButton(
                  style: OutlinedButton.styleFrom(
                    textStyle: const TextStyle(
                        fontSize: 14.0, fontWeight: FontWeight.w600),
                    padding: const EdgeInsets.symmetric(
                        horizontal: 14.0, vertical: 8.0),
                    minimumSize: const Size(0.0, 36.0),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  onPressed: () => setState(() => _pickerOpen = !_pickerOpen),
                  child: const Text('从隐藏版块添加'),
                ),
                OutlinedButton(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: theme.colorScheme.error,
                    textStyle: const TextStyle(
                        fontSize: 14.0, fontWeight: FontWeight.w600),
                    padding: const EdgeInsets.symmetric(
                        horizontal: 14.0, vertical: 8.0),
                    minimumSize: const Size(0.0, 36.0),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  onPressed: () => setState(() => _confirmingDelete = true),
                  child: const Text('删除分组'),
                ),
              ],
            ),
            if (_pickerOpen && _hiddenForums.isNotEmpty) ...[
              const SizedBox(height: 12.0),
              Wrap(
                spacing: 8.0,
                runSpacing: 8.0,
                children: [
                  for (final forum in _hiddenForums)
                    ActionChip(
                      visualDensity: VisualDensity.compact,
                      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      key: ValueKey<String>(
                        'pick-hidden-${forum.id}-${forum.isTimeline}',
                      ),
                      label: ForumNameText(
                        forumName: forum.forumDisplayName,
                        maxLines: 1,
                      ),
                      onPressed: () {
                        setState(() => _hiddenForums.remove(forum));
                        widget.onAddHidden(forum);
                      },
                    ),
                ],
              ),
            ],
          ],
        ),
      ),
      actions: [
        ElevatedButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('完成'),
        ),
      ],
    );
  }
}

enum _DropZone { before, after, into }

class _DropTarget {
  final String nodeId;

  final _DropZone zone;

  const _DropTarget(this.nodeId, this.zone);

  @override
  bool operator ==(Object other) =>
      other is _DropTarget && nodeId == other.nodeId && zone == other.zone;

  @override
  int get hashCode => Object.hash(nodeId, zone);
}

/// 显示版块的树形编辑列表：收藏是固定在最上方的可展开节点，
/// 和分组同一种行为；分组与版块都能直接挂在根下，隐藏区在
/// 底部。宽窄屏共用同一套定义，拖动走 Flutter 原生
/// Draggable/DragTarget，触屏与鼠标一致。
class ForumTreeEditor extends StatefulWidget {
  final ForumTreeState tree;

  final Map<ForumKey, ForumData> forums;

  final Future<void> Function() onToggleFavorites;

  final Future<void> Function(ForumData forum) onToggleFavorite;

  /// 收藏内部换序。[beforeForum] 为 null 时排到收藏末尾。
  final Future<void> Function(ForumData forum, {ForumData? beforeForum})
  onMoveFavorite;

  final Future<void> Function(ForumData forum, bool visible) onSetVisible;

  final Future<void> Function() onShowAllHidden;

  final Future<void> Function(ForumData forum, String? name) onRenameForum;

  final Future<void> Function(String groupId, String name) onRenameGroup;

  final Future<void> Function(String groupId) onToggleGroup;

  final Future<void> Function(
    ForumData forum, {
    required String? parentGroupId,
    String? beforeNodeId,
    bool? visible,
  })
  onMoveForum;

  final Future<void> Function(String groupId, {String? beforeNodeId})
  onMoveGroup;

  final Future<List<ForumData>> Function(String groupId) onDeleteGroup;

  const ForumTreeEditor({
    super.key,
    required this.tree,
    required this.forums,
    required this.onToggleFavorites,
    required this.onToggleFavorite,
    required this.onMoveFavorite,
    required this.onSetVisible,
    required this.onShowAllHidden,
    required this.onRenameForum,
    required this.onRenameGroup,
    required this.onToggleGroup,
    required this.onMoveForum,
    required this.onMoveGroup,
    required this.onDeleteGroup,
  });

  @override
  State<ForumTreeEditor> createState() => ForumTreeEditorState();
}

class ForumTreeEditorState extends State<ForumTreeEditor> {
  final ScrollController _scrollController = ScrollController();

  final GlobalKey _listKey = GlobalKey();

  final Map<String, GlobalKey> _rowKeys = {};

  String? _dragNodeId;

  _DropTarget? _dropTarget;

  Set<ForumKey> _flashKeys = {};

  Timer? _flashTimer;

  Timer? _autoScrollTimer;

  double? _dragGlobalY;

  ForumTreeState get _tree => widget.tree;

  List<ForumData> get _hiddenForums => [
    for (final leaf in _tree.leaves)
      if (widget.forums[leaf.key] case final f? when f.isHidden) f,
  ];

  int get _favoriteCount =>
      _tree.favorites.where(widget.forums.containsKey).length;

  GlobalKey _rowKey(String nodeId) =>
      _rowKeys.putIfAbsent(nodeId, () => GlobalKey());

  @override
  void dispose() {
    _flashTimer?.cancel();
    _autoScrollTimer?.cancel();
    _scrollController.dispose();
    super.dispose();
  }

  /// 滚回列表顶部（新建分组插在最上方，添加后让它露出来）。
  Future<void> scrollToTop() async {
    if (_scrollController.hasClients) {
      await _scrollController.animateTo(
        0.0,
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeOut,
      );
    }
  }

  Future<void> _showGroupEditor(
    ForumTreeGroup group, {
    bool selectAllName = false,
  }) async {
    final moved = await showDialog<List<ForumData>>(
      context: context,
      builder: (context) => GroupEditDialog(
        group: group,
        childCount: _tree.childrenOf(group.id).length,
        hiddenForums: _hiddenForums,
        selectAllName: selectAllName,
        onRename: (name) => widget.onRenameGroup(group.id, name),
        onAddHidden: (forum) =>
            widget.onMoveForum(forum, parentGroupId: group.id, visible: true),
        onDelete: () => widget.onDeleteGroup(group.id),
      ),
    );
    if (moved != null && moved.isNotEmpty && mounted) {
      _flashMoved(moved);
    }
  }

  Future<void> _showForumEditor(ForumData forum) async {
    final leaf = _tree.leafOf(ForumKey.fromForumData(forum));
    await showDialog<void>(
      context: context,
      builder: (context) => ForumEditDialog(
        forum: forum,
        groups: _tree.groups,
        parentGroupId: leaf?.parentGroupId,
        onRename: (name) => widget.onRenameForum(forum, name),
        onMoveToGroup: (parentGroupId) =>
            widget.onMoveForum(forum, parentGroupId: parentGroupId),
      ),
    );
  }

  /// 删组后滚动到隐藏区落点并高亮几秒。
  void _flashMoved(List<ForumData> moved) {
    setState(() {
      _flashKeys = {for (final f in moved) ForumKey.fromForumData(f)};
    });
    _flashTimer?.cancel();
    _flashTimer = Timer(const Duration(milliseconds: 2600), () {
      if (mounted) {
        setState(() => _flashKeys = {});
      }
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final firstKey =
          _rowKeys['leaf:${ForumKey.fromForumData(moved.first).storageKey}'];
      final rowContext = firstKey?.currentContext;
      if (rowContext != null) {
        Scrollable.ensureVisible(
          rowContext,
          alignment: 0.4,
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeOut,
        );
      } else if (_scrollController.hasClients) {
        _scrollController.animateTo(
          _scrollController.position.maxScrollExtent,
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeOut,
        );
      }
    });
  }

  // ---- 拖动 ----

  bool get _draggingGroup =>
      _dragNodeId != null && _tree.nodeById(_dragNodeId!) is ForumTreeGroup;

  ForumData? get _draggingForum {
    final node = _dragNodeId == null ? null : _tree.nodeById(_dragNodeId!);
    return node is ForumTreeLeaf ? widget.forums[node.key] : null;
  }

  /// 正在拖动的收藏子项。收藏子项的拖动标识形如
  /// `favorite:f:1`，与树节点标识区分开，拖动只在收藏内部换序。
  ForumKey? get _draggingFavoriteKey {
    final id = _dragNodeId;
    if (id == null || !id.startsWith('favorite:')) return null;
    return ForumKey.tryParse(id.substring('favorite:'.length));
  }

  static String _favoriteRowId(ForumKey key) =>
      'favorite:${key.storageKey}';

  void _onDragStarted(String nodeId) {
    setState(() {
      _dragNodeId = nodeId;
      _dropTarget = null;
    });
    _autoScrollTimer?.cancel();
    _autoScrollTimer = Timer.periodic(const Duration(milliseconds: 50), (_) {
      _autoScrollStep();
    });
  }

  void _onDragEnded() {
    _autoScrollTimer?.cancel();
    _dragGlobalY = null;
    if (mounted) {
      setState(() {
        _dragNodeId = null;
        _dropTarget = null;
      });
    }
  }

  /// 拖到列表上下边缘时自动滚动，长列表也能跨区拖。
  void _autoScrollStep() {
    final y = _dragGlobalY;
    if (y == null || !_scrollController.hasClients) return;
    final box = _listKey.currentContext?.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize) return;
    final top = box.localToGlobal(Offset.zero).dy;
    final bottom = top + box.size.height;
    const edge = 64.0;
    const step = 14.0;
    final position = _scrollController.position;
    if (y < top + edge && position.pixels > position.minScrollExtent) {
      _scrollController.jumpTo(
        (position.pixels - step).clamp(
          position.minScrollExtent,
          position.maxScrollExtent,
        ),
      );
    } else if (y > bottom - edge &&
        position.pixels < position.maxScrollExtent) {
      _scrollController.jumpTo(
        (position.pixels + step).clamp(
          position.minScrollExtent,
          position.maxScrollExtent,
        ),
      );
    }
  }

  /// 按落点在目标行内的相对高度算落点区。
  _DropZone _zoneFor({
    required BuildContext rowContext,
    required Offset globalOffset,
    required bool isGroupRow,
  }) {
    final box = rowContext.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize || box.size.height == 0) {
      return _DropZone.before;
    }
    final localY = box.globalToLocal(globalOffset).dy;
    final fraction = localY / box.size.height;
    if (isGroupRow && !_draggingGroup) {
      if (fraction > 0.25 && fraction < 0.75) return _DropZone.into;
      return fraction < 0.5 ? _DropZone.before : _DropZone.after;
    }
    return fraction < 0.5 ? _DropZone.before : _DropZone.after;
  }

  bool _canDropOn(ForumTreeNode target) {
    if (_dragNodeId == null || _dragNodeId == target.nodeId) return false;
    // 收藏子项只能在收藏内部换序，拖不到树上其他位置；
    // 普通版块也拖不进收藏，成员资格只由点星控制。
    if (_draggingFavoriteKey != null) return false;
    if (_draggingGroup) {
      // 分组只在根下换序：目标必须是分组或根下版块。
      return target is ForumTreeGroup ||
          (target is ForumTreeLeaf && target.parentGroupId == null);
    }
    return _draggingForum != null;
  }

  void _handleDrop(ForumTreeNode target, _DropZone zone) {
    final dragNodeId = _dragNodeId;
    if (dragNodeId == null) return;
    if (_draggingGroup) {
      final group = _tree.nodeById(dragNodeId) as ForumTreeGroup;
      final beforeNodeId = zone == _DropZone.before
          ? target.nodeId
          : _nextTopLevelNodeId(target.nodeId);
      widget.onMoveGroup(group.id, beforeNodeId: beforeNodeId);
      return;
    }
    final forum = _draggingForum;
    if (forum == null) return;
    switch (target) {
      case ForumTreeGroup group:
        if (zone == _DropZone.into) {
          widget.onMoveForum(forum, parentGroupId: group.id, visible: true);
        } else if (zone == _DropZone.before) {
          widget.onMoveForum(
            forum,
            parentGroupId: null,
            beforeNodeId: group.nodeId,
            visible: true,
          );
        } else {
          widget.onMoveForum(
            forum,
            parentGroupId: null,
            beforeNodeId: _nextTopLevelNodeId(group.nodeId),
            visible: true,
          );
        }
      case ForumTreeLeaf leaf:
        final targetForum = widget.forums[leaf.key];
        final visible = !(targetForum?.isHidden ?? false);
        if (zone == _DropZone.before) {
          widget.onMoveForum(
            forum,
            parentGroupId: leaf.parentGroupId,
            beforeNodeId: leaf.nodeId,
            visible: visible,
          );
        } else {
          widget.onMoveForum(
            forum,
            parentGroupId: leaf.parentGroupId,
            beforeNodeId: _nextSiblingNodeId(leaf),
            visible: visible,
          );
        }
    }
  }

  String? _nextTopLevelNodeId(String nodeId) {
    final top = _tree.topLevel;
    final index = top.indexWhere((n) => n.nodeId == nodeId);
    if (index < 0 || index + 1 >= top.length) return null;
    return top[index + 1].nodeId;
  }

  String? _nextSiblingNodeId(ForumTreeLeaf leaf) {
    final siblings = leaf.parentGroupId == null
        ? _tree.topLevel
        : _tree.childrenOf(leaf.parentGroupId!);
    final index = siblings.indexWhere((n) => n.nodeId == leaf.nodeId);
    if (index < 0 || index + 1 >= siblings.length) return null;
    // 根下版块的下一个兄弟可能是分组，落到它前面仍是根下位置。
    return siblings[index + 1].nodeId;
  }

  Widget _draggableHandle(String nodeId, Widget rowContent) {
    return Draggable<String>(
      data: nodeId,
      dragAnchorStrategy: pointerDragAnchorStrategy,
      feedback: Material(
        elevation: 6.0,
        child: SizedBox(width: 280.0, child: rowContent),
      ),
      childWhenDragging: const Opacity(
        opacity: 0.35,
        child: Icon(Icons.drag_handle),
      ),
      onDragStarted: () => _onDragStarted(nodeId),
      onDragUpdate: (details) => _dragGlobalY = details.globalPosition.dy,
      onDragEnd: (_) => _onDragEnded(),
      onDraggableCanceled: (_, _) => _onDragEnded(),
      child: Padding(
        key: ValueKey<String>('drag-$nodeId'),
        padding: const EdgeInsets.symmetric(horizontal: 4.0, vertical: 8.0),
        child: const Icon(Icons.drag_handle),
      ),
    );
  }

  Widget _dropIndicator(BuildContext context, String nodeId) {
    final target = _dropTarget;
    if (target == null || target.nodeId != nodeId) {
      return const SizedBox.shrink();
    }
    final color = Theme.of(context).colorScheme.primary;
    return switch (target.zone) {
      _DropZone.before => Positioned(
        top: 0.0,
        left: 0.0,
        right: 0.0,
        child: Container(height: 3.0, color: color),
      ),
      _DropZone.after => Positioned(
        bottom: 0.0,
        left: 0.0,
        right: 0.0,
        child: Container(height: 3.0, color: color),
      ),
      _DropZone.into => Positioned.fill(
        child: IgnorePointer(
          child: Container(
            decoration: BoxDecoration(
              border: Border.all(color: color, width: 2.0),
              color: color.withValues(alpha: 0.12),
            ),
          ),
        ),
      ),
    };
  }

  Widget _wrapDropTarget({
    required ForumTreeNode node,
    required bool isGroupRow,
    required Widget child,
  }) {
    return DragTarget<String>(
      onWillAcceptWithDetails: (details) => _canDropOn(node),
      onMove: (details) {
        _dragGlobalY = details.offset.dy;
        final rowContext = _rowKeys[node.nodeId]?.currentContext;
        if (rowContext == null) return;
        final zone = _zoneFor(
          rowContext: rowContext,
          globalOffset: details.offset,
          isGroupRow: isGroupRow,
        );
        final next = _DropTarget(node.nodeId, zone);
        if (_dropTarget != next) {
          setState(() => _dropTarget = next);
        }
      },
      onLeave: (_) {
        if (_dropTarget?.nodeId == node.nodeId) {
          setState(() => _dropTarget = null);
        }
      },
      onAcceptWithDetails: (details) {
        final rowContext = _rowKeys[node.nodeId]?.currentContext;
        final zone = rowContext == null
            ? (_dropTarget?.zone ?? _DropZone.before)
            : _zoneFor(
                rowContext: rowContext,
                globalOffset: details.offset,
                isGroupRow: isGroupRow,
              );
        _handleDrop(node, zone);
      },
      builder: (context, candidateData, rejectedData) =>
          Stack(children: [child, _dropIndicator(context, node.nodeId)]),
    );
  }

  /// 收藏子项的落点：只接受收藏子项拖过来换序。
  Widget _wrapFavoriteDropTarget({
    required ForumData forum,
    required Widget child,
  }) {
    final rowId = _favoriteRowId(ForumKey.fromForumData(forum));
    bool canAccept() {
      final dragKey = _draggingFavoriteKey;
      return dragKey != null &&
          dragKey != ForumKey.fromForumData(forum);
    }

    _DropZone zoneFor(Offset globalOffset) {
      final rowContext = _rowKeys[rowId]?.currentContext;
      if (rowContext == null) return _DropZone.before;
      return _zoneFor(
        rowContext: rowContext,
        globalOffset: globalOffset,
        isGroupRow: false,
      );
    }

    return DragTarget<String>(
      onWillAcceptWithDetails: (details) => canAccept(),
      onMove: (details) {
        _dragGlobalY = details.offset.dy;
        final next = _DropTarget(rowId, zoneFor(details.offset));
        if (_dropTarget != next) {
          setState(() => _dropTarget = next);
        }
      },
      onLeave: (_) {
        if (_dropTarget?.nodeId == rowId) {
          setState(() => _dropTarget = null);
        }
      },
      onAcceptWithDetails: (details) {
        final dragKey = _draggingFavoriteKey;
        final dragForum = dragKey == null ? null : widget.forums[dragKey];
        if (dragForum == null) return;
        final zone = zoneFor(details.offset);
        ForumData? beforeForum;
        if (zone == _DropZone.before) {
          beforeForum = forum;
        } else {
          final keys = _tree.favorites;
          final index = keys.indexOf(ForumKey.fromForumData(forum));
          if (index >= 0 && index + 1 < keys.length) {
            beforeForum = widget.forums[keys[index + 1]];
          }
        }
        // 落到自己原来的位置前面等于没动，不必落盘。
        if (beforeForum != null &&
            ForumKey.fromForumData(beforeForum) == dragKey) {
          return;
        }
        widget.onMoveFavorite(dragForum, beforeForum: beforeForum);
      },
      builder: (context, candidateData, rejectedData) =>
          Stack(children: [child, _dropIndicator(context, rowId)]),
    );
  }

  // ---- 行 ----

  Widget _starButton(ForumData forum, {String keyPrefix = ''}) {
    final theme = Theme.of(context);
    final favorite = _tree.isFavorite(ForumKey.fromForumData(forum));
    final starColor = theme.brightness == Brightness.dark
        ? Colors.amber.shade400
        : Colors.amber.shade800;
    return IconButton(
      key: ValueKey<String>('${keyPrefix}star-${forum.id}-${forum.isTimeline}'),
      visualDensity: VisualDensity.compact,
      tooltip: '收藏',
      onPressed: () => widget.onToggleFavorite(forum),
      icon: Icon(
        favorite ? Icons.star : Icons.star_border,
        size: 20.0,
        color: favorite ? starColor : theme.colorScheme.onSurfaceVariant,
      ),
    );
  }

  Widget _leafRow(
    ForumTreeLeaf leaf, {
    required bool child,
    required bool hidden,
    bool inFavorites = false,
  }) {
    final forum = widget.forums[leaf.key];
    if (forum == null) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final parentGroup = leaf.parentGroupId == null
        ? null
        : _tree.groupById(leaf.parentGroupId!);
    final flash = !inFavorites && _flashKeys.contains(leaf.key);
    // 同一版块可同时出现在收藏与所属分组/隐藏区，行标识与
    // 按钮 key 都要带上出处，避免重复。
    final keyPrefix = inFavorites ? 'fav-' : '';
    final rowId = inFavorites ? _favoriteRowId(leaf.key) : leaf.nodeId;

    final row = Container(
      key: _rowKey(rowId),
      decoration: BoxDecoration(
        color: flash
            ? theme.colorScheme.tertiaryContainer
            : (child || hidden
                  ? null
                  : theme.dividerColor.withValues(alpha: 0.04)),
        border: (!child && !hidden)
            ? Border(left: BorderSide(color: theme.dividerColor, width: 3.0))
            : null,
      ),
      child: Padding(
        padding: EdgeInsets.only(
          left: child || hidden ? 36.0 : 8.0,
          right: 8.0,
          top: 2.0,
          bottom: 2.0,
        ),
        child: Row(
          children: [
            IconButton(
              key: ValueKey<String>(
                '${keyPrefix}eye-${forum.id}-${forum.isTimeline}',
              ),
              visualDensity: VisualDensity.compact,
              tooltip: hidden ? '恢复显示' : '隐藏',
              onPressed: () => widget.onSetVisible(forum, hidden),
              icon: Icon(
                hidden ? Icons.visibility_off : Icons.visibility,
                size: 20.0,
              ),
            ),
            Expanded(
              child: ForumNameText(
                forumName: forum.forumDisplayName,
                textStyle: theme.textTheme.titleMedium,
                maxLines: 1,
              ),
            ),
            if (hidden && !inFavorites && parentGroup != null) ...[
              const SizedBox(width: 6.0),
              Tag(text: parentGroup.name, textStyle: theme.textTheme.bodySmall),
            ],
            _starButton(forum, keyPrefix: keyPrefix),
            IconButton(
              key: ValueKey<String>(
                '${keyPrefix}edit-${forum.id}-${forum.isTimeline}',
              ),
              visualDensity: VisualDensity.compact,
              tooltip: '编辑',
              onPressed: () => _showForumEditor(forum),
              icon: const Icon(Icons.edit, size: 18.0),
            ),
            _draggableHandle(rowId, _leafFeedback(forum)),
          ],
        ),
      ),
    );
    return inFavorites
        ? _wrapFavoriteDropTarget(forum: forum, child: row)
        : _wrapDropTarget(node: leaf, isGroupRow: false, child: row);
  }

  Widget _leafFeedback(ForumData forum) {
    final theme = Theme.of(context);
    return Container(
      color: theme.cardColor,
      padding: const EdgeInsets.symmetric(horizontal: 12.0, vertical: 10.0),
      child: ForumNameText(
        forumName: forum.forumDisplayName,
        textStyle: theme.textTheme.titleMedium,
        maxLines: 1,
      ),
    );
  }

  Widget _groupRow(ForumTreeGroup group) {
    final theme = Theme.of(context);
    final groupColor = forumGroupHeaderColor(context);
    final visibleCount = _tree
        .childrenOf(group.id)
        .where((leaf) => widget.forums[leaf.key]?.isDisplayed ?? false)
        .length;

    final row = Material(
      key: _rowKey(group.nodeId),
      color: theme.dividerColor.withValues(alpha: 0.06),
      child: InkWell(
        onTap: () => widget.onToggleGroup(group.id),
        child: Padding(
          padding: const EdgeInsets.only(
            left: 12.0,
            right: 8.0,
            top: 4.0,
            bottom: 4.0,
          ),
          child: Row(
            children: [
              AnimatedRotation(
                turns: group.expanded ? 0.0 : -0.25,
                duration: const Duration(milliseconds: 160),
                child: Icon(Icons.expand_more, size: 20.0, color: groupColor),
              ),
              const SizedBox(width: 6.0),
              Expanded(
                child: ForumNameText(
                  forumName: group.name,
                  trailing: ' ($visibleCount)',
                  textStyle:
                      (theme.textTheme.titleMedium ??
                              const TextStyle(fontSize: 16.0))
                          .copyWith(
                            color: groupColor,
                            fontWeight: FontWeight.bold,
                          ),
                  maxLines: 1,
                ),
              ),
              IconButton(
                key: ValueKey<String>('edit-group-${group.id}'),
                visualDensity: VisualDensity.compact,
                tooltip: '编辑分组',
                onPressed: () => _showGroupEditor(group),
                icon: const Icon(Icons.edit, size: 18.0),
              ),
              _draggableHandle(
                group.nodeId,
                Container(
                  color: theme.cardColor,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12.0,
                    vertical: 10.0,
                  ),
                  child: Text(
                    group.name,
                    style: theme.textTheme.titleMedium?.copyWith(
                      color: groupColor,
                      fontWeight: FontWeight.bold,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    return _wrapDropTarget(node: group, isGroupRow: true, child: row);
  }

  /// 收藏节点：固定最上方，和分组一样点按展开/收起，
  /// 不可拖动换位、不可改名删除。标题的背景、字色、内边距和
  /// 高度都与分组标题一致，只多一颗星作为标记。
  Widget _favoritesRow() {
    final theme = Theme.of(context);
    final groupColor = forumGroupHeaderColor(context);
    final starColor = theme.brightness == Brightness.dark
        ? Colors.amber.shade400
        : Colors.amber.shade800;
    return Material(
      color: theme.dividerColor.withValues(alpha: 0.06),
      child: InkWell(
        key: const ValueKey<String>('favorites-row'),
        onTap: () => widget.onToggleFavorites(),
        child: Padding(
          padding: const EdgeInsets.only(
            left: 12.0,
            right: 8.0,
            top: 4.0,
            bottom: 4.0,
          ),
          child: SizedBox(
            height: 40.0,
            child: Row(
              children: [
                AnimatedRotation(
                  turns: _tree.favoritesExpanded ? 0.0 : -0.25,
                  duration: const Duration(milliseconds: 160),
                  child: Icon(
                    Icons.expand_more,
                    size: 20.0,
                    color: groupColor,
                  ),
                ),
                const SizedBox(width: 6.0),
                Icon(Icons.star, size: 18.0, color: starColor),
                const SizedBox(width: 8.0),
                Expanded(
                  child: Text(
                    '收藏 ($_favoriteCount)',
                    style: theme.textTheme.titleMedium?.copyWith(
                      color: groupColor,
                      fontWeight: FontWeight.bold,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _hiddenHeader() {
    final theme = Theme.of(context);
    final groupColor = forumGroupHeaderColor(context);
    final hiddenCount = _hiddenForums.length;
    // 与收藏和分组标题同一套背景、字色、内边距和高度。
    final header = Material(
      color: theme.dividerColor.withValues(alpha: 0.06),
      child: Padding(
        padding: const EdgeInsets.only(
          left: 12.0,
          right: 8.0,
          top: 4.0,
          bottom: 4.0,
        ),
        child: SizedBox(
          height: 40.0,
          child: Row(
            children: [
              Expanded(
                child: Text(
                  '隐藏版块 ($hiddenCount)',
                  style: theme.textTheme.titleMedium?.copyWith(
                    color: groupColor,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              TextButton(
                key: const ValueKey<String>('show-all-hidden'),
                style: TextButton.styleFrom(foregroundColor: groupColor),
                onPressed: hiddenCount == 0 ? null : widget.onShowAllHidden,
                child: const Text('全部显示'),
              ),
            ],
          ),
        ),
      ),
    );
    // 拖到隐藏区标题上即隐藏（保留原所属分组）。
    return DragTarget<String>(
      onWillAcceptWithDetails: (details) {
        final forum = _draggingForum;
        return forum != null && forum.isDisplayed;
      },
      onMove: (details) {
        _dragGlobalY = details.offset.dy;
        const next = _DropTarget('hidden-header', _DropZone.into);
        if (_dropTarget != next) {
          setState(() => _dropTarget = next);
        }
      },
      onLeave: (_) {
        if (_dropTarget?.nodeId == 'hidden-header') {
          setState(() => _dropTarget = null);
        }
      },
      onAcceptWithDetails: (details) {
        final forum = _draggingForum;
        if (forum != null) {
          widget.onSetVisible(forum, false);
        }
      },
      builder: (context, candidateData, rejectedData) => Stack(
        key: const ValueKey<String>('hidden-header'),
        children: [header, _dropIndicator(context, 'hidden-header')],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final bottomPadding = MediaQuery.paddingOf(context).bottom;
    final children = <Widget>[_favoritesRow()];

    if (_tree.favoritesExpanded) {
      for (final key in _tree.favorites) {
        final forum = widget.forums[key];
        if (forum == null) continue;
        // 子项是版块的引用：隐藏的照样出现，行与普通版块行同款，
        // 操作作用于同一版块。
        children.add(
          _leafRow(
            _tree.leafOf(key) ?? ForumTreeLeaf(key: key),
            child: true,
            hidden: forum.isHidden,
            inFavorites: true,
          ),
        );
      }
    }

    for (final node in _tree.topLevel) {
      switch (node) {
        case ForumTreeGroup group:
          children.add(_groupRow(group));
          if (group.expanded) {
            for (final leaf in _tree.childrenOf(group.id)) {
              final forum = widget.forums[leaf.key];
              if (forum != null && forum.isDisplayed) {
                children.add(_leafRow(leaf, child: true, hidden: false));
              }
            }
          }
        case ForumTreeLeaf leaf:
          final forum = widget.forums[leaf.key];
          if (forum != null && forum.isDisplayed) {
            children.add(_leafRow(leaf, child: false, hidden: false));
          }
      }
    }

    children.add(_hiddenHeader());
    for (final leaf in _tree.leaves) {
      final forum = widget.forums[leaf.key];
      if (forum != null && forum.isHidden) {
        children.add(_leafRow(leaf, child: true, hidden: true));
      }
    }
    if (bottomPadding > 0.0) {
      children.add(SizedBox(height: bottomPadding));
    }

    return ListView(
      key: _listKey,
      controller: _scrollController,
      children: children,
    );
  }
}

class ReorderForumsView extends StatelessWidget {
  static final GlobalKey<ForumTreeEditorState> _editorKey =
      GlobalKey<ForumTreeEditorState>();

  const ReorderForumsView({super.key});

  @override
  Widget build(BuildContext context) {
    final forums = ForumListService.to;
    // 入口不再等客户端就绪，本页可能在本地版块数据读完前打开：
    // 没读完时先转圈，数据到了自动刷新，不崩也不白屏。
    return Obx(() {
      final ready = forums.isReady.value;
      final theme = Theme.of(context);
      // 顶栏三个操作都是图标按钮，颜色跟标题和返回箭头一致，
      // 图标各不相同，区别写在悬停提示里。
      final actionColor =
          theme.appBarTheme.foregroundColor ?? theme.colorScheme.onPrimary;
      void showRestoreDefault() {
        showDialog<void>(
          context: context,
          builder: (context) =>
              RestoreDefaultDialog(onConfirm: forums.restoreDefault),
        );
      }

      return Scaffold(
        appBar: AppBar(
          title: const Text('显示版块'),
          actions: [
            IconButton(
              key: const ValueKey<String>('restore-default'),
              tooltip: '恢复默认',
              color: actionColor,
              onPressed: ready ? showRestoreDefault : null,
              icon: const Icon(Icons.settings_backup_restore),
            ),
            IconButton(
              key: const ValueKey<String>('add-group'),
              tooltip: '新建分组',
              color: actionColor,
              onPressed: ready
                  ? () async {
                      final name = await showDialog<String>(
                        context: context,
                        builder: (context) => const NewGroupDialog(),
                      );
                      if (name == null) return;
                      await forums.addGroup(name);
                      await _editorKey.currentState?.scrollToTop();
                    }
                  : null,
              icon: const Icon(Icons.create_new_folder),
            ),
            IconButton(
              key: const ValueKey<String>('add-forum'),
              tooltip: '按ID添加隐藏版块',
              color: actionColor,
              onPressed: ready ? () => Get.dialog(_AddForum()) : null,
              icon: const Icon(Icons.library_add),
            ),
          ],
        ),
        body: ResponsivePageBody(
          child: ready
              ? ListenBuilder(
                  listenable: Listenable.merge([
                    forums.displayedForumIndexNotifier,
                    forums.updateForumNameNotifier,
                  ]),
                  builder: (context, _) => ForumTreeEditor(
                    key: _editorKey,
                    tree: forums.tree,
                    forums: {
                      for (final f in forums.forums)
                        ForumKey.fromForumData(f): f,
                    },
                    onToggleFavorites: forums.toggleFavoritesExpanded,
                    onToggleFavorite: forums.toggleFavorite,
                    onMoveFavorite: forums.moveFavorite,
                    onSetVisible: (forum, visible) => visible
                        ? forums.displayForum(forum)
                        : forums.hideForum(forum),
                    onShowAllHidden: forums.showAllHiddenForums,
                    onRenameForum: forums.setForumName,
                    onRenameGroup: forums.renameGroup,
                    onToggleGroup: forums.toggleGroupExpanded,
                    onMoveForum: forums.moveForum,
                    onMoveGroup: forums.moveGroup,
                    onDeleteGroup: forums.deleteGroup,
                  ),
                )
              : const Center(child: CircularProgressIndicator()),
        ),
      );
    });
  }
}
