#!/usr/bin/env bash
CONFIG_DIR="${CONFIG_DIR:-$HOME/.config/sketchybar}"
source "$CONFIG_DIR/colors.sh"

# Clean localized weekday + date + 24h time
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

DATE_STR=$(date '+%m/%d')
TIME_STR=$(date '+%H:%M')

sketchybar --set "$NAME" label="${DATE_STR} ${WK}  ${TIME_STR}"
