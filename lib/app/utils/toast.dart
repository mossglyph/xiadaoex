import 'package:flutter/material.dart';
import 'package:flutter_easyloading/flutter_easyloading.dart';

const EasyLoadingToastPosition appToastPosition =
    EasyLoadingToastPosition.bottom;

Future<void> showToast(String message) {
  debugPrint(message);

  return EasyLoading.showToast(message, toastPosition: appToastPosition);
}
