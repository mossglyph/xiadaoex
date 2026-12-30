# 自动编译与签名

## 触发方式

- 分支规则见项目根目录 `AGENTS.md`：`feat/`、`fix/` 等分支只能合并到 `dev`；
  `main` 加锁，**只能由 `dev` 合并进来**（PR 来源不是 `dev` 会被自动检查拦下，
  直接推送/强推/删除也被分支保护禁止，管理员也不例外）。
- 发布分两批。`dev` 一合并进 `main`，`.github/workflows/build.yml` 先编译
  第一批四个平台：Android、Windows、Linux、Web（mac runner 排队太慢，
  不让它拖住发布）；Release 发布后 `build-apple.yml` 自动编译第二批
  macOS+iOS（单个 job 只排一次队），产物补传到同一个 Release，
  也可在 Actions 页手动指定 tag 补发 Apple 包。
  并把**小版本（第三位）+1**：首次发布出 `0.0.1+1`，下次 `0.0.2+2`，再下次 `0.0.3+3`。
  main 锁着不能回写版本号，所以版本号用 tag 记账：第一批编译成功后
  自动打 `v0.0.1+1` 这样的 tag 并发布同名 GitHub Release（六平台产物最终都挂在
  Release 附件里，应用内更新检查读的就是最新 Release 标签），下次合并在此基础上再 +1。
  想手动跳版本（如 0.1.0）就在 `dev` 里改 `pubspec.yaml`，
  CI 发现 pubspec 版本比最新 tag 新时以 pubspec 为准，不再额外 +1。
- `dev` → `main` 的发布 PR 会先自动编译第一批四个平台做合并前验证
  （用即将发布的版本号，但不打 tag、不发 Release）；验证通过再合并，合并后正式编译、打 tag 并发布 Release。
  合并进 `dev` 的普通 PR 只跑分支规则检查，不编译。
- macOS/iOS job 排队超时被 GitHub 取消（0 步执行）时，
  `retry-queued.yml` 自动重跑失败 job，最多尝试 10 次；代码失败不重试。
  该 workflow 只认 `main` 上的文件，下次 `dev` 合并进 `main` 后生效。
- 流水线文件进 `main` 后，也可以在 Actions 页手动点 `Run workflow` 试跑；
  手动试跑用 pubspec 原版本号，不消耗发布版本、不打 tag、不发 Release。
- 正式发布的产物在仓库 Releases 页下载（长期保留）；每次运行的 Artifacts 里也有，保留 30 天。
  产物名形如 `xiadaoex-0.0.1-1-android`，内含安装包、`SHA256SUMS.txt` 校验和，
  Android 还附 `signing-info.txt`（实际签名证书信息）。

日常流程：从 `dev` 拉 `feat/`/`fix/` 分支开发 → PR 合并回 `dev` 并删分支 →
发布时 `dev` PR 合并进 `main` → 自动编译出包、小版本 +1、打 tag、发布 GitHub Release。

## 签名现状（重要）

流水线已经接好各平台的真签名，但**证书和密码只能放在 GitHub Secrets 里，
不能提交进仓库，也不要发到聊天里**。在仓库
`Settings → Secrets and variables → Actions → New repository secret` 里逐个添加。

没有配对应 Secret 时构建不会失败，而是走兜底并在日志里打黄色警告，
不会假装已签名：

| 平台 | 配好 Secret 后 | 没配时（当前状态） |
| --- | --- | --- |
| Android | 用正式 keystore 签 APK + AAB | debug 密钥签名，**装不上覆盖正式签名版** |
| Windows | 主程序与安装包都做 Authenticode 签名 + 时间戳 | 主程序与安装包都未签名，SmartScreen 会警告 |
| macOS | Developer ID 签名 + 公证（notarize） | 仅 ad-hoc 签名，Gatekeeper 会警告 |
| iOS | 签出可安装的 IPA | 未签名 IPA，供用户用自己的 Apple ID 通过 AltStore / Sideloadly 自签安装（免费账号 7 天续签一次） |
| Linux / Web | GPG 签名校验和文件 | 只有 SHA256 校验和 |

## 各平台要配的 Secrets

### Android

| Secret | 内容 |
| --- | --- |
| `ANDROID_KEYSTORE_BASE64` | keystore 文件的 base64 文本 |
| `ANDROID_KEY_ALIAS` | 密钥别名 |
| `ANDROID_KEY_PASSWORD` | 密钥密码 |
| `ANDROID_STORE_PASSWORD` | keystore 密码 |

如果还没有正式 keystore，在自己电脑上生成一份并**离线备份好**（丢了就再也
无法给已发布的 App 出可覆盖安装的更新）：

```powershell
keytool -genkeypair -v -keystore release.jks -keyalg RSA -keysize 2048 `
  -validity 10000 -alias xiadaoex
