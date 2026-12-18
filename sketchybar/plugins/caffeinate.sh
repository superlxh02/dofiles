#!/usr/bin/env bash
# Inline 1-Click Caffeinate (Keep Mac Awake) Toggle
CONFIG_DIR="${CONFIG_DIR:-$HOME/.config/sketchybar}"
source "$CONFIG_DIR/colors.sh"

sync_state() {
    if pgrep -x caffeinate >/dev/null 2>&1; then
        sketchybar --animate sin 12 --set caffeinate \
            icon="󰅶" \
            icon.color="$MINT_GREEN" \
            background.drawing=on \
            background.color=0x446ee7b7 \
            background.border_color=0x886ee7b7 \
            background.border_width=1
    else
        sketchybar --animate sin 12 --set caffeinate \
            icon="󰛊" \
            icon.color="$MUTED_SLATE" \
            background.drawing=off
    fi
}

case "$SENDER" in
    "mouse.clicked")
        if pgrep -x caffeinate >/dev/null 2>&1; then
            pkill -x caffeinate 2>/dev/null || true
        else
            caffeinate -di >/dev/null 2>&1 &
        fi
        sync_state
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
    *)
        sync_state
        ;;
esac
