import 'dart:collection';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart' hide Image;
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:flutter_image_compress/flutter_image_compress.dart';
import 'package:get/get.dart';
import 'package:image/image.dart' as img;
import 'package:mime/mime.dart';
import 'package:xdnmb_api/xdnmb_api.dart';

import '../data/services/persistent.dart';
import '../data/services/xdnmb_client.dart';
import 'crypto.dart';
import 'exception.dart';
import 'extensions.dart';
import 'image_platform_web.dart'
    if (dart.library.io) 'image_platform_io.dart';
import 'theme.dart';
import 'time.dart';
import 'toast.dart';

export 'image_platform_web.dart'
    if (dart.library.io) 'image_platform_io.dart'
    show xdnmbImageCacheManagerOrNull, clearXdnmbImageCache;

final HashMap<String, String> _imageHashMap = HashMap();

class ReferenceImageCache {
  static final HashMap<int, ReferenceImageCache?> _images =
      HashMap<int, ReferenceImageCache?>();

  static Future<ReferenceImageCache?> getImage(
      int postId, int? mainPostId) async {
    if (!_images.containsKey(postId)) {
      debugPrint('串 ${postId.toPostNumber()} 有图片，开始获取其引用');

      try {
        final reference = await XdnmbClientService.to.client
            .getReference(postId, mainPostId: mainPostId);
        if (reference.hasImage) {
          _images[postId] = ReferenceImageCache(
              image: reference.image, imageExtension: reference.imageExtension);
        } else {
          _images[postId] = null;
        }
      } catch (e) {
        final message = exceptionMessage(e);
        if (message.contains('该串不存在')) {
          _images[postId] = null;
        }

        rethrow;
      }
    }

    return _images[postId];
  }

  final String image;

  final String imageExtension;

  const ReferenceImageCache(
      {required this.image, required this.imageExtension});

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is ReferenceImageCache &&
          image == other.image &&
          imageExtension == other.imageExtension);

  @override
  int get hashCode => Object.hash(image, imageExtension);
}

String _imageFilename(Uint8List imageData) {
  final time = filenameFromTime();
  final mimeType = lookupMimeType(time, headerBytes: imageData);
  if (mimeType == null) {
    return time;
  }
  final imageType = ImageType.fromMimeType(mimeType);

  return imageType != null
      ? '$time.${imageType.extension()}'
      : '$time.${extensionFromMime(mimeType)}';
}

String hashImage(String imageName, [int? length]) {
  assert(length == null || (length > 0 && length <= 64));

  final hash = _imageHashMap[imageName];

  if (hash == null) {
    final digest =
        sha512256Hash(imageName, salt: PersistentDataService.to.imageHashSalt);
    _imageHashMap[imageName] = digest;

    return digest.substring(0, length);
  } else {
    return hash.substring(0, length);
  }
}

class ImageConfig {
  static const int minQuality = 1;

  static const int maxQuality = 100;

  static const int defaultRotate = 0;

  static const int rotateCycle = 360;

  final int _width;

  final int _height;

  int? _minWidth;

  int? _minHeight;

  int? _quality;

  int? _rotate;

  bool mirror;

  ImageConfig({required int width, required int height})
      : assert(width > 0 && height > 0),
        _width = width,
        _height = height,
        mirror = false;

  ImageConfig._inner(
      {required int width,
      required int height,
      required int? minWidth,
      required int? minHeight,
      required int? quality,
      required int? rotate,
      required this.mirror})
      : _width = width,
        _height = height,
        _minWidth = minWidth,
        _minHeight = minHeight,
        _quality = quality,
        _rotate = rotate;

  int get width => _width;

  int get height => _height;

  int get minWidth => _minWidth ?? _width;

  int get minHeight => _minHeight ?? _height;

  int get quality => _quality ?? maxQuality;

  int get rotate => _rotate ?? defaultRotate;

  bool get needModified =>
      minWidth != width ||
      minHeight != height ||
      quality != maxQuality ||
      rotate % rotateCycle != 0 ||
      mirror;

  bool get needCompressed =>
      minWidth != width ||
      minHeight != height ||
      quality != maxQuality ||
      rotate % rotateCycle != 0;

  set minWidth(int width) {
    assert(width > 0);

    _minWidth = width;
  }

  set minHeight(int height) {
    assert(height > 0);

    _minHeight = height;
  }

  set quality(int quality) {
    assert(quality >= minQuality && quality <= maxQuality);

    _quality = quality;
  }

  set rotate(int rotate) {
    _rotate = rotate;
  }

  ImageConfig copy() => ImageConfig._inner(
      width: _width,
      height: _height,
      minWidth: _minWidth,
      minHeight: _minHeight,
      quality: _quality,
      rotate: _rotate,
      mirror: mirror);
}

/// 发图大小上限 2MB，超过自动压缩。
const int maxImageBytes = 2 * 1024 * 1024;

String formatImageBytes(int bytes) {
  if (bytes < 1024) {
    return '$bytes B';
  } else if (bytes < 1024 * 1024) {
    return '${(bytes / 1024).toStringAsFixed(0)} KB';
  } else {
    return '${(bytes / 1024 / 1024).toStringAsFixed(2)} MB';
  }
}

