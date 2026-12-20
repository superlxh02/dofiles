# dofiles

个人 macOS 开发环境与全栈桌面/终端 dotfiles 仓库，统一采用 **DeepSeek Abyss Glass（深海冰蓝毛玻璃）** 视觉风格，覆盖平铺窗口管理、定制顶栏、启动器、终端与所有常用 TUI 工具，以及 C/C++、Rust、Go、Python、Java、前端和 Docker 开发环境。

---

## 快速开始

### 1. 新机一键安装与部署（macOS）

```bash
bash scripts/install.sh
```

会安装 Homebrew 工具链、字体、桌面组件，并自动调用 `scripts/sync.sh push` 部署全部配置和编译 Swift 辅助工具。详情见 [scripts/readme.md](scripts/readme.md)。

### 2. 日常配置双向同步

仓库提供独立的 [scripts/sync.sh](scripts/sync.sh)，方便随时检查差异或双向同步：

```bash
# 检查本机实时配置与仓库的同步状态
bash scripts/sync.sh status

# 把本机最新修改拉回仓库（准备 git commit）
bash scripts/sync.sh pull

# 把仓库配置部署到本机（自动备份旧文件到 ~/.dofiles-backup/，并编译 Swift 工具）
bash scripts/sync.sh push

# 部署后顺带重载 AeroSpace、SketchyBar、Tmux、Vicinae
bash scripts/sync.sh push --reload
```

---

## 按软件整理的目录结构

### 桌面环境与启动器

| 目录 | 软件 | 核心内容 |
|---|---|---|
| [aerospace/](aerospace/) | **AeroSpace** | 平铺窗口配置 `.aerospace.toml`、数字工作区脚本，以及 `center-window.swift`（`Alt+Ctrl+C` 三档居中循环：中 `74%×84%` → 小 `56%×67%` → 大 `88%×92%`） |
| [sketchybar/](sketchybar/) | **SketchyBar** | DeepSeek Abyss 悬浮毛玻璃顶栏（仅主屏显示，`sketchybarrc`、`colors.sh`、`menubar-guard.swift`、`icons/` 原版图标及全部 `plugins/`）：动态托盘（Clash / 微信 / 飞书 / 企业微信 / QQ / AeroSpace 工作区角标与下拉切换 / OrbStack，仅运行时显示）、外接主屏居中灵动岛（多帧弹簧动效 + 4.5fps 律动波形）、原生蓝牙扫描/配对/连接控制中心、CPU 波形图、网速、天气、音量滑块、月历 |
| [vicinae/](vicinae/) | **Vicinae** | 原生启动器配置（纯系统毛玻璃 `material: blur` + `opacity: 0.0`）与定制冰蓝主题 `themes/deepseek-abyss.toml` |
| [clash/](clash/) | **Clash Verge Rev** | 全局扩展脚本 `Script.js`（聚合魔戒与红杏云双订阅 + 三组自动测速地区组），联动 `sketchybar/plugins/clash_smart.sh` 按 Antigravity / ChatGPT 运行状态自动切节点与 TUN 开关 |

#### AeroSpace 工作区布局

每个工作区按窗口加入的顺序排列。原有应用分组保持不变，默认浮动的窗口不占分屏位置。

| 平铺窗口数 | 布局 |
|---|---|
| 1 | 铺满可用区域，保留顶栏和边距 |
| 2 | 左右平分 |
| 3 | 左侧上下分给第 1、3 个窗口，第 2 个窗口占右半屏 |
| 4 | 上排为第 1、2 个窗口，下排为第 3、4 个窗口 |
| 5 及以上 | 前四个保留四宫格，后来的窗口居中浮动，最新窗口置前 |

按 `Ctrl + Option + C` 可循环切换居中尺寸。单个平铺窗口居中后，第二个平铺窗口加入时，两者自动恢复左右平分。关闭或移走窗口后，剩余窗口按加入顺序补位。

自动平铺规则通过 `center-window admit` 把新窗口直接加入目标布局。微信、QQ、企业微信和 OBS 继续由 AeroSpace 区分主窗口和浮动面板。切回单窗口工作区时，脚本会检查窗口是否因跨屏切换变矮。SketchyBar 负责补查后台关窗和移动。部署时请用 `bash scripts/sync.sh push` 一并编译窗口管理工具。

