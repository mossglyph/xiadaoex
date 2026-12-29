# 字体包按需下载

内置字体不再随包分发，改为用户选择内置字体时按需下载字体包。

## 字体包内容

- `NotoSansSC.ttf`：Noto Sans SC 可变字体，字重 100 到 900，
  来源 google/fonts 仓库 `ofl/notosanssc`。
- `GoNotoCJKCore.ttf`：颜文字生僻符号兜底，
  来源 go-noto-universal（去韩文版）。
- `licenses/NotoSansSC-OFL.txt`：OFL 许可证。

随包内置的四个小字体（加拿大原住民音节、泰文、Tagbanwa、Batak）
永远在回退链末尾，系统字体模式下颜文字也不缺字。

## 发布字体包

两个镜像必须放同一份字节，应用竞速测速选源、换源断点续传。

1. 把 `NotoSansSC.ttf`、`GoNotoCJKCore.ttf`、`licenses/` 打成
   `xiadaoex-fonts-v1.zip`。
2. 计算字节数和 SHA-256，更新
   `lib/app/data/services/font_pack.dart` 里 `FontPackManifest`
   的 `sizeBytes` 与 `sha256`，随应用版本一起发布。
3. GitHub 发布专用 Release（不触发六平台 CI）：

   ```powershell
   gh release create fonts-v1 D:\Script\xiadaoex\xiadaoex-fonts-v1.zip `
     --repo mossglyph/xiadaoex --title "字体包 fonts-v1" `
     --notes "内置字体包：Noto Sans SC 可变字体 + Go Noto CJKCore"
   ```

4. Gitee 镜像仓库发布同名 Release 并上传同一份 zip：
   打开 https://gitee.com/mossglyph/xiadaoex/releases 新建发行版，
   标签 `fonts-v1`，附件上传同一份 `xiadaoex-fonts-v1.zip`。
5. 发布后核对两个下载地址都能 Range 请求：

   - https://gitee.com/mossglyph/xiadaoex/releases/download/fonts-v1/xiadaoex-fonts-v1.zip
   - https://github.com/mossglyph/xiadaoex/releases/download/fonts-v1/xiadaoex-fonts-v1.zip

## 更新字体包

字体有更新时递增版本号（`fonts-v2`、资产名同步改），
更新清单常量后随应用发布；旧包保留在 Release 里，
旧版本应用仍能下载。
