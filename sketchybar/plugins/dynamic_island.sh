#!/usr/bin/env bash
# =============================================================================
# DeepSeek Bouncy Dynamic Island (灵动岛) — External Main Screen Center Only
# - Only displays on the main display when it is NOT the built-in MacBook screen.
# - Powered by `media-control` (fixes QQMusic playbackRate=1 + playing=false quirk!)
# - Real visible multi-keyframe "duang-duang" spring bounce + ~4.5 FPS dancing
#   audio visualizer + breathing cyan-cobalt border glow + elastic hover swell.
# =============================================================================

CONFIG_DIR="${CONFIG_DIR:-$HOME/.config/sketchybar}"
source "$CONFIG_DIR/colors.sh"
source "$CONFIG_DIR/plugins/icon_map.sh"

STATE_FILE="/tmp/sketchybar_island_state"
ART_FILE="/tmp/sketchybar_island_art.jpg"
EQ_FILE="/tmp/sketchybar_island_eq"
DISPLAY_CACHE="/tmp/sketchybar_main_display_builtin"
HOVER_FILE="/tmp/sketchybar_island_hover"
ANIM_PID_FILE="/tmp/sketchybar_island_anim.pid"

stop_prev_anim() {
    if [ -f "$ANIM_PID_FILE" ]; then
        local old_pid
        old_pid=$(cat "$ANIM_PID_FILE" 2>/dev/null || true)
        if [ -n "$old_pid" ] && [ "$old_pid" != "$$" ]; then
            kill "$old_pid" 2>/dev/null || true
        fi
    fi
    echo "$$" > "$ANIM_PID_FILE"
}

# Returns 0 if current main display is the built-in MacBook screen, 1 if external
is_main_display_builtin() {
    local force_refresh="${1:-0}"
    local main_id
    main_id=$(sketchybar --query displays 2>/dev/null | jq -r '.[] | select(.["arrangement-id"] == 1) | .DirectDisplayID' | head -n 1)
    [ -z "$main_id" ] && return 1

    if [ "$force_refresh" -eq 0 ] && [ -f "$DISPLAY_CACHE" ]; then
        local cached
        cached=$(cat "$DISPLAY_CACHE" 2>/dev/null || true)
        if [ "${cached%%:*}" = "$main_id" ]; then
            [ "${cached##*:}" = "1" ] && return 0 || return 1
        fi
    fi

    local is_builtin="0"
    if command -v swift >/dev/null 2>&1; then
        is_builtin=$(swift -e 'import CoreGraphics; print(CGDisplayIsBuiltin(CGMainDisplayID()) != 0 ? "1" : "0")' 2>/dev/null || echo "0")
    fi
    echo "${main_id}:${is_builtin}" > "$DISPLAY_CACHE"
    [ "$is_builtin" = "1" ] && return 0 || return 1
}

