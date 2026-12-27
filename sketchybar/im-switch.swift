import Carbon
import CoreGraphics
import Foundation

// =============================================================================
// im-switch — Lightweight macOS Input Source & Squirrel (Rime) Mode CLI
// Usage:
//   im-switch get          -> Prints "<id>|<localizedName>" of current source
//   im-switch set <id>     -> Switches to input source matching <id>
//   im-switch toggle       -> Toggles between Squirrel and ABC (or fallback)
//   im-switch rime-en      -> Sends F19 to Squirrel (forces Squirrel ASCII/EN, never touches macOS ABC)
//   im-switch rime-toggle  -> Sends F18 to Squirrel (toggles Squirrel CN <-> EN)
// =============================================================================

func propString(_ src: TISInputSource, _ key: CFString) -> String {
    guard let raw = TISGetInputSourceProperty(src, key) else { return "" }
    return Unmanaged<CFString>.fromOpaque(raw).takeUnretainedValue() as String
}

func selectableSources() -> [TISInputSource] {
    let filter = [kTISPropertyInputSourceIsSelectCapable: true] as CFDictionary
    guard let raw = TISCreateInputSourceList(filter, false)?.takeRetainedValue() as? [TISInputSource] else {
        return []
    }
    return raw
}

func currentSource() -> (id: String, name: String) {
    let src = TISCopyCurrentKeyboardInputSource().takeRetainedValue()
    return (
        propString(src, kTISPropertyInputSourceID),
        propString(src, kTISPropertyLocalizedName)
    )
}

func selectSource(id targetId: String) -> Bool {
    for src in selectableSources() {
        let sid = propString(src, kTISPropertyInputSourceID)
        if sid == targetId || sid.hasSuffix(targetId) {
            return TISSelectInputSource(src) == noErr
        }
    }
    return false
}

func postVirtualKey(_ keycode: CGKeyCode) {
    guard let down = CGEvent(keyboardEventSource: nil, virtualKey: keycode, keyDown: true),
          let up = CGEvent(keyboardEventSource: nil, virtualKey: keycode, keyDown: false) else {
        return
    }
    down.flags = []
    up.flags = []
    down.post(tap: .cgSessionEventTap)
    usleep(8_000)
    up.post(tap: .cgSessionEventTap)
}

let args = CommandLine.arguments
let cmd = args.count >= 2 ? args[1] : "get"

switch cmd {
case "get":
    let cur = currentSource()
    print("\(cur.id)|\(cur.name)")
case "set":
    guard args.count >= 3 else {
        fputs("Usage: im-switch set <input-source-id>\n", stderr)
        exit(1)
    }
    exit(selectSource(id: args[2]) ? 0 : 1)
case "rime-en":
    let cur = currentSource()
    if cur.id.lowercased().contains("squirrel") || cur.id.lowercased().contains("rime") {
        // F19 (kVK_F19 = 80) -> intercepted by ~/Library/Rime/lua/force_ascii.lua
        postVirtualKey(80)
    }
case "rime-toggle":
    let cur = currentSource()
    if cur.id.lowercased().contains("squirrel") || cur.id.lowercased().contains("rime") {
        // F18 (kVK_F18 = 79) -> intercepted by ~/Library/Rime/lua/force_ascii.lua
        postVirtualKey(79)
    } else if !selectSource(id: "im.rime.inputmethod.Squirrel.Hans") {
        _ = selectSource(id: "im.rime.inputmethod.Squirrel")
    }
case "toggle":
    let cur = currentSource()
    if cur.id.lowercased().contains("squirrel") || cur.id.lowercased().contains("rime") {
        postVirtualKey(79)
    } else if !selectSource(id: "im.rime.inputmethod.Squirrel.Hans") {
        if cur.id.contains("ABC") || cur.id.hasSuffix(".US") {
            for src in selectableSources() {
                let sid = propString(src, kTISPropertyInputSourceID)
                if !sid.contains("ABC") && !sid.contains("CharacterPalette") && !sid.contains("PressAndHold") {
                    _ = TISSelectInputSource(src)
                    break
                }
            }
        } else {
            _ = selectSource(id: "com.apple.keylayout.ABC")
        }
    }
default:
    fputs("Usage: im-switch get | set <id> | toggle | rime-en | rime-toggle\n", stderr)
    exit(1)
}
