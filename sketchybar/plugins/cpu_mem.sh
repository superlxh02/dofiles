#!/usr/bin/env bash
# Live CPU Sparkline Graph + CPU % + Memory % + Native Live Performance Popup
CONFIG_DIR="${CONFIG_DIR:-$HOME/.config/sketchybar}"
source "$CONFIG_DIR/colors.sh"

update_bar() {
    CORE_COUNT=$(sysctl -n machdep.cpu.thread_count 2>/dev/null || echo 8)
    CPU_RAW=$(ps -A -o %cpu | awk -v cores="$CORE_COUNT" '{s+=$1} END {v=s/cores; if (v>100) v=100; printf "%.0f %.2f", v, v/100}')
    CPU_PCT=$(echo "$CPU_RAW" | awk '{print $1}')
    CPU_NORM=$(echo "$CPU_RAW" | awk '{print $2}')

    CPU_COLOR="$STAR_CYAN"
    GRAPH_C="$GRAPH_LINE"
    if [ "$CPU_PCT" -ge 80 ]; then
        CPU_COLOR="$CORAL_ROSE"
        GRAPH_C="$CORAL_ROSE"
    elif [ "$CPU_PCT" -ge 50 ]; then
        CPU_COLOR="$WARM_PEARL"
        GRAPH_C="$WARM_PEARL"
    fi

    FREE_PCT=$(memory_pressure 2>/dev/null | awk '/System-wide memory free percentage:/ {gsub(/%/, "", $NF); print int($NF); exit}')
    if [ -z "$FREE_PCT" ]; then
        MEM_PCT="--"
        MEM_COLOR="$MUTED_SLATE"
    else
        MEM_PCT=$((100 - FREE_PCT))
        MEM_COLOR="$PERIWINKLE"
        if [ "$MEM_PCT" -ge 85 ]; then
            MEM_COLOR="$CORAL_ROSE"
        elif [ "$MEM_PCT" -ge 65 ]; then
            MEM_COLOR="$WARM_PEARL"
        fi
    fi

    sketchybar \
        --push cpu.graph "$CPU_NORM" \
        --set cpu.graph graph.color="$GRAPH_C" \
        --set cpu_pct icon.color="$CPU_COLOR" label="${CPU_PCT}%" \
        --set memory icon.color="$MEM_COLOR" label="${MEM_PCT}%"
}

update_popup() {
    LOAD_AVG=$(sysctl -n vm.loadavg 2>/dev/null | awk '{print $2" / "$3" / "$4}')
    MEM_TOTAL_GB=$(sysctl -n hw.memsize 2>/dev/null | awk '{printf "%.0f GB", $1/1073741824}')
    FREE_PCT=$(memory_pressure 2>/dev/null | awk '/System-wide memory free percentage:/ {gsub(/%/, "", $NF); print int($NF); exit}')
    MEM_USED_PCT=$((100 - ${FREE_PCT:-50}))

    ARGS=(
        --set cpu.pop.header label="性能监控 · 负载 ${LOAD_AVG}"
        --set cpu.pop.mem label="内存占用 ${MEM_USED_PCT}%  (总计 ${MEM_TOTAL_GB})"
    )

    IDX=1
    while IFS= read -r line; do
        [ -z "$line" ] && continue
        PCT=$(echo "$line" | awk '{printf "%5.1f%%", $1}')
        COMM=$(echo "$line" | awk '{$1=""; sub(/^ +/, ""); print}' | awk -F'/' '{print $NF}')
        if [ ${#COMM} -gt 18 ]; then
            COMM="${COMM:0:17}…"
        fi
        ARGS+=(--set "cpu.pop.p${IDX}" icon="${IDX}." label="$(printf '%-18s %s' "$COMM" "$PCT")")
        IDX=$((IDX + 1))
        [ $IDX -gt 5 ] && break
    done < <(ps -Arc -o %cpu,comm | tail -n +2 | head -n 5)

    sketchybar "${ARGS[@]}"
}

case "$SENDER" in
    "mouse.clicked")
        STATE=$(sketchybar --query cpu_pct | jq -r '.popup.drawing')
        if [ "$STATE" = "on" ]; then
            sketchybar --animate sin 10 --set cpu_pct popup.drawing=off
        else
            close_other_popups "cpu_pct"
            update_popup
            sketchybar --animate sin 12 --set cpu_pct popup.drawing=on
        fi
        ;;
    "mouse.entered")
        sketchybar --animate sin 10 --set perf_island \
            background.color="$ISLAND_HOVER_BG" \
            background.border_color="$ISLAND_HOVER_BORDER"
        ;;
    "mouse.exited")
        sketchybar --animate sin 12 --set perf_island \
            background.color="$ISLAND_BG" \
            background.border_color="$ISLAND_BORDER"
        ;;
    "mouse.exited.global")
        sketchybar --animate sin 10 --set cpu_pct popup.drawing=off
        ;;
    *)
        update_bar
        # Also live-refresh popup if currently open
        if [ "$(sketchybar --query cpu_pct | jq -r '.popup.drawing')" = "on" ]; then
            update_popup
        fi
        ;;
esac
