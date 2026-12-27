import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:pro_image_editor/pro_image_editor.dart';

import '../utils/image.dart';
import '../widgets/color.dart';

class PaintController extends GetxController {
  final Rxn<Uint8List> image;

  final bool canReturnImageData;

  PaintController([Uint8List? image, this.canReturnImageData = true])
      : image = Rxn(image);
}

class PaintBinding implements Bindings {
  @override
  void dependencies() {
    Get.put(Get.arguments != null
        ? Get.arguments as PaintController
        : PaintController());
  }
}

class PaintView extends GetView<PaintController> {
  const PaintView({super.key});

  Future<Uint8List> _blankImage(BuildContext context) async {
    final size = MediaQuery.sizeOf(context);
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    canvas.drawPaint(Paint()..color = Colors.white);
    final image = await recorder
        .endRecording()
        .toImage(size.width.floor(), size.height.floor());
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    return data!.buffer.asUint8List();
  }

  Widget _editor(Uint8List bytes) => ProImageEditor.memory(
        bytes,
        callbacks: ProImageEditorCallbacks(
          onImageEditingComplete: (editedBytes) async {
            if (controller.canReturnImageData) {
              Get.back<Uint8List>(result: editedBytes);
            } else {
              await saveImageData(editedBytes);
              Get.back<Uint8List>();
            }
          },
          onCloseEditor: (_) => Get.back<Uint8List>(),
        ),
        configs: const ProImageEditorConfigs(
          mainEditor: MainEditorConfigs(
            tools: [
              SubEditorMode.paint,
              SubEditorMode.text,
              SubEditorMode.cropRotate,
              SubEditorMode.blur,
              SubEditorMode.emoji,
            ],
          ),
          i18n: I18n(
            cancel: '取消',
            undo: '撤销',
            redo: '重做',
            done: '完成',
            remove: '删除',
            doneLoadingMsg: '正在生成图片',
          ),
        ),
      );

  @override
  Widget build(BuildContext context) => ColoredSafeArea(
        child: controller.image.value != null
            ? _editor(controller.image.value!)
            : FutureBuilder<Uint8List>(
                future: _blankImage(context),
                builder: (context, snapshot) => snapshot.hasData
                    ? _editor(snapshot.data!)
                    : const Scaffold(
                        body: Center(child: CircularProgressIndicator()),
                      ),
              ),
      );
}
