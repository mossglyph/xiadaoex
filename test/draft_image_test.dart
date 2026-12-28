import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:nmbxd/app/data/models/draft.dart';

void main() {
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
    await box.add(PostDraftData(
      content: '正文',
      imageData: image,
      isWatermark: true,
    ));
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
}
