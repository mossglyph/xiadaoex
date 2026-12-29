import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../data/services/font_pack.dart';
import '../utils/theme.dart';
import '../utils/toast.dart';

/// 确保字体包下载完成，下载中弹进度框，可关掉转后台继续。
/// 返回字体包是否就绪。
Future<bool> ensureFontPack(BuildContext context) async {
  final service = FontPackService.instance;
  if (service.isReady) {
    return true;
  }
  final future = service.ensureDownloaded();
  if (!context.mounted) {
    return future;
  }
  showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (context) => AlertDialog(
      title: const Text('下载字体包'),
      content: ValueListenableBuilder<FontPackState>(
        valueListenable: service.state,
        builder: (context, state, child) {
          if (state.status == FontPackStatus.ready ||
              state.status == FontPackStatus.failed) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (context.mounted && Navigator.of(context).canPop()) {
                Navigator.of(context).pop();
              }
            });
          }
          final percent = (state.progress * 100).round();
          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              LinearProgressIndicator(
                value: state.progress > 0 ? state.progress : null,
              ),
              const SizedBox(height: 12),
              Text(
                state.progress > 0 ? '$percent%' : '正在测速选源',
                style: Theme.of(context).textTheme.bodyMedium,
              ),
            ],
          );
        },
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('后台下载'),
        ),
      ],
    ),
  );
  final ok = await future;
  if (ok) {
    AppTheme.updatePostTextStyles();
    Get.forceAppUpdate();
  }
  return ok;
}

/// 设置里的字体包状态行：状态、进度、下载与删除。
class FontPackTile extends StatelessWidget {
  const FontPackTile({super.key});

  @override
  Widget build(BuildContext context) {
    final service = FontPackService.instance;
    return ValueListenableBuilder<FontPackState>(
      valueListenable: service.state,
      builder: (context, state, child) {
        final sizeText = formatFontPackSize(FontPackManifest.sizeBytes);
        final (statusText, actionText) = switch (state.status) {
          FontPackStatus.notDownloaded => (
            sizeText.isEmpty ? '未下载' : '未下载 · $sizeText',
            '下载',
          ),
          FontPackStatus.downloading => (
            '下载中 ${(state.progress * 100).round()}%',
            null,
          ),
          FontPackStatus.ready => ('已下载', '删除'),
          FontPackStatus.failed => ('下载失败', '重试'),
        };
        return ListTile(
          title: const Text('字体包'),
          subtitle: Text(statusText),
          trailing: actionText == null
              ? const SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : TextButton(
                  onPressed: () => _onAction(context, state.status),
                  child: Text(actionText),
                ),
        );
      },
    );
  }

  Future<void> _onAction(BuildContext context, FontPackStatus status) async {
    final service = FontPackService.instance;
    if (status == FontPackStatus.ready) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('删除字体包'),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('取消'),
            ),
            ElevatedButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: const Text('删除'),
            ),
          ],
        ),
      );
      if (confirmed == true) {
        await service.delete();
        AppTheme.updatePostTextStyles();
        Get.forceAppUpdate();
      }
      return;
    }
    final ok = await ensureFontPack(context);
    if (!ok) {
      showToast('字体包下载失败');
    }
  }
}
