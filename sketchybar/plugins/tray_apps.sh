#!/usr/bin/env bash
# =============================================================================
# Dynamic Tray Island — Clash · WeChat · AeroSpace · OrbStack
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

update_tray() {
    local any=0
    local args=()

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

refresh_orb_popup() {
    local status_str="OrbStack · 运行中"
    if command -v orb >/dev/null 2>&1; then
        local vm_cnt
        vm_cnt=$(orb list -q 2>/dev/null | grep -c . || true)
        if [ -n "$vm_cnt" ] && [ "$vm_cnt" -gt 0 ] 2>/dev/null; then
            status_str="OrbStack · ${vm_cnt} 台 Linux 实例"
        fi
    fi
    sketchybar --set orb.pop.status label="$status_str"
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
                    click_script="sketchybar --set tray.aerospace popup.drawing=off; aerospace workspace '$sid'"
                )
            else
                args+=(
                    --set "aero.pop.ws${idx}"
                    drawing=on
                    icon="○"
                    icon.color="$MUTED_SLATE"
                    label="$label_txt"
                    label.color="$SOFT_WHITE"
                    click_script="sketchybar --set tray.aerospace popup.drawing=off; aerospace workspace '$sid'"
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
    local state
    state=$(sketchybar --query "$item" | jq -r '.popup.drawing')
    if [ "$state" = "on" ]; then
        sketchybar --animate sin 10 --set "$item" popup.drawing=off
    else
        close_other_popups "$item"
        [ "$item" = "tray.clash" ] && refresh_clash_popup
        [ "$item" = "tray.aerospace" ] && refresh_aerospace_popup
        [ "$item" = "tray.orbstack" ] && refresh_orb_popup
        sketchybar --animate sin 12 --set "$item" popup.drawing=on
    fi
}

case "$1" in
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
            "tray.orbstack")
                if [ "$BUTTON" = "right" ]; then
                    toggle_popup "tray.orbstack"
                else
                    open -a "OrbStack"
                fi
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
        sketchybar --animate sin 10 \
            --set tray.clash popup.drawing=off \
            --set tray.wechat popup.drawing=off \
            --set tray.aerospace popup.drawing=off \
            --set tray.orbstack popup.drawing=off
        ;;
    *)
        update_tray
        ;;
esac
