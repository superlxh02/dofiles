#!/usr/bin/env bash
# =============================================================================
# DeepSeek Unified Mac Dynamic Island (综合灵动岛) — External Main Screen ONLY
# - Top Priority Layer: Music & Video playback (media-control + QQMusic fix)
#   with Duang-Duang spring bounce + ~4.5 FPS dancing equalizer visualizer
# - Native Notification Capture (via menubar-guard AXObserver):
#   * Incoming notification displays for 5 seconds, then hides/collapses
#   * If music is playing, music stays uninterrupted on the primary pill while
#     a split-pill 5s notification toast springs out beside it
#   * Clicking the center capsule opens the unified drawer: Music Controls +
#     all notifications from the last 30 minutes with 1-click & Clear All
# =============================================================================

CONFIG_DIR="${CONFIG_DIR:-$HOME/.config/sketchybar}"
source "$CONFIG_DIR/colors.sh"
source "$CONFIG_DIR/plugins/icon_map.sh"

STATE_FILE="/tmp/sketchybar_island_state"
MEDIA_ACTIVE_FILE="/tmp/sketchybar_island_media_active"
TOAST_STATE_FILE="/tmp/sketchybar_island_toast_state"
ART_FILE="/tmp/sketchybar_island_art.jpg"
EQ_FILE="/tmp/sketchybar_island_eq"
DISPLAY_CACHE="/tmp/sketchybar_main_display_builtin"
HOVER_FILE="/tmp/sketchybar_island_hover"
ANIM_PID_FILE="/tmp/sketchybar_island_anim.pid"
TOAST_PID_FILE="/tmp/sketchybar_island_toast.pid"
NOTIF_STORE="/tmp/sketchybar_notifications.json"
NOTIF_BANNER="/tmp/sketchybar_notif_banner.json"
NOTIF_TTL=1800

stop_prev_anim() {
    if [ -f "$ANIM_PID_FILE" ]; then
        local old_pid
        old_pid=$(cat "$ANIM_PID_FILE" 2>/dev/null || true)
        if [ -n "$old_pid" ] && [ "$old_pid" != "$$" ]; then
            kill "$old_pid" 2>/dev/null || true
        fi
    fi
    printf '%s' "$$" > "$ANIM_PID_FILE"
}

# Returns 0 if current main display is the built-in MacBook screen, 1 if external
is_main_display_builtin() {
    local force_refresh="${1:-0}"
    local main_id
    main_id=$(sketchybar --query displays 2>/dev/null | jq -r '[.[] | select(.["arrangement-id"] == 1) | .DirectDisplayID][0] // empty')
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
    printf '%s:%s' "$main_id" "$is_builtin" > "$DISPLAY_CACHE"
    [ "$is_builtin" = "1" ] && return 0 || return 1
}

# Prune notification store to last 30 minutes (1800s) and print remaining count
prune_and_count_notifs() {
    if [ ! -s "$NOTIF_STORE" ]; then
        echo "0"
        return
    fi
    local now orig_cnt new_cnt
    now=$(date +%s)
    orig_cnt=$(jq 'length' "$NOTIF_STORE" 2>/dev/null || echo "0")
    if [ "${orig_cnt:-0}" -eq 0 ] 2>/dev/null; then
        echo "0"
        return
    fi
    new_cnt=$(jq --argjson now "$now" --argjson ttl "$NOTIF_TTL" \
        '[.[] | select(($now - (.ts // 0)) <= $ttl)] | length' "$NOTIF_STORE" 2>/dev/null || echo "$orig_cnt")
    if [ "$new_cnt" != "$orig_cnt" ]; then
        local tmp="${NOTIF_STORE}.tmp.$$"
        if jq --argjson now "$now" --argjson ttl "$NOTIF_TTL" \
            '[.[] | select(($now - (.ts // 0)) <= $ttl)] | .[0:20]' "$NOTIF_STORE" > "$tmp" 2>/dev/null; then
            mv -f "$tmp" "$NOTIF_STORE"
        else
            rm -f "$tmp"
        fi
    fi
    echo "${new_cnt:-0}"
}

