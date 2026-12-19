#!/usr/bin/env bash
# Smooth Elastic AeroSpace Workspaces Renderer (Bold DeepSeek Cobalt Pill)
CONFIG_DIR="${CONFIG_DIR:-$HOME/.config/sketchybar}"
source "$CONFIG_DIR/colors.sh"
source "$CONFIG_DIR/plugins/icon_map.sh"

FOCUSED="${FOCUSED_WORKSPACE:-$(aerospace list-workspaces --focused 2>/dev/null | head -n 1)}"
ALL_WINDOWS=$(aerospace list-windows --all --format '%{workspace}|%{app-name}' 2>/dev/null)
ALL_WORKSPACES=$(aerospace list-workspaces --all 2>/dev/null)

ARGS=()

while IFS= read -r sid; do
    [ -z "$sid" ] && continue

    APPS=$(printf '%s\n' "$ALL_WINDOWS" | awk -F'|' -v ws="$sid" '$1 == ws { print $2 }' | awk '!seen[$0]++')

    if [ "$sid" = "$FOCUSED" ] || [ -n "$APPS" ]; then
        ICON_STRIP=""
        if [ -n "$APPS" ]; then
            while IFS= read -r app; do
                [ -z "$app" ] && continue
                __icon_map "$app"
                ICON_STRIP+="${icon_result} "
            done <<< "$APPS"
            ICON_STRIP="${ICON_STRIP% }"
        fi

        DISPLAY_NAME="$sid"
        if [ "$sid" = "vscodeworkspace" ]; then
            DISPLAY_NAME="CODE"
        fi

        if [ "$sid" = "$FOCUSED" ]; then
            ARGS+=(
                --set "space.$sid"
                drawing=on
                icon="$DISPLAY_NAME"
                icon.color="$PEARL_WHITE"
                icon.font="$FONT_NUM:Bold:13.0"
                icon.padding_left=9
                icon.padding_right=$( [ -n "$ICON_STRIP" ] && echo 5 || echo 9 )
                label="$ICON_STRIP"
                label.drawing=$( [ -n "$ICON_STRIP" ] && echo "on" || echo "off" )
                label.color="$PEARL_WHITE"
                label.padding_right=9
                background.drawing=on
                background.color="$ACTIVE_BG"
                background.border_color="$ACTIVE_BORDER"
                background.border_width=1
                background.height=24
                background.corner_radius=8
            )
        else
            ARGS+=(
                --set "space.$sid"
                drawing=on
                icon="$DISPLAY_NAME"
                icon.color="$MUTED_SLATE"
                icon.font="$FONT_NUM:SemiBold:12.5"
                icon.padding_left=8
                icon.padding_right=$( [ -n "$ICON_STRIP" ] && echo 4 || echo 8 )
                label="$ICON_STRIP"
                label.drawing=$( [ -n "$ICON_STRIP" ] && echo "on" || echo "off" )
                label.color="$SOFT_WHITE"
                label.padding_right=8
                background.drawing=off
            )
        fi
    else
        ARGS+=(--set "space.$sid" drawing=off)
    fi
done <<< "$ALL_WORKSPACES"

if [ ${#ARGS[@]} -gt 0 ]; then
    sketchybar --animate sin 15 "${ARGS[@]}"
fi

# When switching to an empty workspace, release offscreen app focus (e.g. QQMusic) to Desktop (Finder)
# without opening any Finder window, preventing macOS WindowServer click/popup glitches on empty spaces.
if [ "$SENDER" = "aerospace_workspace_change" ] && [ -n "$FOCUSED" ]; then
    FOCUSED_HAS_WIN=$(printf '%s\n' "$ALL_WINDOWS" | awk -F'|' -v ws="$FOCUSED" '$1 == ws { print 1; exit }')
    if [ -z "$FOCUSED_HAS_WIN" ]; then
        osascript -e 'tell application "System Events" to set frontmost of process "Finder" to true' >/dev/null 2>&1 &
    fi
fi
