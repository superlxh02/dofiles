#!/usr/bin/env bash
CONFIG_DIR="${CONFIG_DIR:-$HOME/.config/sketchybar}"
source "$CONFIG_DIR/colors.sh"

CORE_COUNT=$(sysctl -n machdep.cpu.thread_count 2>/dev/null || echo 8)
CPU_PERCENT=$(ps -A -o %cpu | awk -v cores="$CORE_COUNT" '{s+=$1} END {v=int(s/cores + 0.5); if (v>100) v=100; print v}')

COLOR="$ICE_BLUE"
if [ "$CPU_PERCENT" -ge 80 ]; then
    COLOR="$CORAL_ROSE"
elif [ "$CPU_PERCENT" -ge 50 ]; then
    COLOR="$WARM_PEARL"
fi

sketchybar --set "$NAME" \
    icon.color="$COLOR" \
    label="${CPU_PERCENT}%"