Uint8List _compressToLimit((Uint8List, ImageType) data) {
  final (imageData, imageType) = data;
  var image = _getImageFromData(imageData, imageType);
  // 透明底转白底，避免转 JPEG 后变黑
  if (image.hasAlpha) {
    final background = img.Image(
        width: image.width, height: image.height, numChannels: 3);
    img.fill(background, color: img.ColorRgb8(255, 255, 255));
    image = img.compositeImage(background, image);
  }
  for (final quality in [85, 70, 55, 40]) {
    final encoded = img.encodeJpg(image, quality: quality);
    if (encoded.lengthInBytes <= maxImageBytes) {
      return encoded;
    }
  }
  // 降质量还超就逐步缩小尺寸
  while (image.width > 320 && image.height > 320) {
    image = img.copyResize(image,
        width: (image.width * 0.8).floor(),
        height: (image.height * 0.8).floor());
    final encoded = img.encodeJpg(image, quality: 70);
    if (encoded.lengthInBytes <= maxImageBytes) {
      return encoded;
    }
  }
  return img.encodeJpg(image, quality: 40);
}

Future<Image> getImage(Uint8List imageData, [ImageConfig? config]) async {
  final time = filenameFromTime();
  final mimeType = lookupMimeType(time, headerBytes: imageData);
  if (mimeType != null) {
    final imageType = ImageType.fromMimeType(mimeType);
    if (imageType != null) {
      if (imageType != ImageType.gif && config != null) {
        if (!kIsWeb &&
            (GetPlatform.isAndroid || GetPlatform.isIOS || GetPlatform.isMacOS)) {
          imageData = await _nativeCompressImage(imageData, imageType, config);
        } else {
          imageData =
              await compute(_dartCompressImage, (imageData, imageType, config));
        }
      }

      // 超过 2MB 自动压缩到限制内
      if (imageData.lengthInBytes > maxImageBytes) {
        imageData = await compute(_compressToLimit, (imageData, imageType));
        return Image('$time.jpg', imageData, ImageType.jpeg);
      }

      return Image('$time.${imageType.extension()}', imageData, imageType);
    } else {
      throw '无效的图片格式：$mimeType';
    }
  } else {
    throw '无效的图片格式';
  }
}

Future<Uint8List> _nativeCompressImage(
    Uint8List imageData, ImageType imageType, ImageConfig config) async {
  if (config.needModified) {
    if (config.mirror) {
      imageData = await compute((data) {
        final (imageData, imageType) = data;

        var image = _getImageFromData(imageData, imageType);
        image = img.flipHorizontal(image);

        return _getDataFromImage(image, imageType);
      }, (imageData, imageType));
    }

    if (config.needCompressed) {
      return await FlutterImageCompress.compressWithList(imageData,
          minWidth: config.minWidth,
          minHeight: config.minHeight,
          quality: config.quality,
          rotate: config.rotate,
          format: CompressFormat.jpeg);
    } else {
      return imageData;
    }
  } else {
    return imageData;
  }
}

Uint8List _dartCompressImage((Uint8List, ImageType, ImageConfig) data) {
  final (imageData, imageType, config) = data;

  if (config.needModified) {
    var image = _getImageFromData(imageData, imageType);

    if (config.mirror) {
      image = img.flipHorizontal(image);
    }

    if (config.needCompressed) {
      final scale = _getScale(
          config.width, config.height, config.minWidth, config.minHeight);
      image = img.copyResize(image,
          width: (config.width * scale).floor(),
          height: (config.height * scale).floor());
      image = img.copyRotate(image, angle: config.rotate);

      return img.encodeJpg(image, quality: config.quality);
    } else {
      return _getDataFromImage(image, imageType);
    }
  } else {
    return imageData;
  }
}

img.Image _getImageFromData(Uint8List imageData, ImageType imageType) {
  if (imageType == ImageType.jpeg) {
    return img.decodeJpg(imageData)!;
  } else if (imageType == ImageType.png) {
    return img.decodePng(imageData)!;
  } else if (imageType == ImageType.gif) {
    return img.decodeGif(imageData)!;
  } else {
    throw '无法处理的图片格式：$imageType';
  }
}

Uint8List _getDataFromImage(img.Image image, ImageType imageType) {
  if (imageType == ImageType.jpeg) {
    return img.encodeJpg(image, quality: 100);
  } else if (imageType == ImageType.png) {
    return img.encodePng(image);
  } else {
    throw '无法处理的图片格式：$imageType';
  }
}

double _getScale(
  int width,
  int height,
  int minWidth,
  int minHeight,
) {
  assert(width > 0 && height > 0 && minWidth > 0 && minHeight > 0);

  final scaleW = minWidth / width;
  final scaleH = minHeight / height;
  final scale = min(1.0, max(scaleW, scaleH));

  return scale;
}

Future<Uint8List?> loadImage(PostBase post) => loadPlatformImage(post);

Future<void> savePostImage(PostBase post) => savePlatformPostImage(post);

Future<bool> saveImageData(Uint8List imageData, [String? imageName]) =>
    savePlatformImageData(imageData, imageName ?? _imageFilename(imageData));

Widget loadingThumbImageIndicatorBuilder(
        BuildContext context, String url, DownloadProgress progress) =>
    progress.progress != null
        ? CircularProgressIndicator(value: progress.progress)
        : const SizedBox.shrink();

Widget loadingLargeImageIndicatorBuilder(DownloadProgress progress) =>
    progress.progress != null
        ? Center(
            child: CircularProgressIndicator(value: progress.progress),
          )
        : const SizedBox.shrink();

Widget loadingImageErrorBuilder(
    BuildContext context, String? url, dynamic error,
    {bool showError = true}) {
  if (showError) {
    showToast('图片加载失败：$error');
  } else {
    debugPrint(url != null ? '图片 $url 加载失败：$error' : '图片加载失败：$error');
  }

  return const Center(
    child: Text('图片加载失败', style: AppTheme.boldRed),
  );
}

final Matrix4 identityMatrix = Matrix4.identity();

final Matrix4 _mirrorMatrix = Matrix4.identity()..rotateY(pi);

Matrix4 mirrorTransform(bool mirror) => mirror ? _mirrorMatrix : identityMatrix;
