#!/usr/bin/env bash
CONFIG_DIR="${CONFIG_DIR:-$HOME/.config/sketchybar}"
source "$CONFIG_DIR/colors.sh"

FREE_PCT=$(memory_pressure 2>/dev/null | awk '/System-wide memory free percentage:/ {gsub(/%/, "", $NF); print int($NF); exit}')
if [ -z "$FREE_PCT" ]; then
    MEM_USED="--"
    COLOR="$MUTED_SLATE"
else
    MEM_USED=$((100 - FREE_PCT))
    COLOR="$PERIWINKLE"
    if [ "$MEM_USED" -ge 85 ]; then
        COLOR="$CORAL_ROSE"
    elif [ "$MEM_USED" -ge 65 ]; then
        COLOR="$WARM_PEARL"
    fi
fi

sketchybar --set "$NAME" \
    icon.color="$COLOR" \
    label="${MEM_USED}%"
