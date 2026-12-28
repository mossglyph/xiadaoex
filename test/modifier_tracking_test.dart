import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nmbxd/app/utils/debug_log.dart';
import 'package:nmbxd/app/utils/desktop_interaction.dart';

KeyDownEvent _down(PhysicalKeyboardKey physical, LogicalKeyboardKey logical) =>
    KeyDownEvent(
      physicalKey: physical,
      logicalKey: logical,
      timeStamp: Duration.zero,
    );

KeyUpEvent _up(PhysicalKeyboardKey physical, LogicalKeyboardKey logical) =>
    KeyUpEvent(
      physicalKey: physical,
      logicalKey: logical,
      timeStamp: Duration.zero,
    );

void main() {
  setUp(DesktopInteractionHub.clearTrackedModifiers);
  tearDown(DesktopInteractionHub.clearTrackedModifiers);

  test('Ctrl 按下和松开正确维护状态', () {
    expect(DesktopInteractionHub.isCtrlOrMetaPressed(), isFalse);
    DesktopInteractionHub.trackModifierKeyEvent(
      _down(PhysicalKeyboardKey.controlLeft, LogicalKeyboardKey.controlLeft),
    );
    expect(DesktopInteractionHub.isCtrlOrMetaPressed(), isTrue);
    DesktopInteractionHub.trackModifierKeyEvent(
      _up(PhysicalKeyboardKey.controlLeft, LogicalKeyboardKey.controlLeft),
    );
    expect(DesktopInteractionHub.isCtrlOrMetaPressed(), isFalse);
  });

  test('失焦清空残留的 Ctrl 状态', () {
    DesktopInteractionHub.trackModifierKeyEvent(
      _down(PhysicalKeyboardKey.controlLeft, LogicalKeyboardKey.controlLeft),
    );
    DesktopInteractionHub.clearTrackedModifiers('lifecycle inactive');
    expect(DesktopInteractionHub.isCtrlOrMetaPressed(), isFalse);
  });

  test('引擎状态校准清掉残留并认真实按下的键', () {
    DesktopInteractionHub.trackModifierKeyEvent(
      _down(PhysicalKeyboardKey.controlLeft, LogicalKeyboardKey.controlLeft),
    );
    // 引擎说没有任何键按下，残留状态必须被清掉。
    DesktopInteractionHub.applyEngineKeyboardState({});
    expect(DesktopInteractionHub.isCtrlOrMetaPressed(), isFalse);

    // 引擎说 Ctrl 真的按着，状态应为真。
    DesktopInteractionHub.applyEngineKeyboardState({
      PhysicalKeyboardKey.controlLeft.usbHidUsage:
          LogicalKeyboardKey.controlLeft.keyId,
    });
    expect(DesktopInteractionHub.isCtrlOrMetaPressed(), isTrue);

    // 引擎查询失败返回 null 时保留现有状态。
    DesktopInteractionHub.applyEngineKeyboardState(null);
    expect(DesktopInteractionHub.isCtrlOrMetaPressed(), isTrue);
  });

  test('Windows 上 Win 键不触发后台打开，Ctrl 才触发', () {
    DesktopInteractionHub.debugPlatformOverride = TargetPlatform.windows;
    addTearDown(() => DesktopInteractionHub.debugPlatformOverride = null);
    // 引擎残留的假左 Win 键（usbHidUsage 458979）不能被校准塞回来。
    DesktopInteractionHub.applyEngineKeyboardState({
      PhysicalKeyboardKey.metaLeft.usbHidUsage:
          LogicalKeyboardKey.metaLeft.keyId,
    });
    expect(DesktopInteractionHub.isCtrlOrMetaPressed(), isFalse);
    DesktopInteractionHub.trackModifierKeyEvent(
      _down(PhysicalKeyboardKey.metaLeft, LogicalKeyboardKey.metaLeft),
    );
    expect(DesktopInteractionHub.isCtrlOrMetaPressed(), isFalse);
    DesktopInteractionHub.trackModifierKeyEvent(
      _down(PhysicalKeyboardKey.controlLeft, LogicalKeyboardKey.controlLeft),
    );
    expect(DesktopInteractionHub.isCtrlOrMetaPressed(), isTrue);
  });

  test('macOS 上 Cmd 触发后台打开，Ctrl 不触发', () {
    DesktopInteractionHub.debugPlatformOverride = TargetPlatform.macOS;
    addTearDown(() => DesktopInteractionHub.debugPlatformOverride = null);
    DesktopInteractionHub.trackModifierKeyEvent(
      _down(PhysicalKeyboardKey.controlLeft, LogicalKeyboardKey.controlLeft),
    );
    expect(DesktopInteractionHub.isCtrlOrMetaPressed(), isFalse);
    DesktopInteractionHub.trackModifierKeyEvent(
      _down(PhysicalKeyboardKey.metaLeft, LogicalKeyboardKey.metaLeft),
    );
    expect(DesktopInteractionHub.isCtrlOrMetaPressed(), isTrue);
  });

  test('调试日志默认关闭', () {
    expect(DebugLog.enabled, isFalse);
  });
}