# Bold, unmistakably visible multi-keyframe elastic "DUANG-DUANG" spring drop & bounce!
duang_pop_in() {
    local icon="$1"
    local icon_col="$2"
    local title="$3"
    local rest_h="$4"
    local rest_r="$5"

    # Frame 0: tucked compressed pill above center
    sketchybar --set dynamic_island \
        display=1 \
        drawing=on \
        y_offset=-12 \
        icon="$icon" \
        icon.color="$icon_col" \
        label="$title" \
        background.height=14 \
        background.corner_radius=7 \
        background.border_width=2 \
        icon.padding_left=4 \
        label.padding_right=4 \
        background.color=0xf513326b \
        background.border_color=0xffb8f0ff

    # Frame 1: Big elastic overshoot swell (DUANG!)
    sketchybar --animate tanh 8 --set dynamic_island \
        y_offset=4 \
        background.height=41 \
        background.corner_radius=20 \
        background.border_width=2 \
        icon.padding_left=24 \
        label.padding_right=24 \
        background.color=0xf81d4ed8 \
        background.border_color=0xffc7f3ff
    sleep 0.14

    # Frame 2: Elastic rebound squeeze
    sketchybar --animate tanh 7 --set dynamic_island \
        y_offset=-2 \
        background.height=28 \
        background.corner_radius=14 \
        background.border_width=1 \
        icon.padding_left=10 \
        label.padding_right=10 \
        background.color=0xec0e2247 \
        background.border_color="$ACTIVE_BORDER"
    sleep 0.11

    # Frame 3: Gentle secondary bounce
    sketchybar --animate sin 6 --set dynamic_island \
        y_offset=1 \
        background.height=36 \
        background.corner_radius=18 \
        icon.padding_left=16 \
        label.padding_right=16 \
        background.color=0xf0112a57 \
        background.border_color=0xcc8ad4ff
    sleep 0.09

    # Frame 4: Settle smoothly into resting Dynamic Island pill
    sketchybar --animate sin 8 --set dynamic_island \
        y_offset=0 \
        background.height="$rest_h" \
        background.corner_radius="$rest_r" \
        background.border_width=1 \
        icon.padding_left=14 \
        label.padding_right=14 \
        background.color=0xec0c1a36 \
        background.border_color=0xaa7cc4ff
}

duang_hover_in() {
    touch "$HOVER_FILE"
    sketchybar --animate tanh 8 --set dynamic_island \
        y_offset=2 \
        background.height=40 \
        background.corner_radius=20 \
        background.border_width=2 \
        icon.padding_left=22 \
        label.padding_right=22 \
        background.color=0xf6193e82 \
        background.border_color=0xffb8f0ff
}

duang_hover_out() {
    rm -f "$HOVER_FILE"
    sketchybar --animate tanh 10 --set dynamic_island \
        y_offset=0 \
        background.height=34 \
        background.corner_radius=17 \
        background.border_width=1 \
        icon.padding_left=14 \
        label.padding_right=14 \
        background.color=0xec0c1a36 \
        background.border_color=0xaa7cc4ff
}

EQ_FRAMES=(
    "▁▄█▆▂"
    "▃▇▅▂█"
    "▆▂▇▄▃"
    "█▅▂▇▅"
    "▄█▃▅▆"
    "▂▆█▃▄"
    "▅▃▆█▂"
    "▇▁▄▆█"
)

EQ_COLORS=(
    "0xff67d5ff"
    "0xff7cc4ff"
    "0xff9ae6ff"
    "0xffb0a6ff"
    "0xff6ee7b7"
    "0xff67d5ff"
    "0xff7cc4ff"
    "0xff9ae6ff"
)

BORDER_PULSE=(
    "0xcc7cc4ff"
    "0xee9ae6ff"
    "0x994d8bff"
    "0xdd67d5ff"
)

next_eq_index() {
    local idx=0
    [ -f "$EQ_FILE" ] && idx=$(cat "$EQ_FILE" 2>/dev/null || echo 0)
    idx=$(( (idx + 1) % ${#EQ_FRAMES[@]} ))
    echo "$idx" > "$EQ_FILE"
    echo "$idx"
}

friendly_app() {
    case "$1" in
        *Chrome*)                        echo "Chrome" ;;
        *Safari*)                        echo "Safari" ;;
        *Edge*)                          echo "Edge" ;;
        *QQMusic*|*qqmusic*)             echo "QQ音乐" ;;
        *Netease*|*netease*|*163music*)  echo "网易云音乐" ;;
        *Music*|*music*)                 echo "Apple Music" ;;
        *bilibili*|*Bilibili*)           echo "哔哩哔哩" ;;
        *Spotify*)                       echo "Spotify" ;;
        *IINA*)                          echo "IINA" ;;
        *VLC*)                           echo "VLC" ;;
        *QuickTime*)                     echo "QuickTime" ;;
        *)                               echo "媒体播放" ;;
    esac
}

