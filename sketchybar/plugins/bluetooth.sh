#!/usr/bin/env bash
# =============================================================================
# Native SketchyBar Bluetooth Control Center (Powered by blueutil)
# - Toggle Bluetooth power ON/OFF
# - List all paired devices (connected first) with 1-click connect / disconnect
# - Scan nearby discoverable devices & 1-click pair + connect directly in UI
# - Zero jumps to macOS System Settings
# =============================================================================

CONFIG_DIR="${CONFIG_DIR:-$HOME/.config/sketchybar}"
source "$CONFIG_DIR/colors.sh"

SCAN_CACHE="/tmp/sketchybar_bt_scan.json"
SCAN_LOCK="/tmp/sketchybar_bt_scanning"

has_blueutil() {
    command -v blueutil >/dev/null 2>&1
}

update_bar() {
    if ! has_blueutil; then
        sketchybar --set bluetooth icon="󰂲" icon.color="$MUTED_SLATE"
        return
    fi

    local pwr
    pwr=$(blueutil -p 2>/dev/null || echo "0")
    if [ "$pwr" != "1" ]; then
        sketchybar --set bluetooth icon="󰂲" icon.color="$MUTED_SLATE"
        return
    fi

    local connected_cnt
    connected_cnt=$(blueutil --connected --format json 2>/dev/null | jq 'length' 2>/dev/null || echo 0)
    if [ "${connected_cnt:-0}" -gt 0 ] 2>/dev/null; then
        sketchybar --set bluetooth icon="󰂱" icon.color="$STAR_CYAN"
    else
        sketchybar --set bluetooth icon="󰂯" icon.color="$ICE_BLUE"
    fi
}

clear_dynamic_items() {
    sketchybar --remove '/bt\.dev\..*/' 2>/dev/null || true
    sketchybar --remove '/bt\.scan\..*/' 2>/dev/null || true
}

