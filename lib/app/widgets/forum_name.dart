import 'dart:collection';

import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:html_to_text/html_to_text.dart';
import 'package:xdnmb_api/xdnmb_api.dart';

import '../data/models/forum.dart';
import '../data/services/forum.dart';
import '../utils/extensions.dart';
import '../utils/theme.dart';
import 'dialog.dart';
import 'listenable.dart';
import 'tag.dart';

/// 版块名 span 的缓存键必须带上生成它时用的完整文字样式。
///
/// 系统深浅色切换时主题会走一段过渡动画，中间帧拿到的文字颜色是
/// 白天和黑夜之间插值出来的。以前缓存只按深浅色分开存，中间帧
/// 生成的半深不浅的 span 会被当成黑夜版存下来，动画结束之后也
/// 一直命中这条缓存，版块名就停在发灰发暗的颜色上。把样式本身
/// 放进缓存键之后，中间帧的 span 只会命中它自己那条，动画结束
/// 样式回到最终颜色时自然生成并命中正确的一条。
class _ForumName {
  final String forumName;

  final TextStyle? textStyle;

  const _ForumName(this.forumName, this.textStyle);

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is _ForumName &&
          forumName == other.forumName &&
          textStyle == other.textStyle);

  @override
  int get hashCode => Object.hash(forumName, textStyle);
}

abstract class _ForumNameCache {
  static final HashMap<_ForumName, TextSpan> _spans = HashMap();
}

enum ForumNameStyle {
  bodyLarge,
  bodySmallWithHeaderColor;

  TextSpan _getForumName(BuildContext context, String forumName) {
    final textStyle = switch (this) {
      bodyLarge => Theme.of(context).textTheme.bodyLarge,
      bodySmallWithHeaderColor => Theme.of(context)
          .textTheme
          .bodySmall
          ?.apply(color: AppTheme.headerColor),
    };
    final key = _ForumName(forumName, textStyle);
    return _ForumNameCache._spans.putIfAbsent(
      key,
      () => htmlToTextSpan(context, forumName, textStyle: textStyle),
    );
  }
}

class ForumNameText extends StatelessWidget {
  final String forumName;

  final String? leading;

  final String? trailing;

  final TextStyle? textStyle;

  final int? maxLines;

  final ForumNameStyle? forumNameCache;

  const ForumNameText(
      {super.key,
      required this.forumName,
      this.leading,
      this.trailing,
      this.textStyle,
      this.maxLines,
      this.forumNameCache})
      : assert(forumNameCache == null || textStyle == null);

  @override
  Widget build(BuildContext context) {
    final span = forumNameCache?._getForumName(context, forumName) ??
        htmlToTextSpan(context, forumName, textStyle: textStyle);

    return (leading != null || trailing != null)
        ? RichText(
            text: TextSpan(
              children: [
                if (leading != null) TextSpan(text: leading, style: textStyle),
                span,
                if (trailing != null)
                  TextSpan(text: trailing, style: textStyle),
              ],
              style: textStyle,
            ),
            maxLines: maxLines,
            overflow: maxLines.textOverflow,
            strutStyle: textStyle.sameHeightStrutStyle,
          )
        : RichText(
            text: span,
            maxLines: maxLines,
            overflow: maxLines.textOverflow,
            strutStyle: textStyle.sameHeightStrutStyle,
          );
  }
}

class ForumName extends StatelessWidget {
  final int forumId;

  final bool isTimeline;

  final bool isDisplay;

  final bool? isDeprecated;

  final String? leading;

  final String? trailing;

  final String? fallbackText;

  final TextStyle? textStyle;

  final int? maxLines;

  final ForumNameStyle? forumNameCache;

  const ForumName(
      {super.key,
      required this.forumId,
      this.isTimeline = false,
      this.isDisplay = true,
      this.isDeprecated,
      this.leading,
      this.trailing,
      this.fallbackText,
      this.textStyle,
      this.maxLines,
      this.forumNameCache})
      : assert(isDeprecated == null || (leading == null && trailing == null));

  @override
  Widget build(BuildContext context) {
    final forums = ForumListService.to;

    return ListenBuilder(
      listenable: forums.updateForumNameNotifier,
      builder: (context, child) {
        final name = forums.forumName(forumId,
            isTimeline: isTimeline, isDisplay: isDisplay);
        final Widget nameWidget = name != null
            ? ForumNameText(
                forumName: name,
                leading: leading,
                trailing: trailing,
                textStyle: textStyle,
                maxLines: maxLines,
                forumNameCache: forumNameCache)
            : (fallbackText != null
                ? Text(fallbackText!,
                    style: textStyle,
                    strutStyle: textStyle != null
                        ? StrutStyle.fromTextStyle(textStyle!)
                        : null,
                    maxLines: maxLines,
                    overflow: maxLines.textOverflow)
                : const SizedBox.shrink());

        return (isDeprecated ?? false)
            ? Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Flexible(child: nameWidget),
                  Tag(
                      text: '隐藏',
                      textStyle: Theme.of(context).textTheme.bodySmall),
                ],
              )
            : nameWidget;
      },
    );
  }
}

class EditForumName extends StatefulWidget {
  final ForumData forum;

  const EditForumName({super.key, required this.forum});

  @override
  State<EditForumName> createState() => _EditForumNameState();
}

