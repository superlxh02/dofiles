#!/usr/bin/env bash
# Rebuild the main-display popup fix without replacing Homebrew's files.
set -euo pipefail

config_dir="$(cd "$(dirname "$0")" && pwd)"
version=2.24.1
sha256=802c689799ecec741f5bff1926c37f247fd6ad23524edfbccc9a0f817fd7238a
prefix="$(brew --prefix sketchybar)"
libexec="$HOME/.local/libexec/sketchybar"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

cd "$work"
cp "$prefix/sh.brew.sketchybar.plist" service.plist
/usr/libexec/PlistBuddy -c "Set :ProgramArguments:0 $libexec/sketchybar" service.plist
curl -fsSL --retry 2 "https://codeload.github.com/FelixKratz/SketchyBar/tar.gz/refs/tags/v$version" -o source.tar.gz
echo "$sha256  source.tar.gz" | shasum -a 256 -c -
tar -xzf source.tar.gz
(
    cd "SketchyBar-$version"
    patch -p1 < "$config_dir/main-popups.patch"
    case "$(uname -m)" in
        arm64)  /usr/bin/make -s -j4 arm64 ;;
        x86_64) /usr/bin/make -s -j4 x86 ;;
        *) exit 1 ;;
    esac
    codesign --force --sign - bin/sketchybar
    bin/sketchybar --version
    if ! cmp -s bin/sketchybar "$libexec/sketchybar"; then
        mkdir -p "$libexec"
        install -m 0755 bin/sketchybar "$libexec/sketchybar.new"
        mv -f "$libexec/sketchybar.new" "$libexec/sketchybar"
    fi
)

if brew services restart sketchybar --file="$work/service.plist"; then
    for ((i=0; i<30; i++)); do
        if "$libexec/sketchybar" --query bar 2>/dev/null | grep '"items"' >/dev/null; then
            exit 0
        fi
        sleep 0.2
    done
fi
echo "主屏弹窗版启动失败，正在恢复 Homebrew 原版。" >&2
brew services restart sketchybar
exit 1
