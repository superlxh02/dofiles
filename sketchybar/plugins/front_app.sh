#!/usr/bin/env bash
# Active Front App Pill + Smooth Hover + Native AeroSpace Window Control Popup
CONFIG_DIR="${CONFIG_DIR:-$HOME/.config/sketchybar}"
source "$CONFIG_DIR/colors.sh"
source "$CONFIG_DIR/plugins/icon_map.sh"

case "$SENDER" in
    "mouse.clicked")
        STATE=$(sketchybar --query front_app | jq -r '.popup.drawing')
        if [ "$STATE" = "on" ]; then
            sketchybar --animate sin 10 --set front_app popup.drawing=off
        else
            close_other_popups "front_app"
            sketchybar --animate sin 12 --set front_app popup.drawing=on
        fi
        ;;
    "mouse.entered")
        sketchybar --animate sin 10 --set front_app \
            background.color="$ISLAND_HOVER_BG" \
            background.border_color="$ISLAND_HOVER_BORDER"
        ;;
    "mouse.exited")
        sketchybar --animate sin 12 --set front_app \
            background.color="$ISLAND_SUB_BG" \
            background.border_color="$ISLAND_BORDER"
        ;;
    "mouse.exited.global")
        sketchybar --animate sin 10 --set front_app popup.drawing=off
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
        ;;
esac
