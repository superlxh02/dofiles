#!/usr/bin/env bash
# Battery Widget + Native Power & Battery Health Dashboard Popup
CONFIG_DIR="${CONFIG_DIR:-$HOME/.config/sketchybar}"
source "$CONFIG_DIR/colors.sh"

update_bar() {
    BATT_INFO=$(pmset -g batt 2>/dev/null)
    PERCENTAGE=$(echo "$BATT_INFO" | grep -Eo '[0-9]+%' | head -n 1 | tr -d '%')
    CHARGING=$(echo "$BATT_INFO" | grep -E 'AC Power|charging')

    if [ -z "$PERCENTAGE" ]; then
        sketchybar --set battery drawing=off
        return
    fi

    COLOR="$ICE_BLUE"
    case "$PERCENTAGE" in
        9[0-9]|100) ICON="󰁹" ;;
        8[0-9])     ICON="󰂂" ;;
        7[0-9])     ICON="󰂁" ;;
        6[0-9])     ICON="󰂀" ;;
        5[0-9])     ICON="󰁿" ;;
        4[0-9])     ICON="󰁾" ;;
        3[0-9])     ICON="󰁽" ;;
        2[0-9])     ICON="󰁼"; COLOR="$WARM_PEARL" ;;
        1[0-9])     ICON="󰁻"; COLOR="$CORAL_ROSE" ;;
        *)          ICON="󰁺"; COLOR="$CORAL_ROSE" ;;
    esac

    if [ -n "$CHARGING" ]; then
        ICON="󰂄"
        COLOR="$MINT_GREEN"
    fi

    sketchybar --set battery \
        drawing=on \
        icon="$ICON" \
        icon.color="$COLOR" \
        label="${PERCENTAGE}%"
}

update_popup() {
    BATT_INFO=$(pmset -g batt 2>/dev/null)
    PERCENTAGE=$(echo "$BATT_INFO" | grep -Eo '[0-9]+%' | head -n 1)
    SOURCE="电池供电"
    echo "$BATT_INFO" | grep -q "AC Power" && SOURCE="电源适配器供电"

    STATUS_STR="放电中"
    if echo "$BATT_INFO" | grep -q "charged"; then
        STATUS_STR="已充满"
    elif echo "$BATT_INFO" | grep -q "charging"; then
        STATUS_STR="充电中"
    fi

    REMAIN=$(echo "$BATT_INFO" | grep -Eo '[0-9]+:[0-9]+ remaining' | head -n 1 | awk '{print $1}')
    if [ -n "$REMAIN" ]; then
        TIME_STR="预计剩余 ${REMAIN}"
    elif [ "$STATUS_STR" = "已充满" ]; then
        TIME_STR="电源已充满 · 保护模式"
    else
        TIME_STR="正在估算剩余时间…"
    fi

    # Read cycle count, health & wattage from AppleSmartBattery
    IOREG=$(ioreg -rn AppleSmartBattery 2>/dev/null)
    CYCLES=$(echo "$IOREG" | awk '/"CycleCount" =/ {print $3; exit}')
    MAX_CAP=$(echo "$IOREG" | awk '/"AppleRawMaxCapacity" =/ {print $3; exit}')
    DESIGN_CAP=$(echo "$IOREG" | awk '/"DesignCapacity" =/ {print $3; exit}')
    WATTS=$(echo "$IOREG" | awk '/"Watts"=/ {gsub(/[^0-9]/, "", $0); print; exit}')
    if [ -n "$MAX_CAP" ] && [ -n "$DESIGN_CAP" ] && [ "$DESIGN_CAP" -gt 0 ]; then
        HEALTH=$(awk -v m="$MAX_CAP" -v d="$DESIGN_CAP" 'BEGIN {printf "%.0f%%", (m/d)*100}')
    else
        HEALTH="良好"
    fi

    PWR_LINE="循环 ${CYCLES:-—} 次 · 健康度 ${HEALTH}"
    [ -n "$WATTS" ] && PWR_LINE="${PWR_LINE} · ${WATTS}W"

    sketchybar \
        --set batt.pop.status label="${PERCENTAGE:-—} · ${STATUS_STR}" \
        --set batt.pop.source label="供电来源：${SOURCE}" \
        --set batt.pop.time label="${TIME_STR}" \
        --set batt.pop.health label="${PWR_LINE}"
}

case "$SENDER" in
    "mouse.clicked")
        STATE=$(sketchybar --query battery | jq -r '.popup.drawing')
        if [ "$STATE" = "on" ]; then
            sketchybar --animate sin 10 --set battery popup.drawing=off
        else
            close_other_popups "battery"
            update_popup
            sketchybar --animate sin 12 --set battery popup.drawing=on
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
        sketchybar --animate sin 10 --set battery popup.drawing=off
        ;;
    *)
        update_bar
        ;;
esac
