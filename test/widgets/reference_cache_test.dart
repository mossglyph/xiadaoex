import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:nmbxd/app/data/models/reference.dart';
import 'package:nmbxd/app/data/services/xdnmb_client.dart';
import 'package:nmbxd/app/widgets/reference.dart';
import 'package:xdnmb_api/xdnmb_api.dart';

ReferenceWithData makeData(int id) => ReferenceWithData(
  HtmlReference(
    id: id,
    image: '',
    imageExtension: '',
    postTime: DateTime(2026, 12, 30),
    userHash: 'test',
    content: '正文 $id',
  ),
  ReferenceData(id: id),
);

void main() {
  setUp(ReferenceCache.clear);
  tearDown(ReferenceCache.clear);

  group('ReferenceCache reuse', () {
    test('same post id shares one request, then reuses cache', () async {
      ReferenceCache.configureForTest(minStartInterval: Duration.zero);
      int calls = 0;
      final completer = Completer<ReferenceWithData>();
      Future<ReferenceWithData> fetcher(int id) {
        calls++;
        return completer.future;
      }

      final a = ReferenceCache.acquire(60000001, fetcher: fetcher);
      final b = ReferenceCache.acquire(60000001, fetcher: fetcher);
      // 多处同时点重试也不能绕过进行中的请求发第二条
      final c = ReferenceCache.acquire(
        60000001,
        forceRefresh: true,
        fetcher: fetcher,
        priority: ReferenceLoadPriority.high,
      );
      expect(calls, 1);

      completer.complete(makeData(60000001));
      final results = await Future.wait([a.future, b.future, c.future]);
      expect(results.map((r) => r.reference.id), everyElement(60000001));

      // 成功后重复引用直接复用缓存，不再请求
      final d = await ReferenceCache.getOrFetch(60000001, fetcher: fetcher);
      expect(d.reference.id, 60000001);
      expect(calls, 1);
      expect(ReferenceCache.peek(60000001), isNotNull);
    });

    test('cancelling one waiter keeps shared request for others', () async {
      ReferenceCache.configureForTest(
        maxConcurrent: 1,
        minStartInterval: Duration.zero,
      );
      final blocker = Completer<ReferenceWithData>();
      final started = <int>[];
      Future<ReferenceWithData> fetcher(int id) {
        started.add(id);
        if (id == 60000001) return blocker.future;
        return Future.value(makeData(id));
      }

      final first = ReferenceCache.acquire(60000001, fetcher: fetcher);
      final gone = ReferenceCache.acquire(60000002, fetcher: fetcher);
      final staying = ReferenceCache.acquire(60000002, fetcher: fetcher);
      gone.cancel();
      await expectLater(gone.future, throwsA(isA<ReferenceLoadCancelled>()));

      blocker.complete(makeData(60000001));
      expect((await first.future).reference.id, 60000001);
      expect((await staying.future).reference.id, 60000002);
      expect(started, [60000001, 60000002]);
    });

    test('queued request with no waiters never fires', () async {
      ReferenceCache.configureForTest(
        maxConcurrent: 1,
        minStartInterval: Duration.zero,
      );
      final blocker = Completer<ReferenceWithData>();
      final started = <int>[];
      Future<ReferenceWithData> fetcher(int id) {
        started.add(id);
        if (id == 60000001) return blocker.future;
        return Future.value(makeData(id));
      }

      final first = ReferenceCache.acquire(60000001, fetcher: fetcher);
      final queued = ReferenceCache.acquire(60000002, fetcher: fetcher);
      queued.cancel();
      await expectLater(queued.future, throwsA(isA<ReferenceLoadCancelled>()));

      blocker.complete(makeData(60000001));
      await first.future;
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(started, [60000001]);
      expect(ReferenceCache.peek(60000002), isNull);
    });
  });

  group('ReferenceCache rate limiting', () {
    test('distinct references are staggered, at most 2 concurrent', () async {
      // 用默认限流参数：2 并发、发出间隔 300ms 太慢，测试里等比缩小
      ReferenceCache.configureForTest(
        maxConcurrent: 2,
        minStartInterval: const Duration(milliseconds: 40),
      );
      int active = 0;
      int maxActive = 0;
      final starts = <int>[];
      final stopwatch = Stopwatch()..start();
      Future<ReferenceWithData> fetcher(int id) async {
        starts.add(stopwatch.elapsedMilliseconds);
        active++;
        if (active > maxActive) maxActive = active;
        await Future<void>.delayed(const Duration(milliseconds: 10));
        active--;
        return makeData(id);
      }

      await Future.wait([
        for (int i = 0; i < 5; i++)
          ReferenceCache.getOrFetch(60000000 + i, fetcher: fetcher),
      ]);

      expect(maxActive, lessThanOrEqualTo(2));
      expect(starts.length, 5);
      for (int i = 1; i < starts.length; i++) {
        // 定时器允许少量提前，间隔应接近配置的 40ms 而不是 0
        expect(starts[i] - starts[i - 1], greaterThanOrEqualTo(30));
      }
    });

    test('high priority jumps ahead of queued normal references', () async {
      ReferenceCache.configureForTest(
        maxConcurrent: 1,
        minStartInterval: Duration.zero,
      );
      final blocker = Completer<ReferenceWithData>();
      final started = <int>[];
      Future<ReferenceWithData> fetcher(int id) {
        started.add(id);
        if (id == 60000001) return blocker.future;
        return Future.value(makeData(id));
      }

      final first = ReferenceCache.acquire(60000001, fetcher: fetcher);
      final normal = ReferenceCache.acquire(60000002, fetcher: fetcher);
      final high = ReferenceCache.acquire(
        60000003,
        fetcher: fetcher,
        priority: ReferenceLoadPriority.high,
      );

      blocker.complete(makeData(60000001));
      await Future.wait([first.future, normal.future, high.future]);
      expect(started, [60000001, 60000003, 60000002]);
    });

    test('503 cools down globally and retries instead of failing', () async {
      ReferenceCache.configureForTest(
        maxConcurrent: 1,
        minStartInterval: Duration.zero,
        rateLimitRetryDelays: const [Duration(milliseconds: 60)],
      );
      final starts = <(int, int)>[];
      final stopwatch = Stopwatch()..start();
      int attemptsForFirst = 0;
      Future<ReferenceWithData> fetcher(int id) async {
        starts.add((id, stopwatch.elapsedMilliseconds));
        if (id == 60000001 && ++attemptsForFirst == 1) {
          throw const HttpStatusException(503);
        }
        return makeData(id);
      }

      final results = await Future.wait([
        ReferenceCache.getOrFetch(60000001, fetcher: fetcher),
        ReferenceCache.getOrFetch(60000002, fetcher: fetcher),
      ]);

      expect(results.map((r) => r.reference.id), [60000001, 60000002]);
      // 第一条 503 后冷却 60ms 才重试，排队的第二条在冷却期也不发出
      expect(starts.map((s) => s.$1), [60000001, 60000001, 60000002]);
      expect(starts[1].$2 - starts[0].$2, greaterThanOrEqualTo(50));
      expect(starts[2].$2 - starts[0].$2, greaterThanOrEqualTo(50));
    });

    test('503 surfaces after retries are exhausted', () async {
      ReferenceCache.configureForTest(
        minStartInterval: Duration.zero,
        rateLimitRetryDelays: const [
          Duration(milliseconds: 10),
          Duration(milliseconds: 10),
        ],
      );
      int calls = 0;
      Future<ReferenceWithData> fetcher(int id) async {
        calls++;
        throw const HttpStatusException(503);
      }

      await expectLater(
        ReferenceCache.getOrFetch(60000001, fetcher: fetcher),
        throwsA(
          isA<HttpStatusException>().having(
            (e) => e.statusCode,
            'statusCode',
            503,
          ),
        ),
      );
      expect(calls, 3);
    });

    test('non rate-limit errors fail without retry', () async {
      ReferenceCache.configureForTest(minStartInterval: Duration.zero);
      int calls = 0;
      Future<ReferenceWithData> fetcher(int id) async {
        calls++;
        throw const HttpStatusException(404);
      }

      await expectLater(
        ReferenceCache.getOrFetch(60000001, fetcher: fetcher),
        throwsA(isA<HttpStatusException>()),
      );
      expect(calls, 1);
    });
  });
}
