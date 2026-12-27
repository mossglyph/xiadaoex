import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_colorpicker/flutter_colorpicker.dart';
import 'package:flutter_drawing_board/flutter_drawing_board.dart';
import 'package:get/get.dart';

import '../utils/image.dart';
import '../utils/responsive.dart';
import '../utils/toast.dart';
import '../widgets/color.dart';
import '../widgets/dialog.dart';
import '../widgets/image.dart';

class PaintController extends GetxController {
  final Rxn<Uint8List> image;

  final bool canReturnImageData;

  final DrawingController drawingController = DrawingController();

  PaintController([Uint8List? image, this.canReturnImageData = true])
      : image = Rxn(image);

  @override
  void onClose() {
    drawingController.dispose();
    super.onClose();
  }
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

  Future<Uint8List?> _exportImage() async {
    showToast('正在生成涂鸦');
    final data = await controller.drawingController
        .getImageData(format: ui.ImageByteFormat.png);
    return data?.buffer.asUint8List();
  }

  Future<void> _saveImage() async {
    final data = await _exportImage();
    if (data != null) {
      await saveImageData(data);
    } else {
      showToast('导出图片数据失败');
    }
  }

  void _pickColor(BuildContext context) {
    Color? picked;
    Get.dialog(
      ConfirmCancelDialog(
        contentWidget: HueRingPicker(
          pickerColor: controller.drawingController.drawConfig.value.color,
          onColorChanged: (value) => picked = value,
          enableAlpha: true,
          displayThumbColor: true,
        ),
        onConfirm: () {
          if (picked != null) {
            controller.drawingController.setStyle(color: picked);
          }
          Get.back();
        },
        onCancel: Get.back,
      ),
    );
  }

  Widget _board() => Obx(
        () => DrawingBoard(
          controller: controller.drawingController,
          background: controller.image.value != null
              ? Image.memory(controller.image.value!, fit: BoxFit.contain)
              : Container(color: Colors.white),
        ),
      );

  List<Widget> _tools(BuildContext context) => [
        DefaultToolItem.pen(),
        DefaultToolItem.brush(),
        DefaultToolItem.straightLine(),
        DefaultToolItem.rectangle(),
        DefaultToolItem.circle(),
        DefaultToolItem.eraser(),
        DefaultActionItem(
          childBuilder: (context, drawingController) => ValueListenableBuilder(
            valueListenable: drawingController.drawConfig,
            builder: (context, config, child) => Icon(
              Icons.color_lens,
              color: config.color,
            ),
          ),
          onTap: (_) => _pickColor(context),
        ),
      ];

  List<Widget> _actions() => [
        DefaultActionItem.slider(),
        DefaultActionItem.undo(),
        DefaultActionItem.redo(),
        DefaultActionItem.turn(),
        DefaultActionItem.clear(),
      ];

  /// Responsive 工具栏：宽屏右侧竖排，窄屏底部横排换行。
  Widget _body(BuildContext context) {
    final isWide = AppResponsive.isWide(context);
    final drawingController = controller.drawingController;
    if (isWide) {
      return Row(
        children: [
          Expanded(child: _board()),
          SizedBox(
            width: 64,
            child: SingleChildScrollView(
              child: Column(
                children: [
                  DrawingBar(
                    controller: drawingController,
                    style: const VerticalToolsBarStyle(spacing: 4),
                    tools: _tools(context),
                  ),
                  DrawingBar(
                    controller: drawingController,
                    style: const VerticalToolsBarStyle(spacing: 4),
                    tools: _actions(),
                  ),
                ],
              ),
            ),
          ),
        ],
      );
    }
    return Column(
      children: [
        Expanded(child: _board()),
        DrawingBar(
          controller: drawingController,
          style: const WrapToolsBarStyle(spacing: 4, runSpacing: 4),
          tools: [..._tools(context), ..._actions()],
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) => PopScope(
        canPop: false,
        onPopInvokedWithResult: (didPop, result) async {
          if (didPop) {
            return;
          }

          if (controller.drawingController.canUndo()) {
            final result = await Get.dialog(ApplyImageDialog(
              onApply: controller.canReturnImageData
                  ? () async {
                      final data = await _exportImage();
                      if (data != null) {
                        Get.back(result: data);
                      } else {
                        showToast('导出图片数据失败');
                      }
                    }
                  : null,
              onSave: !controller.canReturnImageData
                  ? () async {
                      Get.back(result: true);
                      await _saveImage();
                    }
                  : null,
              onCancel: () => Get.back(result: false),
              onNotSave: () => Get.back(result: true),
            ));

            if (result is bool && result) {
              Get.back<Uint8List>();
            } else if (result is Uint8List) {
              Get.back<Uint8List>(result: result);
            }
          } else {
            Get.back<Uint8List>();
          }
        },
        child: ColoredSafeArea(
          child: Scaffold(
            appBar: AppBar(
              title: const Text('涂鸦'),
              actions: [
                PickImageBytes(onPickImage: (picked) {
                  controller.image.value = picked.bytes;
                  controller.drawingController.clear();
                }),
                IconButton(
                  onPressed: _saveImage,
                  icon: const Icon(Icons.save),
                ),
                if (controller.canReturnImageData)
                  IconButton(
                    onPressed: () async {
                      final data = await _exportImage();
                      if (data != null) {
                        Get.back<Uint8List>(result: data);
                      } else {
                        showToast('导出图片数据失败');
                      }
                    },
                    icon: const Icon(Icons.check),
                  ),
              ],
            ),
            body: _body(context),
          ),
        ),
      );
}
