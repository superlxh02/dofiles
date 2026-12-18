#!/usr/bin/env bash
# Cached Live Weather Widget + Native 3-Day Forecast Popup
CONFIG_DIR="${CONFIG_DIR:-$HOME/.config/sketchybar}"
source "$CONFIG_DIR/colors.sh"

CACHE_FILE="/tmp/sketchybar_weather.json"
CACHE_TTL=1200

weather_icon() {
    local code="$1"
    case "$code" in
        113) echo "󰖙" ;;                  # Sunny / Clear
        116) echo "󰖕" ;;                  # Partly cloudy
        119|122) echo "󰖐" ;;              # Cloudy / Overcast
        143|248|260) echo "󰖑" ;;          # Mist / Fog
        176|263|266|293|296|299|302|305|308|353|356|359) echo "󰖗" ;; # Rain
        200|386|389) echo "󰖓" ;;          # Thunder
        179|227|230|323|326|329|332|335|338|368|371|392|395) echo "󰼶" ;; # Snow
        *) echo "󰖐" ;;
    esac
}

fetch_weather() {
    local force="$1"
    local now=$(date +%s)
    local need_fetch=1
    if [ "$force" != "force" ] && [ -f "$CACHE_FILE" ]; then
        local mtime=$(stat -f %m "$CACHE_FILE" 2>/dev/null || echo 0)
        if [ $((now - mtime)) -lt $CACHE_TTL ] && [ -s "$CACHE_FILE" ]; then
            need_fetch=0
        fi
    fi

    if [ "$need_fetch" -eq 1 ]; then
        TMP="/tmp/sketchybar_weather.tmp.$$"
        if curl -fsSL --max-time 6 "https://wttr.in/?format=j1&lang=zh" -o "$TMP" 2>/dev/null && jq -e '.current_condition[0]' "$TMP" >/dev/null 2>&1; then
            mv "$TMP" "$CACHE_FILE"
        else
            rm -f "$TMP"
        fi
    fi
}

render_weather() {
    if [ ! -s "$CACHE_FILE" ]; then
        sketchybar --set weather icon="󰖐" icon.color="$MUTED_SLATE" label="--°"
        return
    fi

    TEMP=$(jq -r '.current_condition[0].temp_C // "--"' "$CACHE_FILE")
    [ "$TEMP" = "-0" ] && TEMP="0"
    FEELS=$(jq -r '.current_condition[0].FeelsLikeC // "--"' "$CACHE_FILE")
    [ "$FEELS" = "-0" ] && FEELS="0"
    HUM=$(jq -r '.current_condition[0].humidity // "--"' "$CACHE_FILE")
    WIND=$(jq -r '.current_condition[0].windspeedKmph // "--"' "$CACHE_FILE")
    CODE=$(jq -r '.current_condition[0].weatherCode // "119"' "$CACHE_FILE")
    DESC=$(jq -r '.current_condition[0].lang_zh[0].value // .current_condition[0].weatherDesc[0].value // "多云"' "$CACHE_FILE" | xargs)
    CITY=$(jq -r '.nearest_area[0].areaName[0].value // "当前位置"' "$CACHE_FILE")

    ICON=$(weather_icon "$CODE")
    ICON_COL="$WARM_PEARL"
    case "$CODE" in
        176|263|266|293|296|299|302|305|308|353|356|359) ICON_COL="$STAR_CYAN" ;;
        179|227|230|323|326|329|332|335|338) ICON_COL="$PEARL_WHITE" ;;
        119|122|143|248) ICON_COL="$ICE_BLUE" ;;
    esac

    D0_MIN=$(jq -r '.weather[0].mintempC // "--"' "$CACHE_FILE")
    D0_MAX=$(jq -r '.weather[0].maxtempC // "--"' "$CACHE_FILE")
    D1_MIN=$(jq -r '.weather[1].mintempC // "--"' "$CACHE_FILE")
    D1_MAX=$(jq -r '.weather[1].maxtempC // "--"' "$CACHE_FILE")
    D2_MIN=$(jq -r '.weather[2].mintempC // "--"' "$CACHE_FILE")
    D2_MAX=$(jq -r '.weather[2].maxtempC // "--"' "$CACHE_FILE")

    sketchybar \
        --set weather drawing=on icon="$ICON" icon.color="$ICON_COL" label="${TEMP}°C" \
        --set weather.pop.now icon="$ICON" icon.color="$ICON_COL" label="${CITY} · ${DESC} ${TEMP}°C" \
        --set weather.pop.detail label="体感 ${FEELS}°C · 湿度 ${HUM}% · 风速 ${WIND}km/h" \
        --set weather.pop.d0 label="今天：${D0_MIN}° ~ ${D0_MAX}°C" \
        --set weather.pop.d1 label="明天：${D1_MIN}° ~ ${D1_MAX}°C" \
        --set weather.pop.d2 label="后天：${D2_MIN}° ~ ${D2_MAX}°C"
}

if [ "$1" = "force_refresh" ]; then
    sketchybar --set weather.pop.now label="正在刷新天气…"
    fetch_weather "force"
    render_weather
    exit 0
fi

case "$SENDER" in
    "mouse.clicked")
        STATE=$(sketchybar --query weather | jq -r '.popup.drawing')
        if [ "$STATE" = "on" ]; then
            sketchybar --animate sin 10 --set weather popup.drawing=off
        else
            close_other_popups "weather"
            render_weather
            sketchybar --animate sin 12 --set weather popup.drawing=on
        fi
        ;;
    "mouse.entered")
        sketchybar --animate sin 10 --set weather \
            background.color="$ISLAND_HOVER_BG" \
            background.border_color="$ISLAND_HOVER_BORDER"
        ;;
    "mouse.exited")
        sketchybar --animate sin 12 --set weather \
            background.color="$ISLAND_SUB_BG" \
            background.border_color="$ISLAND_BORDER"
        ;;
    "mouse.exited.global")
        sketchybar --animate sin 10 --set weather popup.drawing=off
        ;;
    *)
        fetch_weather ""
        render_weather
        ;;
esac
