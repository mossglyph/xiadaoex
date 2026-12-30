import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:hive_ce/hive.dart';
import 'package:nmbxd/app/data/models/controller.dart';
import 'package:nmbxd/app/data/models/draft.dart';
import 'package:nmbxd/app/data/services/draft.dart';
import 'package:nmbxd/app/modules/edit_post.dart';
import 'package:nmbxd/app/utils/directory_io.dart';
import 'package:nmbxd/app/widgets/edit_post.dart';
import 'package:path/path.dart' as p;

void main() {
  group('草稿备份', () {
    late Directory root;
    late Directory dbDir;
    late Directory backupDir;
    late PostDraftListService service;

    final image = Uint8List.fromList(
      List<int>.generate(64, (i) => 0xA0 + (i % 16)),
    );

    setUpAll(() async {
      root = await Directory.systemTemp.createTemp('draft_backup_test');
      dbDir = Directory(p.join(root.path, 'db'));
      await dbDir.create(recursive: true);
      databaseDirectory = dbDir.path;
      Hive.init(dbDir.path);
      if (!Hive.isAdapterRegistered(3)) {
        Hive.registerAdapter(PostDraftDataAdapter());
      }
      service = Get.put(PostDraftListService());
      while (!service.isReady.value) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
    });

    setUp(() async {
      backupDir = Directory(
        p.join(root.path, 'backup_${DateTime.now().microsecondsSinceEpoch}'),
      );
      await backupDir.create(recursive: true);
      await service.clear();
    });

    tearDownAll(() async {
      await Hive.close();
      Get.reset();
      await root.delete(recursive: true);
    });

    test('导出草稿不带图片，其余字段完整往返', () async {
      final drafts = [
        PostDraftData(
          title: '标题',
          name: '名字',
          content: '正文',
          imageData: image,
          isWatermark: true,
        ),
        PostDraftData(imageData: image, isWatermark: false),
        PostDraftData(content: '只有文字'),
      ];

      await PostDraftListBackupData(
        drafts: () => drafts,
      ).backup(backupDir.path);

      final file = File(p.join(backupDir.path, 'draft_backup.hive'));
      expect(await file.exists(), isTrue);
      final bytes = await file.readAsBytes();
      // 导出文件里不能有图片本体字节。
      var containsImage = false;
      for (var i = 0; i + image.length <= bytes.length; i++) {
        var same = true;
        for (var j = 0; j < image.length; j++) {
          if (bytes[i + j] != image[j]) {
            same = false;
            break;
          }
        }
        if (same) containsImage = true;
      }
      expect(containsImage, isFalse);

      final box = await Hive.openBox<PostDraftData>(
        'draft_backup',
        path: backupDir.path,
      );
      final restored = box.values.toList();
      await box.close();
      // 只有图片的草稿跳过，其余两条字段不变且无图片无水印标记。
      expect(restored.length, 2);
      expect(restored[0].title, '标题');
      expect(restored[0].name, '名字');
      expect(restored[0].content, '正文');
      expect(restored[0].imageData, isNull);
      expect(restored[0].isWatermark, isNull);
      expect(restored[1].content, '只有文字');
      expect(restored[1].imageData, isNull);
    });

    test('导入带图片的旧备份时剥掉图片，追加不覆盖现有草稿', () async {
      await service.addDraft(PostDraftData(content: '现有草稿'));

      final box = await Hive.openBox<PostDraftData>(
        'draft_backup',
        path: backupDir.path,
      );
      await box.addAll([
        PostDraftData(
          title: '旧标题',
          name: '旧名字',
          content: '旧正文',
          imageData: image,
          isWatermark: true,
        ),
        PostDraftData(imageData: image),
      ]);
      await box.close();

      await PostDraftListRestoreData().restore(backupDir.path);

      expect(service.length, 2);
      expect(service.draft(0)!.content, '现有草稿');
      final imported = service.draft(1)!;
      expect(imported.title, '旧标题');
      expect(imported.name, '旧名字');
      expect(imported.content, '旧正文');
      expect(imported.imageData, isNull);
      expect(imported.isWatermark, isNull);
    });

    test('导入坏文件不破坏已有草稿', () async {
      await service.addDraft(PostDraftData(content: '现有草稿'));
      await File(
        p.join(backupDir.path, 'draft_backup.hive'),
      ).writeAsBytes(List<int>.filled(256, 0xFF));

      Object? error;
      try {
        await PostDraftListRestoreData().restore(backupDir.path);
      } catch (e) {
        error = e;
      }

      // 坏文件要么报错，要么一条都不导入，已有草稿必须原样保留。
      expect(service.length, 1);
      expect(service.draft(0)!.content, '现有草稿');
      expect(error == null || service.length == 1, isTrue);
    });
  });

  group('草稿图片', () {
    late Directory dir;

    setUp(() async {
      dir = await Directory.systemTemp.createTemp('draft_test');
      Hive.init(dir.path);
      if (!Hive.isAdapterRegistered(3)) {
        Hive.registerAdapter(PostDraftDataAdapter());
      }
    });

    tearDown(() async {
      await Hive.close();
      await dir.delete(recursive: true);
    });

    test('草稿图片与水印往返保存', () async {
      final image = Uint8List.fromList([1, 2, 3, 4, 5]);
      var box = await Hive.openBox<PostDraftData>('drafts');
      await box.add(
        PostDraftData(content: '正文', imageData: image, isWatermark: true),
      );
      await box.add(PostDraftData(imageData: image));
      await box.add(PostDraftData(content: '只有文字'));
      await box.close();

      box = await Hive.openBox<PostDraftData>('drafts');
      final first = box.getAt(0)!;
      expect(first.content, '正文');
      expect(first.imageData, image);
      expect(first.isWatermark, isTrue);
      expect(first.hasImage, isTrue);

      final imageOnly = box.getAt(1)!;
      expect(imageOnly.content, isNull);
      expect(imageOnly.imageData, image);

      final textOnly = box.getAt(2)!;
      expect(textOnly.imageData, isNull);
      expect(textOnly.isWatermark, isNull);
      expect(textOnly.hasImage, isFalse);

      expect(first.copy(), first);
    });
  });

  test(
    'InlineThreadDraftStore saves, restores, and clears per-thread drafts',
    () {
      const threadId = 55112233;
      InlineThreadDraftStore.clear(threadId);
      expect(InlineThreadDraftStore.get(threadId), isNull);

      InlineThreadDraftStore.save(
        threadId,
        EditPostController(
          postListType: PostListType.thread,
          id: threadId,
          content: '测试串内草稿',
        ),
      );
      expect(InlineThreadDraftStore.get(threadId)?.content, '测试串内草稿');

      InlineThreadDraftStore.clear(threadId);
      expect(InlineThreadDraftStore.get(threadId), isNull);
    },
  );
}
