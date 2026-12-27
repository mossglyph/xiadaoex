# 霞岛EX

> **支持 X 岛**：X 岛是靠大家发电维持的匿名版，服务器与后续开发都需要费用。如果岛民们愿意，可以到爱发电支持一下 X 岛官方：[https://afdian.com/a/nmbxd](https://afdian.com/a/nmbxd)。量力而行，请在财务上优先保证您自身的生活质量。

霞岛EX 是 [X 岛揭示版](https://www.nmbxd.com/) 的第三方客户端，基于 [orzogc/xdnmb](https://github.com/orzogc/xdnmb)（原版「霞岛」）fork 后独立开发的新软件。

原版霞岛以移动端为主，霞岛EX 在保留其核心功能的基础上，把使用场景扩展到**安卓平板、电脑桌面和浏览器**，围绕宽屏、键鼠和多标签页重新打磨了界面与交互。版本号也从原版的 0.5.x 重置，重新从 **0.0.1** 开始计数。

> 当前状态：开发中，尚未正式发布。`dev` 分支为开发集成，`main` 分支为发布分支。

## 与原版霞岛的不同

### 全平台与宽屏适配

- 支持 Android（手机与平板）、iOS、Windows、macOS、Linux 和 Web（H5）六个平台。
- 宽屏下常驻可折叠的左侧导航栏，顶部是浏览器风格的多标签栏：支持鼠标中键关闭、右键菜单管理、全部标签页下拉列表与串摘要预览，以及 `Ctrl+Shift+T` 恢复已关闭标签页。
- 两种宽屏布局模式，可在顶栏一键切换，也可在「设置 → 界面设置 → 界面基本设置」中配置：
  - **主从分栏**：左列表 + 右串详情，分栏比例可拖拽调节，串详情底部带行内回复条。
  - **多列瀑布流**：版块、时间线与串以多列瀑布流居中限宽展示，信息密度可调。
- 两种模式功能与交互保持一致；窗口在宽窄之间缩放时，草稿、表情面板等状态会自动迁移，不会丢失。

### 桌面端键鼠体验

- 全局快捷键：`Esc` 返回/关闭、`F5` 刷新、`N` 发新串、发串 `Ctrl/Cmd + Enter` 发送、看图 `+/-` 缩放、`R` 旋转、`Ctrl/Cmd + S` 保存，按 `?` 或 `F1` 打开快捷键速查表。
- 鼠标侧键前进/后退、滚轮翻屏与自动滚屏、横向标签栏滚轮滚动、串底滚轮越界自动加载新回复。
- 悬停交互（可配置）：引用串 `>>No.xxxx` 悬停预览、反白内容悬停临时显影、卡片与楼层悬停快捷操作栏、外链地址提示。
- 串卡片、版块与楼层的右键菜单；`Ctrl` + 左键或中键在后台新标签页打开；串详情可划词复制。
- 发串支持剪贴板粘贴截图与文件拖拽上传（Windows 原生与 Web 均可）。

### 发串与编辑

- 编辑菜单栏内置**反白（Spoiler）**与**全角空格**按钮，不用再手动敲代码。
- 参考 Telegram Desktop 的发串辅助面板：颜文字实时搜索、最近使用、字符画预览，以及骰子、草稿、饼干、版块、图片设置等标签页；宽屏下可常驻为右侧面板。
- 串详情底部行内回复条，草稿按串自动保存；版块页可直接在右侧工作区发新串。
- 原 README 里记录的 Flutter 全角空格光标 bug（[flutter#149099](https://github.com/flutter/flutter/issues/149099)）已由上游修复，本项目使用的 Flutter 版本早已包含该修复。

### 图片查看

- 图片查看器基于 extended_image 重构，适配大屏默认缩放：鼠标滚轮以光标为焦点缩放、串内多图切换、长图滚动查看。

### 版块与排版

- 接入官方版块分组 API，版块列表支持可折叠分组，和网页版保持一致。
- 内置思源黑体作为全平台默认字体，生僻颜文字有字体回退；大屏设备自动适配默认字号，`Ctrl` + 滚轮可缩放字号。

### Web（H5）版

- 完整支持 Flutter Web 编译运行，本地数据用 IndexedDB 持久化，历史、订阅、标签、备份等功能在浏览器里同样可用。
- 浏览器受 CORS 与禁止自定义 `Cookie` 请求头限制，H5 端通过可配置的反向代理网关转发请求，仓库内置本地代理服务与 Cloudflare Worker 两种部署方式，见下文。

### 工程与发布

- 升级到 Flutter 3.41.7 与全量最新依赖；数据库迁移到 isar_community 与 hive_ce；Android 构建升级 Gradle 9.7.1 与 AGP 9.5.0。
- X 岛 API 层拆为仓库内的本地包 `packages/xdnmb_api`，平台差异（IO / Web）用条件导入隔离。
- 自动化发布流水线：`dev` 合并进 `main` 后自动编译六个平台并打版本 tag，每次发布小版本第三位 +1（如 0.0.1 → 0.0.2）；发布 PR 会先编译六平台验证，合并后才正式出包。各平台签名通过 GitHub Secrets 配置，详见 [docs/ci-and-signing.md](docs/ci-and-signing.md)。
- 分支规则：功能与修复走 `feat/`、`fix/` 等分支合并到 `dev`，`main` 只接受 `dev` 的合并并已开启分支保护。

## 继承自原版霞岛的功能

以下核心功能来自原版霞岛，在霞岛EX 中继续保留与维护：

- 版块、时间线浏览与多标签页，启动后恢复标签页
- 发串、回复、引用、举报，颜文字（含蓝岛颜文字）与骰子
- 饼干管理：多饼干、饼干颜色、发串前选择饼干、扫码导入饼干
- 订阅、历史记录（含搜索）、串标签系统、黑名单
- 图片保存（可自定义路径）、压缩、旋转与镜像
- 应用数据备份与恢复、丰富的界面与高级设置

## 构建

需要 Flutter 3.41.7（stable）。

```bash
flutter pub get
flutter run                 # 调试运行，自动选择已连接的设备
flutter build apk           # Android
flutter build windows       # Windows
flutter build linux         # Linux
flutter build macos         # macOS
flutter build ios           # iOS
flutter build web           # Web（H5）
```

正式发布产物由 GitHub Actions 在 `dev` 合并进 `main` 后自动编译，见仓库的 Actions 页面。

## H5（Flutter Web）构建与反向代理说明

浏览器环境受 CORS 跨域策略及禁止自定义 `Cookie` 请求头限制，H5 端需配合轻量反向代理转发请求：

1. 构建 H5 静态资源：
   ```bash
   flutter build web
   ```
2. 启动内置轻量反代与静态托管服务（同时托管 `build/web` 与 `/proxy` 接口）：
   ```bash
   dart run scripts/web_proxy/proxy_server.dart --port=8787
   ```
   打开 `http://127.0.0.1:8787` 即可直接使用；也可将 `scripts/web_proxy/cloudflare_worker.js` 部署到 Serverless 环境，并在应用内「设置 → 高级设置 → 网络设置 → 反向代理网关地址」中填入对应地址。

## 致谢与许可

- 感谢原版霞岛作者 [orzogc](https://github.com/orzogc) 与贡献者们打下的基础，没有原版就没有霞岛EX。原仓库在这里：[orzogc/xdnmb](https://github.com/orzogc/xdnmb)，想使用原版或了解原版开发进展的朋友请前往原仓库，也请给原作者点个 Star 表示支持。
- 本项目为非官方第三方客户端，与 X 岛官方无关。
- 许可：[GNU AGPL-3.0](LICENSE)，与原版霞岛一致。
