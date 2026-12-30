import 'dart:io';

import 'package:device_info_plus/device_info_plus.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:permission_handler/permission_handler.dart';

/// 文件 / 文件夹选择：安卓选文件优先委托 OS 文件管理器，
/// OS 不支持或委托失败时才回退谷歌选择器（file_picker / DocumentsUI）。
/// 选文件夹各平台都委托系统选择器，安卓就是谷歌选择器。
const MethodChannel _osPickerChannel = MethodChannel('os_file_picker');

class OsPickedFile {
  final String path;
  final String name;

  const OsPickedFile({required this.path, required this.name});

  Future<Uint8List> readAsBytes() => File(path).readAsBytes();
}

/// 选单个文件。用户取消返回 null，不回退；OS 委托失败才回退谷歌。
Future<OsPickedFile?> pickFileOsFirst({
  String? dialogTitle,
  String? initialDirectory,
  FileType type = FileType.any,
  List<String>? allowedExtensions,
}) async {
  if (GetPlatform.isAndroid) {
    try {
      final result = await _osPickerChannel.invokeMapMethod<String, dynamic>(
        'pickFile',
        {'allowedExtensions': allowedExtensions},
      );
      if (result != null) {
        if (result['cancelled'] == true) {
          return null;
        }
        final path = result['path'] as String?;
        if (path != null) {
          return OsPickedFile(
              path: path, name: result['name'] as String? ?? path);
        }
      }
    } on PlatformException {
      // OS 委托失败，走谷歌兜底
    }
  }
  final file = await FilePicker.pickFile(
    dialogTitle: dialogTitle,
    initialDirectory: initialDirectory,
    type: type,
    allowedExtensions: allowedExtensions,
    windowsOptions: const WindowsOptions(lockParentWindow: true),
    linuxOptions: const LinuxOptions(lockParentWindow: true),
  );
  final path = file?.path;
  if (file == null || path == null) {
    return null;
  }
  return OsPickedFile(path: path, name: file.name);
}

/// 安卓 11 或以上版本往选好的文件夹里写文件需要
/// `MANAGE_EXTERNAL_STORAGE` 权限，其他平台不需要。
/// 返回是否已经拿到权限。
Future<bool> requestFolderWritePermission() async {
  if (kIsWeb || !GetPlatform.isAndroid) return true;
  if ((await DeviceInfoPlugin().androidInfo).version.sdkInt < 30) {
    return true;
  }
  PermissionStatus status = await Permission.manageExternalStorage.status;
  if (status.isDenied) {
    status = await Permission.manageExternalStorage.request();
  }
  return status.isGranted;
}

/// 选文件夹。各平台都委托系统选择器，安卓是谷歌选择器
/// （DocumentsUI），返回转换好的真实路径，调用方写文件前
/// 已经先要了存储权限。用户取消返回 null。
Future<String?> getDirectoryPathOsFirst({
  String? dialogTitle,
  String? initialDirectory,
}) {
  // ignore: deprecated_member_use
  return FilePicker.getDirectoryPath(
    dialogTitle: dialogTitle,
    initialDirectory: initialDirectory,
  );
}

