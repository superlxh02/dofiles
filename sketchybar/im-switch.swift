import AppKit
import ApplicationServices
import Carbon
import Foundation

// =============================================================================
// im-switch — Ultra-fast macOS Keyboard Input Source CLI for SketchyBar & Neovim
//
// Usage:
//   im-switch get          -> Prints "<id>|<localizedName>" of current source
//   im-switch set <id>     -> Switches to input source matching <id>
//   im-switch toggle       -> Toggles between ABC and Sogou Pinyin (or first non-ABC)
//   im-switch prefs        -> Opens real Sogou Preferences window via macOS TextInputMenuAgent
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

func openSogouPreferences() -> Bool {
    // Ensure Sogou input method is selected so macOS TextInputMenuAgent exposes its "偏好设置" item
    let prev = currentSource().id
    if !prev.lowercased().contains("sogou") {
        _ = selectSource(id: "com.sogou.inputmethod.sogou.pinyin")
        usleep(120_000)
    }

    guard let agent = NSWorkspace.shared.runningApplications.first(where: { $0.bundleIdentifier == "com.apple.TextInputMenuAgent" }) else {
        return false
    }
    let ax = AXUIElementCreateApplication(agent.processIdentifier)
    var mb: AnyObject?
    guard AXUIElementCopyAttributeValue(ax, kAXExtrasMenuBarAttribute as CFString, &mb) == .success,
          let el = mb else { return false }
    var ch: AnyObject?
    guard AXUIElementCopyAttributeValue(el as! AXUIElement, kAXChildrenAttribute as CFString, &ch) == .success,
          let items = ch as? [AXUIElement], let icon = items.first else { return false }

    AXUIElementPerformAction(icon, kAXPressAction as CFString)
    usleep(180_000)

    var pressed = false
    var sub: AnyObject?
    if AXUIElementCopyAttributeValue(icon, kAXChildrenAttribute as CFString, &sub) == .success,
       let subs = sub as? [AXUIElement], let menu = subs.first {
        var mch: AnyObject?
        if AXUIElementCopyAttributeValue(menu, kAXChildrenAttribute as CFString, &mch) == .success,
           let mis = mch as? [AXUIElement] {
            for mi in mis {
                var t: AnyObject?
                AXUIElementCopyAttributeValue(mi, kAXTitleAttribute as CFString, &t)
                let title = t as? String ?? ""
                if (title == "偏好设置" || title == "偏好设置…" || (title.contains("偏好设置") && !title.contains("键盘") && !title.contains("系统"))) {
                    AXUIElementPerformAction(mi, kAXPressAction as CFString)
                    pressed = true
                    break
                }
            }
        }
        if !pressed {
            AXUIElementPerformAction(menu, kAXCancelAction as CFString)
        }
    }
    return pressed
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
case "prefs":
    exit(openSogouPreferences() ? 0 : 1)
default:
    fputs("Usage: im-switch get | set <id> | toggle | prefs\n", stderr)
    exit(1)
}
