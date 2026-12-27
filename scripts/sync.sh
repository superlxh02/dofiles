#!/usr/bin/env bash
# =============================================================================
# dofiles 双向同步脚本 (macOS)
#
# 用法:
#   bash scripts/sync.sh pull             # 从本机实时配置同步到本仓库
#   bash scripts/sync.sh push [--reload]  # 从本仓库部署到本机（自动备份旧文件并编译 Swift 工具）
#   bash scripts/sync.sh status           # 检查本机与本仓库的配置差异状态
# =============================================================================

set -Eeuo pipefail
trap 'echo "同步失败：第 ${LINENO} 行执行出错。" >&2' ERR

readonly DOFILES_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
readonly BACKUP_ROOT="${HOME}/.dofiles-backup/$(date +%Y%m%d-%H%M%S)"
BACKUP_CREATED=false

# Format: "repo_relative_path|live_absolute_path|mode"
# mode: 0644 (config) or 0755 (executable script)
readonly FILE_MAP=(
    # Shell
    "zsh/.zshrc|${HOME}/.zshrc|0644"
    "fish/config.fish|${HOME}/.config/fish/config.fish|0644"
    "fish/fish_plugins|${HOME}/.config/fish/fish_plugins|0644"
    "fish/conf.d/deepseek_theme.fish|${HOME}/.config/fish/conf.d/deepseek_theme.fish|0644"
    "fish/functions/fish_prompt.fish|${HOME}/.config/fish/functions/fish_prompt.fish|0644"
    "fish/functions/fish_right_prompt.fish|${HOME}/.config/fish/functions/fish_right_prompt.fish|0644"
    "fish/functions/y.fish|${HOME}/.config/fish/functions/y.fish|0644"

    # Terminal & Multiplexer
    "kitty/workspace_motion.py|${HOME}/.config/kitty/workspace_motion.py|0644"
    "kitty/kitty.conf|${HOME}/.config/kitty/kitty.conf|0644"
    "kitty/deepseek-abyss.conf|${HOME}/.config/kitty/deepseek-abyss.conf|0644"
    "kitty/current-theme.conf|${HOME}/.config/kitty/current-theme.conf|0644"
    "tmux/.tmux.conf|${HOME}/.tmux.conf|0644"

    # Window Manager & Bar & Launcher
    "aerospace/.aerospace.toml|${HOME}/.aerospace.toml|0644"
    "aerospace/assign-numeric-workspace.sh|${HOME}/.config/aerospace/assign-numeric-workspace.sh|0755"
    "aerospace/window-layout.swift|${HOME}/.config/aerospace/window-layout.swift|0644"
    "aerospace/center-window.swift|${HOME}/.config/aerospace/center-window.swift|0644"
    "aerospace/workspace-motion.swift|${HOME}/.config/aerospace/workspace-motion.swift|0644"
    "aerospace/install-motion.sh|${HOME}/.config/aerospace/install-motion.sh|0755"
    "sketchybar/sketchybarrc|${HOME}/.config/sketchybar/sketchybarrc|0755"
    "sketchybar/install-main-popups.sh|${HOME}/.config/sketchybar/install-main-popups.sh|0755"
    "sketchybar/main-popups.patch|${HOME}/.config/sketchybar/main-popups.patch|0644"
    "sketchybar/colors.sh|${HOME}/.config/sketchybar/colors.sh|0644"
    "sketchybar/menubar-guard.swift|${HOME}/.config/sketchybar/menubar-guard.swift|0644"
    "sketchybar/app-menu.swift|${HOME}/.config/sketchybar/app-menu.swift|0644"
    "sketchybar/im-switch.swift|${HOME}/.config/sketchybar/im-switch.swift|0644"
    "sketchybar/icons/clash.png|${HOME}/.config/sketchybar/icons/clash.png|0644"
    "sketchybar/icons/orbstack_menubar.png|${HOME}/.config/sketchybar/icons/orbstack_menubar.png|0644"
    "sketchybar/icons/sogou.png|${HOME}/.config/sketchybar/icons/sogou.png|0644"
    "sketchybar/icons/squirrel.png|${HOME}/.config/sketchybar/icons/squirrel.png|0644"
    "rime/default.custom.yaml|${HOME}/Library/Rime/default.custom.yaml|0644"
    "rime/squirrel.custom.yaml|${HOME}/Library/Rime/squirrel.custom.yaml|0644"
    "rime/rime_ice.custom.yaml|${HOME}/Library/Rime/rime_ice.custom.yaml|0644"
    "rime/melt_eng.custom.yaml|${HOME}/Library/Rime/melt_eng.custom.yaml|0644"
    "rime/rime_ice_custom.dict.yaml|${HOME}/Library/Rime/rime_ice_custom.dict.yaml|0644"
    "rime/melt_eng_custom.dict.yaml|${HOME}/Library/Rime/melt_eng_custom.dict.yaml|0644"
    "rime/lua/force_ascii.lua|${HOME}/Library/Rime/lua/force_ascii.lua|0644"
    "rime/cn_dicts/ai_llm.dict.yaml|${HOME}/Library/Rime/cn_dicts/ai_llm.dict.yaml|0644"
    "rime/cn_dicts/office_daily.dict.yaml|${HOME}/Library/Rime/cn_dicts/office_daily.dict.yaml|0644"
    "rime/cn_dicts/thuocl_it.dict.yaml|${HOME}/Library/Rime/cn_dicts/thuocl_it.dict.yaml|0644"
    "rime/en_dicts/tech_ai.dict.yaml|${HOME}/Library/Rime/en_dicts/tech_ai.dict.yaml|0644"
    "vicinae/settings.json|${HOME}/.config/vicinae/settings.json|0644"
    "vicinae/themes/deepseek-abyss.toml|${HOME}/.local/share/vicinae/themes/deepseek-abyss.toml|0644"
    "clash/Script.js|${HOME}/Library/Application Support/io.github.clash-verge-rev.clash-verge-rev/profiles/Script.js|0644"

    # Editors
    "nvim/lua/community.lua|${HOME}/.config/nvim/lua/community.lua|0644"
    "nvim/lua/keymaps.lua|${HOME}/.config/nvim/lua/keymaps.lua|0644"
    "nvim/lua/plugins/theme.lua|${HOME}/.config/nvim/lua/plugins/theme.lua|0644"
    "nvim/lua/plugins/development.lua|${HOME}/.config/nvim/lua/plugins/development.lua|0644"
    "nvim/lua/plugins/markdown.lua|${HOME}/.config/nvim/lua/plugins/markdown.lua|0644"
    "nvim/lua/plugins/myplugins.lua|${HOME}/.config/nvim/lua/plugins/myplugins.lua|0644"
    "nvim/lua/plugins/supernvim.lua|${HOME}/.config/nvim/lua/plugins/supernvim.lua|0644"
    "neovide/config.toml|${HOME}/.config/neovide/config.toml|0644"

    # File Manager & TUI Tools
    "yazi/yazi.toml|${HOME}/.config/yazi/yazi.toml|0644"
    "yazi/keymap.toml|${HOME}/.config/yazi/keymap.toml|0644"
    "yazi/theme.toml|${HOME}/.config/yazi/theme.toml|0644"
    "yazi/init.lua|${HOME}/.config/yazi/init.lua|0644"
    "btop/btop.conf|${HOME}/.config/btop/btop.conf|0644"
    "btop/themes/deepseek-abyss.theme|${HOME}/.config/btop/themes/deepseek-abyss.theme|0644"
    "htop/htoprc|${HOME}/.config/htop/htoprc|0644"
    "lazygit/config.yml|${HOME}/Library/Application Support/lazygit/config.yml|0644"
    "lazydocker/config.yml|${HOME}/.config/lazydocker/config.yml|0644"
    "gitui/theme.ron|${HOME}/.config/gitui/theme.ron|0644"

    # Fastfetch
    "fastfetch/config.jsonc|${HOME}/.config/fastfetch/config.jsonc|0644"
    "fastfetch/config-all.jsonc|${HOME}/.config/fastfetch/config-all.jsonc|0644"
    "fastfetch/config-pokemon.jsonc|${HOME}/.config/fastfetch/config-pokemon.jsonc|0644"
    "fastfetch/config-v2.jsonc|${HOME}/.config/fastfetch/config-v2.jsonc|0644"
    "fastfetch/apple-logo.txt|${HOME}/.config/fastfetch/apple-logo.txt|0644"
)

