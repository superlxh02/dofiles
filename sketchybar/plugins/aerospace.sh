#!/usr/bin/env bash
# Smooth Elastic AeroSpace Workspaces Renderer (Bold DeepSeek Cobalt Pill)
CONFIG_DIR="${CONFIG_DIR:-$HOME/.config/sketchybar}"
source "$CONFIG_DIR/colors.sh"
source "$CONFIG_DIR/plugins/icon_map.sh"

FOCUSED="${FOCUSED_WORKSPACE:-$(aerospace list-workspaces --focused 2>/dev/null | head -n 1)}"
# The Dock needs a target before macOS activates the clicked application.
# Share this existing query atomically, without window titles.
ALL_WINDOWS=$(aerospace list-windows --all --format '%{workspace}|%{window-id}|%{app-bundle-id}|%{monitor-appkit-nsscreen-screens-id}|%{workspace-is-visible}|%{app-name}' 2>/dev/null)
dock_cache="${TMPDIR:-/tmp}/sketchybar-dock-windows-$UID"
if dock_tmp=$(mktemp "$dock_cache.XXXXXX"); then
    printf '%s\n' "$FOCUSED" "$ALL_WINDOWS" > "$dock_tmp" && mv -f "$dock_tmp" "$dock_cache" || rm -f "$dock_tmp"
fi
ALL_WORKSPACES=$(aerospace list-workspaces --all 2>/dev/null)

# A background window can close or move without an AeroSpace focus event.
# Reuse the bar's existing window list and only notify on membership changes.
layout_helper="$HOME/.config/aerospace/center-window"
layout_cache="${TMPDIR:-/tmp}/sketchybar-aerospace-members-$UID"
if [ -x "$layout_helper" ]; then
    members=$(printf '%s\n' "$ALL_WINDOWS" | awk -F'|' 'NF >= 6 { print $1, $2 }' | LC_ALL=C sort)
    previous=$(cat "$layout_cache" 2>/dev/null)
    if [ "$members" != "$previous" ]; then
        printf '%s\n' "$members" > "$layout_cache"
        # New windows already have a dedicated on-window-detected callback.
        # A missing (workspace, ID) pair means a window closed or moved.
        if [ -n "$previous" ] && [ -n "$(LC_ALL=C comm -23 <(printf '%s\n' "$previous") <(printf '%s\n' "$members"))" ]; then
            "$layout_helper" reflow >/dev/null 2>&1 &
        fi
    fi
fi

ARGS=()

while IFS= read -r sid; do
    [ -z "$sid" ] && continue

    APPS=$(printf '%s\n' "$ALL_WINDOWS" | awk -F'|' -v ws="$sid" '$1 == ws { print $6 }' | awk '!seen[$0]++')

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
