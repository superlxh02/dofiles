#!/usr/bin/env bash
CONFIG_DIR="${CONFIG_DIR:-$HOME/.config/sketchybar}"
source "$CONFIG_DIR/colors.sh"

STATE="$(echo "$INFO" | jq -r '.state // empty' 2>/dev/null)"
if [ "$STATE" = "playing" ]; then
    TITLE="$(echo "$INFO" | jq -r '.title // empty' 2>/dev/null)"
    ARTIST="$(echo "$INFO" | jq -r '.artist // empty' 2>/dev/null)"
    MEDIA="$TITLE"
    if [ -n "$ARTIST" ]; then
        MEDIA="$TITLE — $ARTIST"
    fi
    if [ ${#MEDIA} -gt 28 ]; then
        MEDIA="${MEDIA:0:27}…"
    fi
    sketchybar --animate tanh 12 \
        --set "$NAME" \
        drawing=on \
        label="$MEDIA"
else
    sketchybar --set "$NAME" drawing=off
fi
