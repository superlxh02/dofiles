import Carbon
import CoreGraphics
import Foundation

// =============================================================================
// im-switch — Lightweight macOS Input Source & Squirrel (Rime) Mode CLI
// Usage:
//   im-switch get          -> Prints "<id>|<localizedName>" of current source
//   im-switch set <id>     -> Switches to input source matching <id>
//   im-switch toggle       -> Toggles Squirrel CN <-> EN (via harmless Shift_L tap)
//   im-switch rime-en      -> If Squirrel is currently in CN mode (/tmp/rime_ascii_mode == "0"),
//                             taps Shift_L once to switch Squirrel into internal English mode
//                             (never switches to macOS ABC, never sends printable/F-keys).
//   im-switch rime-toggle  -> Toggles Squirrel CN <-> EN via Shift_L flagsChanged tap.
// =============================================================================

let rimeStatePath = "/tmp/rime_ascii_mode"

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

func isSquirrelActive(_ id: String) -> Bool {
    let low = id.lowercased()
    return low.contains("squirrel") || low.contains("rime")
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

func readRimeAsciiState() -> String {
    guard let raw = try? String(contentsOfFile: rimeStatePath, encoding: .utf8) else { return "" }
    return raw.trimmingCharacters(in: .whitespacesAndNewlines)
}

// Solo Left-Shift flagsChanged tap: cleanly toggles Squirrel's ascii_composer without
// emitting any character or terminal escape sequence (safe in Kitty/Neovim/prompts).
func postShiftTap() {
    guard let down = CGEvent(keyboardEventSource: nil, virtualKey: 56, keyDown: true),
          let up = CGEvent(keyboardEventSource: nil, virtualKey: 56, keyDown: false) else {
        return
    }
    down.type = .flagsChanged
    down.flags = .maskShift
    up.type = .flagsChanged
    up.flags = []
    down.post(tap: .cgSessionEventTap)
    usleep(12_000)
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
    if isSquirrelActive(cur.id) && readRimeAsciiState() == "0" {
        postShiftTap()
    }
case "rime-toggle":
    let cur = currentSource()
    if isSquirrelActive(cur.id) {
        postShiftTap()
    } else if !selectSource(id: "im.rime.inputmethod.Squirrel.Hans") {
        _ = selectSource(id: "im.rime.inputmethod.Squirrel")
    }
case "toggle":
    let cur = currentSource()
    if isSquirrelActive(cur.id) {
        postShiftTap()
    } else if !selectSource(id: "im.rime.inputmethod.Squirrel.Hans") {
        _ = selectSource(id: "im.rime.inputmethod.Squirrel")
    }
default:
    fputs("Usage: im-switch get | set <id> | toggle | rime-en | rime-toggle\n", stderr)
    exit(1)
}
