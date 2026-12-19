#!/usr/bin/env bash
# =============================================================================
# Active Front App Pill — 100% DeepSeek Frosted-Glass Multi-Level App Menu Bar
# + Collapsible AeroSpace Workspace Settings (Zero Native macOS NSMenu!)
# =============================================================================

CONFIG_DIR="${CONFIG_DIR:-$HOME/.config/sketchybar}"
source "$CONFIG_DIR/colors.sh"
source "$CONFIG_DIR/plugins/icon_map.sh"

APP_MENU_BIN="$CONFIG_DIR/app-menu"
WS_STATE_FILE="/tmp/sketchybar_front_ws_open"
NAV_STACK_FILE="/tmp/sketchybar_front_menu_nav"
MAX_SLOTS=22

b64_encode() {
    printf '%s' "$1" | base64 | tr -d '\n'
}

b64_decode() {
    printf '%s' "$1" | base64 --decode 2>/dev/null || true
}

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
            --set front.ws.toggle drawing=on label="工作区设置  ▾" \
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

render_root_menus() {
    rm -f "$NAV_STACK_FILE" "$WS_STATE_FILE"
    if [ ! -x "$APP_MENU_BIN" ]; then
        return
    fi

    local raw
    raw=$("$APP_MENU_BIN" list 2>/dev/null || true)
    [ -z "$raw" ] && return

    local pid="" app_name=""
    local args=(
        --set front.menu.back drawing=off
        --set front.menu.page drawing=off
        --set front.ws.toggle drawing=on label="工作区设置  ▸"
        --set win.center drawing=off
        --set win.tile drawing=off
        --set win.full drawing=off
        --set win.nextmon drawing=off
        --set win.balance drawing=off
    )
    local slot=0

    while IFS='|' read -r col1 col2 col3; do
        if [ "$col1" = "PID" ]; then
            pid="$col2"
            app_name="$col3"
            args+=(--set front.menu.hdr label="应用菜单 · ${app_name:-当前应用}")
            continue
        fi
        [ -z "$col1" ] || [ -z "$col2" ] && continue
        slot=$((slot + 1))
        [ "$slot" -gt "$MAX_SLOTS" ] && break

        local ic_pair icon icol b64_t
        ic_pair=$(menu_icon_and_color "$slot" "$col2")
        icon="${ic_pair%%$'\t'*}"
        icol="${ic_pair#*$'\t'}"
        b64_t=$(b64_encode "$col2")

        args+=(
            --set "front.menu.${slot}"
                drawing=on
                icon="$icon"
                icon.color="$icol"
                label="${col2}  ▸"
                label.font="$FONT_LABEL:Medium:13.0"
                label.color="$PEARL_WHITE"
                click_script="$CONFIG_DIR/plugins/front_app.sh drill ${pid} ${col1} ${b64_t}"
        )
    done <<< "$raw"

    while [ "$slot" -lt "$MAX_SLOTS" ]; do
        slot=$((slot + 1))
        args+=(--set "front.menu.${slot}" drawing=off)
    done

    sketchybar "${args[@]}"
}

build_breadcrumb() {
    if [ ! -s "$NAV_STACK_FILE" ]; then
        echo "应用菜单"
        return
    fi
    local crumb=""
    while IFS='|' read -r _p _path _b64; do
        local t
        t=$(b64_decode "$_b64")
        [ -z "$t" ] && continue
        if [ -z "$crumb" ]; then
            crumb="$t"
        else
            crumb="${crumb} › ${t}"
        fi
    done < "$NAV_STACK_FILE"
    if [ "${#crumb}" -gt 32 ]; then
        crumb="…${crumb: -31}"
    fi
    echo "$crumb"
}

