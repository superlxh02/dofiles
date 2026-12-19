#!/usr/bin/env bash
# =============================================================================
# Clash Verge Rev (Mihomo) — Smart App-Aware Auto-Switcher
#
# Rules:
#   1. No AI apps (normal)        -> mode=rule, tun=false, 🚀 智能总出口 = ⚡ 魔戒·港日新最快
#   2. Only Antigravity           -> mode=rule, tun=true,  🚀 智能总出口 = ⚡ 红杏·韩新最快
#   3. Only ChatGPT / Codex       -> mode=rule, tun=true,  🚀 智能总出口 = ⚡ 魔戒·日新GPT最快
#   4. Both Antigravity & GPT     -> mode=rule, tun=true,  🚀 智能总出口 = ⚡ 红杏·韩新最快
#
# Communicates directly with Mihomo via /tmp/verge/verge-mihomo.sock.
# =============================================================================

set -u

SOCK="/tmp/verge/verge-mihomo.sock"
PAUSE_FILE="/tmp/clash_smart_paused"
STATE_FILE="/tmp/clash_smart_last_state"

SMART_MAIN="🚀 智能总出口"
GROUP_MOJIE_ALL="⚡ 魔戒·港日新最快"
GROUP_MOJIE_GPT="⚡ 魔戒·日新GPT最快"
GROUP_HONGXING_AI="⚡ 红杏·韩新最快"

mihomo_get() {
    local endpoint="$1"
    [ -S "$SOCK" ] || return 1
    curl -fsS --max-time 0.8 --unix-socket "$SOCK" "http://localhost${endpoint}" 2>/dev/null
}

mihomo_patch() {
    local endpoint="$1"
    local body="$2"
    [ -S "$SOCK" ] || return 1
    curl -fsS --max-time 0.8 --unix-socket "$SOCK" -X PATCH -H "Content-Type: application/json" -d "$body" "http://localhost${endpoint}" >/dev/null 2>&1
}

mihomo_put() {
    local endpoint="$1"
    local body="$2"
    [ -S "$SOCK" ] || return 1
    curl -fsS --max-time 0.8 --unix-socket "$SOCK" -X PUT -H "Content-Type: application/json" -d "$body" "http://localhost${endpoint}" >/dev/null 2>&1
}

urlencode() {
    python3 -c 'import urllib.parse, sys; print(urllib.parse.quote(sys.argv[1], safe=""))' "$1" 2>/dev/null
}

select_group() {
    local group="$1"
    local target="$2"
    local enc
    enc=$(urlencode "$group")
    [ -n "$enc" ] && mihomo_put "/proxies/${enc}" "{\"name\":\"${target}\"}"
}