populate_popup() {
    clear_dynamic_items

    if ! has_blueutil; then
        sketchybar \
            --set bt.pop.power icon="󰂲" icon.color="$CORAL_ROSE" label="未安装 blueutil（brew install blueutil）" \
            --set bt.pop.paired_hdr drawing=off \
            --set bt.pop.scan drawing=off
        return
    fi

    local pwr
    pwr=$(blueutil -p 2>/dev/null || echo "0")

    if [ "$pwr" != "1" ]; then
        sketchybar \
            --set bt.pop.power icon="󰂲" icon.color="$CORAL_ROSE" label="蓝牙：已关闭（点击开启）" \
            --set bt.pop.paired_hdr drawing=off \
            --set bt.pop.scan drawing=off
        return
    fi

    local paired_json connected_cnt
    paired_json=$(blueutil --paired --format json 2>/dev/null || echo "[]")
    connected_cnt=$(printf '%s' "$paired_json" | jq '[.[] | select(.connected == true)] | length' 2>/dev/null || echo 0)

    local hdr_label="蓝牙：已开启（点击关闭）"
    [ "${connected_cnt:-0}" -gt 0 ] 2>/dev/null && hdr_label="蓝牙：已连接 ${connected_cnt} 台（点击关闭）"

    local args=(
        --set bt.pop.power icon="󰂯" icon.color="$MINT_GREEN" label="$hdr_label"
        --set bt.pop.paired_hdr drawing=on label="已配对设备（点击连接 / 断开）"
        --set bt.pop.scan drawing=on
    )

    if [ -f "$SCAN_LOCK" ]; then
        args+=(--set bt.pop.scan icon="󰑐" icon.color="$WARM_PEARL" label="正在扫描附近蓝牙设备 (5s)…")
    else
        args+=(--set bt.pop.scan icon="󰐕" icon.color="$STAR_CYAN" label="扫描并添加附近蓝牙设备")
    fi

    # List paired devices sorted by connected desc, then name
    local idx=0
    while IFS=$'\t' read -r addr connected name; do
        [ -z "$addr" ] && continue
        idx=$((idx + 1))
        [ "$idx" -gt 10 ] && break
        local display_name="${name:-$addr}"
        [ "${#display_name}" -gt 24 ] && display_name="${display_name:0:23}…"
        local item="bt.dev.${idx}"
        if [ "$connected" = "true" ]; then
            args+=(
                --add item "$item" popup.bluetooth
                --set "$item"
                    icon="●"
                    icon.color="$MINT_GREEN"
                    icon.font="$FONT_ICON:Bold:12.5"
                    icon.padding_left=14
                    icon.padding_right=8
                    label="${display_name}  · 已连接"
                    label.font="$FONT_LABEL:Semibold:13.0"
                    label.color="$PEARL_WHITE"
                    label.padding_right=14
                    background.height=28
                    click_script="$CONFIG_DIR/plugins/bluetooth.sh disconnect '$addr' '$item'"
            )
        else
            args+=(
                --add item "$item" popup.bluetooth
                --set "$item"
                    icon="○"
                    icon.color="$MUTED_SLATE"
                    icon.font="$FONT_ICON:Bold:12.5"
                    icon.padding_left=14
                    icon.padding_right=8
                    label="${display_name}"
                    label.font="$FONT_LABEL:Regular:13.0"
                    label.color="$SOFT_WHITE"
                    label.padding_right=14
                    background.height=28
                    click_script="$CONFIG_DIR/plugins/bluetooth.sh connect '$addr' '$item'"
            )
        fi
    done < <(printf '%s' "$paired_json" | jq -r 'unique_by(.address) | sort_by((if .connected then 0 else 1 end), (.name // .address))[] | [.address, (.connected|tostring), (.name // .address)] | @tsv' 2>/dev/null)

    if [ "$idx" -eq 0 ]; then
        args+=(
            --add item bt.dev.empty popup.bluetooth
            --set bt.dev.empty
                icon="󰂲" icon.color="$MUTED_SLATE" icon.padding_left=14 icon.padding_right=8
                label="暂无已配对设备" label.color="$MUTED_SLATE" label.padding_right=14 background.height=26
        )
    fi

    # Append recently discovered nearby unpaired devices if available
    if [ -s "$SCAN_CACHE" ] && [ ! -f "$SCAN_LOCK" ]; then
        local paired_addrs
        paired_addrs=$(printf '%s' "$paired_json" | jq -r '.[].address' 2>/dev/null || true)
        local sidx=0
        while IFS=$'\t' read -r addr name; do
            [ -z "$addr" ] && continue
            if printf '%s\n' "$paired_addrs" | grep -qxF "$addr"; then
                continue
            fi
            sidx=$((sidx + 1))
            [ "$sidx" -gt 6 ] && break
            if [ "$sidx" -eq 1 ]; then
                args+=(
                    --add item bt.scan.hdr popup.bluetooth
                    --set bt.scan.hdr
                        icon="󰂳" icon.color="$STAR_CYAN" icon.padding_left=12 icon.padding_right=8
                        label="附近可添加设备（点击配对连接）" label.font="$FONT_LABEL:Medium:12.0" label.color="$MUTED_SLATE"
                        label.padding_right=14 background.height=24
                )
            fi
            local dname="${name:-$addr}"
            [ "$dname" = "null" ] && dname="$addr"
            [ "${#dname}" -gt 24 ] && dname="${dname:0:23}…"
            local sitem="bt.scan.${sidx}"
            args+=(
                --add item "$sitem" popup.bluetooth
                --set "$sitem"
                    icon="＋"
                    icon.color="$STAR_CYAN"
                    icon.font="$FONT_ICON:Bold:13.0"
                    icon.padding_left=14
                    icon.padding_right=8
                    label="${dname}"
                    label.font="$FONT_LABEL:Medium:13.0"
                    label.color="$ICE_BLUE"
                    label.padding_right=14
                    background.height=28
                    click_script="$CONFIG_DIR/plugins/bluetooth.sh pair_connect '$addr' '$sitem'"
            )
        done < <(jq -r 'unique_by(.address)[] | select((.name // "") != "") | [.address, .name] | @tsv' "$SCAN_CACHE" 2>/dev/null)
    fi

    sketchybar "${args[@]}"
}