render_submenu_page() {
    local pid="$1"
    local path="$2"
    local page="${3:-1}"
    [ ! -x "$APP_MENU_BIN" ] && return

    local raw
    raw=$("$APP_MENU_BIN" children "$pid" "$path" 2>/dev/null || true)

    local lines=()
    if [ -n "$raw" ]; then
        while IFS= read -r ln; do
            [ -n "$ln" ] && lines+=("$ln")
        done <<< "$raw"
    fi

    local total=${#lines[@]}
    local total_pages=$(( (total + MAX_SLOTS - 1) / MAX_SLOTS ))
    [ "$total_pages" -lt 1 ] && total_pages=1
    [ "$page" -lt 1 ] && page=1
    [ "$page" -gt "$total_pages" ] && page=1

    local start_idx=$(( (page - 1) * MAX_SLOTS ))
    local end_idx=$(( start_idx + MAX_SLOTS ))
    [ "$end_idx" -gt "$total" ] && end_idx="$total"

    local crumb
    crumb=$(build_breadcrumb)

    local args=(
        --set front.menu.hdr label="$crumb"
        --set front.menu.back drawing=on label="返回上一级"
        --set front.ws.toggle drawing=off
        --set win.center drawing=off
        --set win.tile drawing=off
        --set win.full drawing=off
        --set win.nextmon drawing=off
        --set win.balance drawing=off
    )

    local slot=0
    if [ "$total" -eq 0 ]; then
        slot=1
        args+=(
            --set front.menu.1
                drawing=on
                icon="─"
                icon.color="$MUTED_SLATE"
                label="（无可用菜单项）"
                label.font="$FONT_LABEL:Regular:12.5"
                label.color="$MUTED_SLATE"
                click_script=""
        )
    else
        local idx=$start_idx
        while [ "$idx" -lt "$end_idx" ]; do
            local line="${lines[$idx]}"
            local cpath title shortcut enabled has_sub checked
            IFS='|' read -r cpath title shortcut enabled has_sub checked <<< "$line"
            slot=$((slot + 1))

            local disp_title="$title"
            if [ "${#disp_title}" -gt 26 ]; then
                disp_title="${disp_title:0:25}…"
            fi

            if [ "$has_sub" = "1" ]; then
                local b64_t
                b64_t=$(b64_encode "$title")
                local lcol="$PEARL_WHITE"
                local icol="$STAR_CYAN"
                local cscript="$CONFIG_DIR/plugins/front_app.sh drill ${pid} ${cpath} ${b64_t}"
                if [ "$enabled" = "0" ]; then
                    lcol="$MUTED_SLATE"
                    icol="$MUTED_SLATE"
                    cscript=""
                fi
                args+=(
                    --set "front.menu.${slot}"
                        drawing=on
                        icon="󰅂"
                        icon.color="$icol"
                        label="${disp_title}  ▸"
                        label.font="$FONT_LABEL:Medium:13.0"
                        label.color="$lcol"
                        click_script="$cscript"
                )
            elif [ "$enabled" = "0" ]; then
                args+=(
                    --set "front.menu.${slot}"
                        drawing=on
                        icon="─"
                        icon.color="$MUTED_SLATE"
                        label="${disp_title}"
                        label.font="$FONT_LABEL:Regular:12.0"
                        label.color="$MUTED_SLATE"
                        click_script=""
                )
            else
                local lbl="$disp_title"
                [ -n "$shortcut" ] && lbl="${disp_title}   ${shortcut}"
                local ic="•"
                local ic_col="$ICE_BLUE"
                local lb_col="$SOFT_WHITE"
                if [ "$checked" = "1" ]; then
                    ic="󰄬"
                    ic_col="$MINT_GREEN"
                    lb_col="$PEARL_WHITE"
                fi
                args+=(
                    --set "front.menu.${slot}"
                        drawing=on
                        icon="$ic"
                        icon.color="$ic_col"
                        label="$lbl"
                        label.font="$FONT_LABEL:Regular:13.0"
                        label.color="$lb_col"
                        click_script="$CONFIG_DIR/plugins/front_app.sh press ${pid} ${cpath}"
                )
            fi
            idx=$((idx + 1))
        done
    fi

    while [ "$slot" -lt "$MAX_SLOTS" ]; do
        slot=$((slot + 1))
        args+=(--set "front.menu.${slot}" drawing=off)
    done

    if [ "$total_pages" -gt 1 ]; then
        local next_page=$(( (page % total_pages) + 1 ))
        args+=(
            --set front.menu.page
                drawing=on
                label="切换更多菜单项 (第 ${page}/${total_pages} 页)  ▸"
                click_script="$CONFIG_DIR/plugins/front_app.sh page ${pid} ${path} ${next_page}"
        )
    else
        args+=(--set front.menu.page drawing=off)
    fi

    sketchybar "${args[@]}"
}

case "$1" in
    "prewarm")
        render_root_menus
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
    "drill")
        target_pid="$2"
        menu_path="$3"
        b64_title="$4"
        printf '%s|%s|%s\n' "$target_pid" "$menu_path" "$b64_title" >> "$NAV_STACK_FILE"
        render_submenu_page "$target_pid" "$menu_path" 1
        exit 0
        ;;
    "page")
        target_pid="$2"
        menu_path="$3"
        page_num="$4"
        render_submenu_page "$target_pid" "$menu_path" "$page_num"
        exit 0
        ;;
    "back")
        if [ -s "$NAV_STACK_FILE" ]; then
            line_cnt=$(wc -l < "$NAV_STACK_FILE" | tr -d ' ')
            if [ "${line_cnt:-0}" -le 1 ]; then
                render_root_menus
            else
                head -n $((line_cnt - 1)) "$NAV_STACK_FILE" > "${NAV_STACK_FILE}.tmp"
                mv -f "${NAV_STACK_FILE}.tmp" "$NAV_STACK_FILE"
                last_line=$(tail -n 1 "$NAV_STACK_FILE")
                IFS='|' read -r prev_pid prev_path _prev_b64 <<< "$last_line"
                render_submenu_page "$prev_pid" "$prev_path" 1
            fi
        else
            render_root_menus
        fi
        exit 0
        ;;
    "press")
        target_pid="$2"
        menu_path="$3"
        rm -f "$POPUP_STATE_FILE" "$WS_STATE_FILE" "$NAV_STACK_FILE"
        sketchybar --set front_app popup.drawing=off
        if [ -x "$APP_MENU_BIN" ] && [ -n "$target_pid" ] && [ -n "$menu_path" ]; then
            "$APP_MENU_BIN" press "$target_pid" "$menu_path" >/dev/null 2>&1 &
        fi
        # Silently reset popup back to root view so next click opens cleanly with zero flash
        (sleep 0.08; render_root_menus) >/dev/null 2>&1 &
        exit 0
        ;;
esac

case "$SENDER" in
    "mouse.clicked")
        # If user previously left popup in a submenu or expanded workspace settings, reset to root before opening
        if [ -f "$NAV_STACK_FILE" ] || [ -f "$WS_STATE_FILE" ]; then
            render_root_menus
        fi
        if toggle_popup_fast "front_app"; then
            render_root_menus &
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
        render_root_menus &
        ;;
esac