backup_file() {
    local target="$1"
    local relative_target backup_target

    [[ -f "${target}" || -L "${target}" ]] || return 0
    relative_target="${target#"${HOME}/"}"
    backup_target="${BACKUP_ROOT}/${relative_target}"
    mkdir -p "$(dirname "${backup_target}")"
    cp -p "${target}" "${backup_target}"
    BACKUP_CREATED=true
}

copy_file() {
    local src="$1"
    local dst="$2"
    local mode="$3"
    local do_backup="${4:-false}"

    [[ -f "${src}" ]] || return 0
    if [[ -f "${dst}" ]] && cmp -s "${src}" "${dst}"; then
        chmod "${mode}" "${dst}" 2>/dev/null || true
        return 0
    fi
    if [[ "${do_backup}" == "true" ]]; then
        backup_file "${dst}"
    fi
    mkdir -p "$(dirname "${dst}")"
    install -m "${mode}" "${src}" "${dst}"
    echo "  已同步: ${dst}"
}

build_swift_helpers() {
    if ! command -v swiftc >/dev/null 2>&1; then
        echo "  跳过 Swift 编译：未检测到 swiftc（请先安装 Xcode Command Line Tools）。"
        return 0
    fi
    if [[ -f "${HOME}/.config/aerospace/center-window.swift" ]]; then
        echo "  编译 AeroSpace 居中工具: center-window"
        cat "${HOME}/.config/aerospace/window-layout.swift" "${HOME}/.config/aerospace/center-window.swift" | swiftc -O - -o "${HOME}/.config/aerospace/center-window"
    fi
    if [[ -x "${HOME}/.config/aerospace/install-motion.sh" ]]; then
        echo "  安装 AeroSpace 分屏与切换动画助手"
        "${HOME}/.config/aerospace/install-motion.sh"
    fi
    if [[ -f "${HOME}/.config/sketchybar/menubar-guard.swift" ]]; then
        echo "  编译 SketchyBar 顶栏守卫: menubar-guard"
        cat "${HOME}/.config/aerospace/window-layout.swift" "${HOME}/.config/sketchybar/menubar-guard.swift" | swiftc -O - -o "${HOME}/.config/sketchybar/menubar-guard"
    fi
    if [[ -f "${HOME}/.config/sketchybar/app-menu.swift" ]]; then
        echo "  编译 SketchyBar 应用菜单桥接工具: app-menu"
        swiftc -O "${HOME}/.config/sketchybar/app-menu.swift" -o "${HOME}/.config/sketchybar/app-menu"
    fi
    if [[ -f "${HOME}/.config/sketchybar/im-switch.swift" ]]; then
        echo "  编译 SketchyBar 输入法切换工具: im-switch"
        swiftc -O "${HOME}/.config/sketchybar/im-switch.swift" -o "${HOME}/.config/sketchybar/im-switch"
    fi
}

