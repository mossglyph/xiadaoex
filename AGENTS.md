# Git 工作流约定

## 分支模型

- 长期分支只保留两个：`main`（发布分支）和 `dev`（开发集成分支）。
- `main` 加锁保护：禁止直接向 `main` 提交、推送、强推或删除分支，
  管理员也不例外（GitHub 分支保护，`enforce_admins` 开启）。
- **`main` 只能由 `dev` 合并进来。** 任何其他分支（包括 `feat/`、`fix/`）
  不得直接向 `main` 提 PR 或合并；自动检查 `Branch rules guard` 会拦下
  来源不是 `dev` 的 main PR，该检查是 main 合并的必过项。
- `dev` 一合并进 `main`，自动编译六个平台（Android、Windows、Linux、Web、
  macOS、iOS），且**小版本（版本号第三位）+1**，构建号同步 +1
  （首次发布 `0.0.1+1`，之后 `0.0.2+2` → `0.0.3+3`）。
  版本号用发布 tag 记账（`v0.0.1+1`），不回写 `main`；六平台编译成功后自动发布
  同名 GitHub Release 并挂上全部产物，应用内更新检查读最新 Release 标签；
  详见 `docs/ci-and-signing.md`。

## 所有提交走功能分支合并到 dev

- 所有开发与提交一律先从 `dev` 拉独立分支，禁止直接向 `dev` 或 `main`
  提交或推送。紧急修复也不例外，走 `fix/` 分支合并到 `dev`，
  再随发布由 `dev` 合并进 `main`。
- 分支命名按变更类型加前缀：`feat/`（新功能）、`fix/`（修复）、
  `chore/`（杂务/依赖）、`build/`（构建）、`refactor/`（重构）、
  `docs/`（文档）、`test/`（测试）、`ci/`（流水线）等，
  后接简短英文描述，例如 `feat/web-forum-groups`、`fix/waterfall-mode-parity`。
- 标准合入流程：从 `dev` 拉分支 → 提交代码 → 创建 PR（目标分支只能是 `dev`）
  → Code Review（CR）→ 合并。即使无人工 CR，也必须走分支与 PR 流程，
  不得绕过 PR 直接合并到 `dev`，更不得绕过 `dev` 直接进 `main`。
- 功能分支合并进 `dev` 后立即删除（本地与远端都删），
  仓库长期只保留 `main` 和 `dev`。
- 提交前先检查当前所在分支；若处于 `main` 或 `dev`，
  必须先从 `dev` 切出新分支再提交。
