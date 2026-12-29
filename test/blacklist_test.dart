import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:nmbxd/app/data/models/forum.dart';
import 'package:nmbxd/app/data/services/blacklist.dart';
import 'package:nmbxd/app/data/services/forum.dart';
import 'package:nmbxd/app/modules/blacklist.dart';

class _FakeBlacklistService extends BlacklistService {
  @override
  // ignore: must_call_super
  void onInit() {}

  @override
  int get forumBlacklistLength => 0;

  @override
  BlockForumData? blockedForum(int index) => null;

  @override
  int get postBlacklistLength => 1;

  @override
  int? blockedPost(int index) => 70000000;

  @override
  int get userBlacklistLength => 1;

  @override
  String? blockedUser(int index) => 'abc123';
}

class _FakeForumListService extends ForumListService {
  @override
  // ignore: must_call_super
  void onInit() {}

  @override
  // ignore: must_call_super
  void onClose() {}
}

void main() {
  setUpAll(() {
    Get.put<BlacklistService>(_FakeBlacklistService());
    Get.put<ForumListService>(_FakeForumListService());
  });

  testWidgets('嵌入设置时黑名单仍有三个分类标签和清空菜单', (tester) async {
    await tester.pumpWidget(
      const GetMaterialApp(home: BlacklistView(embedded: true)),
    );
    await tester.pump();

    expect(find.text('版块'), findsOneWidget);
    expect(find.text('串号'), findsOneWidget);
    expect(find.text('饼干'), findsOneWidget);
    expect(find.byIcon(Icons.more_vert), findsOneWidget);
    // 标签条与顶栏同色（红底），字和指示线都是顶栏前景色，
    // 不能在白色主体上另起一套颜色，更不能是蓝线。
    final theme = Theme.of(tester.element(find.byType(TabBar)));
    final tabBar = tester.widget<TabBar>(find.byType(TabBar));
    expect(tabBar.labelColor, theme.colorScheme.onPrimary);
    expect(tabBar.indicatorColor, theme.colorScheme.onPrimary);
    final strip = tester.widget<Material>(
      find
          .ancestor(of: find.byType(TabBar), matching: find.byType(Material))
          .first,
    );
    expect(
      strip.color,
      theme.appBarTheme.backgroundColor ?? theme.colorScheme.primary,
    );
    expect(find.text('没有黑名单'), findsOneWidget);

    await tester.tap(find.text('串号'));
    await tester.pumpAndSettle();
    expect(find.text('70000000'), findsOneWidget);

    await tester.tap(find.text('饼干'));
    await tester.pumpAndSettle();
    expect(find.text('abc123'), findsOneWidget);

    await tester.tap(find.byIcon(Icons.more_vert));
    await tester.pumpAndSettle();
    expect(find.text('清空'), findsOneWidget);
  });

  testWidgets('窄屏黑名单标题和标签都在顶栏里', (tester) async {
    await tester.pumpWidget(const GetMaterialApp(home: BlacklistView()));
    await tester.pump();

    expect(find.text('版块黑名单'), findsOneWidget);
    expect(find.text('版块'), findsOneWidget);
    expect(find.text('串号'), findsOneWidget);
    expect(find.text('饼干'), findsOneWidget);
    expect(find.byIcon(Icons.more_vert), findsOneWidget);
    final tabBar = tester.widget<TabBar>(find.byType(TabBar));
    expect(tabBar.indicatorColor, isNot(Colors.blue));
  });
}
