import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:pro_image_editor/pro_image_editor.dart';

import '../utils/image.dart';
import '../utils/toast.dart';
import '../widgets/color.dart';

class PaintController extends GetxController {
  final Rxn<Uint8List> image;

  final bool canReturnImageData;

  /// pro_image_editor 点「完成」时会先回调 onImageEditingComplete，
  /// 紧接着又回调 onCloseEditor。两边都 Get.back() 会连退两页，
  /// 把调用方页面也弹掉，涂鸦结果就丢了。所以退页只允许一次。
  bool _popped = false;

  /// 生成失败时不退页，但要吞掉紧随其后的那次 onCloseEditor，
  /// 让用户留在编辑器里重试。
  bool _ignoreNextClose = false;

  PaintController([Uint8List? image, this.canReturnImageData = true])
      : image = Rxn(image);

  @override
  void onInit() {
    super.onInit();
    _popped = false;
    _ignoreNextClose = false;
  }

  void _popOnce([Uint8List? result]) {
    if (_popped) {
      return;
    }
    _popped = true;
    Get.back<Uint8List>(result: result);
  }

  Future<void> onEditingComplete(Uint8List editedBytes) async {
    if (editedBytes.isEmpty) {
      _ignoreNextClose = true;
      showToast('生成涂鸦失败，请重试');
      return;
    }
    if (canReturnImageData) {
      _popOnce(editedBytes);
    } else {
      await saveImageData(editedBytes);
      _popOnce();
    }
  }

  void onEditorClose() {
    if (_ignoreNextClose) {
      _ignoreNextClose = false;
      return;
    }
    _popOnce();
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
          onImageEditingComplete: controller.onEditingComplete,
          onCloseEditor: (_) => controller.onEditorClose(),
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
            importStateHistoryMsg: '正在初始化编辑器',
            paintEditor: I18nPaintEditor(
              moveAndZoom: '缩放',
              bottomNavigationBarText: '涂鸦',
              freestyle: '自由画',
              freestyleArrowStart: '自由画（起点箭头）',
              freestyleArrowEnd: '自由画（终点箭头）',
              freestyleArrowStartEnd: '自由画（双向箭头）',
              arrow: '箭头',
              line: '直线',
              rectangle: '矩形',
              circle: '圆形',
              dashLine: '虚线',
              dashDotLine: '点划线',
              hexagon: '六边形',
              polygon: '多边形',
              blur: '模糊',
              pixelate: '马赛克',
              custom1: '自定义 1',
              custom2: '自定义 2',
              custom3: '自定义 3',
              lineWidth: '线宽',
              eraser: '橡皮擦',
              toggleFill: '切换填充',
              changeOpacity: '调整不透明度',
              undo: '撤销',
              redo: '重做',
              done: '完成',
              back: '返回',
              smallScreenMoreTooltip: '更多',
              opacity: '不透明度',
              color: '颜色',
              strokeWidth: '线条粗细',
              fill: '填充',
              cancel: '取消',
            ),
            textEditor: I18nTextEditor(
              inputHintText: '输入文字',
              bottomNavigationBarText: '文字',
              back: '返回',
              done: '完成',
              textAlign: '文字对齐',
              fontScale: '字号',
              backgroundMode: '背景模式',
              smallScreenMoreTooltip: '更多',
            ),
            cropRotateEditor: I18nCropRotateEditor(
              bottomNavigationBarText: '裁剪/旋转',
              rotate: '旋转',
              flip: '翻转',
              tilt: '倾斜',
              tiltRotate: '旋转',
              tiltHorizontal: '水平',
              tiltVertical: '垂直',
              ratio: '比例',
              back: '返回',
              done: '完成',
              cancel: '取消',
              undo: '撤销',
              redo: '重做',
              smallScreenMoreTooltip: '更多',
              reset: '重置',
            ),
            blurEditor: I18nBlurEditor(
              bottomNavigationBarText: '模糊',
              back: '返回',
              done: '完成',
            ),
            emojiEditor: I18nEmojiEditor(
              bottomNavigationBarText: '表情',
              search: '搜索表情',
              categoryRecent: '最近使用',
              categorySmileys: '笑脸与人物',
              categoryAnimals: '动物与自然',
              categoryFood: '食物与饮品',
              categoryActivities: '活动',
              categoryTravel: '旅行与地点',
              categoryObjects: '物品',
              categorySymbols: '符号',
              categoryFlags: '旗帜',
            ),
            layerInteraction: I18nLayerInteraction(
              remove: '删除',
              edit: '编辑',
              rotateScale: '旋转与缩放',
            ),
            various: I18nVarious(
              loadingDialogMsg: '请稍候…',
              closeEditorWarningTitle: '关闭涂鸦？',
              closeEditorWarningMessage: '确定要关闭吗？未保存的修改将会丢失。',
              closeEditorWarningConfirmBtn: '确定',
              closeEditorWarningCancelBtn: '取消',
            ),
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
