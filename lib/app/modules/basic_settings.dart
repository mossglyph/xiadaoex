import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:uuid/uuid.dart';

import '../data/services/settings.dart';
import '../data/services/user.dart';
import '../utils/responsive.dart';
import '../utils/theme.dart';
import '../widgets/dialog.dart';
import '../widgets/forum_name.dart';
import '../widgets/listenable.dart';

class _RestoreTabs extends StatelessWidget {
  // ignore: unused_element
  const _RestoreTabs();

  @override
  Widget build(BuildContext context) {
    final settings = SettingsService.to;

    return ListenBuilder(
      listenable: settings.isRestoreTabsListenable,
      builder: (context, child) => SwitchListTile(
        title: const Text('启动时恢复标签页'),
        value: settings.isRestoreTabs,
        onChanged: (value) => settings.isRestoreTabs = value,
      ),
    );
  }
}

class _InitialForum extends StatelessWidget {
  // ignore: unused_element
  const _InitialForum();

  @override
  Widget build(BuildContext context) {
    final settings = SettingsService.to;

    return ListenBuilder(
      listenable: settings.initialForumListenable,
      builder: (context, child) => ListTile(
        title: Text(
          '启动显示版块',
          style: TextStyle(
            color:
                settings.isRestoreTabs ? AppTheme.inactiveSettingColorOf(context) : null,
          ),
        ),
        trailing: TextButton(
          onPressed: settings.isRestoreTabs
              ? null
              : () => Get.dialog(
                    SelectForum(
                      onSelect: (forum) {
                        settings.initialForum = forum.copy();
                        Get.back();
                      },
                    ),
                  ),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 150.0),
            child: ForumName(
              forumId: settings.initialForum.id,
              isTimeline: settings.initialForum.isTimeline,
              textStyle: TextStyle(
                  color: settings.isRestoreTabs
                      ? Colors.grey
                      : AppTheme.highlightColorOf(context)),
              maxLines: 1,
            ),
          ),
        ),
      ),
    );
  }
}

class _ShowImage extends StatelessWidget {
  // ignore: unused_element
  const _ShowImage();

  @override
  Widget build(BuildContext context) {
    final settings = SettingsService.to;

    return ListenBuilder(
      listenable: settings.showImageListenable,
      builder: (context, child) => SwitchListTile(
        title: const Text('显示图片'),
        value: settings.showImage,
        onChanged: (value) => settings.showImage = value,
      ),
    );
  }
}

class _ShowLargeImageInPost extends StatelessWidget {
  // ignore: unused_element
  const _ShowLargeImageInPost();

  @override
  Widget build(BuildContext context) {
    final settings = SettingsService.to;

    return ListenBuilder(
      listenable: settings.showLargeImageInPostListenable,
      builder: (context, child) => SwitchListTile(
          title: const Text('点击缩略图展示大图'),
          value: settings.showLargeImageInPost,
          onChanged: (value) => settings.showLargeImageInPost = value),
    );
  }
}

class _ReferenceExpandDepth extends StatelessWidget {
  // ignore: unused_element
  const _ReferenceExpandDepth();

  @override
  Widget build(BuildContext context) {
    final settings = SettingsService.to;
    final textStyle = Theme.of(context).textTheme.bodyMedium;

    return ListTile(
      title: const Text('引用展开层数'),
      trailing: ListenBuilder(
        listenable: settings.referenceExpandDepthListenable,
        builder: (context, child) => DropdownButton<int>(
          value: settings.referenceExpandDepth,
          alignment: Alignment.centerRight,
          underline: const SizedBox.shrink(),
          icon: const SizedBox.shrink(),
          style: textStyle,
          onChanged: (value) {
            if (value != null) {
              settings.referenceExpandDepth = value;
            }
          },
          items: [
            for (int depth = SettingsService.minReferenceExpandDepth;
                depth <= SettingsService.maxReferenceExpandDepth;
                depth++)
              DropdownMenuItem<int>(
                value: depth,
                alignment: Alignment.centerRight,
                child: Text('$depth 层'),
              ),
          ],
        ),
      ),
    );
  }
}

