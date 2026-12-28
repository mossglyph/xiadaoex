import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:fs_picker/fs_picker.dart';
import 'package:material_ui/material_ui.dart' show Colors, Theme;

import 'theme.dart';
import 'package:get/get.dart';

/// 文件 / 文件夹选择：安卓优先委托 OS 文件管理器，
/// OS 不支持或委托失败时才回退谷歌选择器（file_picker / DocumentsUI）。
/// 其他平台直接用 file_picker。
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

/// 选文件夹。安卓用应用内文件浏览器（fs_picker），不委托系统选择器：
/// OS 文件管理器没有公开的选文件夹入口，系统目录选择只有谷歌选择器。
/// 其他平台用 file_picker 的系统原生对话框。用户取消返回 null。
Future<String?> getDirectoryPathOsFirst(
  BuildContext context, {
  String? dialogTitle,
  String? initialDirectory,
}) async {
  if (GetPlatform.isAndroid) {
    final accent = Theme.of(context).brightness == Brightness.dark
        ? AppTheme.primaryColorDark
        : AppTheme.primaryColorLight;
    return FsPicker.pickDirectory(
      context,
      title: dialogTitle,
      initialDirectory: initialDirectory,
      localeCode: 'zh',
      roots: _androidRoots(),
      theme: FsPickerTheme(
        accentColor: accent,
        onAccentColor: Colors.white,
        folderIconColor: accent,
        selectedTileColor: accent.withValues(alpha: 0.15),
      ),
    );
  }
  // ignore: deprecated_member_use
  return FilePicker.getDirectoryPath(
    dialogTitle: dialogTitle,
    initialDirectory: initialDirectory,
  );
}

/// 安卓存储根目录：内部存储只给一个（fs_picker 默认探测会重复），
/// 有 SD 卡等外置卷时再加上。
List<FsRoot> _androidRoots() {
  final roots = <FsRoot>[
    const FsRoot(
      path: '/storage/emulated/0',
      kind: FsRootKind.internalStorage,
    ),
  ];
  try {
    for (final entity in Directory('/storage').listSync()) {
      final name = entity.path.split('/').last;
      if (entity is Directory && name != 'emulated' && name != 'self') {
        roots.add(FsRoot(path: entity.path, kind: FsRootKind.externalStorage));
      }
    }
  } catch (_) {
    // 探测失败只保留内部存储
  }
  return roots;
}

