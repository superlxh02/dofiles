#!/usr/bin/env bash
# =============================================================================
# Dynamic Tray Island — Clash · Messaging · AeroSpace · OrbStack
# Shows icons ONLY for apps that are currently running; hides when not running
# =============================================================================

CONFIG_DIR="${CONFIG_DIR:-$HOME/.config/sketchybar}"
source "$CONFIG_DIR/colors.sh"

CLASH_SOCK="/tmp/verge/verge-mihomo.sock"

mihomo_get() {
    local ep="$1"
    if [ -S "$CLASH_SOCK" ]; then
        curl -fsS --max-time 0.6 --unix-socket "$CLASH_SOCK" "http://localhost${ep}" 2>/dev/null
        return $?
    fi
    for port in 9097 9090 19090; do
        if curl -fsS --max-time 0.4 "http://127.0.0.1:${port}${ep}" 2>/dev/null; then
            return 0
        fi
    done
    return 1
}

mihomo_patch() {
    local ep="$1"
    local body="$2"
    if [ -S "$CLASH_SOCK" ]; then
        curl -fsS --max-time 0.6 --unix-socket "$CLASH_SOCK" -X PATCH -H "Content-Type: application/json" -d "$body" "http://localhost${ep}" >/dev/null 2>&1
        return $?
    fi
    for port in 9097 9090 19090; do
        if curl -fsS --max-time 0.4 -X PATCH -H "Content-Type: application/json" -d "$body" "http://127.0.0.1:${port}${ep}" >/dev/null 2>&1; then
            return 0
        fi
    done
    return 1
}

is_clash_running() {
    pgrep -x "clash-verge" >/dev/null 2>&1 || \
    pgrep -x "ClashX Pro" >/dev/null 2>&1 || \
    pgrep -x "ClashX" >/dev/null 2>&1
}

sogou_item_args() {
    local cur_raw cur_id
    cur_raw=$("$CONFIG_DIR/im-switch" get 2>/dev/null || true)
    cur_id="${cur_raw%%|*}"
    if [[ "$cur_id" == *sogou* ]]; then
        SOGOU_ARGS=(
            --set tray.sogou
                drawing=on
                icon.drawing=off
                background.color="$TRANSPARENT"
                background.border_width=0
                background.image="$CONFIG_DIR/icons/sogou.png"
                background.image.drawing=on
                background.image.scale=0.22
        )
    else
        SOGOU_ARGS=(
            --set tray.sogou
                drawing=on
                icon="A"
                icon.drawing=on
                icon.color="$PEARL_WHITE"
                icon.padding_left=7
                icon.padding_right=7
                background.image.drawing=off
                background.color=0x337cc4ff
                background.border_color=0x887cc4ff
                background.border_width=1
        )
    fi
}

refresh_sogou_popup() {
    local cur_raw cur_id cur_name
    cur_raw=$("$CONFIG_DIR/im-switch" get 2>/dev/null || echo "|未知")
    cur_id="${cur_raw%%|*}"
    cur_name="${cur_raw#*|}"
    [ -z "$cur_name" ] && cur_name="未知"

    local cn_ic="○" cn_col="$MUTED_SLATE" cn_lcol="$SOFT_WHITE"
    local abc_ic="○" abc_col="$MUTED_SLATE" abc_lcol="$SOFT_WHITE"
    if [[ "$cur_id" == *sogou* ]]; then
        cn_ic="●"; cn_col="$MINT_GREEN"; cn_lcol="$PEARL_WHITE"
    elif [[ "$cur_id" == *ABC* ]] || [[ "$cur_id" == *.US ]]; then
        abc_ic="●"; abc_col="$STAR_CYAN"; abc_lcol="$PEARL_WHITE"
    fi

    sketchybar \
        --set sogou.pop.status label="当前输入法：${cur_name}（右键图标快切）" \
        --set sogou.pop.cn icon="$cn_ic" icon.color="$cn_col" label.color="$cn_lcol" \
        --set sogou.pop.abc icon="$abc_ic" icon.color="$abc_col" label.color="$abc_lcol"
}

