import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_easyloading/flutter_easyloading.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:hive_ce/hive.dart';
import 'package:nmbxd/app/data/models/reference.dart';
import 'package:nmbxd/app/data/services/blacklist.dart';
import 'package:nmbxd/app/data/services/persistent.dart';
import 'package:nmbxd/app/data/services/settings.dart';
import 'package:nmbxd/app/data/services/time.dart';
import 'package:nmbxd/app/data/services/user.dart';
import 'package:nmbxd/app/data/services/xdnmb_client.dart';
import 'package:nmbxd/app/utils/regex.dart';
import 'package:nmbxd/app/widgets/content.dart';
import 'package:nmbxd/app/widgets/expanded_reference.dart';
import 'package:nmbxd/app/widgets/image.dart';
import 'package:nmbxd/app/widgets/listenable.dart';
import 'package:nmbxd/app/widgets/reference.dart';
import 'package:xdnmb_api/xdnmb_api.dart';

import '../support/fakes.dart';

class _FakeSettingsService extends GetxService implements SettingsService {
  static bool showImageValue = false;

  static int referenceExpandDepthValue = 5;

  @override
  int get referenceExpandDepth => referenceExpandDepthValue;

  @override
  ValueListenable<Box> get referenceExpandDepthListenable => _listenable;

  void setReferenceExpandDepth(int value) {
    referenceExpandDepthValue = value;
    _boxNotifier.value = FakeBox();
  }

  static final ValueNotifier<Box> _boxNotifier =
      ValueNotifier<Box>(FakeBox());

  ValueListenable<Box> get _listenable => _boxNotifier;

  @override
  ValueListenable<Box> get showImageListenable => _listenable;

  @override
  bool get showImage => showImageValue;

