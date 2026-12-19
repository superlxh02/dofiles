#!/usr/bin/env bash
# Native Volume Widget + Draggable Slider Popup + Audio Output Device Switcher + Scroll Wheel
CONFIG_DIR="${CONFIG_DIR:-$HOME/.config/sketchybar}"
source "$CONFIG_DIR/colors.sh"

get_vol_info() {
    MUTED=$(osascript -e 'output muted of (get volume settings)' 2>/dev/null)
    VOL=$(osascript -e 'output volume of (get volume settings)' 2>/dev/null)
    if ! [[ "$VOL" =~ ^[0-9]+$ ]]; then
        VOL="na"
        DISPLAY_VOL="na"
        return
    fi
    if [ "$MUTED" = "true" ]; then
        DISPLAY_VOL=0
    else
        DISPLAY_VOL="$VOL"
    fi
}

render_volume() {
    local v="$1"
    if ! [[ "$v" =~ ^[0-9]+$ ]]; then
        sketchybar --animate sin 10 \
            --set volume icon="󰕾" icon.color="$MUTED_SLATE" label="--" \
            --set volume.slider slider.percentage=0
        return
    fi
    local color="$ICE_BLUE"
    local icon="󰕾"
    case "$v" in
        [6-9][0-9]|100) icon="󰕾" ;;
        [3-5][0-9])     icon="󰖀" ;;
        [1-9]|[1-2][0-9]) icon="󰕿" ;;
        *)              icon="󰖁"; color="$CORAL_ROSE" ;;
    esac

    sketchybar --animate sin 10 \
        --set volume icon="$icon" icon.color="$color" label="${v}%" \
        --set volume.slider slider.percentage="$v"
}

populate_devices() {
    # Remove previously generated dynamic audio device items
    sketchybar --remove '/volume\.dev\..*/' 2>/dev/null || true

    if ! command -v SwitchAudioSource >/dev/null 2>&1; then
        return
    fi

    CURRENT=$(SwitchAudioSource -c -t output 2>/dev/null)
    IDX=0
    ARGS=()
    while IFS= read -r dev; do
        [ -z "$dev" ] && continue
        IDX=$((IDX + 1))
        ITEM="volume.dev.${IDX}"
        if [ "$dev" = "$CURRENT" ]; then
            ICON="●"
            ICOL="$STAR_CYAN"
            LCOL="$PEARL_WHITE"
        else
            ICON="○"
            ICOL="$MUTED_SLATE"
            LCOL="$SOFT_WHITE"
        fi
        ESCAPED_DEV=$(printf '%s' "$dev" | sed "s/'/'\\\\''/g")
        ARGS+=(
            --add item "$ITEM" popup.volume
            --set "$ITEM"
                icon="$ICON"
                icon.color="$ICOL"
                icon.font="$FONT_ICON:Bold:13.0"
                icon.padding_left=12
                icon.padding_right=8
                label="$dev"
                label.font="$FONT_LABEL:Medium:13.0"
                label.color="$LCOL"
                label.padding_right=12
                background.height=28
                background.corner_radius=8
                click_script="SwitchAudioSource -t output -s '${ESCAPED_DEV}' >/dev/null 2>&1; sketchybar --trigger volume_change; $CONFIG_DIR/plugins/volume.sh refresh_devices"
        )
    done < <(SwitchAudioSource -a -t output 2>/dev/null)

    if [ ${#ARGS[@]} -gt 0 ]; then
        sketchybar "${ARGS[@]}"
    fi
}

if [ "$1" = "refresh_devices" ]; then
    populate_devices
    exit 0
fi

if [ "$1" = "slider_drag" ]; then
    osascript -e "set volume output volume $PERCENTAGE" 2>/dev/null
    osascript -e "set volume output muted false" 2>/dev/null
    render_volume "$PERCENTAGE"
    exit 0
fi

if [ "$1" = "toggle_mute" ]; then
    osascript -e 'set volume output muted (not (output muted of (get volume settings)))' 2>/dev/null
    get_vol_info
    render_volume "$DISPLAY_VOL"
    exit 0
fi

case "$SENDER" in
    "volume_change")
        render_volume "${INFO:-0}"
        ;;
    "mouse.scrolled")
        get_vol_info
        if ! [[ "$VOL" =~ ^[0-9]+$ ]]; then exit 0; fi
        DELTA=$(( ${SCROLL_DELTA:-0} * 4 ))
        NEW_VOL=$(( VOL + DELTA ))
        [ "$NEW_VOL" -gt 100 ] && NEW_VOL=100
        [ "$NEW_VOL" -lt 0 ] && NEW_VOL=0
        osascript -e "set volume output volume $NEW_VOL" 2>/dev/null
        osascript -e "set volume output muted false" 2>/dev/null
        render_volume "$NEW_VOL"
        ;;
    "mouse.clicked")
        STATE=$(sketchybar --query volume | jq -r '.popup.drawing')
        if [ "$STATE" = "on" ]; then
            sketchybar --animate sin 10 --set volume popup.drawing=off
        else
            close_other_popups "volume"
            get_vol_info
            render_volume "$DISPLAY_VOL"
            populate_devices
            sketchybar --animate sin 12 --set volume popup.drawing=on
        fi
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
    "mouse.exited.global")
        sketchybar --animate sin 10 --set volume popup.drawing=off
        ;;
    *)
        get_vol_info
        render_volume "$DISPLAY_VOL"
        ;;
esac