hide_island() {
    rm -f "$HOVER_FILE"
    if [ -f "$STATE_FILE" ]; then
        rm -f "$STATE_FILE"
        sketchybar --animate tanh 10 --set dynamic_island \
            y_offset=-10 \
            background.height=10 \
            icon.padding_left=2 \
            label.padding_right=2 \
            popup.drawing=off \
            drawing=off
    else
        sketchybar --set dynamic_island popup.drawing=off drawing=off
    fi
}

# Smooth ~4.5 FPS animated visualizer + subtle border breathing within the 1s tick
pulse_playing_frames() {
    local bar_text="$1"
    local step idx eq_str eq_col b_col
    for step in 0 1 2 3; do
        idx=$(next_eq_index)
        eq_str="${EQ_FRAMES[$idx]}"
        eq_col="${EQ_COLORS[$idx]}"
        b_col="${BORDER_PULSE[$step]}"

        if [ -f "$HOVER_FILE" ]; then
            sketchybar --set dynamic_island \
                display=1 \
                drawing=on \
                icon="$eq_str" \
                icon.color="$eq_col" \
                label="$bar_text"
        else
            local h=34
            [ "$((step % 2))" -eq 1 ] && h=35
            sketchybar --animate sin 5 --set dynamic_island \
                display=1 \
                drawing=on \
                icon="$eq_str" \
                icon.color="$eq_col" \
                label="$bar_text" \
                background.height="$h" \
                background.corner_radius=17 \
                background.border_color="$b_col"
        fi
        [ "$step" -lt 3 ] && sleep 0.21
    done
}

