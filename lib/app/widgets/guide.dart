import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:showcaseview/showcaseview.dart';

import '../data/services/settings.dart';
import '../utils/responsive.dart';

abstract class Guide {
  static bool isShowForumGuides = false;

  static bool isShowDrawerGuides = false;

  static bool isShowEndDrawerGuides = false;

  static bool _isRegistered = false;

  static void register({required VoidCallback onFinish}) {
    if (_isRegistered) {
      return;
    }
    ShowcaseView.register(onFinish: onFinish);
    _isRegistered = true;
  }

  static void unregister() {
    if (!_isRegistered) {
      return;
    }
    ShowcaseView.get().unregister();
    _isRegistered = false;
  }

  static void start(List<GlobalKey> guides) {
    if (_isRegistered && guides.isNotEmpty) {
      ShowcaseView.get().startShowCase(guides);
    }
  }

  static bool canShowGuide(BuildContext context) =>
      SettingsService.shouldShowGuide &&
      _isRegistered &&
      !AppResponsive.isWide(context);

  static List<GlobalKey> get forumGuides => [
        if (AppBarMenuGuide._key.currentState?.mounted ?? false)
          AppBarMenuGuide._key,
        if (AppBarTitleGuide._key.currentState?.mounted ?? false)
          AppBarTitleGuide._key,
        if (AppBarPageButtonGuide._key.currentState?.mounted ?? false)
          AppBarPageButtonGuide._key,
        if (AppBarPopupMenuGuide._key.currentState?.mounted ?? false)
          AppBarPopupMenuGuide._key,
        if (ThreadGuide._key.currentState?.mounted ?? false) ThreadGuide._key,
        if (FloatingButtonGuide._key.currentState?.mounted ?? false)
          FloatingButtonGuide._key,
      ];

  static List<GlobalKey> get drawerGuides => [
        if (TabListGuide._key.currentState?.mounted ?? false) TabListGuide._key,
        if (ForumListGuide._key.currentState?.mounted ?? false)
          ForumListGuide._key,
        if (DarkModeGuide._key.currentState?.mounted ?? false)
          DarkModeGuide._key,
        if (SearchGuide._key.currentState?.mounted ?? false) SearchGuide._key,
        if (SettingsGuide._key.currentState?.mounted ?? false)
          SettingsGuide._key,
        if (HistoryGuide._key.currentState?.mounted ?? false) HistoryGuide._key,
        if (FeedGuide._key.currentState?.mounted ?? false) FeedGuide._key,
      ];

  static List<GlobalKey> get endDrawerGuides => [
        if (ForumListGuide._key.currentState?.mounted ?? false)
          ForumListGuide._key,
        if (TabListGuide._key.currentState?.mounted ?? false) TabListGuide._key,
        if (ReorderForumsGuide._key.currentState?.mounted ?? false)
          ReorderForumsGuide._key,
      ];
}

class AppBarMenuGuide extends StatelessWidget {
  static final GlobalKey _key = GlobalKey();

  final Widget child;

  const AppBarMenuGuide(this.child, {super.key});

  @override
  Widget build(BuildContext context) {
    if (!Guide.canShowGuide(context)) {
      return child;
    }
    final settings = SettingsService.to;

    return Obx(
      () {
        final text = settings.endDrawerSettingRx == 1 ? '标签页列表' : '版块列表';

        // autocorrect: false
        return Showcase(
          key: _key,
          title: '$text菜单',
          description: '打开$text',
          child: child,
        );
        // autocorrect: true
      },
    );
  }
}

class AppBarTitleGuide extends StatelessWidget {
  static final GlobalKey _key = GlobalKey();

  final Widget child;

  const AppBarTitleGuide(this.child, {super.key});

  @override
  Widget build(BuildContext context) => Guide.canShowGuide(context)
      ? Showcase(
          key: _key,
          title: '标题栏',
          description: '刷新',
          child: child,
        )
      : child;
}

class AppBarPageButtonGuide extends StatelessWidget {
  static final GlobalKey _key = GlobalKey();

  final Widget child;

  const AppBarPageButtonGuide(this.child, {super.key});

  @override
  Widget build(BuildContext context) => Guide.canShowGuide(context)
      ? Showcase(key: _key, title: '页数', description: '跳转页数', child: child)
      : child;
}

class AppBarPopupMenuGuide extends StatelessWidget {
  static final GlobalKey _key = GlobalKey();

  final Widget child;

  const AppBarPopupMenuGuide(this.child, {super.key});

