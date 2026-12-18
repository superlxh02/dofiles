#!/usr/bin/env bash
# DeepSeek Control Center Popup (100% Native SketchyBar Menu)
CONFIG_DIR="${CONFIG_DIR:-$HOME/.config/sketchybar}"
source "$CONFIG_DIR/colors.sh"

refresh_menu() {
    OS_VER=$(sw_vers -productVersion 2>/dev/null)
    CHIP=$(sysctl -n machdep.cpu.brand_string 2>/dev/null | sed 's/Apple //')
    if pgrep -x menubar-guard >/dev/null 2>&1; then
        GUARD_LBL="原生顶栏拦截：已开启 (按住⌥可呼出)"
        GUARD_COL="$MINT_GREEN"
    else
        GUARD_LBL="原生顶栏拦截：已关闭 (点击开启)"
        GUARD_COL="$MUTED_SLATE"
    fi

    if pgrep -x caffeinate >/dev/null 2>&1; then
        CAFF_LBL="屏幕常亮模式：已开启"
        CAFF_COL="$MINT_GREEN"
    else
        CAFF_LBL="屏幕常亮模式：已关闭"
        CAFF_COL="$MUTED_SLATE"
    fi

    sketchybar \
        --set menu.header label="DeepSeek Abyss · macOS ${OS_VER} (${CHIP})" \
        --set menu.guard icon.color="$GUARD_COL" label="$GUARD_LBL" \
        --set menu.caff icon.color="$CAFF_COL" label="$CAFF_LBL"
}

if [ "$1" = "toggle_guard" ]; then
    if pgrep -x menubar-guard >/dev/null 2>&1; then
        pkill -x menubar-guard 2>/dev/null || true
        sleep 0.15
        refresh_menu
    else
        nohup "$CONFIG_DIR/menubar-guard" --prompt </dev/null >/dev/null 2>&1 &
        sleep 0.4
        if pgrep -x menubar-guard >/dev/null 2>&1; then
            refresh_menu
        else
            sketchybar --set menu.guard icon.color="$WARM_PEARL" label="请先在「隐私→辅助功能」勾选 menubar-guard"
        fi
    fi
    exit 0
fi

if [ "$1" = "toggle_caff" ]; then
    if pgrep -x caffeinate >/dev/null 2>&1; then
        pkill -x caffeinate 2>/dev/null || true
    else
        caffeinate -di >/dev/null 2>&1 &
    fi
    sleep 0.1
    refresh_menu
    "$CONFIG_DIR/plugins/caffeinate.sh" &
    exit 0
fi

case "$SENDER" in
    "mouse.clicked")
        STATE=$(sketchybar --query deepseek_logo | jq -r '.popup.drawing')
        if [ "$STATE" = "on" ]; then
            sketchybar --animate sin 10 --set deepseek_logo popup.drawing=off
        else
            close_other_popups "deepseek_logo"
            refresh_menu
            sketchybar --animate sin 12 --set deepseek_logo popup.drawing=on
        fi
        ;;
    "mouse.entered")
        sketchybar --animate sin 10 --set left_island \
            background.color="$ISLAND_HOVER_BG" \
            background.border_color="$ISLAND_HOVER_BORDER" \
            --set deepseek_logo icon.color="$PEARL_WHITE"
        ;;
    "mouse.exited")
        sketchybar --animate sin 12 --set left_island \
            background.color="$ISLAND_BG" \
            background.border_color="$ISLAND_BORDER" \
            --set deepseek_logo icon.color="$STAR_CYAN"
        ;;
    "mouse.exited.global")
        sketchybar --animate sin 10 --set deepseek_logo popup.drawing=off
        ;;
esac
