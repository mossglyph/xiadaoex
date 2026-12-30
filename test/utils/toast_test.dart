import 'package:flutter_easyloading/flutter_easyloading.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nmbxd/app/utils/toast.dart';

void main() {
  test('toast position is always bottom', () {
    expect(appToastPosition, EasyLoadingToastPosition.bottom);
  });
}
