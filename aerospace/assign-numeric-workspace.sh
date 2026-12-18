#!/bin/sh

# Assign unclassified apps to numeric workspaces 1-9. Windows from the same
# application stay together. If every numeric workspace is occupied, use the
# workspace with the fewest windows (ties go to the lower workspace number).

set -eu

aerospace_bin="${AEROSPACE_BIN:-aerospace}"
window_id="${AEROSPACE_WINDOW_ID:-}"

[ -n "$window_id" ] || exit 0

windows="$($aerospace_bin list-windows --all --format '%{window-id}%{tab}%{app-bundle-id}%{tab}%{app-name}%{tab}%{workspace}')"

app_key="$(
    printf '%s\n' "$windows" | awk -F '\t' -v id="$window_id" '
        $1 == id {
            print ($2 != "" ? "id:" $2 : "name:" $3)
            exit
        }
    '
)"

[ -n "$app_key" ] || exit 0

target_workspace="$(
    printf '%s\n' "$windows" | awk -F '\t' -v id="$window_id" -v app="$app_key" '
        $1 != id && $4 ~ /^[1-9]$/ {
            key = ($2 != "" ? "id:" $2 : "name:" $3)
            if (key == app) {
                print $4
                exit
            }
        }
    '
)"

if [ -z "$target_workspace" ]; then
    target_workspace="$(
        printf '%s\n' "$windows" | awk -F '\t' '
            BEGIN {
                for (i = 1; i <= 9; i++) {
                    count[i] = 0
                }
            }
            $4 ~ /^[1-9]$/ {
                count[$4]++
            }
            END {
                target = 1
                for (i = 1; i <= 9; i++) {
                    if (count[i] == 0) {
                        print i
                        exit
                    }
                    if (count[i] < count[target]) {
                        target = i
                    }
                }
                print target
            }
        '
    )"
fi

exec "$aerospace_bin" move-node-to-workspace --window-id "$window_id" "$target_workspace"
