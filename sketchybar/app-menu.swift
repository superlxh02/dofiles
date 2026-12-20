import AppKit
import ApplicationServices
import Foundation

// =============================================================================
// app-menu — Pure Headless macOS Accessibility Menu Bridge for SketchyBar
// (Zero native NSMenu UI — powers 100% DeepSeek Abyss frosted-glass drill-down)
//
// Usage:
//   app-menu running                   -> Running application bundle IDs
//   app-menu hide|quit <bundle>        -> Act on a running app without launching it
//   app-menu list                      -> Frontmost app PID + top-level menus
//   app-menu children <pid> <path>     -> Submenu items at dot path (e.g. "2" or "5.7")
//   app-menu press <pid> <path>        -> Perform AXPress on target menu item
// =============================================================================

func axAttr(_ elem: AXUIElement, _ attr: String) -> AnyObject? {
    var ref: AnyObject?
    guard AXUIElementCopyAttributeValue(elem, attr as CFString, &ref) == .success else { return nil }
    return ref
}

func axString(_ elem: AXUIElement, _ attr: String) -> String? {
    return axAttr(elem, attr) as? String
}

func axBool(_ elem: AXUIElement, _ attr: String, default def: Bool = true) -> Bool {
    if let b = axAttr(elem, attr) as? Bool { return b }
    if let n = axAttr(elem, attr) as? NSNumber { return n.boolValue }
    return def
}

func axInt(_ elem: AXUIElement, _ attr: String) -> Int? {
    if let n = axAttr(elem, attr) as? NSNumber { return n.intValue }
    return nil
}

func sanitizeField(_ s: String) -> String {
    return s
        .replacingOccurrences(of: "|", with: "｜")
        .replacingOccurrences(of: "\t", with: " ")
        .replacingOccurrences(of: "\r", with: " ")
        .replacingOccurrences(of: "\n", with: " ")
        .trimmingCharacters(in: .whitespacesAndNewlines)
}

func formatShortcut(cmdChar: String, modOpt: Int?) -> String {
    let ch = cmdChar.trimmingCharacters(in: .whitespacesAndNewlines)
    if ch.isEmpty || ch.count > 2 { return "" }
    let mod = modOpt ?? 0
    var out = ""
    if (mod & 16) != 0 { out += "🌐" }
    if (mod & 4) != 0  { out += "⌃" }
    if (mod & 2) != 0  { out += "⌥" }
    if (mod & 1) != 0  { out += "⇧" }
    if (mod & 8) == 0  { out += "⌘" }
    out += ch.uppercased()
    return out
}

func getMenuBarItems(for pid: pid_t) -> [AXUIElement] {
    let axApp = AXUIElementCreateApplication(pid)
    guard let mbObj = axAttr(axApp, kAXMenuBarAttribute),
          let children = axAttr(mbObj as! AXUIElement, kAXChildrenAttribute) as? [AXUIElement] else {
        return []
    }
    return children
}

// Resolve an AXMenuItem / AXMenuBarItem at dot-separated path (e.g. "5" or "5.7" or "5.7.1")
func resolveElement(pid: pid_t, path: String) -> AXUIElement? {
    let parts = path.split(separator: ".").compactMap { Int($0) }
    guard !parts.isEmpty else { return nil }

    let topItems = getMenuBarItems(for: pid)
    guard parts[0] >= 0 && parts[0] < topItems.count else { return nil }
    var current = topItems[parts[0]]

    for idx in parts.dropFirst() {
        guard let subContainers = axAttr(current, kAXChildrenAttribute) as? [AXUIElement],
              let axMenu = subContainers.first,
              let menuItems = axAttr(axMenu, kAXChildrenAttribute) as? [AXUIElement],
              idx >= 0 && idx < menuItems.count else {
            return nil
        }
        current = menuItems[idx]
    }
    return current
}

func hasNonEmptySubmenu(_ item: AXUIElement) -> Bool {
    guard let subContainers = axAttr(item, kAXChildrenAttribute) as? [AXUIElement],
          let axMenu = subContainers.first else {
        return false
    }
    let role = axString(axMenu, kAXRoleAttribute) ?? ""
    if role != kAXMenuRole { return false }
    if let children = axAttr(axMenu, kAXChildrenAttribute) as? [AXUIElement] {
        return !children.isEmpty
    }
    return true
}

func listFrontmostMenus() {
    guard let app = NSWorkspace.shared.frontmostApplication else { return }
    let pid = app.processIdentifier
    let appName = sanitizeField(app.localizedName ?? "")
    let items = getMenuBarItems(for: pid)
    print("PID|\(pid)|\(appName)")
    if items.count <= 1 { return }
    for idx in 1..<items.count {
        let title = sanitizeField(axString(items[idx], kAXTitleAttribute) ?? "")
        if title.isEmpty { continue }
        print("\(idx)|\(title)")
    }
}

func listChildren(pid: pid_t, path: String) {
    guard let node = resolveElement(pid: pid, path: path),
          let subContainers = axAttr(node, kAXChildrenAttribute) as? [AXUIElement],
          let axMenu = subContainers.first,
          let menuItems = axAttr(axMenu, kAXChildrenAttribute) as? [AXUIElement] else {
        return
    }

    for (idx, item) in menuItems.enumerated() {
        let title = sanitizeField(axString(item, kAXTitleAttribute) ?? "")
        if title.isEmpty { continue } // skip separator lines

        let enabled = axBool(item, kAXEnabledAttribute, default: true) ? "1" : "0"
        let hasSub = hasNonEmptySubmenu(item) ? "1" : "0"
        let mark = sanitizeField(axString(item, kAXMenuItemMarkCharAttribute) ?? "")
        let checked = mark.isEmpty ? "0" : "1"
        let cmdChar = axString(item, kAXMenuItemCmdCharAttribute) ?? ""
        let cmdMod = axInt(item, kAXMenuItemCmdModifiersAttribute)
        let shortcut = (hasSub == "1") ? "" : formatShortcut(cmdChar: cmdChar, modOpt: cmdMod)

        let childPath = "\(path).\(idx)"
        print("\(childPath)|\(title)|\(shortcut)|\(enabled)|\(hasSub)|\(checked)")
    }
}

func pressItem(pid: pid_t, path: String) {
    guard let elem = resolveElement(pid: pid, path: path) else { return }
    if let targetApp = NSRunningApplication(processIdentifier: pid), !targetApp.isActive {
        targetApp.activate(options: [])
        usleep(30_000)
    }
    AXUIElementPerformAction(elem, kAXPressAction as CFString)
}

// Entrypoint
let args = CommandLine.arguments
if args.count == 2 && args[1] == "running" {
    for app in NSWorkspace.shared.runningApplications {
        if let id = app.bundleIdentifier, !app.isTerminated { print(id) }
    }
} else if args.count == 3 && ["hide", "quit"].contains(args[1]) {
    for app in NSRunningApplication.runningApplications(withBundleIdentifier: args[2]) {
        if args[1] == "hide" { app.hide() } else { app.terminate() }
    }
} else if args.count >= 2 && args[1] == "list" {
    listFrontmostMenus()
} else if args.count >= 4 && args[1] == "children",
          let pid = pid_t(args[2]) {
    listChildren(pid: pid, path: args[3])
} else if args.count >= 4 && args[1] == "press",
          let pid = pid_t(args[2]) {
    pressItem(pid: pid, path: args[3])
} else {
    fputs("Usage: app-menu running | hide <bundle> | quit <bundle> | list | children <pid> <path> | press <pid> <path>\n", stderr)
    exit(1)
}