  @override
  int get cacheImageCount => 200;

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

class _FakePersistentDataService extends GetxService
    implements PersistentDataService {
  @override
  String get imageHashSalt => 'test-salt';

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

HtmlReference makePost(
  int id,
  String content, {
  String userHash = '6wVSHeQ',
  bool withImage = false,
}) => HtmlReference(
  id: id,
  image: withImage ? '2026/12/28/test' : '',
  imageExtension: withImage ? '.jpg' : '',
  postTime: DateTime(2026, 12, 27),
  userHash: userHash,
  content: content,
);

Finder findRichText(String text) => find.byWidgetPredicate(
  (widget) => widget is RichText && widget.text.toPlainText().contains(text),
);

ReferenceWithData makeData(int id, String content, {bool withImage = false}) =>
    ReferenceWithData(
      makePost(id, content, withImage: withImage),
      ReferenceData(id: id),
    );

void main() {
  late _FakeSettingsService fakeSettings;

  setUp(() {
    ReferenceCache.clear();
    _FakeSettingsService.showImageValue = false;
    _FakeSettingsService.referenceExpandDepthValue = 5;
    fakeSettings = _FakeSettingsService();
    Get.put<SettingsService>(fakeSettings);
    Get.put<UserService>(FakeUserService());
    Get.put<TimeService>(FakeTimeService());
    Get.put<BlacklistService>(_FakeBlacklistService());
    Get.put<PersistentDataService>(_FakePersistentDataService());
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
    bool withNextPost = false,
  }) async {
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(800, 2400);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(brightness: Brightness.dark),
        home: Scaffold(
          body: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Content(
                  post: post,
                  maxLines: maxLines,
                  onTapLink: (context, link, text) {},
                  textStyle: const TextStyle(fontSize: 14.0),
                  referenceFetcher: fetcher,
                  onTapReferenceId: onTapReferenceId,
                  onCopyReference: onCopyReference,
                ),
                if (withNextPost)
                  const Text('下一帖标题', key: ValueKey('next-post-title')),
              ],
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
      expect(find.text('展开下 5 层'), findsNothing);
      expect(find.text('>>No.70000000'), findsOneWidget);
      expect(calls, 1);

      await tester.tap(find.text('>>No.70000000'));
      await tester.pump();
      await tester.pump();
      expect(find.text('No.70000000'), findsNWidgets(10));
      expect(find.text('展开下 5 层'), findsNothing);
      expect(find.text('>>No.70000000'), findsOneWidget);
      expect(calls, 1);

      await tester.tap(find.text('>>No.70000000'));
      await tester.pump();
      await tester.pump();
      expect(find.text('No.70000000'), findsNWidgets(15));
      expect(find.text('展开下 5 层'), findsNothing);
      expect(find.text('>>No.70000000'), findsOneWidget);
      expect(find.textContaining('已达上限'), findsNothing);
      expect(calls, 1);
    });

    testWidgets(
      'expand depth setting 2 expands 2, 4, then by 2 to 15 cap',
      (tester) async {
        _FakeSettingsService.referenceExpandDepthValue = 2;
        final tapped = <int>[];
        Future<ReferenceWithData> fetcher(int postId) async =>
            makeData(70000000, '70000000');

        await pumpContent(
          tester,
          makePost(70000100, '&gt;&gt;No.70000000'),
          fetcher: fetcher,
          onTapReferenceId: tapped.add,
        );

        expect(find.text('No.70000000'), findsNWidgets(2));
        expect(find.text('>>No.70000000'), findsOneWidget);

        for (final expected in [4, 6, 8, 10, 12, 14, 15]) {
          await tester.ensureVisible(find.text('>>No.70000000'));
          await tester.tap(find.text('>>No.70000000'));
          await tester.pump();
          await tester.pump();
          expect(find.text('No.70000000'), findsNWidgets(expected));
          expect(find.text('>>No.70000000'), findsOneWidget);
        }

        // 到 15 层封顶后引用行不再展开，点它走普通引用预览入口。
        await tester.ensureVisible(find.text('>>No.70000000'));
        await tester.tap(find.text('>>No.70000000'));
        await tester.pump();
        expect(find.text('No.70000000'), findsNWidgets(15));
        expect(tapped, [70000000]);
      },
    );

    testWidgets('changing expand depth setting rebuilds open content', (
      tester,
    ) async {
      Future<ReferenceWithData> fetcher(int postId) async =>
          makeData(70000000, '70000000');

      await pumpContent(
        tester,
        makePost(70000100, '&gt;&gt;No.70000000'),
        fetcher: fetcher,
      );
      expect(find.text('No.70000000'), findsNWidgets(5));

      fakeSettings.setReferenceExpandDepth(2);
      await tester.pump();
      await tester.pump();
      expect(find.text('No.70000000'), findsNWidgets(2));
      expect(find.text('>>No.70000000'), findsOneWidget);
    });

    testWidgets('reference dialog expands by setting without overflow', (
      tester,
    ) async {
      _FakeSettingsService.referenceExpandDepthValue = 2;
      ReferenceCache.seedForTest(
        70000000,
        makeData(70000000, '70000000'),
      );
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(800, 600);
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: Center(child: ReferenceCard(postId: 70000000)),
          ),
        ),
      );
      await tester.pump();
      await tester.pump();

      // 卡片本身的串号 1 处 + 默认展开 2 层。
      expect(find.text('No.70000000'), findsNWidgets(3));
      expect(find.text('>>No.70000000'), findsOneWidget);
      expect(tester.takeException(), isNull);

      await tester.ensureVisible(find.text('>>No.70000000'));
      await tester.tap(find.text('>>No.70000000'));
      await tester.pump();
      await tester.pump();