do_pull() {
    echo "==> 从本机实时配置同步到仓库: ${DOFILES_ROOT}"
    local entry repo_rel live_path mode
    for entry in "${FILE_MAP[@]}"; do
        IFS='|' read -r repo_rel live_path mode <<<"${entry}"
        copy_file "${live_path}" "${DOFILES_ROOT}/${repo_rel}" "${mode}" false
    done

    # Sync all SketchyBar plugin scripts
    if [[ -d "${HOME}/.config/sketchybar/plugins" ]]; then
        mkdir -p "${DOFILES_ROOT}/sketchybar/plugins"
        local plugin_file base
        for plugin_file in "${HOME}/.config/sketchybar/plugins/"*.sh; do
            [[ -f "${plugin_file}" ]] || continue
            base="$(basename "${plugin_file}")"
            copy_file "${plugin_file}" "${DOFILES_ROOT}/sketchybar/plugins/${base}" 0755 false
        done
    fi

    echo "同步完成 (pull)。可运行 git status 查看变更。"
}

do_push() {
    local reload="${1:-false}"
    echo "==> 从仓库部署配置到本机: ${DOFILES_ROOT}"
    local entry repo_rel live_path mode
    for entry in "${FILE_MAP[@]}"; do
        IFS='|' read -r repo_rel live_path mode <<<"${entry}"
        copy_file "${DOFILES_ROOT}/${repo_rel}" "${live_path}" "${mode}" true
    done

    # Deploy all SketchyBar plugin scripts
    if [[ -d "${DOFILES_ROOT}/sketchybar/plugins" ]]; then
        mkdir -p "${HOME}/.config/sketchybar/plugins"
        local plugin_file base
        for plugin_file in "${DOFILES_ROOT}/sketchybar/plugins/"*.sh; do
            [[ -f "${plugin_file}" ]] || continue
            base="$(basename "${plugin_file}")"
            copy_file "${plugin_file}" "${HOME}/.config/sketchybar/plugins/${base}" 0755 true
        done
    fi

    build_swift_helpers

    if [[ "${BACKUP_CREATED}" == true ]]; then
        echo "旧配置已备份至: ${BACKUP_ROOT}"
    fi

    if [[ "${reload}" == "true" ]]; then
        echo "==> 重载运行中的桌面与终端组件"
        command -v aerospace >/dev/null 2>&1 && aerospace reload-config 2>/dev/null || true
        command -v sketchybar >/dev/null 2>&1 && sketchybar --reload 2>/dev/null || true
        tmux source-file "${HOME}/.tmux.conf" 2>/dev/null || true
        if [[ -x "/Applications/Vicinae.app/Contents/MacOS/vicinae-cli" ]]; then
            /Applications/Vicinae.app/Contents/MacOS/vicinae-cli theme set deepseek-abyss 2>/dev/null || true
        fi
    fi

    echo "部署完成 (push)。"
}