class _Watermark extends StatelessWidget {
  // ignore: unused_element
  const _Watermark();

  @override
  Widget build(BuildContext context) {
    final settings = SettingsService.to;

    return ListenBuilder(
      listenable: settings.isWatermarkListenable,
      builder: (context, child) => SwitchListTile(
        title: const Text('发送图片默认附带水印'),
        value: settings.isWatermark,
        onChanged: (value) => settings.isWatermark = value,
      ),
    );
  }
}

class _AutoJump extends StatelessWidget {
  // ignore: unused_element
  const _AutoJump();

  @override
  Widget build(BuildContext context) {
    final settings = SettingsService.to;
    final textStyle = Theme.of(context).textTheme.bodyMedium;

    return ListTile(
      title: const Text('打开串跳转到上次位置'),
      trailing: ListenBuilder(
        listenable: settings.jumpToLastBrowseSettingListenable,
        builder: (context, child) => DropdownButton<int>(
          value: settings.jumpToLastBrowseSetting,
          alignment: Alignment.centerRight,
          underline: const SizedBox.shrink(),
          icon: const SizedBox.shrink(),
          style: textStyle,
          onChanged: (value) {
            if (value != null) {
              settings.jumpToLastBrowseSetting = value;
            }
          },
          items: const [
            DropdownMenuItem<int>(
              value: 0,
              alignment: Alignment.centerRight,
              child: Text('跳转位置'),
            ),
            DropdownMenuItem<int>(
              value: 1,
              alignment: Alignment.centerRight,
              child: Text('只跳转页数'),
            ),
            DropdownMenuItem<int>(
              value: 2,
              alignment: Alignment.centerRight,
              child: Text('不跳转'),
            ),
          ],
        ),
      ),
    );
  }
}

class _AfterPostRefresh extends StatelessWidget {
  // ignore: unused_element
  const _AfterPostRefresh();

  @override
  Widget build(BuildContext context) {
    final settings = SettingsService.to;

    return ListenBuilder(
      listenable: settings.isAfterPostRefreshListenable,
      builder: (context, child) => SwitchListTile(
        title: const Text('发串后自动刷新'),
        value: settings.isAfterPostRefresh,
        onChanged: (value) => settings.isAfterPostRefresh = value,
      ),
    );
  }
}

class _DismissibleTab extends StatelessWidget {
  // ignore: unused_element
  const _DismissibleTab();

  @override
  Widget build(BuildContext context) {
    final settings = SettingsService.to;

    return ListenBuilder(
      listenable: settings.dismissibleTabListenable,
      builder: (context, child) => SwitchListTile(
        title: const Text('滑动关闭标签页'),
        value: settings.dismissibleTab,
        onChanged: (value) => settings.dismissibleTab = value,
      ),
    );
  }
}

class _SelectCookieBeforePost extends StatelessWidget {
  // ignore: unused_element
  const _SelectCookieBeforePost();

  @override
  Widget build(BuildContext context) {
    final settings = SettingsService.to;

    return ListenBuilder(
      listenable: settings.selectCookieBeforePostListenable,
      builder: (context, child) => SwitchListTile(
        title: const Text('发串时选择饼干'),
        value: settings.selectCookieBeforePost,
        onChanged: (value) => settings.selectCookieBeforePost = value,
      ),
    );
  }
}

class _ForbidDuplicatedPosts extends StatelessWidget {
  // ignore: unused_element
  const _ForbidDuplicatedPosts();

  @override
  Widget build(BuildContext context) {
    final settings = SettingsService.to;

    return ListenBuilder(
      listenable: settings.forbidDuplicatedPostsListenable,
      builder: (context, child) => SwitchListTile(
        title: const Text('过滤重复串'),
        value: settings.forbidDuplicatedPosts,
        onChanged: (value) => settings.forbidDuplicatedPosts = value,
      ),
    );
  }
}

