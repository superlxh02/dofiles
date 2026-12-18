#!/usr/bin/env bash
CONFIG_DIR="${CONFIG_DIR:-$HOME/.config/sketchybar}"
source "$CONFIG_DIR/colors.sh"

IFACE=$(route -n get default 2>/dev/null | awk '/interface:/ {print $2; exit}')

if [ -z "$IFACE" ]; then
    sketchybar --set "$NAME" \
        icon="󰖪" \
        icon.color="$CORAL_ROSE" \
        label="离线" \
        label.drawing=on \
        label.color="$CORAL_ROSE"
    exit 0
fi

WIFI_DEV=$(networksetup -listallhardwareports 2>/dev/null | awk '/Wi-Fi/{getline; print $2; exit}')

if [ "$IFACE" = "$WIFI_DEV" ]; then
    # Clean icon-only when connected to keep right island ultra-sleek & notch-friendly
    sketchybar --set "$NAME" \
        icon="󰖩" \
        icon.color="$STAR_CYAN" \
        label.drawing=off
else
    sketchybar --set "$NAME" \
        icon="󰈀" \
        icon.color="$MINT_GREEN" \
        label.drawing=off
fi