#### 分屏和工作区动画

- 顶栏助手检测到使用 `admit` 规则的新窗口后，按当前工作区布局提前开始移动和缩放，动画约 155 毫秒。已有的平铺窗口由 AeroSpace 一次调整到位。第五个窗口和三档居中也直接移动真实窗口。
- kitty 以 840 × 500 打开新窗口。其他应用如果恢复了上次的铺满尺寸，顶栏助手会在收到窗口创建事件后尽早缩小它。应用可能在 macOS 发出事件前就画出第一帧。
- 按 `⌘W`、`⌘Q` 或单击标准红色关闭按钮时，助手会为受管理窗口准备约 240 毫秒的缩小淡出。快捷键等待助手回复的上限为 14 毫秒。只关标签页、取消关闭或弹出保存提示时，窗口还在就不会播放。
- 在前台 kitty 中输入 `exit` 关闭窗口的最后一个终端时，`workspace_motion.py` 会通过独立进程通知助手，最多等待 35 毫秒。它只传递进程和窗口编号，不读取终端内容。强制结束进程等无法提前通知的情况可能跳过淡出。
- 工作区变空时，助手会尽量把焦点留在当前桌面，避免 macOS 激活其他工作区的应用。Finder 没有打开窗口时由它接收焦点，否则由顶栏助手接收。
- 切换工作区时，新旧桌面用约 180 毫秒左右滑动，顶栏保持固定。支持工作区快捷键、`Option + Tab`、顶栏和托盘菜单。直接运行 `aerospace workspace` 仍会立即切换。
- 点击 Dock 中已在其他工作区打开的应用时，按下图标准备画面，松开后确认目标并滑动。应用已有可见窗口、拖动图标或长按打开菜单时跳过滑动。

`bash scripts/sync.sh push --reload` 会安装 `~/Applications/Workspace Motion.app`。首次使用时，请在 macOS「系统设置 → 隐私与安全性 → 屏幕与系统音频录制」中允许 Workspace Motion，按系统提示重新打开助手。若列表中没有它，可用「+」添加该应用。重新编译后，macOS 可能要求再次授权。

助手在准备工作区滑动和关窗淡出时取用画面。关窗时只取对应的屏幕区域，若窗口仍在，快捷键关窗等待约 120 毫秒，点击关闭和退出应用等待约 280 毫秒，之后丢弃画面。画面只保留在本机内存中，不保存、不上传，也不采集音频。未授权时，开窗动画仍可通过辅助功能运行。开启系统「减弱动态效果」可跳过动画。如果重新编译后开关已打开但助手仍没有权限，可在设置中移除旧条目，再添加上述应用。

#### 右侧 MacBook 内屏与外接主屏

在这套三屏排列下，内屏与主屏底部对齐时，AeroSpace 把后台窗口移到主屏右下角，哔哩哔哩窗口随之缩到内屏的可用高度。将右侧内屏上移 32 点，切回工作区时窗口就能保持主屏高度。鼠标跨屏时的相对高度也会改变 32 点。

macOS 单独保存显示器排列，`sync.sh` 不会自动更改它。可在仓库根目录手动运行 [align-displays.swift](aerospace/align-displays.swift)。

```sh
swift aerospace/align-displays.swift status  # 查看当前高度差
swift aerospace/align-displays.swift apply   # 将右侧内屏上移 32 点
swift aerospace/align-displays.swift reset   # 恢复底部对齐
```

### 终端、Shell 与复用器