do_status() {
    local synced=0 diff_cnt=0 missing_repo=0 missing_live=0
    local entry repo_rel live_path mode repo_path
    for entry in "${FILE_MAP[@]}"; do
        IFS='|' read -r repo_rel live_path mode <<<"${entry}"
        repo_path="${DOFILES_ROOT}/${repo_rel}"
        if [[ ! -f "${repo_path}" ]]; then
            echo "[仅本机] ${repo_rel}"
            missing_repo=$((missing_repo + 1))
        elif [[ ! -f "${live_path}" ]]; then
            echo "[仅仓库] ${repo_rel}"
            missing_live=$((missing_live + 1))
        elif cmp -s "${repo_path}" "${live_path}"; then
            synced=$((synced + 1))
        else
            echo "[有差异] ${repo_rel} <-> ${live_path}"
            diff_cnt=$((diff_cnt + 1))
        fi
    done

    if [[ -d "${HOME}/.config/sketchybar/plugins" ]]; then
        local plugin_file base repo_p
        for plugin_file in "${HOME}/.config/sketchybar/plugins/"*.sh; do
            [[ -f "${plugin_file}" ]] || continue
            base="$(basename "${plugin_file}")"
            repo_p="${DOFILES_ROOT}/sketchybar/plugins/${base}"
            if [[ ! -f "${repo_p}" ]]; then
                echo "[仅本机] sketchybar/plugins/${base}"
                missing_repo=$((missing_repo + 1))
            elif cmp -s "${repo_p}" "${plugin_file}"; then
                synced=$((synced + 1))
            else
                echo "[有差异] sketchybar/plugins/${base}"
                diff_cnt=$((diff_cnt + 1))
            fi
        done
    fi

    echo "状态统计: 已同步=${synced}, 有差异=${diff_cnt}, 仅本机=${missing_repo}, 仅仓库=${missing_live}"
}

usage() {
    cat <<'EOF'
用法: bash scripts/sync.sh <pull|push|status> [--reload]

  pull             从本机实时配置抓取并同步到本仓库
  push [--reload]  从本仓库部署到本机（自动备份并编译 Swift 辅助工具；加 --reload 顺带重载服务）
  status           对比本机实时配置与本仓库的同步状态
EOF
}

case "${1:-status}" in
    pull)
        do_pull
        ;;
    push|deploy)
        if [[ "${2:-}" == "--reload" ]]; then
            do_push true
        else
            do_push false
        fi
        ;;
    status)
        do_status
        ;;
    -h|--help)
        usage
        ;;
    *)
        usage >&2
        exit 1
        ;;
esac
