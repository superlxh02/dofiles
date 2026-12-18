#!/usr/bin/env bash
# DeepSeek Starlight Clock + Native Monthly Calendar Grid Popup
CONFIG_DIR="${CONFIG_DIR:-$HOME/.config/sketchybar}"
source "$CONFIG_DIR/colors.sh"

update_bar() {
    WEEKDAY_NUM=$(date '+%u')
    case "$WEEKDAY_NUM" in
        1) WK="周一" ;;
        2) WK="周二" ;;
        3) WK="周三" ;;
        4) WK="周四" ;;
        5) WK="周五" ;;
        6) WK="周六" ;;
        7) WK="周日" ;;
        *) WK="" ;;
    esac
    sketchybar --set clock label="$(date '+%m/%d') ${WK}  $(date '+%H:%M')"
}

update_calendar_popup() {
    YEAR=$(date '+%Y')
    MONTH=$(date '+%-m')
    TODAY=$(date '+%-d')
    WEEK_NO=$(date '+%V')
    UPTIME_STR=$(uptime | sed -E 's/.*up ([^,]+),.*/\1/' | xargs)

    ARGS=(
        --set cal.header label="${YEAR}年 ${MONTH}月  ·  第 ${WEEK_NO} 周"
        --set cal.dow label=" 日   一   二   三   四   五   六 "
    )

    # Generate clean fixed-width calendar rows with today bracketed like [18]
    ROWS=$(python3 -c "
import calendar, datetime
today = datetime.date.today()
cal = calendar.Calendar(firstweekday=6)
weeks = cal.monthdayscalendar(today.year, today.month)
for w in weeks:
    cells = []
    for d in w:
        if d == 0:
            cells.append('    ')
        elif d == today.day:
            cells.append(f'[{d:2d}]')
        else:
            cells.append(f' {d:2d} ')
    print(' '.join(cells))
" 2>/dev/null)

    ROW_IDX=1
    while IFS= read -r row; do
        [ $ROW_IDX -gt 6 ] && break
        if echo "$row" | grep -q "\["; then
            ARGS+=(--set "cal.w${ROW_IDX}" drawing=on label="$row" label.color="$STAR_CYAN")
        else
            ARGS+=(--set "cal.w${ROW_IDX}" drawing=on label="$row" label.color="$SOFT_WHITE")
        fi
        ROW_IDX=$((ROW_IDX + 1))
    done <<< "$ROWS"

    while [ $ROW_IDX -le 6 ]; do
        ARGS+=(--set "cal.w${ROW_IDX}" drawing=off)
        ROW_IDX=$((ROW_IDX + 1))
    done

    ARGS+=(--set cal.footer label="已连续运行：${UPTIME_STR}")
    sketchybar "${ARGS[@]}"
}

case "$SENDER" in
    "mouse.clicked")
        STATE=$(sketchybar --query clock | jq -r '.popup.drawing')
        if [ "$STATE" = "on" ]; then
            sketchybar --animate sin 10 --set clock popup.drawing=off
        else
            close_other_popups "clock"
            update_calendar_popup
            sketchybar --animate sin 12 --set clock popup.drawing=on
        fi
        ;;
    "mouse.entered")
        sketchybar --animate sin 10 --set clock \
            background.color="$CLOCK_HOVER_BG" \
            background.border_color="$ACTIVE_BORDER" \
            icon.color="$PEARL_WHITE"
        ;;
    "mouse.exited")
        sketchybar --animate sin 12 --set clock \
            background.color="$CLOCK_BG" \
            background.border_color="$CLOCK_BORDER" \
            icon.color="$STAR_CYAN"
        ;;
    "mouse.exited.global")
        sketchybar --animate sin 10 --set clock popup.drawing=off
        ;;
    *)
        update_bar
        ;;
esac
