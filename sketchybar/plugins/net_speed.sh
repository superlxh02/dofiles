#!/usr/bin/env bash
# Live Network Throughput (stacked ▲/▼) + Wi-Fi/LAN + Native Network Dashboard Popup
CONFIG_DIR="${CONFIG_DIR:-$HOME/.config/sketchybar}"
source "$CONFIG_DIR/colors.sh"

STATE_FILE="/tmp/sketchybar_net_state"

format_rate() {
    local bytes="$1"
    awk -v b="$bytes" 'BEGIN {
        if (b >= 1048576) printf "%.1fM", b/1048576;
        else if (b >= 1024) printf "%dK", b/1024;
        else printf "%dB", b;
    }'
}

update_bar() {
    IFACE=$(route -n get default 2>/dev/null | awk '/interface:/ {print $2; exit}')
    if [ -z "$IFACE" ]; then
        sketchybar \
            --set wifi icon="󰖪" icon.color="$CORAL_ROSE" \
            --set net_up label="▲ 0B" label.color="$MUTED_SLATE" \
            --set net_down label="▼ 0B" label.color="$MUTED_SLATE"
        return
    fi

    WIFI_DEV=$(networksetup -listallhardwareports 2>/dev/null | awk '/Wi-Fi/{getline; print $2; exit}')
    if [ "$IFACE" = "$WIFI_DEV" ]; then
        W_ICON="󰖩"
        W_COL="$STAR_CYAN"
    else
        W_ICON="󰈀"
        W_COL="$MINT_GREEN"
    fi

    # Read cumulative in/out bytes for active interface
    STATS=$(netstat -ibn 2>/dev/null | awk -v iface="$IFACE" '$1 == iface && $4 ~ /Link/ {print $7, $10; exit}')
    RX=$(echo "$STATS" | awk '{print $1}')
    TX=$(echo "$STATS" | awk '{print $2}')
    NOW=$(date +%s)

    UP_RATE="0B"
    DOWN_RATE="0B"
    UP_COL="$MUTED_SLATE"
    DOWN_COL="$MUTED_SLATE"

    if [ -n "$RX" ] && [ -n "$TX" ]; then
        if [ -f "$STATE_FILE" ]; then
            read -r PREV_T PREV_RX PREV_TX PREV_IF < "$STATE_FILE"
            DT=$((NOW - PREV_T))
            if [ "$DT" -gt 0 ] && [ "$PREV_IF" = "$IFACE" ]; then
                DRX=$(( (RX - PREV_RX) / DT ))
                DTX=$(( (TX - PREV_TX) / DT ))
                [ "$DRX" -lt 0 ] && DRX=0
                [ "$DTX" -lt 0 ] && DTX=0
                UP_RATE=$(format_rate "$DTX")
                DOWN_RATE=$(format_rate "$DRX")
                [ "$DTX" -ge 10240 ] && UP_COL="$ICE_BLUE"
                [ "$DRX" -ge 10240 ] && DOWN_COL="$MINT_GREEN"
            fi
        fi
        echo "$NOW $RX $TX $IFACE" > "$STATE_FILE"
    fi

    sketchybar \
        --set wifi icon="$W_ICON" icon.color="$W_COL" \
        --set net_up label="▲ $UP_RATE" label.color="$UP_COL" \
        --set net_down label="▼ $DOWN_RATE" label.color="$DOWN_COL"
}

update_popup() {
    IFACE=$(route -n get default 2>/dev/null | awk '/interface:/ {print $2; exit}')
    LOCAL_IP=$(ipconfig getifaddr "$IFACE" 2>/dev/null || echo "无连接")
    GATEWAY=$(route -n get default 2>/dev/null | awk '/gateway:/ {print $2; exit}')
    GATEWAY="${GATEWAY:-—}"

    WIFI_DEV=$(networksetup -listallhardwareports 2>/dev/null | awk '/Wi-Fi/{getline; print $2; exit}')
    if [ "$IFACE" = "$WIFI_DEV" ]; then
        SSID=$(ipconfig getsummary "$IFACE" 2>/dev/null | awk -F ' : ' '/^  SSID/ {print $2; exit}')
        if [ -z "$SSID" ] || [ "$SSID" = "<redacted>" ]; then
            NET_LABEL="Wi-Fi (${IFACE})"
        else
            NET_LABEL="Wi-Fi · ${SSID}"
        fi
    elif [ -n "$IFACE" ]; then
        NET_LABEL="有线网络 (${IFACE})"
    else
        NET_LABEL="网络已断开"
    fi

    # Detect active proxy / VPN (Clash Verge / ClashX / Tailscale)
    PROXIES=()
    pgrep -qi "clash" && PROXIES+=("Clash")
    pgrep -qi "mihomo" && PROXIES+=("Mihomo")
    pgrep -qi "tailscale" && PROXIES+=("Tailscale")
    if [ ${#PROXIES[@]} -gt 0 ]; then
        PROXY_STR=$(IFS=" · "; echo "${PROXIES[*]}")
        PROXY_COL="$MINT_GREEN"
    else
        PROXY_STR="未检测到代理运行"
        PROXY_COL="$MUTED_SLATE"
    fi

    sketchybar \
        --set wifi.pop.net label="$NET_LABEL" \
        --set wifi.pop.ip label="本机 IP：${LOCAL_IP}  (点击复制)" \
            click_script="printf '%s' '$LOCAL_IP' | pbcopy; sketchybar --set wifi.pop.ip label='已复制：${LOCAL_IP} ✓'" \
        --set wifi.pop.gw label="网关路由：${GATEWAY}" \
        --set wifi.pop.proxy label="代理通道：${PROXY_STR}" icon.color="$PROXY_COL"
}

case "$SENDER" in
    "mouse.clicked")
        STATE=$(sketchybar --query wifi | jq -r '.popup.drawing')
        if [ "$STATE" = "on" ]; then
            sketchybar --animate sin 10 --set wifi popup.drawing=off
        else
            close_other_popups "wifi"
            update_popup
            sketchybar --animate sin 12 --set wifi popup.drawing=on
        fi
        ;;
    "mouse.entered")
        sketchybar --animate sin 10 --set net_island \
            background.color="$ISLAND_HOVER_BG" \
            background.border_color="$ISLAND_HOVER_BORDER"
        ;;
    "mouse.exited")
        sketchybar --animate sin 12 --set net_island \
            background.color="$ISLAND_BG" \
            background.border_color="$ISLAND_BORDER"
        ;;
    "mouse.exited.global")
        sketchybar --animate sin 10 --set wifi popup.drawing=off
        ;;
    *)
        update_bar
        ;;
esac