sogou_action() {
    local act="$1"
    local arg="$2"
    close_all_popups
    case "$act" in
        set)
            [ -n "$arg" ] && "$CONFIG_DIR/im-switch" set "$arg" >/dev/null 2>&1 || true
            sleep 0.05
            sogou_item_args
            sketchybar "${SOGOU_ARGS[@]}"
            refresh_sogou_popup
            ;;
        prefs)
            # SogouPreference stays alive with 0 windows after closing ×, causing `open` to show menu only.
            # If no AeroSpace window exists for it, restart the process cleanly so its window always appears!
            local pref_win
            pref_win=$(aerospace list-windows --all --format '%{window-id}|%{app-bundle-id}' 2>/dev/null | awk -F'|' '$2 == "com.sogou.SogouPreference" {print $1; exit}')
            if [ -n "$pref_win" ]; then
                aerospace move-node-to-workspace --window-id "$pref_win" "$(aerospace list-workspaces --focused 2>/dev/null | head -n 1)" 2>/dev/null || true
                aerospace focus --window-id "$pref_win" 2>/dev/null || open "/Library/Input Methods/SogouInput.app/Contents/SogouPreference.app"
            else
                pkill -x "SogouPreference" 2>/dev/null || true
                sleep 0.15
                open "/Library/Input Methods/SogouInput.app/Contents/SogouPreference.app"
            fi
            ;;
        skin)
            pkill -x "SGSkinManager" 2>/dev/null || true
            sleep 0.15
            open "/Library/Input Methods/SogouInput.app/Contents/SGSkinManager.app"
            ;;
        sys)
            open "x-apple.systempreferences:com.apple.Keyboard-Settings.extension"
            ;;
    esac
}

update_tray() {
    local any=0
    local args=()

    # 0. Sogou Input Method / Active Input Source (shows Sogou icon when CN, A badge when ABC)
    if [ -d "/Library/Input Methods/SogouInput.app" ] && [ -x "$CONFIG_DIR/im-switch" ]; then
        any=1
        sogou_item_args
        args+=("${SOGOU_ARGS[@]}")
    else
        args+=(--set tray.sogou drawing=off popup.drawing=off)
    fi

    # 1. Clash (Clash Verge / ClashX) — uses real Clash Verge app icon + smart app-aware switcher
    if is_clash_running; then
        any=1
        args+=(--set tray.clash drawing=on)
        "$CONFIG_DIR/plugins/clash_smart.sh" apply >/dev/null 2>&1 &
    else
        args+=(--set tray.clash drawing=off popup.drawing=off)
    fi

    # 2. WeChat
    if pgrep -x "WeChat" >/dev/null 2>&1; then
        any=1
        args+=(--set tray.wechat drawing=on icon=":wechat:" icon.color="$MINT_GREEN")
    else
        args+=(--set tray.wechat drawing=off popup.drawing=off)
    fi

    local app running current
    running=$("$CONFIG_DIR/app-menu" running)
    current=$(cat "$POPUP_STATE_FILE" 2>/dev/null)
    for app in "${CHAT_APPS[@]}"; do
        chat_app_info "$app"
        if grep -Fxq "$chat_bundle" <<< "$running"; then
            any=1
            args+=(--set "tray.$app" drawing=on background.image="app.$chat_bundle"
                background.image.scale=0.74 background.image.drawing=on)
        else
            args+=(--set "tray.$app" drawing=off popup.drawing=off)
            if [ "$current" = "tray.$app" ]; then rm -f "$POPUP_STATE_FILE"; fi
        fi
    done

    # 3. AeroSpace (shows focused workspace badge like native AeroSpace menu bar icon)
    if pgrep -x "AeroSpace" >/dev/null 2>&1; then
        any=1
        local ws="${FOCUSED_WORKSPACE:-$(aerospace list-workspaces --focused 2>/dev/null | head -n 1)}"
        [ -z "$ws" ] && ws="1"
        [ "$ws" = "vscodeworkspace" ] && ws="CODE"
        args+=(--set tray.aerospace drawing=on icon="$ws" icon.color="$PEARL_WHITE")
    else
        args+=(--set tray.aerospace drawing=off popup.drawing=off)
    fi

    # 4. OrbStack — uses real OrbStack MenuBarIcon extracted from Assets.car
    if pgrep -x "OrbStack" >/dev/null 2>&1; then
        any=1
        args+=(--set tray.orbstack drawing=on)
    else
        args+=(--set tray.orbstack drawing=off popup.drawing=off)
        if [ "$current" = "tray.orbstack" ]; then rm -f "$POPUP_STATE_FILE"; fi
    fi

    # Show/hide outer island bracket and spacers cleanly
    if [ "$any" -eq 1 ]; then
        args+=(
            --set tray.pad_l drawing=on
            --set tray.pad_r drawing=on
            --set tray_island background.drawing=on
            --set right_gap1b drawing=on
        )
    else
        args+=(
            --set tray.pad_l drawing=off
            --set tray.pad_r drawing=off
            --set tray_island background.drawing=off
            --set right_gap1b drawing=off
        )
    fi

    sketchybar "${args[@]}"
}

