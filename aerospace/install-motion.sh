#!/bin/bash
# Install a per-user background app so macOS can grant it a separate screen
# capture permission. Do not rebuild an identical ad-hoc signature on every sync.
set -eu
cd "$(dirname "$0")"
app="$HOME/Applications/Workspace Motion.app"
bundle=local.dofiles.workspace-motion
if [ -e "$app" ] && [ "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$app/Contents/Info.plist" 2>/dev/null)" != "$bundle" ]; then
    echo "已有同名应用，保留原应用" >&2
    exit 1
fi
bin="$app/Contents/MacOS/WorkspaceMotion"
if [ ! -x "$bin" ] || ! cmp -s workspace-motion.swift "$app/Contents/Resources/workspace-motion.swift"; then
    mkdir -p "$HOME/Applications"
    staging=$(mktemp -d "$HOME/Applications/.workspace-motion.XXXXXX")
    cleanup_motion_install() {
        if [ -d "$staging/old.app" ] && [ ! -e "$app" ]; then
            mv "$staging/old.app" "$app" || return 1
        fi
        rm -rf "$staging"
    }
    trap cleanup_motion_install EXIT
    dir="$staging/Workspace Motion.app/Contents"
    mkdir -p "$dir/MacOS" "$dir/Resources"
    swiftc -O workspace-motion.swift -o "$dir/MacOS/WorkspaceMotion"
    cp workspace-motion.swift "$dir/Resources/"
    cat > "$dir/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>$bundle</string>
<key>CFBundleExecutable</key><string>WorkspaceMotion</string>
<key>CFBundleName</key><string>Workspace Motion</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleVersion</key><string>1</string>
<key>CFBundleShortVersionString</key><string>1.0</string>
<key>LSUIElement</key><true/>
<key>NSHighResolutionCapable</key><true/>
<key>NSScreenCaptureUsageDescription</key><string>在本机短暂显示分屏缩放和工作区滑动动画。画面仅保留在内存中，不采集音频。</string>
</dict></plist>
EOF
    codesign --force --sign - "$staging/Workspace Motion.app"
    if [ -d "$app" ]; then
        pkill -x WorkspaceMotion 2>/dev/null || true
        mv "$app" "$staging/old.app"
    fi
    mv "$staging/Workspace Motion.app" "$app"
fi
if [ "${1:-}" = --request-access ]; then
    set -- --args --request-access
else
    set --
fi
# LaunchServices may still refer to the terminated instance during an upgrade.
open -g "$app" "$@" || { sleep 0.5; open -g "$app" "$@"; }
