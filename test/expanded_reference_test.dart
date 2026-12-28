import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:hive_ce/hive.dart';
import 'package:nmbxd/app/data/models/reference.dart';
import 'package:nmbxd/app/data/services/blacklist.dart';
import 'package:nmbxd/app/data/services/settings.dart';
import 'package:nmbxd/app/data/services/time.dart';
import 'package:nmbxd/app/data/services/user.dart';
import 'package:nmbxd/app/data/services/xdnmb_client.dart';
import 'package:nmbxd/app/utils/regex.dart';
import 'package:nmbxd/app/widgets/content.dart';
import 'package:nmbxd/app/widgets/expanded_reference.dart';
import 'package:nmbxd/app/widgets/listenable.dart';
import 'package:nmbxd/app/widgets/reference.dart';
import 'package:xdnmb_api/xdnmb_api.dart';

class _FakeBox implements Box {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeSettingsService extends GetxService implements SettingsService {
  final ValueNotifier<Box> _boxNotifier = ValueNotifier<Box>(_FakeBox());

  ValueListenable<Box> get _listenable => _boxNotifier;

  @override
  ValueListenable<Box> get showImageListenable => _listenable;

  @override
  bool get showImage => false;

  @override
  ValueListenable<Box> get showPoCookieTagListenable => _listenable;

  @override
  bool get showPoCookieTag => true;

  @override
  ValueListenable<Box> get poCookieColorListenable => _listenable;

  @override
  Color get poCookieColor => Colors.red;

  @override
  ValueListenable<Box> get showUserCookieNoteListenable => _listenable;

  @override
  bool get showUserCookieNote => false;

  @override
  ValueListenable<Box> get showUserCookieColorListenable => _listenable;

  @override
  bool get showUserCookieColor => false;

  @override
  ValueListenable<Box> get showRelativeTimeListenable => _listenable;

  @override
  bool get showRelativeTime => true;

  @override
  double get postHeaderLineHeight => 1.2;

  @override
  TextStyle postHeaderTextStyle([TextStyle? textStyle]) =>
      textStyle ?? const TextStyle(fontSize: 12.0);

