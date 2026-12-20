# 脚本说明

本目录包含三个面向 macOS 的自动化脚本：

| 脚本 | 用途 |
|---|---|
| [sync.sh](sync.sh) | 日常双向同步本机实时配置与本仓库（`pull` / `push` / `status`），自动备份并编译 Swift 辅助工具 |
| [install.sh](install.sh) | 新 macOS 机器的一键环境初始化（Homebrew、多语言工具链、字体、桌面组件 + 调用 `sync.sh push`） |
| [brew-llvm.sh](brew-llvm.sh) | 按需 `source`，将 Homebrew LLVM 的 `PATH` / `LDFLAGS` / `CPPFLAGS` / `PKG_CONFIG_PATH` 注入当前 Shell |

---

## 1. 日常同步：`scripts/sync.sh`

```bash
# 查看本机实时配置和本仓库是否有差异
bash scripts/sync.sh status

# 把本机最新修改同步回本仓库（不会抓取密钥、运行态 DB 或编译产物）
bash scripts/sync.sh pull

# 把仓库配置部署到本机（修改前先备份旧文件到 ~/.dofiles-backup/YYYYMMDD-HHMMSS/）
bash scripts/sync.sh push

# 部署后同时重载 AeroSpace、SketchyBar、Tmux、Vicinae
bash scripts/sync.sh push --reload
```

`push` 会自动完成以下附加步骤：
* 保留所有 `.sh` 脚本与 `sketchybarrc` 的可执行权限（`0755`）；
* 将共享的 `~/.config/aerospace/window-layout.swift` 分别放在 `center-window.swift` 和 `menubar-guard.swift` 前面，使用 `swiftc -O` 编译两个工具，并运行 `install-motion.sh` 安装 Workspace Motion。

---

## 2. 新机初始化：`scripts/install.sh`

在仓库根目录运行：

```bash
bash scripts/install.sh
```

执行阶段：
1. 检查 macOS 与 Xcode Command Line Tools。
2. 安装或加载 Homebrew，并更新索引。
3. 安装命令行与多语言开发工具链（含 `btop`、`yazi`、`gitui`、`lazygit`、`lazydocker`、`neovim`、`fish`、`tmux`、`fastfetch`、`fzf`、`llvm`、`rustup`、`go`、`openjdk@21`、`uv`、`node`、`pnpm` 等）。
4. 初始化 Rust `stable` 工具链及 `rust-analyzer`、`rust-src`、`rustfmt`、`clippy`。
5. 安装 `FelixKratz/formulae` 的 `borders` 与 `sketchybar`，以及 `aerospace`、`kitty`、Nerd Fonts（`FiraCode` / `JetBrainsMono` / `Mononoki` / `sketchybar-app-font`）、`miniconda` 与容器运行时（macOS 14+ 安装 `orbstack`）。
6. 初始化 Conda `py-base-env`（Python 3.12）。
7. 安装 Oh My Zsh、自动建议和语法高亮插件。
8. 初始化 AstroNvim 模板（仅在 `~/.config/nvim` 不存在时）并调用 `scripts/sync.sh push` 部署全部配置。
9. 安装 Fisher / TPM 插件，并将 Fish 注册到 `/etc/shells`。

### 明确不执行的操作
* 不安装或部署 WezTerm；
* 不构建任何 Dockerfile；
* 不自动启动 OrbStack / Docker Desktop / Neovim；
* 不删除现有 `~/.config/nvim` 缓存，不覆盖 `fish_variables`，不提交任何密钥。

---

## 3. 静态语法检查

```bash
bash -n scripts/install.sh scripts/sync.sh scripts/brew-llvm.sh
shellcheck scripts/install.sh scripts/sync.sh scripts/brew-llvm.sh
```