# Prints "<id>\t<formatted_text>" if an unexpired 5s banner exists, returns 1 otherwise
read_active_banner() {
    [ -s "$NOTIF_BANNER" ] || return 1
    local now
    now=$(date +%s)
    local line
    line=$(jq -r --argjson now "$now" '
        if ((.expiresAt // 0) > $now) then
            [(.id // ""), (.app // "通知"), (.title // ""), (.body // "")] | @tsv
        else
            empty
        end
    ' "$NOTIF_BANNER" 2>/dev/null || true)

    if [ -z "$line" ]; then
        rm -f "$NOTIF_BANNER"
        return 1
    fi

    local bid bapp btitle bbody btext
    IFS=$'\t' read -r bid bapp btitle bbody <<< "$line"
    btext="$btitle"
    if [ -n "$bapp" ] && [ "$bapp" != "通知" ] && [ "$bapp" != "$btitle" ]; then
        btext="${bapp} · ${btitle}"
    fi
    if [ -n "$bbody" ]; then
        btext="${btext}：${bbody}"
    fi
    if [ "${#btext}" -gt 28 ]; then
        btext="${btext:0:27}…"
    fi
    printf '%s\t%s' "$bid" "$btext"
    return 0
}

# Refresh 30-min notification section inside popup.dynamic_island in ONE atomic call
refresh_notif_popup() {
    local cnt
    cnt=$(prune_and_count_notifs)
    cnt="${cnt:-0}"

    local hdr_col="$MUTED_SLATE"
    local hdr_icon_col="$MUTED_SLATE"
    if [ "$cnt" -gt 0 ] 2>/dev/null; then
        hdr_col="$ICE_BLUE"
        hdr_icon_col="$WARM_PEARL"
    fi

    local args=(
        --set island.pop.nhdr
            icon.color="$hdr_icon_col"
            label="最近 30 分钟通知 (${cnt})"
            label.color="$hdr_col"
    )

    local idx=0
    if [ "$cnt" -gt 0 ] 2>/dev/null && [ -s "$NOTIF_STORE" ]; then
        args+=(--set island.pop.nempty drawing=off)
        while IFS=$'\t' read -r nid ntime napp ntitle nbody; do
            [ -z "$nid" ] && continue
            idx=$((idx + 1))
            [ "$idx" -gt 8 ] && break

            local row_text="$ntitle"
            if [ -n "$napp" ] && [ "$napp" != "通知" ] && [ "$napp" != "$ntitle" ]; then
                row_text="${napp} · ${ntitle}"
            fi
            if [ -n "$nbody" ]; then
                row_text="${row_text} — ${nbody}"
            fi
            local full_label="${ntime}  ${row_text}"
            if [ "${#full_label}" -gt 40 ]; then
                full_label="${full_label:0:39}…"
            fi

            local safe_id
            safe_id=$(printf '%s' "$nid" | tr -cd '0-9A-Za-z_-')
            args+=(
                --set "island.pop.n${idx}"
                    drawing=on
                    icon="󰂚"
                    icon.color="$WARM_PEARL"
                    label="$full_label"
                    label.color="$PEARL_WHITE"
                    click_script="$CONFIG_DIR/plugins/dynamic_island.sh clear_one '${safe_id}'"
            )
        done < <(jq -r '.[0:8][] | [(.id // ""), (.timeStr // ""), (.app // "通知"), (.title // ""), (.body // "")] | @tsv' "$NOTIF_STORE" 2>/dev/null)

        args+=(
            --set island.pop.nclear
                drawing=on
                label="清除全部通知 (${cnt}) · 点击单条也可清除"
        )
    else
        args+=(
            --set island.pop.nempty drawing=on
            --set island.pop.nclear drawing=off
        )
    fi

    while [ "$idx" -lt 8 ]; do
        idx=$((idx + 1))
        args+=(--set "island.pop.n${idx}" drawing=off)
    done

    sketchybar "${args[@]}"
}

set_media_popup_visible() {
    local vis="$1"
    if [ "$vis" = "off" ]; then
        sketchybar \
            --set island.pop.art drawing=off \
            --set island.pop.title drawing=off \
            --set island.pop.artist drawing=off \
            --set island.pop.prev drawing=off \
            --set island.pop.play drawing=off \
            --set island.pop.next drawing=off
    fi
}

# Bold elastic "DUANG-DUANG" spring drop & bounce for primary island
duang_pop_in() {
    local icon="$1"
    local icon_col="$2"
    local title="$3"
    local rest_h="$4"
    local rest_r="$5"
    local rest_bg="${6:-0xec0c1a36}"
    local rest_border="${7:-0xaa7cc4ff}"

    sketchybar --set dynamic_island \
        display=1 \
        drawing=on \
        y_offset=-12 \
        icon="$icon" \
        icon.color="$icon_col" \
        label="$title" \
        label.drawing=on \
        background.height=14 \
        background.corner_radius=7 \
        background.border_width=2 \
        icon.padding_left=4 \
        label.padding_right=4 \
        background.color=0xf513326b \
        background.border_color=0xffb8f0ff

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

    sketchybar --animate sin 6 --set dynamic_island \
        y_offset=1 \
        background.height=36 \
        background.corner_radius=18 \
        icon.padding_left=16 \
        label.padding_right=16 \
        background.color=0xf0112a57 \
        background.border_color=0xcc8ad4ff
    sleep 0.09

    sketchybar --animate sin 8 --set dynamic_island \
        y_offset=0 \
        background.height="$rest_h" \
        background.corner_radius="$rest_r" \
        background.border_width=1 \
        icon.padding_left=14 \
        label.padding_right=14 \
        background.color="$rest_bg" \
        background.border_color="$rest_border"
}

# Bouncy Duang split-pill toast beside music (keeps music at top priority!)
duang_toast_pop_in() {
    local text="$1"
    sketchybar --set dynamic_island_toast \
        display=1 \
        drawing=on \
        y_offset=-10 \
        icon="󰂚" \
        icon.color="$WARM_PEARL" \
        label="$text" \
        background.height=14 \
        background.corner_radius=7 \
        icon.padding_left=4 \
        label.padding_right=4 \
        background.color=0xf61d3a6e \
        background.border_color=0xffffe4b5

    sketchybar --animate tanh 8 --set dynamic_island_toast \
        y_offset=3 \
        background.height=38 \
        background.corner_radius=19 \
        icon.padding_left=18 \
        label.padding_right=18 \
        background.border_width=2 \
        background.border_color=0xffffe4b5
    sleep 0.13

    sketchybar --animate sin 8 --set dynamic_island_toast \
        y_offset=0 \
        background.height=32 \
        background.corner_radius=16 \
        icon.padding_left=12 \
        label.padding_right=12 \
        background.border_width=1 \
        background.color=0xf0112446 \
        background.border_color=0xddffd699
}

hide_toast() {
    if [ -f "$TOAST_STATE_FILE" ]; then
        rm -f "$TOAST_STATE_FILE"
        sketchybar --animate tanh 8 --set dynamic_island_toast \
            y_offset=-10 \
            background.height=10 \
            icon.padding_left=2 \
            label.padding_right=2 \
            drawing=off
    else
        sketchybar --set dynamic_island_toast drawing=off
    fi
}

show_notif_mini_pill() {
    local cnt="$1"
    local cur_state=""
    [ -f "$STATE_FILE" ] && cur_state=$(cat "$STATE_FILE" 2>/dev/null || true)
    local target_state="notif_badge|${cnt}"

    hide_toast
    if [ "$cur_state" = "$target_state" ] && [ ! -f "$HOVER_FILE" ]; then
        return
    fi

    printf '%s' "$target_state" > "$STATE_FILE"
    sketchybar --animate sin 10 --set dynamic_island \
        display=1 \
        drawing=on \
        y_offset=0 \
        icon="󰂚" \
        icon.font="$FONT_ICON:Bold:14.0" \
        icon.color="$WARM_PEARL" \
        icon.padding_left=11 \
        icon.padding_right=5 \
        label="${cnt}" \
        label.drawing=on \
        label.color="$PEARL_WHITE" \
        label.padding_right=11 \
        background.height=28 \
        background.corner_radius=14 \
        background.border_width=1 \
        background.color=0xd80d1d3b \
        background.border_color=0x99ffd699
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
    local cur_state=""
    [ -f "$STATE_FILE" ] && cur_state=$(cat "$STATE_FILE" 2>/dev/null || true)
    case "$cur_state" in
        notif_badge\|*)
            sketchybar --animate tanh 10 --set dynamic_island \
                y_offset=0 \
                background.height=28 \
                background.corner_radius=14 \
                background.border_width=1 \
                icon.padding_left=11 \
                label.padding_right=11 \
                background.color=0xd80d1d3b \
                background.border_color=0x99ffd699
            ;;
        notif_toast\|*)
            sketchybar --animate tanh 10 --set dynamic_island \
                y_offset=0 \
                background.height=34 \
                background.corner_radius=17 \
                background.border_width=1 \
                icon.padding_left=14 \
                label.padding_right=14 \
                background.color=0xf0112446 \
                background.border_color=0xddffd699
            ;;
        *)
            sketchybar --animate tanh 10 --set dynamic_island \
                y_offset=0 \
                background.height=34 \
                background.corner_radius=17 \
                background.border_width=1 \
                icon.padding_left=14 \
                label.padding_right=14 \
                background.color=0xec0c1a36 \
                background.border_color=0xaa7cc4ff
            ;;
    esac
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
    printf '%s' "$idx" > "$EQ_FILE"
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
    rm -f "$HOVER_FILE" "$MEDIA_ACTIVE_FILE"
    hide_toast
    if [ -f "$STATE_FILE" ]; then
        rm -f "$STATE_FILE"
        if [ -f "$POPUP_STATE_FILE" ] && [ "$(cat "$POPUP_STATE_FILE" 2>/dev/null)" = "dynamic_island" ]; then
            rm -f "$POPUP_STATE_FILE"
        fi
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
                icon.font="$FONT_NUM:Bold:14.0" \
                icon.color="$eq_col" \
                label="$bar_text"
        else
            local h=34
            [ "$((step % 2))" -eq 1 ] && h=35
            sketchybar --animate sin 5 --set dynamic_island \
                display=1 \
                drawing=on \
                icon="$eq_str" \
                icon.font="$FONT_NUM:Bold:14.0" \
                icon.color="$eq_col" \
                label="$bar_text" \
                background.height="$h" \
                background.corner_radius=17 \
                background.border_color="$b_col"
        fi
        [ "$step" -lt 3 ] && sleep 0.21
    done
}

schedule_toast_expiry() {
    if [ -f "$TOAST_PID_FILE" ]; then
        local old_tpid
        old_tpid=$(cat "$TOAST_PID_FILE" 2>/dev/null || true)
        [ -n "$old_tpid" ] && kill "$old_tpid" 2>/dev/null || true
    fi
    (
        sleep 5.2
        "$CONFIG_DIR/plugins/dynamic_island.sh" expire_toast
    ) >/dev/null 2>&1 &
    printf '%s' "$!" > "$TOAST_PID_FILE"
}

handle_notify() {
    refresh_notif_popup
    if is_main_display_builtin 0; then
        return
    fi

    local banner_line bid btext
    banner_line=$(read_active_banner) || return
    IFS=$'\t' read -r bid btext <<< "$banner_line"
    [ -z "$btext" ] && return

    schedule_toast_expiry

    # Music ALWAYS owns top priority on the primary pill!
    if [ -f "$MEDIA_ACTIVE_FILE" ]; then
        printf '%s' "$bid" > "$TOAST_STATE_FILE"
        duang_toast_pop_in "$btext"
    else
        stop_prev_anim
        hide_toast
        set_media_popup_visible off
        printf 'notif_toast|%s' "$bid" > "$STATE_FILE"
        sketchybar --set dynamic_island icon.font="$FONT_ICON:Bold:15.0"
        duang_pop_in "󰂚" "$WARM_PEARL" "$btext" 34 17 0xf0112446 0xddffd699
    fi
}

update_island() {
    local force_disp="${1:-0}"
    stop_prev_anim

    if is_main_display_builtin "$force_disp"; then
        hide_island
        return
    fi

    local raw title=""
    raw=$(media-control get 2>/dev/null || true)
    if [ -n "$raw" ] && [ "$raw" != "null" ]; then
        title=$(printf '%s' "$raw" | jq -r '.title // empty' 2>/dev/null || true)
    fi

    # -------------------------------------------------------------------------
    # BRANCH A: MUSIC / MEDIA ACTIVE -> ALWAYS TOP PRIORITY ON PRIMARY ISLAND
    # -------------------------------------------------------------------------
    if [ -n "$title" ]; then
        touch "$MEDIA_ACTIVE_FILE"

        local playing artist bundle art_b64
        playing=$(printf '%s' "$raw" | jq -r 'if (.playing == true) or ((.playbackRate // 0) > 0) then "true" else "false" end')
        artist=$(printf '%s' "$raw" | jq -r '.artist // empty')
        bundle=$(printf '%s' "$raw" | jq -r '.bundleIdentifier // empty')

        local app_label
        app_label=$(friendly_app "$bundle")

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

        local track_sig="media|${title}|${artist}|${playing}"
        local prev_sig=""
        [ -f "$STATE_FILE" ] && prev_sig=$(cat "$STATE_FILE" 2>/dev/null || true)

        local prev_kind prev_rest prev_title prev_playing
        prev_kind="${prev_sig%%|*}"
        prev_rest="${prev_sig#*|}"
        prev_title="${prev_rest%%|*}"
        prev_playing="${prev_sig##*|}"

        if [ "$title" != "$prev_title" ] || [ ! -f "$ART_FILE" ]; then
            art_b64=$(printf '%s' "$raw" | jq -r '.artworkData // empty')
            if [ -n "$art_b64" ]; then
                printf '%s' "$art_b64" | base64 --decode > "$ART_FILE" 2>/dev/null || rm -f "$ART_FILE"
            else
                rm -f "$ART_FILE"
            fi
        fi

        local pop_title="$title"
        [ ${#pop_title} -gt 30 ] && pop_title="${pop_title:0:29}…"
        local pop_sub="${app_label}"
        [ -n "$artist" ] && [ "$artist" != "null" ] && pop_sub="${artist} · ${app_label}"
        [ ${#pop_sub} -gt 32 ] && pop_sub="${pop_sub:0:31}…"

        if [ -s "$ART_FILE" ]; then
            sketchybar \
                --set island.pop.art drawing=on background.image="$ART_FILE" background.image.scale=0.18 background.image.corner_radius=10 \
                --set island.pop.title drawing=on label="$pop_title" \
                --set island.pop.artist drawing=on label="$pop_sub" \
                --set island.pop.prev drawing=on \
                --set island.pop.play drawing=on icon="$play_btn_icon" label="$play_btn_label" \
                --set island.pop.next drawing=on
        else
            sketchybar \
                --set island.pop.art drawing=off \
                --set island.pop.title drawing=on label="$pop_title" \
                --set island.pop.artist drawing=on label="$pop_sub" \
                --set island.pop.prev drawing=on \
                --set island.pop.play drawing=on icon="$play_btn_icon" label="$play_btn_label" \
                --set island.pop.next drawing=on
        fi

        # Keep split-pill toast synced with 5s banner expiry
        local banner_line bid btext
        if banner_line=$(read_active_banner); then
            IFS=$'\t' read -r bid btext <<< "$banner_line"
            local prev_toast_id=""
            [ -f "$TOAST_STATE_FILE" ] && prev_toast_id=$(cat "$TOAST_STATE_FILE" 2>/dev/null || true)
            if [ "$bid" != "$prev_toast_id" ] && [ -n "$btext" ]; then
                printf '%s' "$bid" > "$TOAST_STATE_FILE"
                duang_toast_pop_in "$btext" &
            fi
        else
            hide_toast
        fi

        if [ "$prev_kind" != "media" ] || [ "$title" != "$prev_title" ] || { [ "$playing" = "true" ] && [ "$prev_playing" != "true" ]; }; then
            printf '%s' "$track_sig" > "$STATE_FILE"
            sketchybar --set dynamic_island icon.font="$FONT_NUM:Bold:14.0" icon.padding_right=8
            duang_pop_in "$eq_str" "$icon_col" "$bar_text" "$rest_h" "$rest_r"
        elif [ "$playing" = "true" ]; then
            printf '%s' "$track_sig" > "$STATE_FILE"
            pulse_playing_frames "$bar_text"
        else
            printf '%s' "$track_sig" > "$STATE_FILE"
            if [ ! -f "$HOVER_FILE" ]; then
                sketchybar --animate sin 8 --set dynamic_island \
                    display=1 \
                    drawing=on \
                    y_offset=0 \
                    icon="$eq_str" \
                    icon.font="$FONT_ICON:Bold:14.0" \
                    icon.color="$icon_col" \
                    label="$bar_text" \
                    background.height="$rest_h" \
                    background.corner_radius="$rest_r" \
                    background.border_color=0x667cc4ff
            fi
        fi
        return
    fi

    # -------------------------------------------------------------------------
    # BRANCH B: NO MEDIA PLAYING -> 5s NOTIFICATION TOAST OR 30-MIN MINI BADGE
    # -------------------------------------------------------------------------
    if [ -f "$MEDIA_ACTIVE_FILE" ]; then
        rm -f "$MEDIA_ACTIVE_FILE"
        set_media_popup_visible off
    fi
    hide_toast

    local banner_line bid btext
    if banner_line=$(read_active_banner); then
        IFS=$'\t' read -r bid btext <<< "$banner_line"
        local cur_state=""
        [ -f "$STATE_FILE" ] && cur_state=$(cat "$STATE_FILE" 2>/dev/null || true)
        if [ "$cur_state" != "notif_toast|${bid}" ] && [ -n "$btext" ]; then
            printf 'notif_toast|%s' "$bid" > "$STATE_FILE"
            sketchybar --set dynamic_island icon.font="$FONT_ICON:Bold:15.0"
            duang_pop_in "󰂚" "$WARM_PEARL" "$btext" 34 17 0xf0112446 0xddffd699
        fi
        return
    fi

    local cnt
    cnt=$(prune_and_count_notifs)
    if [ "${cnt:-0}" -gt 0 ] 2>/dev/null; then
        show_notif_mini_pill "$cnt"
    else
        hide_island
    fi
}

case "$1" in
    "prewarm")
        if [ ! -f "$MEDIA_ACTIVE_FILE" ]; then
            set_media_popup_visible off
        fi
        refresh_notif_popup
        exit 0
        ;;
    "notify")
        handle_notify
        exit 0
        ;;
    "expire_toast")
        # Only expire if no newer banner extended expiresAt
        if read_active_banner >/dev/null 2>&1; then
            exit 0
        fi
        hide_toast
        refresh_notif_popup
        if [ ! -f "$MEDIA_ACTIVE_FILE" ]; then
            update_island 0
        fi
        exit 0
        ;;
    "open_popup")
        if toggle_popup_fast "dynamic_island"; then
            refresh_notif_popup &
        fi
        exit 0
        ;;
    "clear_one")
        target_id="$2"
        if [ -s "$NOTIF_STORE" ] && [ -n "$target_id" ]; then
            tmp="${NOTIF_STORE}.tmp.$$"
            if jq --arg id "$target_id" '[.[] | select((.id // "") != $id)]' "$NOTIF_STORE" > "$tmp" 2>/dev/null; then
                mv -f "$tmp" "$NOTIF_STORE"
            else
                rm -f "$tmp"
            fi
        fi
        if [ -s "$NOTIF_BANNER" ] && [ -n "$target_id" ]; then
            bid=$(jq -r '.id // empty' "$NOTIF_BANNER" 2>/dev/null || true)
            if [ "$bid" = "$target_id" ]; then
                rm -f "$NOTIF_BANNER"
                hide_toast
            fi
        fi
        refresh_notif_popup
        rem=$(prune_and_count_notifs)
        if [ ! -f "$MEDIA_ACTIVE_FILE" ] && [ "${rem:-0}" -eq 0 ] 2>/dev/null; then
            rm -f "$POPUP_STATE_FILE"
            hide_island
        elif [ ! -f "$MEDIA_ACTIVE_FILE" ]; then
            show_notif_mini_pill "$rem"
        fi
        exit 0
        ;;
    "clear_all")
        printf '[]' > "$NOTIF_STORE"
        rm -f "$NOTIF_BANNER" "$POPUP_STATE_FILE"
        sketchybar --set dynamic_island popup.drawing=off
        hide_toast
        refresh_notif_popup
        if [ ! -f "$MEDIA_ACTIVE_FILE" ]; then
            hide_island
        fi
        exit 0
        ;;
    "prev")
        media-control previous-track >/dev/null 2>&1
        sleep 0.25
        update_island 0
        exit 0
        ;;
    "toggle")
        media-control toggle-play-pause >/dev/null 2>&1
        sleep 0.25
        update_island 0
        exit 0
        ;;
    "next")
        media-control next-track >/dev/null 2>&1
        sleep 0.25
        update_island 0
        exit 0
        ;;
esac

case "$SENDER" in
    "display_change"|"system_woke")
        update_island 1
        ;;
    "mouse.clicked")
        if toggle_popup_fast "dynamic_island"; then
            duang_hover_in
            refresh_notif_popup &
        else
            duang_hover_out
        fi
        ;;
    "mouse.entered")
        duang_hover_in
        ;;
    "mouse.exited")
        duang_hover_out
        ;;
    "mouse.exited.global")
        ;;
    *)
        update_island 0
        ;;
esac