  @override
  Widget build(BuildContext context) => Guide.canShowGuide(context)
      ? Showcase(key: _key, title: '菜单', description: '功能菜单', child: child)
      : child;
}

class ThreadGuide extends StatelessWidget {
  static final GlobalKey _key = GlobalKey();

  static bool get exist => _key.currentState?.mounted ?? false;

  final Widget child;

  const ThreadGuide(this.child, {super.key});

  @override
  Widget build(BuildContext context) => Guide.canShowGuide(context)
      ? Showcase(
          key: _key, title: '主串', description: '查看串，长按菜单', child: child)
      : child;
}

class FloatingButtonGuide extends StatelessWidget {
  static final GlobalKey _key = GlobalKey();

  final Widget child;

  const FloatingButtonGuide(this.child, {super.key});

  @override
  Widget build(BuildContext context) => Guide.canShowGuide(context)
      ? Showcase(key: _key, title: '发串', description: '发串/回串', child: child)
      : child;
}

class TabListGuide extends StatelessWidget {
  static final GlobalKey _key = GlobalKey();

  static final GlobalKey _key2 = GlobalKey();

  final Widget child;

  const TabListGuide(this.child, {super.key});

  @override
  Widget build(BuildContext context) {
    if (!Guide.canShowGuide(context)) {
      return child;
    }
    final settings = SettingsService.to;

    return Obx(() {
      final text = settings.endDrawerSettingRx == 1
          ? '右划打开标签页列表，'
          : '左划打开标签页列表，';

      // autocorrect: false
      return Showcase(
        key: _key.currentState == null ? _key : _key2,
        title: '标签页列表',
        description: '$text切换标签页',
        child: child,
      );
      // autocorrect: true
    });
  }
}

class DarkModeGuide extends StatelessWidget {
  static final GlobalKey _key = GlobalKey();

  final Widget child;

  const DarkModeGuide(this.child, {super.key});

  @override
  Widget build(BuildContext context) => Guide.canShowGuide(context)
      ? Showcase(
          key: _key, title: '黑夜模式', description: '切换白天/黑夜', child: child)
      : child;
}

class SearchGuide extends StatelessWidget {
  static final GlobalKey _key = GlobalKey();

  final Widget child;

  const SearchGuide(this.child, {super.key});

  @override
  Widget build(BuildContext context) => Guide.canShowGuide(context)
      ? Showcase(
          key: _key,
          title: '查询',
          description: '只能查询串号和标签',
          child: child)
      : child;
}

class SettingsGuide extends StatelessWidget {
  static final GlobalKey _key = GlobalKey();

  final Widget child;

  const SettingsGuide(this.child, {super.key});

  @override
  Widget build(BuildContext context) => Guide.canShowGuide(context)
      ? Showcase(
          key: _key,
          title: '设置',
          description: '设置与饼干管理',
          child: child)
      : child;
}

class HistoryGuide extends StatelessWidget {
  static final GlobalKey _key = GlobalKey();

  final Widget child;

  const HistoryGuide(this.child, {super.key});

  @override
  Widget build(BuildContext context) => Guide.canShowGuide(context)
      ? Showcase(
          key: _key, title: '历史记录', description: '浏览/发串/回复记录', child: child)
      : child;
}

class FeedGuide extends StatelessWidget {
  static final GlobalKey _key = GlobalKey();

  final Widget child;

  const FeedGuide(this.child, {super.key});

  @override
  Widget build(BuildContext context) => Guide.canShowGuide(context)
      ? Showcase(
          key: _key, title: '订阅/标签', description: '订阅和标签', child: child)
      : child;
}

class ForumListGuide extends StatelessWidget {
  static final GlobalKey _key = GlobalKey();

  final Widget child;

  const ForumListGuide(this.child, {super.key});

  @override
  Widget build(BuildContext context) {
    if (!Guide.canShowGuide(context)) {
      return child;
    }
    final settings = SettingsService.to;

    return Obx(() {
      final text = settings.endDrawerSettingRx == 1
          ? '左划打开版块列表，'
          : '右划打开版块列表，';

      // autocorrect: false
      return Showcase(
        key: _key,
        title: '版块列表',
        description: '$text进入版块，长按菜单',
        child: child,
      );
      // autocorrect: true
    });
  }
}

class ReorderForumsGuide extends StatelessWidget {
  static final GlobalKey _key = GlobalKey();

  final Widget child;

  const ReorderForumsGuide(this.child, {super.key});

  @override
  Widget build(BuildContext context) => Guide.canShowGuide(context)
      ? Showcase(
          key: _key,
          title: '版块管理',
          description: '版块顺序与显隐',
          child: child)
      : child;
}