detect_scene() {
    local hint="${1:-}"
    local has_ag=0 has_gpt=0

    [ "$hint" = "ag" ] && has_ag=1
    [ "$hint" = "gpt" ] && has_gpt=1

    # Single-pass LC_ALL=C process scan:
    # - Avoids macOS pgrep ancestor-exclusion quirk and ps comm UTF-8 truncation
    # - Excludes Codex's permanent background launchd daemons (app-server-daemon / --managed-daemon)
    local flags
    flags=$(LC_ALL=C ps -axo tty=,args= 2>/dev/null | LC_ALL=C awk '
        BEGIN { ag = 0; gpt = 0 }
        {
            tty = $1
            line = $0
            sub(/^[[:space:]]*[^[:space:]]+[[:space:]]+/, "", line)
            cmd = $2

            # Ignore permanent background Codex app-server daemons & language servers
            if (line ~ /app-server-daemon|--managed-daemon|pid-update-loop|[[:space:]]app-server([[:space:]]|$)/) {
                next
            }

            # 1. Antigravity GUI (main app binary) or interactive Antigravity CLI (agy / antigravity)
            if (line ~ /^\/Applications\/Antigravity\.app\/Contents\/MacOS\/Antigravity([[:space:]]|$)/) {
                ag = 1
            } else if (tty != "??" && (cmd ~ /(^|\/)(agy|antigravity)$/ || line ~ /^\/Users\/[^[:space:]]+\/\.local\/bin\/agy([[:space:]]|$)/)) {
                ag = 1
            }

            # 2. ChatGPT / Codex GUI (main app binary) or interactive Codex CLI in terminal
            if (line ~ /^\/Applications\/(ChatGPT|Codex)\.app\/Contents\/MacOS\/(ChatGPT|Codex)([[:space:]]|$)/) {
                gpt = 1
            } else if (tty != "??" && (cmd ~ /(^|\/)codex$/ || (cmd ~ /(^|\/)node$/ && line ~ /node_modules\/@openai\/codex\/bin\/codex\.js/))) {
                gpt = 1
            }
        }
        END { printf "%d %d\n", ag, gpt }
    ')

    local scan_ag=0 scan_gpt=0
    read -r scan_ag scan_gpt <<< "$flags"
    [ "${scan_ag:-0}" -eq 1 ] && has_ag=1
    [ "${scan_gpt:-0}" -eq 1 ] && has_gpt=1

    if [ "$has_ag" -eq 1 ] && [ "$has_gpt" -eq 1 ]; then
        echo "both|true|${GROUP_HONGXING_AI}|双AI(反重力+GPT)"
    elif [ "$has_ag" -eq 1 ]; then
        echo "ag|true|${GROUP_HONGXING_AI}|仅反重力"
    elif [ "$has_gpt" -eq 1 ]; then
        echo "gpt|true|${GROUP_MOJIE_GPT}|仅GPT"
    else
        echo "normal|false|${GROUP_MOJIE_ALL}|普通模式"
    fi
}

apply_smart() {
    local force="${1:-0}"
    local hint="${2:-}"
    [ -S "$SOCK" ] || return 0
    [ -f "$PAUSE_FILE" ] && return 0

    local info scene want_tun want_group scene_cn
    info=$(detect_scene "$hint")
    IFS='|' read -r scene want_tun want_group scene_cn <<<"$info"

    local proxies_json
    proxies_json=$(mihomo_get "/proxies") || return 0
    local has_smart=0
    if printf '%s' "$proxies_json" | jq -e --arg g "$SMART_MAIN" '.proxies[$g] != null' >/dev/null 2>&1; then
        has_smart=1
    fi

    local cfg_json cur_tun cur_mode cur_main
    cfg_json=$(mihomo_get "/configs") || return 0
    cur_tun=$(printf '%s' "$cfg_json" | jq -r '.tun.enable // false')
    cur_mode=$(printf '%s' "$cfg_json" | jq -r '.mode // "rule"')
    cur_main=""
    if [ "$has_smart" -eq 1 ]; then
        cur_main=$(printf '%s' "$proxies_json" | jq -r --arg g "$SMART_MAIN" '.proxies[$g].now // empty')
    fi

    local sig="${scene}|${want_tun}|${want_group}|${has_smart}"
    local prev_sig=""
    [ -f "$STATE_FILE" ] && prev_sig=$(cat "$STATE_FILE" 2>/dev/null || true)

    # Respect manual node override while the AI scene & TUN state haven't changed!
    if [ "$force" -eq 0 ] && [ "$sig" = "$prev_sig" ] && [ "$cur_tun" = "$want_tun" ] && [ "$cur_mode" = "rule" ]; then
        return 0
    fi

    # 1. Ensure rule mode and desired TUN state
    if [ "$cur_mode" != "rule" ] || [ "$cur_tun" != "$want_tun" ]; then
        mihomo_patch "/configs" "{\"mode\":\"rule\",\"tun\":{\"enable\":${want_tun}}}"
    fi

    # 2. Switch 🚀 智能总出口 to desired fastest region group (and align subscription proxy groups)
    if [ "$has_smart" -eq 1 ]; then
        select_group "$SMART_MAIN" "$want_group"

        # Align existing top-level subscription proxy groups to follow 🚀 智能总出口
        local grp cur_sel
        for grp in "🌐 代理" "🤖 AI" "🔍 谷歌" "📹 油管" "✈️ 电报" "🎬 奈飞" "🐟 兜底" "节点选择" "ChatGPT" "Gemini" "谷歌服务" "Telegram" "Netflix"; do
            cur_sel=$(printf '%s' "$proxies_json" | jq -r --arg g "$grp" --arg m "$SMART_MAIN" 'if (.proxies[$g].all // [] | index($m)) != null then (.proxies[$g].now // "") else "" end')
            if [ -n "$cur_sel" ] && [ "$cur_sel" != "$SMART_MAIN" ]; then
                select_group "$grp" "$SMART_MAIN"
            fi
        done
    fi

    echo "$sig" > "$STATE_FILE"
}

print_status() {
    if [ -f "$PAUSE_FILE" ]; then
        echo "paused|智能分流：已暂停（点击开启）"
        return 0
    fi
    if [ ! -S "$SOCK" ]; then
        echo "offline|智能分流：Clash 未就绪"
        return 0
    fi

    local info scene want_tun want_group scene_cn
    info=$(detect_scene)
    IFS='|' read -r scene want_tun want_group scene_cn <<<"$info"

    local proxies_json
    proxies_json=$(mihomo_get "/proxies") || { echo "offline|智能分流：连接失败"; return 0; }

    if printf '%s' "$proxies_json" | jq -e --arg g "$SMART_MAIN" '.proxies[$g] != null' >/dev/null 2>&1; then
        # Follow nested group chain (select -> fallback -> url-test -> actual leaf node)
        local leaf_node
        leaf_node=$(printf '%s' "$proxies_json" | jq -r --arg g "$SMART_MAIN" '
            .proxies as $p |
            def resolve($k; $d):
              if $d <= 0 then $k
              elif ($p[$k].now // "") != "" then resolve($p[$k].now; $d - 1)
              else $k end;
            resolve($g; 5)
        ' 2>/dev/null || true)
        if [ -n "$leaf_node" ]; then
            echo "active|智能(${scene_cn})：${leaf_node}"
        else
            echo "active|智能(${scene_cn})：${want_group}"
        fi
    else
        echo "need_reload|智能(${scene_cn})：需在 Clash Verge 刷新配置"
    fi
}

case "${1:-apply}" in
    apply)
        apply_smart 0 ""
        ;;
    hint)
        apply_smart 0 "${2:-}"
        ;;
    force)
        rm -f "$STATE_FILE"
        apply_smart 1 ""
        ;;
    toggle)
        if [ -f "$PAUSE_FILE" ]; then
            rm -f "$PAUSE_FILE" "$STATE_FILE"
            apply_smart 1
        else
            touch "$PAUSE_FILE"
        fi
        ;;
    status)
        print_status
        ;;
    *)
        apply_smart 0
        ;;
esac