class _EditFeedId extends StatelessWidget {
  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();

  // ignore: unused_element
  _EditFeedId();

  @override
  Widget build(BuildContext context) {
    final settings = SettingsService.to;
    final feedId = settings.feedId.obs;
    String? id;

    // autocorrect: false
    return InputDialog(
      content: Form(
        key: _formKey,
        child: Obx(
          () => TextFormField(
            key: ValueKey<String>(feedId.value),
            decoration: const InputDecoration(labelText: '订阅ID'),
            autofocus: true,
            initialValue: feedId.value,
            onSaved: (newValue) => id = newValue,
            validator: (value) => value == null ? '请输入订阅ID' : null,
          ),
        ),
      ),
      actions: [
        ElevatedButton(
          onPressed: () => feedId.value = const Uuid().v4(),
          child: const Text('生成UUID'),
        ),
        ElevatedButton(
          onPressed: () {
            if (_formKey.currentState!.validate()) {
              _formKey.currentState!.save();

              settings.feedId = id!;
              Get.back();
            }
          },
          child: const Text('确定'),
        ),
      ],
    );
    // autocorrect: true
  }
}

class _FeedId extends StatelessWidget {
  // ignore: unused_element
  const _FeedId();

  @override
  Widget build(BuildContext context) {
    final settings = SettingsService.to;

    return ListenBuilder(
      listenable: Listenable.merge(
          [UserService.to.browseCookieListenable, settings.feedIdListenable]),
      builder: (context, child) {
        final textStyle = TextStyle(
            color: settings.useHtmlFeed ? AppTheme.inactiveSettingColorOf(context) : null);

        return ListTile(
          // autocorrect: false
          title: Text('订阅ID', style: textStyle),
          // autocorrect: true
          subtitle: Text(settings.feedId, style: textStyle),
          onTap: !settings.useHtmlFeed ? () => Get.dialog(_EditFeedId()) : null,
        );
      },
    );
  }
}

class _UseHtmlFeed extends StatelessWidget {
  // ignore: unused_element
  const _UseHtmlFeed();

  @override
  Widget build(BuildContext context) {
    final user = UserService.to;
    final settings = SettingsService.to;

    return ListenBuilder(
      listenable: Listenable.merge(
          [user.browseCookieListenable, settings.useHtmlFeedListenable]),
      builder: (context, child) => SwitchListTile(
        title: Text(
          '使用网页版订阅',
          style: TextStyle(
            color: !user.hasBrowseCookie ? AppTheme.inactiveSettingColorOf(context) : null,
          ),
        ),
        value: settings.useHtmlFeed,
        onChanged: user.hasBrowseCookie
            ? (value) => settings.useHtmlFeed = value
            : null,
      ),
    );
  }
}

class BasicSettingsView extends StatelessWidget {
  /// 宽屏设置主从分栏中嵌入右侧时为 true，不显示返回按钮。
  final bool embedded;

  const BasicSettingsView({super.key, this.embedded = false});

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: embedded ? null : AppBar(
            automaticallyImplyLeading: !embedded,
            title: const Text('基本设置')),
        body: ResponsivePageBody(
          maxWidth: embedded ? double.infinity : 760.0,
          child: ListView(
            children: const [
              _RestoreTabs(),
              _InitialForum(),
              _ShowImage(),
              _ShowLargeImageInPost(),
              _ReferenceExpandDepth(),
              _Watermark(),
              _AutoJump(),
              _AfterPostRefresh(),
              _DismissibleTab(),
              _SelectCookieBeforePost(),
              _ForbidDuplicatedPosts(),
              _FeedId(),
              _UseHtmlFeed(),
            ],
          ),
        ),
      );
}
