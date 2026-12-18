#!/usr/bin/env bash
# Smooth buttery hover glow for pills and brackets
CONFIG_DIR="${CONFIG_DIR:-$HOME/.config/sketchybar}"
source "$CONFIG_DIR/colors.sh"

TARGET="${1:-$NAME}"
STYLE="${2:-island}"

if [ "$SENDER" = "mouse.entered" ]; then
    if [ "$STYLE" = "clock" ]; then
        sketchybar --animate sin 10 --set "$TARGET" \
            background.color="$CLOCK_HOVER_BG" \
            background.border_color="$ACTIVE_BORDER" \
            icon.color="$PEARL_WHITE"
    elif [ "$STYLE" = "popup_item" ]; then
        sketchybar --animate sin 8 --set "$TARGET" \
            background.drawing=on \
            background.color="$POPUP_ITEM_HOVER"
    else
        sketchybar --animate sin 10 --set "$TARGET" \
            background.color="$ISLAND_HOVER_BG" \
            background.border_color="$ISLAND_HOVER_BORDER"
    fi
elif [ "$SENDER" = "mouse.exited" ]; then
    if [ "$STYLE" = "clock" ]; then
        sketchybar --animate sin 12 --set "$TARGET" \
            background.color="$CLOCK_BG" \
            background.border_color="$CLOCK_BORDER" \
            icon.color="$STAR_CYAN"
    elif [ "$STYLE" = "popup_item" ]; then
        sketchybar --animate sin 10 --set "$TARGET" \
            background.drawing=off
    else
        sketchybar --animate sin 12 --set "$TARGET" \
            background.color="$ISLAND_BG" \
            background.border_color="$ISLAND_BORDER"
    fi
fi