  @override
  TextStyle postContentTextStyle([TextStyle? textStyle]) =>
      textStyle ?? const TextStyle(fontSize: 14.0);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeUserService extends GetxService implements UserService {
  @override
  final Notifier cookieNotifier = Notifier();

  @override
  Color? getCookieColor(String name) => null;

  @override
  String? getCookieNote(String name) => null;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeTimeService extends GetxService implements TimeService {
  @override
  DateTime get now => DateTime.now();

  @override
  String relativeTime(DateTime time) => '1天前';

  @override
  void updateTime() {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeBlacklistService extends GetxService implements BlacklistService {
  @override
  final Notifier postAndUserBlacklistNotifier = Notifier();

  @override
  bool hasPost(int postId) => false;

  @override
  bool hasUser(String userHash) => false;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

HtmlReference makePost(int id, String content, {String userHash = '6wVSHeQ'}) =>
    HtmlReference(
      id: id,
      postTime: DateTime(2026, 12, 27),
      userHash: userHash,
      content: content,
    );

Finder findRichText(String text) => find.byWidgetPredicate(
  (widget) => widget is RichText && widget.text.toPlainText().contains(text),
);

ReferenceWithData makeData(int id, String content) =>
    ReferenceWithData(makePost(id, content), ReferenceData(id: id));

void main() {
  setUp(() {
    ReferenceCache.clear();
    Get.put<SettingsService>(_FakeSettingsService());
    Get.put<UserService>(_FakeUserService());
    Get.put<TimeService>(_FakeTimeService());
    Get.put<BlacklistService>(_FakeBlacklistService());
  });

  tearDown(() async {
    ReferenceCache.clear();
    Get.reset();
  });

  Future<void> pumpContent(
    WidgetTester tester,
    PostBase post, {
    ReferenceFetcher? fetcher,
    ValueSetter<int>? onTapReferenceId,
    ValueSetter<int>? onCopyReference,
    int? maxLines,
  }) async {
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(800, 2400);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(brightness: Brightness.dark),
        home: Scaffold(
          body: SingleChildScrollView(
            child: Content(
              post: post,
              maxLines: maxLines,
              onTapLink: (context, link, text) {},
              textStyle: const TextStyle(fontSize: 14.0),
              referenceFetcher: fetcher,
              onTapReferenceId: onTapReferenceId,
              onCopyReference: onCopyReference,
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
  }

  group('splitReferences', () {
    test('splits >>No. and bare post numbers, keeps text in place', () {
      final segments = Regex.splitReferences(
        '前&gt;&gt;No.70000000<br>中 60000001 后',
      );
      expect(segments.length, 5);
      expect(segments[0].text, '前');
      expect(segments[1].referenceId, 70000000);
      expect(segments[2].text, '中');
      expect(segments[3].referenceId, 60000001);
      expect(segments[4].text, '后');
    });

    test('does not split links, hidden text or small numbers', () {
      final segments = Regex.splitReferences(
        '看 https://example.com/70000000 和 [h]&gt;&gt;No.70000000[/h] 还有 12345678',
      );
      expect(segments.where((segment) => segment.isReference), isEmpty);
    });
  });

  group('ExpandedReference', () {
    testWidgets('self reference expands 5 by default, then 10, then 15 cap', (
      tester,
    ) async {
      int calls = 0;
      Future<ReferenceWithData> fetcher(int postId) async {
        calls++;
        return makeData(70000000, '70000000');
      }

      await pumpContent(
        tester,
        makePost(70000100, '&gt;&gt;No.70000000<br>递归笑话', userHash: '1E2bBX3'),
        fetcher: fetcher,
      );

      expect(find.text('No.70000000'), findsNWidgets(5));
      expect(find.text('展开下 5 层'), findsOneWidget);
      expect(calls, 1);

      await tester.tap(find.text('展开下 5 层'));
      await tester.pump();
      await tester.pump();
      expect(find.text('No.70000000'), findsNWidgets(10));
      expect(find.text('展开下 5 层'), findsOneWidget);
      expect(calls, 1);

      await tester.tap(find.text('展开下 5 层'));
      await tester.pump();
      await tester.pump();
      expect(find.text('No.70000000'), findsNWidgets(15));
      expect(find.text('展开下 5 层'), findsNothing);
      expect(find.text('>>No.70000000'), findsOneWidget);
      expect(find.textContaining('已达上限'), findsNothing);
      expect(calls, 1);
    });

    testWidgets('collapse keeps expanded layers', (tester) async {
      Future<ReferenceWithData> fetcher(int postId) async =>
          makeData(70000000, '70000000');

      await pumpContent(
        tester,
        makePost(70000100, '&gt;&gt;No.70000000'),
        fetcher: fetcher,
      );
      await tester.tap(find.text('展开下 5 层'));
      await tester.pump();
      await tester.pump();
      expect(find.text('No.70000000'), findsNWidgets(10));

      await tester.tap(find.byIcon(Icons.expand_more).first);
      await tester.pump();
      expect(find.text('No.70000000'), findsOneWidget);

      await tester.tap(find.byIcon(Icons.expand_more).first);
      await tester.pump();
      expect(find.text('No.70000000'), findsNWidgets(10));
    });

    testWidgets('multiple references expand independently', (tester) async {
      Future<ReferenceWithData> fetcher(int postId) async =>
          makeData(postId, postId == 60000001 ? '甲' : '乙');

      await pumpContent(
        tester,
        makePost(70000100, '前&gt;&gt;No.60000001<br>中&gt;&gt;No.60000002<br>后'),
        fetcher: fetcher,
      );

      expect(find.text('No.60000001'), findsOneWidget);
      expect(find.text('No.60000002'), findsOneWidget);
      expect(findRichText('甲'), findsOneWidget);
      expect(findRichText('乙'), findsOneWidget);
    });

    testWidgets('missing reference shows 引用不存在', (tester) async {
      Future<ReferenceWithData> fetcher(int postId) async =>
          throw XdnmbApiException('该串不存在');

      await pumpContent(
        tester,
        makePost(70000100, '&gt;&gt;No.60000000<br>正文'),
        fetcher: fetcher,
      );

      expect(find.text('引用不存在'), findsOneWidget);
      expect(find.textContaining('加载失败'), findsNothing);
    });

    testWidgets('loading placeholder, then content', (tester) async {
      final completer = Completer<ReferenceWithData>();
      Future<ReferenceWithData> fetcher(int postId) => completer.future;

      await pumpContent(
        tester,
        makePost(70000100, '&gt;&gt;No.60000001'),
        fetcher: fetcher,
      );
      expect(find.text('加载中…'), findsOneWidget);

      completer.complete(makeData(60000001, '正文'));
      await tester.pump();
      await tester.pump();
      expect(find.text('加载中…'), findsNothing);
      expect(find.text('No.60000001'), findsOneWidget);
    });

    testWidgets('cached reference fills without loading or fetching', (
      tester,
    ) async {
      ReferenceCache.seedForTest(60000001, makeData(60000001, '正文'));
      int calls = 0;
      Future<ReferenceWithData> fetcher(int postId) async {
        calls++;
        return makeData(postId, '不该请求');
      }

      await pumpContent(
        tester,
        makePost(70000100, '&gt;&gt;No.60000001'),
        fetcher: fetcher,
      );

      expect(find.text('加载中…'), findsNothing);
      expect(find.text('No.60000001'), findsOneWidget);
      expect(calls, 0);
    });

    testWidgets('failure shows retry and recovers', (tester) async {
      int calls = 0;
      Future<ReferenceWithData> fetcher(int postId) async {
        calls++;
        if (calls == 1) throw Exception('network');
        return makeData(postId, '正文');
      }

      await pumpContent(
        tester,
        makePost(70000100, '&gt;&gt;No.60000001'),
        fetcher: fetcher,
      );
      expect(find.text('加载失败，点击重试'), findsOneWidget);
      expect(find.text('引用不存在'), findsNothing);

      await tester.tap(find.text('加载失败，点击重试'));
      await tester.pump();
      await tester.pump();
      expect(find.text('No.60000001'), findsOneWidget);
      expect(calls, 2);
    });

    testWidgets('tap post number previews, long press copies only', (
      tester,
    ) async {
      final tapped = <int>[];
      final copied = <int>[];
      Future<ReferenceWithData> fetcher(int postId) async =>
          makeData(70000000, '70000000');

      await pumpContent(
        tester,
        makePost(70000100, '&gt;&gt;No.70000000'),
        fetcher: fetcher,
        onTapReferenceId: tapped.add,
        onCopyReference: copied.add,
      );

      await tester.tap(find.text('No.70000000').first);
      await tester.pump();
      expect(tapped, [70000000]);
      expect(copied, isEmpty);

      await tester.longPress(find.text('No.70000000').first);
      await tester.pump();
      expect(copied, [70000000]);
      expect(tapped, [70000000]);
    });

    testWidgets('maxLines cards do not expand references', (tester) async {
      int calls = 0;
      Future<ReferenceWithData> fetcher(int postId) async {
        calls++;
        return makeData(postId, '正文');
      }

      await pumpContent(
        tester,
        makePost(70000100, '&gt;&gt;No.60000001<br>正文'),
        fetcher: fetcher,
        maxLines: 2,
      );

      expect(find.byType(ExpandedReference), findsNothing);
      expect(calls, 0);
    });
  });

  testWidgets('reference preview has no title row', (tester) async {
    ReferenceCache.seedForTest(70000000, makeData(70000000, '70000000'));
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(800, 1200);
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(brightness: Brightness.dark),
        home: const Scaffold(
          body: Center(child: ReferenceCard(postId: 70000000)),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();

    expect(find.textContaining('引用预览'), findsNothing);
    expect(find.byIcon(Icons.close), findsOneWidget);
    expect(find.text('No.70000000'), findsOneWidget);
  });
}
