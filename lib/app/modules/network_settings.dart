import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../data/services/settings.dart';
import '../data/services/xdnmb_client.dart';
import '../utils/http_client.dart';
import '../utils/responsive.dart';
import '../widgets/dialog.dart';
import '../widgets/listenable.dart';

class _UseBackupApi extends StatelessWidget {
  const _UseBackupApi();

  @override
  Widget build(BuildContext context) {
    final settings = SettingsService.to;
    final client = XdnmbClientService.to.client;

    return ListenBuilder(
      listenable: settings.useBackupApiListenable,
      builder: (context, child) => SwitchListTile(
        // autocorrect: false
        title: const Text('使用X岛备用API'),
        // autocorrect: true
        value: settings.useBackupApi,
        onChanged: (value) {
          client.useBackupApi(value);
          settings.useBackupApi = value;
        },
      ),
    );
  }
}

class _ConnectionTimeout extends StatelessWidget {
  const _ConnectionTimeout();

  @override
  Widget build(BuildContext context) {
    final settings = SettingsService.to;

    return ListenBuilder(
      listenable: settings.connectionTimeoutListenable,
      builder: (context, child) => ListTile(
        title: const Text('连接超时'),
        trailing: Text('${settings.connectionTimeout}'),
        onTap: () async {
          final n = await Get.dialog<int>(NumRangeDialog<int>(
              text: '超时秒数', initialValue: settings.connectionTimeout, min: 1));

          if (n != null) {
            settings.connectionTimeout = n;
            XdnmbHttpClient.updateConnectionTimeout(
                SettingsService.connectionTimeoutSecond);
            XdnmbClientService.to.client.connectionTimeout =
                SettingsService.connectionTimeoutSecond;
          }
        },
      ),
    );
  }
}

class _WebProxySettings extends StatelessWidget {
  const _WebProxySettings();

  @override
  Widget build(BuildContext context) {
    final settings = SettingsService.to;

    return ListenBuilder(
      listenable: settings.webProxyListenable,
      builder: (context, child) {
        final proxyUrl = settings.webProxyUrl;
        final hasProxy = proxyUrl.isNotEmpty;

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Divider(height: 10.0, thickness: 1.0),
            ListTile(
              title: const Text('反向代理网关地址'),
              subtitle: Text(hasProxy ? proxyUrl : '未配置，留空则直连'),
              trailing: const Icon(Icons.edit_outlined),
              onTap: () async {
                final textController = TextEditingController(text: proxyUrl);
                final result = await Get.dialog<String>(
                  AlertDialog(
                    title: const Text('反向代理网关地址'),
                    titlePadding:
                        const EdgeInsets.fromLTRB(20.0, 18.0, 20.0, 0.0),
                    contentPadding:
                        const EdgeInsets.fromLTRB(20.0, 14.0, 20.0, 8.0),
                    buttonPadding:
                        const EdgeInsets.symmetric(horizontal: 4.0),
                    content: ConstrainedBox(
                      constraints: const BoxConstraints(
                          maxWidth: AppResponsive.dialogContentMaxWidth),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          TextField(
                            controller: textController,
                            autofocus: true,
                            decoration: const InputDecoration(
                              hintText: '例如 http://127.0.0.1:8787/proxy 或 /proxy',
                              helperText: '留空则直连，仅网页版需要。',
                            ),
                            onSubmitted: (v) => Get.back<String>(result: v),
                          ),
                        ],
                      ),
                    ),
                    actions: [
                      TextButton(
                        onPressed: () {
                          textController.text =
                              SettingsService.defaultWebProxyUrl;
                        },
                        child: const Text('恢复默认'),
                      ),
                      OutlinedButton(
                        onPressed: () => Get.back<String>(),
                        child: const Text('取消'),
                      ),
                      ElevatedButton(
                        onPressed: () =>
                            Get.back<String>(result: textController.text),
                        child: const Text('确定'),
                      ),
                    ],
                  ),
                );

                if (result != null) {
                  settings.webProxyUrl = result;
                  await XdnmbClientService.to.reloadNetwork();
                }
              },
            ),
            SwitchListTile(
              title: const Text('通过反向代理加载图片'),
              value: settings.proxyImages,
              onChanged: hasProxy ? (v) => settings.proxyImages = v : null,
            ),
          ],
        );
      },
    );
  }
}

class NetworkSettingsView extends StatelessWidget {
  /// 宽屏设置主从分栏中嵌入右侧时为 true，不显示返回按钮。
  final bool embedded;

  const NetworkSettingsView({super.key, this.embedded = false});

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: embedded ? null : AppBar(
          automaticallyImplyLeading: !embedded,
          title: const Text('网络设置'),
        ),
        body: Center(
          child: ConstrainedBox(
            constraints: BoxConstraints(
                maxWidth: embedded ? double.infinity : 760.0),
            child: ListView(
              children: const [
                _UseBackupApi(),
                _ConnectionTimeout(),
                // 反向代理只为网页版绕浏览器跨域限制，原生平台直连，不显示这一项。
                if (kIsWeb) _WebProxySettings(),
              ],
            ),
          ),
        ),
      );
}