refresh_clash_popup() {
    local clash_running=0
    is_clash_running && clash_running=1
    local sys_proxy="关闭"
    local sys_col="$MUTED_SLATE"
    if scutil --proxy 2>/dev/null | grep -qE "HTTPEnable : 1|SOCKSEnable : 1"; then
        sys_proxy="已开启"
        sys_col="$MINT_GREEN"
    fi

    local cfg_json tun_on mode_raw mode_str="运行中" tun_str="未启用"
    cfg_json=$(mihomo_get "/configs" 2>/dev/null || true)
    if [ -n "$cfg_json" ]; then
        tun_on=$(printf '%s' "$cfg_json" | jq -r '.tun.enable // false')
        [ "$tun_on" = "true" ] && tun_str="TUN 开启"
        mode_raw=$(printf '%s' "$cfg_json" | jq -r '.mode // empty')
        case "$mode_raw" in
            rule)   mode_str="规则模式 (Rule)" ;;
            global) mode_str="全局模式 (Global)" ;;
            direct) mode_str="直连模式 (Direct)" ;;
            *)      [ -n "$mode_raw" ] && mode_str="$mode_raw" ;;
        esac
    elif ifconfig 2>/dev/null | grep -q "198.18.0."; then
        tun_str="TUN 接管中"
    fi

    local smart_raw smart_state smart_label smart_col="$STAR_CYAN"
    smart_raw=$("$CONFIG_DIR/plugins/clash_smart.sh" status 2>/dev/null || echo "offline|智能分流：未就绪")
    smart_state="${smart_raw%%|*}"
    smart_label="${smart_raw#*|}"
    case "$smart_state" in
        active)      smart_col="$MINT_GREEN" ;;
        paused)      smart_col="$MUTED_SLATE" ;;
        need_reload) smart_col="$WARM_PEARL" ;;
        *)           smart_col="$MUTED_SLATE" ;;
    esac

    if [ "$clash_running" -eq 1 ]; then
        sketchybar \
            --set clash.pop.status icon.color="$MINT_GREEN" label="Clash Verge · ${mode_str}" \
            --set clash.pop.smart icon.color="$smart_col" label="$smart_label" \
            --set clash.pop.proxy icon.color="$sys_col" label="系统代理：${sys_proxy} · ${tun_str}"
    else
        sketchybar \
            --set clash.pop.status icon.color="$CORAL_ROSE" label="Clash Verge 未运行" \
            --set clash.pop.smart icon.color="$MUTED_SLATE" label="智能分流：待启动" \
            --set clash.pop.proxy icon.color="$MUTED_SLATE" label="系统代理：${sys_proxy}"
    fi
}

focus_app() {
    local bundle="$1" window
    window=$(aerospace list-windows --all --format '%{window-id}|%{app-bundle-id}' 2>/dev/null |
        awk -F'|' -v id="$bundle" '$2 == id {print $1; exit}')
    if [ -n "$window" ] && aerospace focus --window-id "$window" 2>/dev/null; then return; fi
    open -b "$bundle"
}