# 转 base64 后把输出粘贴到 ANDROID_KEYSTORE_BASE64
[Convert]::ToBase64String([IO.File]::ReadAllBytes('release.jks')) | Set-Clipboard
```

注意：如果这个 App 以前已经用某个 keystore 签名发布过，必须用原来那份，
换新 keystore 的包无法覆盖安装旧版。

本地手动打包时，把 `release.jks` 放到 `android/app/`，并在 `android/key.properties`
写 `storeFile=release.jks`、`keyAlias`、`keyPassword`、`storePassword`
（该文件和 `*.jks` 都已被 `.gitignore` 忽略）。没有 `key.properties` 时
release 构建自动退回 debug 签名，保证 CI 能出包。

本地只打单个架构时，先设置环境变量
`ORG_GRADLE_PROJECT_xiadaoAbiFilters=arm64-v8a`，打出的安装包就只带
该架构的原生库，不会再混入其他架构的插件库。这一项只在本次打包
生效，CI 不设置，拆分包和应用包仍保持全部架构。本地单架构包用
`--target-platform` 指定架构，不要用 `--split-per-abi`，拆分方式会
改写实际 versionCode。

```powershell
$env:ORG_GRADLE_PROJECT_xiadaoAbiFilters = 'arm64-v8a'
flutter build apk --release --target-platform android-arm64 --build-name=0.0.1 --build-number=<构建号>
```

### Windows

| Secret | 内容 |
| --- | --- |
| `WINDOWS_CERT_BASE64` | 代码签名证书 `.pfx` 的 base64 文本 |
| `WINDOWS_CERT_PASSWORD` | `.pfx` 密码 |

Windows 每次发布出两个包：安装版 `xiadaoex-<版本>-windows-x64-setup.exe` 和便携版 `xiadaoex-<版本>-windows-x64-portable.zip`，两个文件都会挂到 GitHub Release 附件里，校验和也同时写进 Windows 产物的 `SHA256SUMS.txt`。安装包由 Inno Setup 编译，脚本在 `windows/installer/xiadaoex.iss`，简体中文语言文件随仓库提供在 `windows/installer/languages/` 目录里，CI 优先使用 runner 预装的 Inno Setup 6，找不到时用 Chocolatey 补装。安装版按系统级安装，默认装到 `C:\Program Files\xiadaoex`，安装时需要管理员权限，开始菜单快捷方式默认创建，桌面快捷方式是安装向导里的可选项，卸载走标准卸载项。安装版与便携版共用同一份用户数据，饼干、设置和历史记录保存在 AppData 应用支持目录里，安装、升级和卸载都不会触碰这些数据。

可信的 Windows 签名需要向证书机构购买 OV/EV 代码签名证书（或用
Azure Trusted Signing 这类服务）。自签名证书虽然能签，但用户电脑不信任它，
SmartScreen 警告照样出现，只适合自用测试。

### macOS / iOS

需要加入 Apple Developer Program（99 美元/年），在
[developer.apple.com](https://developer.apple.com) 创建证书后导出 `.p12`。

macOS（站外分发用 Developer ID Application 证书 + 公证）：

| Secret | 内容 |
| --- | --- |
| `MACOS_CERTIFICATE_BASE64` | `.p12` 的 base64 文本 |
| `MACOS_CERTIFICATE_PASSWORD` | `.p12` 密码 |
| `MACOS_SIGNING_IDENTITY` | 形如 `Developer ID Application: Your Name (TEAMID)` |
| `APPLE_ID` | Apple ID 邮箱 |
| `APPLE_APP_SPECIFIC_PASSWORD` | App 专用密码（appleid.apple.com 生成） |
| `APPLE_TEAM_ID` | 10 位 Team ID |

iOS（分发证书 + 描述文件）：

| Secret | 内容 |
| --- | --- |
| `IOS_CERTIFICATE_BASE64` | `.p12` 的 base64 文本 |
| `IOS_CERTIFICATE_PASSWORD` | `.p12` 密码 |
| `IOS_PROVISIONING_PROFILE_BASE64` | `.mobileprovision` 的 base64 文本 |
| `APPLE_TEAM_ID` | 10 位 Team ID |
| `IOS_EXPORT_METHOD` | 可选，默认 `ad-hoc`；上架用 `app-store-connect`，企业用 `enterprise` |

描述文件的 Bundle ID 必须是 `dev.mossglyph.nmbxd`。`ad-hoc` 包只能装到
描述文件里登记过 UDID 的设备上；想让任何人都能装，要走 TestFlight / App Store。

### Linux / Web（GPG 签校验和）

| Secret | 内容 |
| --- | --- |
| `GPG_PRIVATE_KEY` | GPG 私钥的 ASCII armor 文本 |
| `GPG_PASSPHRASE` | 私钥口令 |

```bash
gpg --full-generate-key
gpg --armor --export-secret-keys <你的邮箱>   # 输出粘贴到 GPG_PRIVATE_KEY
gpg --armor --export <你的邮箱>               # 公钥，公开给用户验证用
```

产物里会多一个 `SHA256SUMS.txt.asc`，用户用你的公钥即可验证校验和没被篡改。

## 改版本 / 改 Flutter 版本

- 发布版本号自动递增（小版本 +1），不用手改；只有想跳大/次版本时才在
  `dev` 里改 `pubspec.yaml` 的 `version:`。产物名自动跟着实际版本变。
- CI 用的 Flutter 版本固定在 workflow 顶部的 `FLUTTER_VERSION`，
  和本地开发版本保持一致，升级时两边一起改。
