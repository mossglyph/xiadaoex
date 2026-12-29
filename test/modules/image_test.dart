import 'dart:math';
import 'dart:typed_data';

import 'package:extended_image/extended_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:image/image.dart' as img;
import 'package:nmbxd/app/modules/image.dart';
import 'package:nmbxd/app/utils/desktop_io.dart';
import 'package:nmbxd/app/utils/image.dart';
import 'package:nmbxd/app/utils/theme.dart';
import 'package:xdnmb_api/xdnmb_api.dart';

void main() {
  test('超过 2MB 的图片自动压缩到限制内', () async {
    final random = Random(42);
    final image = img.Image(width: 1600, height: 1200, numChannels: 3);
    for (final pixel in image) {
      pixel
        ..r = random.nextInt(256)
        ..g = random.nextInt(256)
        ..b = random.nextInt(256);
    }
    final png = img.encodePng(image);
    expect(png.lengthInBytes, greaterThan(maxImageBytes));

    final result = await getImage(png);
    expect(result.data.length, lessThanOrEqualTo(maxImageBytes));
    expect(result.filename, endsWith('.jpg'));
  });

  group('ExtendedImage viewer metrics & large-screen adaptation', () {
    test(
      'defaults to fitScreen on desktop/wide screens even for tall portrait screenshots',
      () {
        // 模拟 1920x1080 桌面窗口打开 1080x2400 手机竖屏截图
        final metrics = ImageViewerMetrics.compute(
          viewportSize: const Size(1920, 1080),
          imageSize: const Size(1080, 2400),
          devicePixelRatio: 1.0,
        );

        expect(metrics.defaultMode, ImageViewerFitMode.fitScreen);
        expect(metrics.baseSize.width, closeTo(486.0, 0.1));
        expect(metrics.baseSize.height, closeTo(1080.0, 0.1));
        expect(metrics.scaleForMode(ImageViewerFitMode.fitScreen), 1.0);
        expect(metrics.actualScale, closeTo(1080 / 486, 0.01));
        expect(metrics.fitWidthScale, closeTo(1920 / 486, 0.01));
        expect(
          metrics.alignmentForMode(
            ImageViewerFitMode.fitScreen,
            const Size(1920, 1080),
          ),
          InitialAlignment.center,
        );
        expect(
          metrics.alignmentForMode(
            ImageViewerFitMode.actualSize,
            const Size(1920, 1080),
          ),
          InitialAlignment.topCenter,
        );
        expect(
          metrics.alignmentForMode(
            ImageViewerFitMode.fitWidth,
            const Size(1920, 1080),
          ),
          InitialAlignment.topCenter,
        );
      },
    );

    test(
      'preserves small images at intrinsic size without blurry upscaling',
      () {
        final metrics = ImageViewerMetrics.compute(
          viewportSize: const Size(1920, 1080),
          imageSize: const Size(240, 240),
          devicePixelRatio: 1.0,
        );

        expect(metrics.defaultMode, ImageViewerFitMode.fitScreen);
        expect(metrics.baseSize, const Size(240, 240));
        expect(metrics.actualScale, 1.0);
      },
    );

    test(
      'auto-enables fitWidth only for ultra-long strips on compact portrait phones',
      () {
        final normalPhonePhoto = ImageViewerMetrics.compute(
          viewportSize: const Size(390, 844),
          imageSize: const Size(1080, 1920),
          devicePixelRatio: 3.0,
        );
        expect(normalPhonePhoto.defaultMode, ImageViewerFitMode.fitScreen);

        final ultraLongStrip = ImageViewerMetrics.compute(
          viewportSize: const Size(390, 844),
          imageSize: const Size(750, 6000),
          devicePixelRatio: 3.0,
        );
        expect(ultraLongStrip.defaultMode, ImageViewerFitMode.fitWidth);
        expect(ultraLongStrip.fitWidthScale, greaterThan(1.0));
        expect(
          ultraLongStrip.maxScale,
          greaterThanOrEqualTo(ultraLongStrip.fitWidthScale),
        );
        expect(
          ultraLongStrip.alignmentForMode(
            ImageViewerFitMode.fitWidth,
            const Size(390, 844),
          ),
          InitialAlignment.topCenter,
        );
      },
    );

    testWidgets(
      'ImageView renders tall portrait image fitted at 100% on wide desktop viewport and switches modes',
      (tester) async {
        // 构造一张 400x1200 的竖长 PNG（高宽比 3:1）
        final encoded = img.encodePng(img.Image(width: 400, height: 1200));
        final bytes = Uint8List.fromList(encoded);
        final controller = ImageController(
          heroTag: UniqueKey(),
          imageData: bytes,
        );

        tester.view.physicalSize = const Size(1280, 720);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        await tester.pumpWidget(
          GetMaterialApp(
            theme: AppTheme.theme,
            home: ImageView(controller: controller),
          ),
        );
        // 等待原生图像解码器在 FakeAsync 外完成解码
        await tester.runAsync(() async {
          final ctx = tester.element(find.byType(ImageView));
          await precacheImage(MemoryImage(bytes), ctx);
        });
        await tester.pumpAndSettle();

        // 确认底层已切换为 ExtendedImage + ExtendedImageGesture + ExtendedImageSlidePage
        expect(find.byType(ExtendedImage), findsOneWidget);
        expect(find.byType(ExtendedImageGesture), findsOneWidget);
        expect(find.byType(ExtendedImageSlidePage), findsOneWidget);

        // 桌面大屏 (1280x720) 打开 400x1200 竖长图：baseSize = 240x720，默认 100% 适应窗口
        expect(find.text('100%'), findsOneWidget);
        expect(find.text('1:1'), findsOneWidget);

        // 切换到原图 1:1 (400 / 240 = 167%)
        await tester.tap(find.text('1:1'));
        await tester.pumpAndSettle();
        expect(find.text('167%'), findsOneWidget);

        // 切换到适应宽度 (1280 / 240 = 533%)
        await tester.tap(find.byIcon(Icons.swap_horiz));
        await tester.pumpAndSettle();
        expect(find.text('533%'), findsOneWidget);

        // 点适应窗口按钮一键回到 100%
        await tester.tap(find.byIcon(Icons.fit_screen));
        await tester.pumpAndSettle();
        expect(find.text('100%'), findsOneWidget);

        // 旋转与镜像均可正常工作无异常
        await tester.tap(find.byIcon(Icons.rotate_right));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)),
        );
        await tester.pumpAndSettle();
        expect(find.text('100%'), findsOneWidget);

        await tester.tap(find.byIcon(Icons.flip));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      },
    );
  });

  test(
    'normalizeUploadImageBytes passes PNG through and transcodes BMP screenshots to PNG',
    () async {
      expect(isSupportedImagePath('photo.png'), isTrue);
      expect(isSupportedImagePath('shot.BMP'), isTrue);
      expect(isSupportedImagePath('meme.webp'), isTrue);
      expect(isSupportedImagePath('notes.txt'), isFalse);

      final sample = img.Image(width: 8, height: 8);
      final pngBytes = Uint8List.fromList(img.encodePng(sample));
      final keptPng = await normalizeUploadImageBytes(
        pngBytes,
        filenameHint: 'a.png',
      );
      expect(keptPng, equals(pngBytes));

      final bmpBytes = Uint8List.fromList(img.encodeBmp(sample));
      final converted = await normalizeUploadImageBytes(
        bmpBytes,
        filenameHint: 'clipboard.bmp',
      );
      expect(converted, isNotNull);
      // PNG 文件魔数: 0x89 0x50 0x4E 0x47
      expect(converted!.sublist(0, 4), equals([0x89, 0x50, 0x4E, 0x47]));
    },
  );

  test(
    'ImageController multi-image gallery navigation bounds & updates post',
    () {
      Post makeImagePost(int id) => Post(
        id: id,
        forumId: 4,
        replyCount: 0,
        postTime: DateTime.utc(2026, 12, 23),
        userHash: 'User1',
        name: '',
        title: '',
        content: '图 $id',
        image: 'img_$id',
        imageExtension: '.png',
        isAdmin: false,
      );

      final p1 = makeImagePost(1);
      final p2 = makeImagePost(2);
      final p3 = makeImagePost(3);

      final ctrl = ImageController(
        heroTag: UniqueKey(),
        post: p2,
        galleryPosts: [p1, p2, p3],
        initialGalleryIndex: 1,
      );
      expect(ctrl.hasGallery, isTrue);
      expect(ctrl.canGoPrev, isTrue);
      expect(ctrl.canGoNext, isTrue);
      expect(ctrl.post.value?.id, 2);

      expect(ctrl.selectGalleryIndex(0), isTrue);
      expect(ctrl.post.value?.id, 1);
      expect(ctrl.canGoPrev, isFalse);
      expect(ctrl.canGoNext, isTrue);

      expect(ctrl.selectGalleryIndex(2), isTrue);
      expect(ctrl.post.value?.id, 3);
      expect(ctrl.canGoNext, isFalse);
      expect(ctrl.selectGalleryIndex(3), isFalse);
    },
  );
}