refresh_orb_popup() {
    local status="未启动" machines="Linux 实例" containers="Docker 容器" ids
    if orbctl status >/dev/null 2>&1; then
        status="运行中"
        if ids=$(orbctl list -rq 2>/dev/null); then
            machines+="  ·  $(printf '%s\n' "$ids" | awk 'NF {n++} END {print n+0}') 台运行中"
        fi
        if ids=$(docker --context orbstack ps -q 2>/dev/null); then
            containers+="  ·  $(printf '%s\n' "$ids" | awk 'NF {n++} END {print n+0}') 个运行中"
        fi
    elif ! command -v orbctl >/dev/null; then
        status="未安装命令行工具"
    fi
    sketchybar --set orb.pop.status label="OrbStack · $status  ⟳" \
        --set orb.pop.machines label="$machines" --set orb.pop.containers label="$containers"
}

orb_action() {
    if [ "$1" = refresh ]; then refresh_orb_popup; return; fi
    close_all_popups
    case "$1" in
        open) focus_app dev.kdrag0n.MacVirt ;;
        quit) "$CONFIG_DIR/app-menu" quit dev.kdrag0n.MacVirt ;;
        top) open -na kitty --args --title "OrbStack · 资源监控" "$(command -v orbctl)" top ;;
        machines) open -na kitty --args --hold --title "OrbStack · Linux" "$(command -v orbctl)" list ;;
        containers) open -na kitty --args --hold --title "OrbStack · Docker" "$(command -v docker)" --context orbstack ps -a ;;
    esac
}

set_clash_mode() {
    local mode="$1"
    mihomo_patch "/configs" "{\"mode\":\"${mode}\"}"
    refresh_clash_popup
    update_tray
}

refresh_aerospace_popup() {
    local focused="${FOCUSED_WORKSPACE:-$(aerospace list-workspaces --focused 2>/dev/null | head -n 1)}"
    local all_win
    all_win=$(aerospace list-windows --all --format '%{workspace}|%{app-name}' 2>/dev/null)
    local all_ws
    all_ws=$(aerospace list-workspaces --all 2>/dev/null)

    local args=(--set aero.pop.status label="AeroSpace · Workspace ${focused:-?}")
    local idx=1

    while IFS= read -r sid; do
        [ -z "$sid" ] && continue
        [ "$idx" -gt 12 ] && break
        local apps
        apps=$(printf '%s\n' "$all_win" | awk -F'|' -v ws="$sid" '$1 == ws { print $2 }' | awk '!seen[$0]++' | paste -sd ', ' -)
        if [ "$sid" = "$focused" ] || [ -n "$apps" ]; then
            local display="$sid"
            [ "$sid" = "vscodeworkspace" ] && display="CODE"
            local label_txt="$display"
            [ -n "$apps" ] && label_txt="${display}  ·  ${apps}"
            if [ "${#label_txt}" -gt 34 ]; then
                label_txt="${label_txt:0:33}…"
            fi
            if [ "$sid" = "$focused" ]; then
                args+=(
                    --set "aero.pop.ws${idx}"
                    drawing=on
                    icon="●"
                    icon.color="$STAR_CYAN"
                    label="$label_txt"
                    label.color="$PEARL_WHITE"
                    click_script="rm -f /tmp/sketchybar_open_popup; sketchybar --set tray.aerospace popup.drawing=off; \"$HOME/.config/aerospace/center-window\" switch workspace '$sid' || aerospace workspace '$sid'"
                )
            else
                args+=(
                    --set "aero.pop.ws${idx}"
                    drawing=on
                    icon="○"
                    icon.color="$MUTED_SLATE"
                    label="$label_txt"
                    label.color="$SOFT_WHITE"
                    click_script="rm -f /tmp/sketchybar_open_popup; sketchybar --set tray.aerospace popup.drawing=off; \"$HOME/.config/aerospace/center-window\" switch workspace '$sid' || aerospace workspace '$sid'"
                )
            fi
            idx=$((idx + 1))
        fi
    done <<< "$all_ws"

    while [ "$idx" -le 12 ]; do
        args+=(--set "aero.pop.ws${idx}" drawing=off)
        idx=$((idx + 1))
    done

    sketchybar "${args[@]}"
}