      // 点引用行再展开 2 层：卡片本身 1 处 + 展开 4 层。
      expect(find.text('No.70000000'), findsNWidgets(5));
      expect(find.text('>>No.70000000'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('reference dialog content fills width, header avoids close', (
      tester,
    ) async {
      _FakeSettingsService.referenceExpandDepthValue = 2;
      ReferenceCache.seedForTest(
        70000000,
        makeData(70000000, '70000000'),
      );
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(400, 800);
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: Center(child: ReferenceCard(postId: 70000000)),
          ),
        ),
      );
      await tester.pump();
      await tester.pump();

      // Card 的 rect 含 margin，取内部 Material 才是对话框可见边缘。
      final cardRect = tester.getRect(
        find
            .descendant(of: find.byType(Card), matching: find.byType(Material))
            .first,
      );
      final contentRect =
          tester.getRect(find.byType(ExpandedReference).first);
      // 正文区右侧只留外层 6 + PostContent 10 的正常 padding，
      // 不能被关闭按钮的预留空间挤出一条空白。
      expect(cardRect.right - contentRect.right, lessThanOrEqualTo(17.0));

      final closeRect = tester.getRect(
        find.widgetWithIcon(IconButton, Icons.close),
      );
      final headerPostIdRect =
          tester.getRect(find.text('No.70000000').first);
      expect(headerPostIdRect.right, lessThanOrEqualTo(closeRect.left));
      expect(tester.takeException(), isNull);
    });

    testWidgets('reference dialogs cap at 5, hover preview not counted', (
      tester,
    ) async {
      for (int i = 1; i <= 6; i++) {
        ReferenceCache.seedForTest(
          60000000 + i,
          makeData(60000000 + i, '甲'),
        );
      }
      await tester.pumpWidget(
        MaterialApp(
          builder: EasyLoading.init(),
          home: const Scaffold(
            body: SingleChildScrollView(
              child: Column(
                children: [
                  ReferenceCard(postId: 60000001),
                  ReferenceCard(postId: 60000002),
                  ReferenceCard(postId: 60000003),
                  ReferenceCard(postId: 60000004),
                  ReferenceCard(postId: 60000005),
                  ReferenceCard(postId: 60000006, isHoverPreview: true),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump();

      expect(referenceDialogMaxDepth, 5);
      expect(openReferenceDialogCount, 5);
      expect(tryOpenReferenceDialog(postId: 60000006), isFalse);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('引用对话框已达上限'), findsOneWidget);
      expect(openReferenceDialogCount, 5);

      await tester.pump(const Duration(seconds: 3));
      await tester.pumpWidget(const MaterialApp(home: SizedBox()));
      await tester.pump();
      expect(openReferenceDialogCount, 0);
    });

    testWidgets('collapse keeps expanded layers', (tester) async {
      Future<ReferenceWithData> fetcher(int postId) async =>
          makeData(70000000, '70000000');

      await pumpContent(
        tester,
        makePost(70000100, '&gt;&gt;No.70000000'),
        fetcher: fetcher,
      );
      await tester.tap(find.text('>>No.70000000'));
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

      // 限流延时加载：第一条先回来，第二条还在排队等发出间隔
      expect(find.text('No.60000001'), findsOneWidget);
      expect(findRichText('甲'), findsOneWidget);
      expect(find.text('>>No.60000002'), findsOneWidget);
      expect(find.text('加载中…'), findsOneWidget);
      expect(findRichText('乙'), findsNothing);

      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump();
      expect(find.text('No.60000002'), findsOneWidget);
      expect(findRichText('乙'), findsOneWidget);
      expect(find.text('加载中…'), findsNothing);
    });

    testWidgets('same reference twice in one post fetches once', (
      tester,
    ) async {
      int calls = 0;
      Future<ReferenceWithData> fetcher(int postId) async {
        calls++;
        return makeData(postId, '甲');
      }

      await pumpContent(
        tester,
        makePost(70000100, '前&gt;&gt;No.60000001<br>中&gt;&gt;No.60000001<br>后'),
        fetcher: fetcher,
      );

      expect(calls, 1);
      expect(find.text('No.60000001'), findsNWidgets(2));
      expect(findRichText('甲'), findsNWidgets(2));
    });

    testWidgets('leaving screen cancels queued reference load', (tester) async {
      final started = <int>[];
      Future<ReferenceWithData> fetcher(int postId) async {
        started.add(postId);
        return makeData(postId, '甲');
      }

      await pumpContent(
        tester,
        makePost(70000100, '前&gt;&gt;No.60000001<br>中&gt;&gt;No.60000002<br>后'),
        fetcher: fetcher,
      );
      expect(started, [60000001]);

      await tester.pumpWidget(const MaterialApp(home: SizedBox()));
      await tester.pump(const Duration(seconds: 1));
      expect(started, [60000001]);
    });

    testWidgets('retrying one failed copy recovers the other copy', (
      tester,
    ) async {
      int calls = 0;
      Future<ReferenceWithData> fetcher(int postId) async {
        calls++;
        if (calls == 1) throw Exception('network');
        return makeData(postId, '甲');
      }

      await pumpContent(
        tester,
        makePost(70000100, '前&gt;&gt;No.60000001<br>中&gt;&gt;No.60000001<br>后'),
        fetcher: fetcher,
      );
      expect(find.text('加载失败，点击重试'), findsNWidgets(2));
      expect(calls, 1);

      await tester.tap(find.text('加载失败，点击重试').first);
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump();
      expect(calls, 2);
      expect(find.text('加载失败，点击重试'), findsNothing);
      expect(find.text('No.60000001'), findsNWidgets(2));
      expect(findRichText('甲'), findsNWidgets(2));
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
      await tester.pump(const Duration(milliseconds: 400));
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

  group('expanded reference with images', () {
    testWidgets(
      'quoted image takes height and does not overlap following text',
      (tester) async {
        _FakeSettingsService.showImageValue = true;
        Future<ReferenceWithData> fetcher(int postId) async =>
            makeData(69817051, '分享图片', withImage: true);

        await pumpContent(
          tester,
          makePost(
            69817094,
            '&gt;&gt;No.69817051<br>是说我作息什么的，因为我还是没去睡',
            userHash: 'GMaZEKM',
          ),
          fetcher: fetcher,
          withNextPost: true,
        );
        await tester.pump(const Duration(milliseconds: 100));

        final thumbRect = tester.getRect(find.byType(ThumbImage));
        final referenceRect = tester.getRect(find.byType(ExpandedReference));
        final trailingRect = tester.getRect(findRichText('是说我作息'));
        final nextRect = tester.getRect(
          find.byKey(const ValueKey('next-post-title')),
        );

        expect(thumbRect.height, greaterThanOrEqualTo(ThumbImage.minHeight));
        expect(thumbRect.bottom, lessThanOrEqualTo(referenceRect.bottom + 0.5));
        expect(trailingRect.top, greaterThanOrEqualTo(thumbRect.bottom - 0.5));
        expect(nextRect.top, greaterThanOrEqualTo(thumbRect.bottom - 0.5));
      },
    );

    testWidgets('outer image plus quoted image do not overlap next post', (
      tester,
    ) async {
      _FakeSettingsService.showImageValue = true;
      Future<ReferenceWithData> fetcher(int postId) async =>
          makeData(69817051, '分享图片', withImage: true);

      await pumpContent(
        tester,
        makePost(
          69817094,
          '&gt;&gt;No.69817051<br>是说我作息什么的，因为我还是没去睡',
          userHash: 'GMaZEKM',
          withImage: true,
        ),
        fetcher: fetcher,
        withNextPost: true,
      );
      await tester.pump(const Duration(milliseconds: 100));

      final thumbs = find.byType(ThumbImage);
      expect(thumbs, findsNWidgets(2));
      final nextRect = tester.getRect(
        find.byKey(const ValueKey('next-post-title')),
      );
      for (int i = 0; i < 2; i++) {
        final thumbRect = tester.getRect(thumbs.at(i));
        expect(thumbRect.height, greaterThanOrEqualTo(ThumbImage.minHeight));
        expect(nextRect.top, greaterThanOrEqualTo(thumbRect.bottom - 0.5));
      }
      final referenceRect = tester.getRect(find.byType(ExpandedReference));
      final quotedThumbRect = tester.getRect(thumbs.last);
      expect(
        quotedThumbRect.bottom,
        lessThanOrEqualTo(referenceRect.bottom + 0.5),
      );
    });
  });
}
