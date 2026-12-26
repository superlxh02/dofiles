#!/usr/bin/env bash
# =============================================================================
# DeepSeek Abyss Studio — Bold Animated SketchyBar Palette & Constants
# Tailored to /Users/lxh/Pictures/【哲风壁纸】AI形象-deepseek.jpg
# =============================================================================

export PATH="/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin:$PATH"

# Glass Island Surfaces (0xAARRGGBB)
export TRANSPARENT=0x00000000
export ISLAND_BG=0xd60b172e         # Rich frosted deep-ocean glass
export ISLAND_HOVER_BG=0xe8162c54   # Illuminated hover glass
export ISLAND_SUB_BG=0xc20e1d38     # Secondary airy glass
export ISLAND_BORDER=0x667cc4ff     # Luminous ice-blue rim
export ISLAND_HOVER_BORDER=0xcc93d5ff # Bright specular hover rim

export POPUP_BG=0xf2091326          # Deep velvet-ocean frosted popup panel
export POPUP_BORDER=0xaa7cc4ff      # Glowing ice-blue popup frame
export POPUP_ITEM_HOVER=0x552563eb  # Soft cobalt hover highlight inside popups

# Active & Signature Accents
export ACTIVE_BG=0xf22563eb         # Signature DeepSeek cobalt sapphire
export ACTIVE_BORDER=0xff9ae6ff     # Starlight rim
export CLOCK_BG=0xe61d4ed8          # Luminous whale-blue clock capsule
export CLOCK_HOVER_BG=0xf52563eb    # Bright hover cobalt
export CLOCK_BORDER=0xb89ae6ff      # Ice-blue border

# CPU Graph Colors
export GRAPH_LINE=0xff67d5ff        # Bright starlight cyan curve
export GRAPH_FILL=0x552563eb        # Translucent cobalt under-curve glow

# Foreground & Semantic Colors
export PEARL_WHITE=0xfff4f8ff       # Maid apron crisp pearl white
export SOFT_WHITE=0xffdce9fc        # High-legibility bright label
export MUTED_SLATE=0xff8da6ce       # Subtle secondary metadata
export ACCENT_BLUE=0xff4d8bff       # DeepSeek sapphire
export ICE_BLUE=0xff7cc4ff          # Hair highlight & starry whale glow
export STAR_CYAN=0xff67d5ff         # Bright ice cyan
export PERIWINKLE=0xffb0a6ff        # Starlight lavender (RAM)
export MINT_GREEN=0xff6ee7b7        # Bioluminescent seafoam (charging / healthy / proxy)
export WARM_PEARL=0xfff6d8ae        # Warm porcelain gold (weather / medium load)
export CORAL_ROSE=0xffff7b9c        # Soft coral rose (high load / muted / alert)
export SEP_COLOR=0x447cc4ff         # Delicate hairline divider

# Typography — Native PingFang SC + JetBrainsMono Nerd Font + App Icons
export FONT_ICON="JetBrainsMono Nerd Font"
export FONT_LABEL="PingFang SC"
export FONT_NUM="JetBrainsMono Nerd Font"
export FONT_APP="sketchybar-app-font"

# Instant Native-Feel Popup State & Helpers
export POPUP_STATE_FILE="/tmp/sketchybar_open_popup"
export ALL_POPUPS=(deepseek_logo front_app weather dynamic_island cpu_pct wifi tray.sogou tray.clash tray.wechat tray.qq tray.wecom tray.feishu tray.aerospace tray.orbstack bluetooth volume battery clock)

CHAT_APPS=(qq wecom feishu)
chat_app_info() {
    case "$1" in
        qq)     chat_title="QQ"; chat_bundle="com.tencent.qq" ;;
        wecom)  chat_title="企业微信"; chat_bundle="com.tencent.WeWorkMac" ;;
        feishu) chat_title="飞书"; chat_bundle="com.bytedance.macos.feishu" ;;
        *) return 1 ;;
    esac
}

# Helper: close all popups except optional $1 (instant, zero animation lag)
close_other_popups() {
    local keep="$1"
    local args=()
    for p in "${ALL_POPUPS[@]}"; do
        if [ "$p" != "$keep" ]; then
            args+=(--set "$p" popup.drawing=off)
        fi
    done
    if [ ${#args[@]} -gt 0 ]; then
        sketchybar "${args[@]}"
    fi
}

close_all_popups() {
    rm -f "$POPUP_STATE_FILE"
    local args=()
    for p in "${ALL_POPUPS[@]}"; do
        args+=(--set "$p" popup.drawing=off)
    done
    sketchybar "${args[@]}"
}

# Zero-lag popup toggle:
#   - Click same icon while open -> closes immediately (returns 1)
#   - Click while closed         -> closes any other open popup & opens immediately in 1 call (returns 0)
toggle_popup_fast() {
    local item="$1"
    local cur=""
    [ -f "$POPUP_STATE_FILE" ] && cur=$(cat "$POPUP_STATE_FILE" 2>/dev/null || true)

    if [ "$cur" = "$item" ]; then
        rm -f "$POPUP_STATE_FILE"
        sketchybar --set "$item" popup.drawing=off
        return 1
    fi

    local args=()
    if [ -n "$cur" ] && [ "$cur" != "$item" ]; then
        args+=(--set "$cur" popup.drawing=off)
    else
        for p in "${ALL_POPUPS[@]}"; do
            [ "$p" != "$item" ] && args+=(--set "$p" popup.drawing=off)
        done
    fi
    args+=(--set "$item" popup.drawing=on)
    printf '%s' "$item" > "$POPUP_STATE_FILE"
    sketchybar "${args[@]}"
    return 0
}