case "$1" in
    "toggle_power")
        if has_blueutil; then
            cur=$(blueutil -p 2>/dev/null || echo "0")
            if [ "$cur" = "1" ]; then
                blueutil -p 0 >/dev/null 2>&1
                rm -f "$SCAN_CACHE" "$SCAN_LOCK"
            else
                blueutil -p 1 >/dev/null 2>&1
            fi
            sleep 0.4
            update_bar
            populate_popup
        fi
        exit 0
        ;;
    "connect")
        addr="$2"
        item="$3"
        [ -n "$item" ] && sketchybar --set "$item" icon="󰑐" icon.color="$WARM_PEARL" label="正在连接…"
        blueutil --connect "$addr" >/dev/null 2>&1 || true
        sleep 0.5
        update_bar
        populate_popup
        exit 0
        ;;
    "disconnect")
        addr="$2"
        item="$3"
        [ -n "$item" ] && sketchybar --set "$item" icon="󰑐" icon.color="$WARM_PEARL" label="正在断开…"
        blueutil --disconnect "$addr" >/dev/null 2>&1 || true
        sleep 0.4
        update_bar
        populate_popup
        exit 0
        ;;
    "scan")
        if ! has_blueutil || [ -f "$SCAN_LOCK" ]; then exit 0; fi
        touch "$SCAN_LOCK"
        sketchybar --set bt.pop.scan icon="󰑐" icon.color="$WARM_PEARL" label="正在扫描附近蓝牙设备 (5s)…"
        (
            blueutil --inquiry 5 --format json 2>/dev/null > "${SCAN_CACHE}.tmp" || echo "[]" > "${SCAN_CACHE}.tmp"
            mv -f "${SCAN_CACHE}.tmp" "$SCAN_CACHE"
            rm -f "$SCAN_LOCK"
            populate_popup
            # Notify if nothing new was found
            local found_cnt
            found_cnt=$(sketchybar --query bluetooth | jq '[.popup.items[] | select(startswith("bt.scan."))] | length' 2>/dev/null || echo 0)
            if [ "${found_cnt:-0}" -eq 0 ] 2>/dev/null; then
                sketchybar --set bt.pop.scan icon="󰐕" icon.color="$STAR_CYAN" label="未发现新设备（点击重新扫描）"
            fi
        ) >/dev/null 2>&1 &
        exit 0
        ;;
    "pair_connect")
        addr="$2"
        item="$3"
        [ -n "$item" ] && sketchybar --set "$item" icon="󰑐" icon.color="$WARM_PEARL" label="正在配对并连接…"
        (
            blueutil --pair "$addr" >/dev/null 2>&1 || true
            sleep 0.6
            blueutil --connect "$addr" >/dev/null 2>&1 || true
            sleep 0.6
            rm -f "$SCAN_CACHE"
            update_bar
            populate_popup
        ) >/dev/null 2>&1 &
        exit 0
        ;;
esac

case "$SENDER" in
    "mouse.clicked")
        STATE=$(sketchybar --query bluetooth | jq -r '.popup.drawing')
        if [ "$STATE" = "on" ]; then
            sketchybar --animate sin 10 --set bluetooth popup.drawing=off
        else
            close_other_popups "bluetooth"
            update_bar
            populate_popup
            sketchybar --animate sin 12 --set bluetooth popup.drawing=on
        fi
        ;;
    "mouse.entered")
        sketchybar --animate sin 10 --set ctrl_island \
            background.color="$ISLAND_HOVER_BG" \
            background.border_color="$ISLAND_HOVER_BORDER"
        ;;
    "mouse.exited")
        sketchybar --animate sin 12 --set ctrl_island \
            background.color="$ISLAND_BG" \
            background.border_color="$ISLAND_BORDER"
        ;;
    "mouse.exited.global")
        sketchybar --animate sin 10 --set bluetooth popup.drawing=off
        ;;
    *)
        update_bar
        ;;
esac
