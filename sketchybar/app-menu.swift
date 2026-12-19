import AppKit
import ApplicationServices
import Foundation

// =============================================================================
// app-menu — Native macOS Application Menu Bar Bridge for SketchyBar
//
// Usage:
//   app-menu list                  -> Prints frontmost app PID + top-level menus
//   app-menu popup <pid> <index>   -> Pops up native dark NSMenu for that menu
//                                     and executes AXPress on the chosen item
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

func getMenuBarItems(for pid: pid_t) -> [AXUIElement] {
    let axApp = AXUIElementCreateApplication(pid)
    guard let mbObj = axAttr(axApp, kAXMenuBarAttribute),
          let children = axAttr(mbObj as! AXUIElement, kAXChildrenAttribute) as? [AXUIElement] else {
        return []
    }
    return children
}

func listFrontmostMenus() {
    guard let app = NSWorkspace.shared.frontmostApplication else { return }
    let pid = app.processIdentifier
    let appName = app.localizedName ?? ""
    let items = getMenuBarItems(for: pid)
    print("PID\t\(pid)\t\(appName)")
    if items.count <= 1 { return }
    for idx in 1..<items.count {
        let title = (axString(items[idx], kAXTitleAttribute) ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if title.isEmpty { continue }
        print("\(idx)\t\(title)")
    }
}

final class MenuBridge: NSObject, NSMenuDelegate {
    let targetPid: pid_t
    var itemElements: [Int: AXUIElement] = [:]
    var submenuRoots: [ObjectIdentifier: (elem: AXUIElement, depth: Int)] = [:]
    var populatedMenus: Set<ObjectIdentifier> = []
    var nextTag: Int = 1

    init(pid: pid_t) {
        self.targetPid = pid
        super.init()
    }

    func registerElement(_ elem: AXUIElement) -> Int {
        let tag = nextTag
        nextTag += 1
        itemElements[tag] = elem
        return tag
    }

    func modifierMask(from axMod: Int?) -> NSEvent.ModifierFlags {
        let mod = axMod ?? 0
        var flags: NSEvent.ModifierFlags = []
        if (mod & 8) == 0 { flags.insert(.command) }
        if (mod & 1) != 0 { flags.insert(.shift) }
        if (mod & 2) != 0 { flags.insert(.option) }
        if (mod & 4) != 0 { flags.insert(.control) }
        if (mod & 16) != 0 { flags.insert(.function) }
        return flags
    }

    func populate(nsMenu: NSMenu, from axMenu: AXUIElement, depth: Int) {
        let menuId = ObjectIdentifier(nsMenu)
        if populatedMenus.contains(menuId) { return }
        populatedMenus.insert(menuId)
        nsMenu.removeAllItems()
        nsMenu.autoenablesItems = false

        guard let children = axAttr(axMenu, kAXChildrenAttribute) as? [AXUIElement] else {
            return
        }

        var lastWasSeparator = true
        for child in children {
            let title = (axString(child, kAXTitleAttribute) ?? "")
                .trimmingCharacters(in: .newlines)

            // Separator item
            if title.isEmpty {
                if !lastWasSeparator {
                    nsMenu.addItem(NSMenuItem.separator())
                    lastWasSeparator = true
                }
                continue
            }

            lastWasSeparator = false
            let enabled = axBool(child, kAXEnabledAttribute, default: true)
            let cmdChar = axString(child, kAXMenuItemCmdCharAttribute) ?? ""
            let cmdMod = axInt(child, kAXMenuItemCmdModifiersAttribute)
            let mark = axString(child, kAXMenuItemMarkCharAttribute) ?? ""

            let mi = NSMenuItem(title: title, action: #selector(handleClick(_:)), keyEquivalent: "")
            mi.target = self
            mi.isEnabled = enabled
            mi.tag = registerElement(child)

            if !cmdChar.isEmpty && cmdChar.count == 1 {
                mi.keyEquivalent = cmdChar.lowercased()
                mi.keyEquivalentModifierMask = modifierMask(from: cmdMod)
            }

            if !mark.isEmpty {
                mi.state = .on
            }

            // Check if this menu item owns a nested AXMenu submenu
            if depth < 4,
               let subChildren = axAttr(child, kAXChildrenAttribute) as? [AXUIElement],
               let subAXMenu = subChildren.first {
                let role = axString(subAXMenu, kAXRoleAttribute) ?? ""
                if role == kAXMenuRole {
                    let subMenu = NSMenu(title: title)
                    subMenu.autoenablesItems = false
                    subMenu.delegate = self
                    submenuRoots[ObjectIdentifier(subMenu)] = (subAXMenu, depth + 1)
                    mi.submenu = subMenu
                    mi.action = nil
                }
            }

            nsMenu.addItem(mi)
        }

        // Remove trailing separator if any
        if let last = nsMenu.items.last, last.isSeparatorItem {
            nsMenu.removeItem(last)
        }

        if nsMenu.items.isEmpty {
            let empty = NSMenuItem(title: "（无可用菜单项）", action: nil, keyEquivalent: "")
            empty.isEnabled = false
            nsMenu.addItem(empty)
        }
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        let menuId = ObjectIdentifier(menu)
        if let info = submenuRoots[menuId] {
            populate(nsMenu: menu, from: info.elem, depth: info.depth)
        }
    }

    @objc func handleClick(_ sender: NSMenuItem) {
        guard let elem = itemElements[sender.tag] else { return }
        if let targetApp = NSRunningApplication(processIdentifier: targetPid), !targetApp.isActive {
            targetApp.activate(options: [])
            usleep(30_000)
        }
        AXUIElementPerformAction(elem, kAXPressAction as CFString)
    }
}

func popupMenu(pid: pid_t, index: Int) {
    let items = getMenuBarItems(for: pid)
    guard index >= 0 && index < items.count else { return }

    let topItem = items[index]
    guard let subChildren = axAttr(topItem, kAXChildrenAttribute) as? [AXUIElement],
          let axMenu = subChildren.first else {
        // Fallback: direct press if no submenu container
        AXUIElementPerformAction(topItem, kAXPressAction as CFString)
        return
    }

    let app = NSApplication.shared
    app.setActivationPolicy(.accessory)
    app.appearance = NSAppearance(named: .darkAqua)

    let bridge = MenuBridge(pid: pid)
    let rootMenu = NSMenu(title: axString(topItem, kAXTitleAttribute) ?? "")
    rootMenu.delegate = bridge
    bridge.populate(nsMenu: rootMenu, from: axMenu, depth: 0)

    // Pop up cleanly at current mouse location (just below SketchyBar if near top edge)
    var loc = NSEvent.mouseLocation
    if let screen = NSScreen.screens.first(where: { $0.frame.contains(loc) }) ?? NSScreen.main {
        let maxY = screen.frame.maxY - 50.0
        if loc.y > maxY {
            loc.y = maxY
        }
    }

    rootMenu.popUp(positioning: nil, at: loc, in: nil)
}

// Entrypoint
let args = CommandLine.arguments
if args.count >= 2 && args[1] == "list" {
    listFrontmostMenus()
} else if args.count >= 4 && args[1] == "popup",
          let pid = pid_t(args[2]),
          let idx = Int(args[3]) {
    popupMenu(pid: pid, index: idx)
} else {
    fputs("Usage: app-menu list | app-menu popup <pid> <index>\n", stderr)
    exit(1)
}
