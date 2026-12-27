import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:nmbxd/app/utils/image.dart';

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
}