| 目录 | 软件 | 核心内容 |
|---|---|---|
| [kitty/](kitty/) | **Kitty** | 毛玻璃透明配置（`background_opacity 0.78`、`background_blur 28`）与 `deepseek-abyss.conf` 主题（[说明](kitty/readme.md)） |
| [fish/](fish/) | **Fish** | 主配置 `config.fish`（含 `fzf` 透明 DeepSeek 配色）、`conf.d/deepseek_theme.fish`、自定义提示符 `functions/fish_*prompt.fish` 与 Yazi 目录跳转函数 `y.fish`（[说明](fish/readme.md)） |
| [zsh/](zsh/) | **Zsh** | Oh My Zsh、自动建议与语法高亮（[说明](zsh/readme.md)） |
| [tmux/](tmux/) | **Tmux** | TPM + Catppuccin 透明状态栏（`@catppuccin_status_background "none"`）+ 透明窗格 + 跨 Neovim 导航（[说明](tmux/readme.md)） |
| [fastfetch/](fastfetch/) | **Fastfetch** | 多套 JSONC 配置与自定义 `apple-logo.txt` |

### 编辑器与终端 UI（全部透明透出 Kitty 毛玻璃）

| 目录 | 软件 | 核心内容 |
|---|---|---|
| [nvim/](nvim/) | **Neovim (SUPERNVIM)** | 基于 AstroNvim v5 深度定制：全宽纵深 **SUPERNVIM** 启动首页、浮岛胶囊状态栏、平滑滚动与动态缩进线、Helix 悬浮快捷键卡、Catppuccin Mocha 全透明 DeepSeek 配色（[说明](nvim/lua/readme.md)） |
| [neovide/](neovide/) | **Neovide** | 字体与图形参数配置（透明度 `0.78` + 模糊由 `nvim/lua/plugins/theme.lua` 联动控制） |
| [yazi/](yazi/) | **Yazi** | 终端文件管理器完整配置（`yazi.toml`、`keymap.toml`、`init.lua`）与透明 `theme.toml` |
| [btop/](btop/) | **btop** | `theme_background = False` 全透明配置 + 专属 `themes/deepseek-abyss.theme` |
| [htop/](htop/) | **htop** | 终端默认透明配色（`color_scheme=0`）与树状进程视图 |
| [lazygit/](lazygit/) | **lazygit** | 圆角冰蓝边框 + 透明背景配色 |
| [lazydocker/](lazydocker/) | **lazydocker** | 透明底 + 青蓝边框主题 |
| [gitui/](gitui/) | **gitui** | `Reset` 透明底栏 + DeepSeek Abyss 高亮主题 `theme.ron` |

### 脚本、容器与手动参考

| 目录 | 说明 |
|---|---|
| [scripts/](scripts/readme.md) | `install.sh`（macOS 完整初始化）、`sync.sh`（双向同步）、`brew-llvm.sh`（LLVM 环境辅助） |
| [docker/](docker/readme.md) | 多场景开发 Dockerfile 与手动构建脚本（安装/同步脚本不自动构建） |
| [wezterm/](wezterm/readme.md) | 手动参考配置（不自动部署） |
| [spaceship/](spaceship/readme.md) | 可选 Spaceship prompt 配置说明 |

---

## 配置部署映射表

已有目标文件内容不同时，`sync.sh push` 会先备份到 `~/.dofiles-backup/YYYYMMDD-HHMMSS/`，再覆盖部署。

| 仓库路径 | 本机实际路径 |
|---|---|
| `zsh/.zshrc` | `~/.zshrc` |
| `fish/config.fish`、`fish_plugins`、`conf.d/`、`functions/` | `~/.config/fish/` 对应路径 |
| `kitty/kitty.conf`、`workspace_motion.py`、`deepseek-abyss.conf`、`current-theme.conf` | `~/.config/kitty/` |
| `tmux/.tmux.conf` | `~/.tmux.conf` |
| `aerospace/.aerospace.toml` | `~/.aerospace.toml` |
| `aerospace/assign-numeric-workspace.sh`、`window-layout.swift`、`center-window.swift`、`workspace-motion.swift`、`install-motion.sh` | `~/.config/aerospace/`（编译 `center-window` 并安装 Workspace Motion） |
| `sketchybar/*`（含 `plugins/`、`icons/`、`menubar-guard.swift`） | `~/.config/sketchybar/`（自动编译 `menubar-guard` 和 `app-menu`） |
| `vicinae/settings.json` | `~/.config/vicinae/settings.json` |
| `vicinae/themes/deepseek-abyss.toml` | `~/.local/share/vicinae/themes/deepseek-abyss.toml` |
| `nvim/lua/**`（除 `readme.md`） | `~/.config/nvim/lua/` 对应路径 |
| `neovide/config.toml` | `~/.config/neovide/config.toml` |
| `yazi/*` | `~/.config/yazi/` |
| `btop/btop.conf`、`themes/deepseek-abyss.theme` | `~/.config/btop/` |
| `htop/htoprc` | `~/.config/htop/htoprc` |
| `lazygit/config.yml` | `~/Library/Application Support/lazygit/config.yml` |
| `lazydocker/config.yml` | `~/.config/lazydocker/config.yml` |
| `gitui/theme.ron` | `~/.config/gitui/theme.ron` |
| `fastfetch/*.jsonc`、`apple-logo.txt` | `~/.config/fastfetch/` |

