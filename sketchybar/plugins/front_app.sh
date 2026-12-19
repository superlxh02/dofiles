#!/usr/bin/env bash
# =============================================================================
# Active Front App Pill + Native macOS App Menu Bar Mapping + Collapsible
# AeroSpace Workspace Settings
# =============================================================================

CONFIG_DIR="${CONFIG_DIR:-$HOME/.config/sketchybar}"
source "$CONFIG_DIR/colors.sh"
source "$CONFIG_DIR/plugins/icon_map.sh"

APP_MENU_BIN="$CONFIG_DIR/app-menu"
WS_STATE_FILE="/tmp/sketchybar_front_ws_open"

menu_icon_and_color() {
    local idx="$1"
    local title="$2"
    if [ "$idx" -eq 1 ]; then
        printf '%s\t%s' "󰘳" "$STAR_CYAN"
        return
    fi
    case "$title" in
        File|文件|档案|檔案)                     printf '%s\t%s' "󰈔" "$ICE_BLUE" ;;
        Edit|编辑|編輯)                          printf '%s\t%s' "󰏫" "$ICE_BLUE" ;;
        Selection|选择|選擇)                     printf '%s\t%s' "󰒉" "$ICE_BLUE" ;;
        View|显示|视图|檢視|顯示)                printf '%s\t%s' "󰈈" "$ICE_BLUE" ;;
        Go|前往|转到|轉到)                       printf '%s\t%s' "󰁔" "$ICE_BLUE" ;;
        History|历史记录|歷史記錄)               printf '%s\t%s' "󰋚" "$ICE_BLUE" ;;
        Bookmarks|书签|書籤)                     printf '%s\t%s' "󰃀" "$ICE_BLUE" ;;
        Profiles|个人资料|用戶)                  printf '%s\t%s' "󰀄" "$ICE_BLUE" ;;
        Tab|标签页|標籤頁)                       printf '%s\t%s' "󰓩" "$ICE_BLUE" ;;
        Run|运行|Debug|调试)                     printf '%s\t%s' "󰐊" "$MINT_GREEN" ;;
        Terminal|终端|終端|Shell)                printf '%s\t%s' "󰆍" "$MINT_GREEN" ;;
        Window|窗口|視窗)                        printf '%s\t%s' "󱂬" "$PERIWINKLE" ;;
        Help|帮助|說明)                          printf '%s\t%s' "󰋗" "$WARM_PEARL" ;;
        *)                                       printf '%s\t%s' "󰒍" "$SOFT_WHITE" ;;
    esac
}

set_ws_expanded() {
    local expand="$1"
    if [ "$expand" = "1" ]; then
        touch "$WS_STATE_FILE"
        sketchybar \
            --set front.ws.toggle label="工作区设置  ▾" \
            --set win.center drawing=on \
            --set win.tile drawing=on \
            --set win.full drawing=on \
            --set win.nextmon drawing=on \
            --set win.balance drawing=on
    else
        rm -f "$WS_STATE_FILE"
        sketchybar \
            --set front.ws.toggle label="工作区设置  ▸" \
            --set win.center drawing=off \
            --set win.tile drawing=off \
            --set win.full drawing=off \
            --set win.nextmon drawing=off \
            --set win.balance drawing=off
    fi
}

refresh_app_menus() {
    if [ ! -x "$APP_MENU_BIN" ]; then
        return
    fi

    local raw
    raw=$("$APP_MENU_BIN" list 2>/dev/null || true)
    [ -z "$raw" ] && return

    local pid="" app_name=""
    local args=()
    local slot=0

    while IFS=$'\t' read -r col1 col2 col3; do
        if [ "$col1" = "PID" ]; then
            pid="$col2"
            app_name="$col3"
            args+=(--set front.menu.hdr label="应用菜单 · ${app_name:-当前应用}")
            continue
        fi
        [ -z "$col1" ] || [ -z "$col2" ] && continue
        slot=$((slot + 1))
        [ "$slot" -gt 12 ] && break

        local ic_pair icon icol
        ic_pair=$(menu_icon_and_color "$slot" "$col2")
        icon="${ic_pair%%$'\t'*}"
        icol="${ic_pair#*$'\t'}"

        args+=(
            --set "front.menu.${slot}"
                drawing=on
                icon="$icon"
                icon.color="$icol"
                label="${col2}  ▸"
                click_script="$CONFIG_DIR/plugins/front_app.sh open_menu ${pid} ${col1}"
        )
    done <<< "$raw"

    while [ "$slot" -lt 12 ]; do
        slot=$((slot + 1))
        args+=(--set "front.menu.${slot}" drawing=off)
    done

    if [ ${#args[@]} -gt 0 ]; then
        sketchybar "${args[@]}"
    fi
}

case "$1" in
    "prewarm")
        set_ws_expanded 0
        refresh_app_menus
        exit 0
        ;;
    "toggle_ws")
        if [ -f "$WS_STATE_FILE" ]; then
            set_ws_expanded 0
        else
            set_ws_expanded 1
        fi
        exit 0
        ;;
    "open_menu")
        target_pid="$2"
        menu_idx="$3"
        rm -f "$POPUP_STATE_FILE" "$WS_STATE_FILE"
        sketchybar \
            --set front_app popup.drawing=off \
            --set front.ws.toggle label="工作区设置  ▸" \
            --set win.center drawing=off \
            --set win.tile drawing=off \
            --set win.full drawing=off \
            --set win.nextmon drawing=off \
            --set win.balance drawing=off
        if [ -x "$APP_MENU_BIN" ] && [ -n "$target_pid" ] && [ -n "$menu_idx" ]; then
            nohup "$APP_MENU_BIN" popup "$target_pid" "$menu_idx" </dev/null >/dev/null 2>&1 &
        fi
        exit 0
        ;;
esac

case "$SENDER" in
    "mouse.clicked")
        [ -f "$WS_STATE_FILE" ] && set_ws_expanded 0
        if toggle_popup_fast "front_app"; then
            refresh_app_menus &
        fi
        ;;
    "mouse.entered")
        sketchybar --animate sin 8 --set front_app \
            background.color="$ISLAND_HOVER_BG" \
            background.border_color="$ISLAND_HOVER_BORDER"
        ;;
    "mouse.exited")
        sketchybar --animate sin 10 --set front_app \
            background.color="$ISLAND_SUB_BG" \
            background.border_color="$ISLAND_BORDER"
        ;;
    "mouse.exited.global")
        ;;
    *)
        APP_NAME="$INFO"
        if [ -z "$APP_NAME" ]; then
            APP_NAME=$(osascript -e 'tell application "System Events" to get name of first application process whose frontmost is true' 2>/dev/null)
        fi
        if [ -n "$APP_NAME" ]; then
            __icon_map "$APP_NAME"
            sketchybar --animate sin 14 \
                --set front_app \
                icon="$icon_result" \
                label="$APP_NAME"
        fi
        refresh_app_menus &
        ;;
esac
