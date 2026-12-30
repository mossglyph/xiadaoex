import 'package:flutter/foundation.dart';
import 'package:hive_ce/hive.dart';

import '../../modules/edit_post.dart';

part 'draft.g.dart';

/// 草稿数据
@HiveType(typeId: 3)
class PostDraftData extends HiveObject {
  /// 草稿标题
  @HiveField(0, defaultValue: null)
  final String? title;

  /// 草稿名字
  @HiveField(1, defaultValue: null)
  final String? name;

  /// 草稿内容
  @HiveField(2, defaultValue: null)
  final String? content;

  /// 草稿图片（原图字节，未压缩）
  @HiveField(3, defaultValue: null)
  final Uint8List? imageData;

  /// 草稿图片是否加水印
  @HiveField(4, defaultValue: null)
  final bool? isWatermark;

  PostDraftData({
    this.title,
    this.name,
    this.content,
    this.imageData,
    this.isWatermark,
  }) : assert((title?.isNotEmpty ?? false) ||
            (name?.isNotEmpty ?? false) ||
            (content?.isNotEmpty ?? false) ||
            imageData != null);

  PostDraftData.fromController(EditPostController controller)
      : assert(controller.hasText || controller.imageData != null),
        title = controller.title,
        name = controller.name,
        content = controller.content,
        imageData = controller.imageData,
        isWatermark = controller.isWatermark;

  bool get hasImage => imageData != null;

  PostDraftData copy() => PostDraftData(
        title: title,
        name: name,
        content: content,
        imageData: imageData,
        isWatermark: isWatermark,
      );

  /// 备份用的副本：不带图片和水印标记。只有图片、没有文字的
  /// 草稿剥掉图片后是空的，返回 null，备份时跳过。
  PostDraftData? copyWithoutImage() {
    if ((title?.isEmpty ?? true) &&
        (name?.isEmpty ?? true) &&
        (content?.isEmpty ?? true)) {
      return null;
    }
    return PostDraftData(title: title, name: name, content: content);
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is PostDraftData &&
          title == other.title &&
          name == other.name &&
          content == other.content &&
          listEquals(imageData, other.imageData) &&
          isWatermark == other.isWatermark);

  @override
  int get hashCode =>
      Object.hash(title, name, content, imageData?.length, isWatermark);
}