---

## 安全边界（明确排除的内容）

为了避免泄露敏感信息和污染跨机器环境，仓库和同步脚本明确**不纳入**：

* 含 API Key / Token 的配置（如 `opencode.json` 等）；
* 机器专属运行态与数据库（如 `fish_variables`、`lazygit/state.yml`、`vicinae/*.db`、Neovim 插件缓存）；
* 编译产物二进制（`aerospace/center-window`、`sketchybar/menubar-guard` 仅存 `.swift` 源码，部署时自动 `swiftc -O` 编译）；
* 不自动构建 Docker 镜像，不自动启动 OrbStack / Neovim，也不覆盖 WezTerm 参考目录。

---

## 安装后常用收尾命令

```bash
# 编译并启动带主屏弹窗修复的 SketchyBar
~/.config/sketchybar/install-main-popups.sh

# 如需将 Fish 设为默认 Shell
chsh -s "$(brew --prefix)/bin/fish"

# 首次打开 Neovim 后可按需同步插件与 LSP
# :Lazy sync / :MasonToolsInstallSync / :checkhealth
```

### SketchyBar 通知与托盘

- 外接主屏上的通知卡片滑入后停留约 1.8 秒，随后在胶囊显示约 7 秒。播放音乐时通知显示在歌曲旁边。点击中央胶囊可查看最近 30 分钟内的通知。接连收到多条消息时，最新消息优先展示，之前的消息保留在历史中。
- 通知使用本机应用图标。仅在 iPhone 上安装的应用不显示专属图标。使用内建屏作为主屏时保留 macOS 原生通知。
- QQ、企业微信和飞书运行时才显示托盘图标。点击图标可切换到对应工作区、隐藏窗口或退出。微信沿用左键打开、右键显示菜单的操作。
- 点击 OrbStack 图标查看运行状态，点击标题刷新数量。容器列表、Linux 实例列表和实时监控会在 Kitty 中打开。容器列表使用 `orbstack` Docker 上下文。

### SketchyBar 多屏弹窗

切换到空工作区时，macOS 可能把活动菜单栏移到副屏。主屏顶栏仍能收到点击，但弹窗可能消失或只剩背景。[补丁](sketchybar/main-popups.patch) 让 `display=main` 模式下的弹窗和菜单项始终跟随主屏顶栏。切换工作区时也不再强制激活访达。

- [安装脚本](sketchybar/install-main-popups.sh) 下载并校验 SketchyBar 2.24.1 源码，将修复版编译到 `~/.local/libexec/sketchybar/sketchybar`，再通过 Homebrew 服务启动并设置登录自启。首次使用若提示辅助功能权限，授权后运行 `sketchybar --reload`。
- `scripts/sync.sh push` 同步脚本与补丁。新机部署、补丁更新或 Homebrew 升级重置服务后，重新运行安装脚本。日常修改配置只需 `sketchybar --reload`。
- 运行 `brew services restart sketchybar` 可恢复 Homebrew 原版。

> 如需 SketchyBar 直接镜像原生菜单栏（含未读红点等），可在 macOS「系统设置 → 隐私与安全性 → 录屏与系统录音」中为 `sketchybar` 授权；当前默认使用从 `.app` 提取的原版图标，无需额外权限即可使用。