class _EditForumNameState extends State<EditForumName> {
  final GlobalKey<FormFieldState<String>> _formKey =
      GlobalKey<FormFieldState<String>>();

  late final TextEditingController _controller;

  @override
  void initState() {
    super.initState();

    _controller = TextEditingController(text: widget.forum.forumDisplayName);
  }

  @override
  void dispose() {
    _controller.dispose();

    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final forums = ForumListService.to;

    return InputDialog(
      content: TextFormField(
        key: _formKey,
        controller: _controller,
        decoration: InputDecoration(
            labelText: widget.forum.isTimeline ? '时间线名字' : '版块名字'),
        autofocus: true,
        validator: (value) => (value == null || value.isEmpty)
            ? '请输入${widget.forum.isTimeline ? '时间线' : '版块'}名字'
            : null,
      ),
      actions: [
        ElevatedButton(
          onPressed: () {
            if (mounted) {
              setState(() => _controller.text = widget.forum.showName);
            }
          },
          child: const Text('默认名字'),
        ),
        ElevatedButton(
          onPressed: () async {
            if (_formKey.currentState!.validate()) {
              await forums.setForumName(widget.forum, _controller.text);
              Get.back(result: true);
            }
          },
          child: const Text('确定'),
        ),
      ],
    );
  }
}

class SelectForum extends StatefulWidget {
  final bool isOnlyForum;

  /// 选取版块时调用，参数是版块数据
  final ValueSetter<ForumData> onSelect;

  const SelectForum(
      {super.key, this.isOnlyForum = false, required this.onSelect});

  @override
  State<SelectForum> createState() => _SelectForumState();
}

class _SelectForumState extends State<SelectForum> {
  final Set<String> _collapsedGroupIds = <String>{};

  Widget _forumOption(ForumData forum, ThemeData theme,
      {required double leftPadding}) {
    return SimpleDialogOption(
      padding:
          EdgeInsets.only(left: leftPadding, right: 20.0, top: 10.0, bottom: 10.0),
      onPressed: () => widget.onSelect(forum),
      child: ForumName(
        forumId: forum.id,
        isTimeline: forum.isTimeline,
        isDeprecated: forum.isDeprecated,
        textStyle: theme.textTheme.bodyLarge?.copyWith(fontSize: 15.0),
        maxLines: 1,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final forumService = ForumListService.to;
    final entries = forumService.treeEntriesFor(
      onlyForum: widget.isOnlyForum,
    );
    final theme = Theme.of(context);
    final groupColor = theme.brightness == Brightness.dark
        ? Colors.red.shade300
        : Colors.red.shade700;

    return SimpleDialog(
      children: [
        for (final entry in entries)
          switch (entry) {
            ForumTreeFavoritesEntry(:final forums) => Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  InkWell(
                    onTap: () {
                      setState(() {
                        if (!_collapsedGroupIds.remove('__favorites__')) {
                          _collapsedGroupIds.add('__favorites__');
                        }
                      });
                    },
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 20.0, vertical: 8.0),
                      child: Row(
                        children: [
                          Icon(
                            Icons.star,
                            size: 16.0,
                            color: theme.brightness == Brightness.dark
                                ? Colors.amber.shade400
                                : Colors.amber.shade800,
                          ),
                          const SizedBox(width: 6.0),
                          Expanded(
                            child: Text(
                              '收藏 (${forums.length})',
                              style: (theme.textTheme.titleSmall ??
                                      const TextStyle(fontSize: 14.0))
                                  .copyWith(fontWeight: FontWeight.bold),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          AnimatedRotation(
                            turns:
                                _collapsedGroupIds.contains('__favorites__')
                                    ? -0.25
                                    : 0.0,
                            duration: const Duration(milliseconds: 160),
                            child: Icon(
                              Icons.expand_more,
                              size: 20.0,
                              color: theme.colorScheme.onSurface,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  if (!_collapsedGroupIds.contains('__favorites__'))
                    for (final forum in forums)
                      _forumOption(forum, theme, leftPadding: 32.0),
                ],
              ),
            ForumTreeRootEntry(:final forum) =>
              _forumOption(forum, theme, leftPadding: 20.0),
            ForumTreeGroupEntry(:final section) => Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  InkWell(
                    onTap: () {
                      setState(() {
                        if (!_collapsedGroupIds.remove(section.group.id)) {
                          _collapsedGroupIds.add(section.group.id);
                        }
                      });
                    },
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 20.0, vertical: 8.0),
                      child: Row(
                        children: [
                          Expanded(
                            child: ForumNameText(
                              forumName: section.group.name,
                              textStyle: (theme.textTheme.titleSmall ??
                                      const TextStyle(fontSize: 14.0))
                                  .copyWith(
                                color: groupColor,
                                fontWeight: FontWeight.bold,
                              ),
                              maxLines: 1,
                            ),
                          ),
                          AnimatedRotation(
                            turns: _collapsedGroupIds
                                    .contains(section.group.id)
                                ? -0.25
                                : 0.0,
                            duration: const Duration(milliseconds: 160),
                            child: Icon(
                              Icons.expand_more,
                              size: 20.0,
                              color: groupColor,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  if (!_collapsedGroupIds.contains(section.group.id))
                    for (final forum in section.forums)
                      _forumOption(forum, theme,
                          leftPadding: 32.0),
                ],
              ),
          },
      ],
    );
  }
}