update_media() {
    local force_disp="${1:-0}"
    stop_prev_anim

    # Never show when MacBook built-in screen is the main display
    if is_main_display_builtin "$force_disp"; then
        hide_island
        return
    fi

    local raw
    raw=$(media-control get 2>/dev/null)

    if [ -z "$raw" ] || [ "$raw" = "null" ]; then
        hide_island
        return
    fi

    local playing title artist bundle art_b64
    # Fix: QQMusic reports playbackRate=1 while playing=false! Check both.
    playing=$(printf '%s' "$raw" | jq -r 'if (.playing == true) or ((.playbackRate // 0) > 0) then "true" else "false" end')
    title=$(printf '%s' "$raw" | jq -r '.title // empty')
    artist=$(printf '%s' "$raw" | jq -r '.artist // empty')
    bundle=$(printf '%s' "$raw" | jq -r '.bundleIdentifier // empty')

    if [ -z "$title" ]; then
        hide_island
        return
    fi

    local app_label
    app_label=$(friendly_app "$bundle")

    # Build compact bar title
    local bar_text="$title"
    if [ -n "$artist" ] && [ "$artist" != "null" ]; then
        bar_text="${title} · ${artist}"
    fi
    if [ ${#bar_text} -gt 28 ]; then
        bar_text="${bar_text:0:27}…"
    fi

    local eq_str icon_col play_btn_icon play_btn_label rest_h rest_r
    if [ "$playing" = "true" ]; then
        local init_idx
        init_idx=$(next_eq_index)
        eq_str="${EQ_FRAMES[$init_idx]}"
        icon_col="${EQ_COLORS[$init_idx]}"
        play_btn_icon="󰏤"
        play_btn_label="暂停播放"
        rest_h=34
        rest_r=17
    else
        eq_str="󰏤"
        icon_col="$MUTED_SLATE"
        play_btn_icon="󰐊"
        play_btn_label="继续播放"
        rest_h=30
        rest_r=15
    fi

    local track_sig="${title}|${artist}|${playing}"
    local prev_sig=""
    [ -f "$STATE_FILE" ] && prev_sig=$(cat "$STATE_FILE" 2>/dev/null)

    local prev_title prev_playing
    prev_title="${prev_sig%%|*}"
    prev_playing="${prev_sig##*|}"

    # Extract artwork only when track changes
    if [ "$title" != "$prev_title" ] || [ ! -f "$ART_FILE" ]; then
        art_b64=$(printf '%s' "$raw" | jq -r '.artworkData // empty')
        if [ -n "$art_b64" ]; then
            printf '%s' "$art_b64" | base64 --decode > "$ART_FILE" 2>/dev/null || rm -f "$ART_FILE"
        else
            rm -f "$ART_FILE"
        fi
    fi

    # Update Dynamic Island Expanded Popup Card first (fast, non-blocking)
    local pop_title="$title"
    [ ${#pop_title} -gt 30 ] && pop_title="${pop_title:0:29}…"
    local pop_sub="${app_label}"
    [ -n "$artist" ] && [ "$artist" != "null" ] && pop_sub="${artist} · ${app_label}"
    [ ${#pop_sub} -gt 32 ] && pop_sub="${pop_sub:0:31}…"

    if [ -s "$ART_FILE" ]; then
        sketchybar \
            --set island.pop.art drawing=on background.image="$ART_FILE" background.image.scale=0.18 background.image.corner_radius=10 \
            --set island.pop.title label="$pop_title" \
            --set island.pop.artist label="$pop_sub" \
            --set island.pop.play icon="$play_btn_icon" label="$play_btn_label"
    else
        sketchybar \
            --set island.pop.art drawing=off \
            --set island.pop.title label="$pop_title" \
            --set island.pop.artist label="$pop_sub" \
            --set island.pop.play icon="$play_btn_icon" label="$play_btn_label"
    fi

    # Trigger DUANG-DUANG bounce on first appearance, track change, or resume playback
    if [ -z "$prev_sig" ] || [ "$title" != "$prev_title" ] || { [ "$playing" = "true" ] && [ "$prev_playing" != "true" ]; }; then
        echo "$track_sig" > "$STATE_FILE"
        duang_pop_in "$eq_str" "$icon_col" "$bar_text" "$rest_h" "$rest_r"
    elif [ "$playing" = "true" ]; then
        echo "$track_sig" > "$STATE_FILE"
        pulse_playing_frames "$bar_text"
    else
        echo "$track_sig" > "$STATE_FILE"
        if [ ! -f "$HOVER_FILE" ]; then
            sketchybar --animate sin 8 --set dynamic_island \
                display=1 \
                drawing=on \
                y_offset=0 \
                icon="$eq_str" \
                icon.color="$icon_col" \
                label="$bar_text" \
                background.height="$rest_h" \
                background.corner_radius="$rest_r" \
                background.border_color=0x667cc4ff
        fi
    fi
}

case "$1" in
    "prev")
        media-control previous-track >/dev/null 2>&1
        sleep 0.25
        update_media 0
        exit 0
        ;;
    "toggle")
        media-control toggle-play-pause >/dev/null 2>&1
        sleep 0.25
        update_media 0
        exit 0
        ;;
    "next")
        media-control next-track >/dev/null 2>&1
        sleep 0.25
        update_media 0
        exit 0
        ;;
esac

case "$SENDER" in
    "display_change"|"system_woke")
        update_media 1
        ;;
    "mouse.clicked")
        STATE=$(sketchybar --query dynamic_island | jq -r '.popup.drawing')
        if [ "$STATE" = "on" ]; then
            sketchybar --animate sin 10 --set dynamic_island popup.drawing=off
        else
            close_other_popups "dynamic_island"
            duang_hover_in
            sketchybar --animate sin 12 --set dynamic_island popup.drawing=on
        fi
        ;;
    "mouse.entered")
        duang_hover_in
        ;;
    "mouse.exited")
        duang_hover_out
        ;;
    "mouse.exited.global")
        sketchybar --animate sin 10 --set dynamic_island popup.drawing=off
        duang_hover_out
        ;;
    *)
        update_media 0
        ;;
esac
