import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nmbxd/app/widgets/desktop_interactions.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('修饰键状态残留防护', () {
    late int syncCount;

    setUp(() {
      syncCount = 0;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.keyboard, (call) async {
        if (call.method == 'getKeyboardState') {
          syncCount++;
          return <int, int>{};
        }
        return null;
      });
    });

    tearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.keyboard, null);
    });

    testWidgets('应用回到前台时同步键盘状态，清除失焦期间残留的修饰键',
        (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: DesktopGlobalInputWrapper(child: SizedBox.expand()),
        ),
      );

      tester.binding.handleAppLifecycleStateChanged(
        AppLifecycleState.paused,
      );
      await tester.pump();
      expect(syncCount, 0);

      tester.binding.handleAppLifecycleStateChanged(
        AppLifecycleState.resumed,
      );
      await tester.pump();
      expect(syncCount, 1);
    });

    testWidgets('鼠标按下时同步键盘状态，普通单击不被误判为 Ctrl+点击',
        (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: DesktopGlobalInputWrapper(child: SizedBox.expand()),
        ),
      );

      final gesture = await tester.createGesture(
        kind: PointerDeviceKind.mouse,
      );
      await gesture.down(const Offset(10, 10));
      await tester.pump();
      expect(syncCount, greaterThanOrEqualTo(1));
      await gesture.up();
    });
  });
}
