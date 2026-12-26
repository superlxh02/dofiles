import Carbon
import Foundation

// =============================================================================
// im-switch — Ultra-fast macOS Keyboard Input Source CLI for SketchyBar & Neovim
//
// Usage:
//   im-switch get          -> Prints "<id>|<localizedName>" of current source
//   im-switch set <id>     -> Switches to input source matching <id>
//   im-switch toggle       -> Toggles between ABC and Sogou Pinyin (or first non-ABC)
// =============================================================================

func propString(_ src: TISInputSource, _ key: CFString) -> String {
    guard let raw = TISGetInputSourceProperty(src, key) else { return "" }
    return Unmanaged<CFString>.fromOpaque(raw).takeUnretainedValue() as String
}

func selectableSources() -> [TISInputSource] {
    let filter = [
        kTISPropertyInputSourceIsSelectCapable: true,
        kTISPropertyInputSourceCategory: kTISCategoryKeyboardInputSource!,
    ] as CFDictionary
    return (TISCreateInputSourceList(filter, false)?.takeRetainedValue() as? [TISInputSource]) ?? []
}

func currentSource() -> (id: String, name: String) {
    guard let cur = TISCopyCurrentKeyboardInputSource()?.takeRetainedValue() else {
        return ("", "")
    }
    return (propString(cur, kTISPropertyInputSourceID), propString(cur, kTISPropertyLocalizedName))
}

func selectSource(id targetId: String) -> Bool {
    for src in selectableSources() {
        let sid = propString(src, kTISPropertyInputSourceID)
        if sid == targetId || sid.hasPrefix(targetId) {
            return TISSelectInputSource(src) == noErr
        }
    }
    return false
}

let args = CommandLine.arguments
let cmd = args.count >= 2 ? args[1] : "get"

switch cmd {
case "get":
    let cur = currentSource()
    print("\(cur.id)|\(cur.name)")
case "set":
    guard args.count >= 3 else { exit(1) }
    exit(selectSource(id: args[2]) ? 0 : 1)
case "toggle":
    let cur = currentSource()
    if cur.id.contains("ABC") || cur.id.hasSuffix(".US") {
        // Switch to Sogou Pinyin (or first non-ABC source)
        if !selectSource(id: "com.sogou.inputmethod.sogou.pinyin") {
            for src in selectableSources() {
                let sid = propString(src, kTISPropertyInputSourceID)
                if !sid.contains("ABC") && !sid.hasSuffix(".US") {
                    _ = TISSelectInputSource(src)
                    break
                }
            }
        }
    } else {
        _ = selectSource(id: "com.apple.keylayout.ABC")
    }
default:
    fputs("Usage: im-switch get | set <id> | toggle\n", stderr)
    exit(1)
}