toggle_popup() {
    local item="$1"
    if toggle_popup_fast "$item"; then
        case "$item" in
            "tray.sogou")     refresh_sogou_popup & ;;
            "tray.clash")     refresh_clash_popup & ;;
            "tray.aerospace") refresh_aerospace_popup & ;;
            "tray.orbstack")  refresh_orb_popup & ;;
        esac
    fi
}

case "$1" in
    "prewarm")
        if [ -x "$CONFIG_DIR/im-switch" ]; then refresh_sogou_popup; fi
        refresh_clash_popup
        refresh_aerospace_popup
        if pgrep -x OrbStack >/dev/null; then refresh_orb_popup; fi
        exit 0
        ;;
    "sogou")
        sogou_action "$2" "$3"
        exit 0
        ;;
    "chat")
        chat_app_info "$2" || exit 1
        close_all_popups
        case "$3" in
            open) focus_app "$chat_bundle" ;;
            hide|quit) "$CONFIG_DIR/app-menu" "$3" "$chat_bundle" ;;
        esac
        exit 0
        ;;
    "orb")
        orb_action "$2"
        exit 0
        ;;
    "clash_mode")
        set_clash_mode "$2"
        exit 0
        ;;
    "clash_smart_toggle")
        "$CONFIG_DIR/plugins/clash_smart.sh" toggle
        refresh_clash_popup
        exit 0
        ;;
    "clash_open")
        rm -f "$POPUP_STATE_FILE"
        sketchybar --set tray.clash popup.drawing=off
        if pgrep -x "ClashX Pro" >/dev/null 2>&1; then
            open -a "ClashX Pro"
        else
            open -a "Clash Verge"
        fi
        exit 0
        ;;
esac

case "$SENDER" in
    "input_source_change")
        if [ -d "/Library/Input Methods/SogouInput.app" ] && [ -x "$CONFIG_DIR/im-switch" ]; then
            sogou_item_args
            sketchybar "${SOGOU_ARGS[@]}"
            refresh_sogou_popup &
        fi
        ;;
    "aerospace_workspace_change")
        if pgrep -x "AeroSpace" >/dev/null 2>&1; then
            ws="${FOCUSED_WORKSPACE:-$(aerospace list-workspaces --focused 2>/dev/null | head -n 1)}"
            [ -z "$ws" ] && ws="1"
            [ "$ws" = "vscodeworkspace" ] && ws="CODE"
            sketchybar --set tray.aerospace drawing=on icon="$ws" icon.color="$PEARL_WHITE"
        fi
        ;;
    "mouse.clicked")
        case "$NAME" in
            "tray.sogou")
                if [ "$BUTTON" = "right" ]; then
                    "$CONFIG_DIR/im-switch" toggle >/dev/null 2>&1 || true
                    sleep 0.05
                    sogou_item_args
                    sketchybar "${SOGOU_ARGS[@]}"
                    refresh_sogou_popup &
                else
                    toggle_popup "tray.sogou"
                fi
                ;;
            "tray.clash")
                toggle_popup "tray.clash"
                ;;
            "tray.wechat")
                if [ "$BUTTON" = "right" ]; then
                    toggle_popup "tray.wechat"
                else
                    open -a "WeChat"
                fi
                ;;
            "tray.aerospace")
                toggle_popup "tray.aerospace"
                ;;
            "tray.orbstack"|"tray.qq"|"tray.wecom"|"tray.feishu")
                toggle_popup "$NAME"
                ;;
        esac
        ;;
    "mouse.entered")
        sketchybar --animate sin 10 --set tray_island \
            background.color="$ISLAND_HOVER_BG" \
            background.border_color="$ISLAND_HOVER_BORDER"
        ;;
    "mouse.exited")
        sketchybar --animate sin 12 --set tray_island \
            background.color="$ISLAND_BG" \
            background.border_color="$ISLAND_BORDER"
        ;;
    "mouse.exited.global")
        ;;
    *)
        update_tray
        ;;
esac
