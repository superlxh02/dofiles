import AppKit
import ApplicationServices
import CoreGraphics
import CoreServices
import Foundation

// =============================================================================
// menubar-guard — Main-Display HID Guard + Instant Popup Dismiss + Dynamic Island
//                 Native Notification Interceptor (macOS Sequoia)
//
// 1. HID-level top-edge clamp on primary display only (blocks native menu bar reveal;
//    hold Option ⌥ to reveal intentionally; secondary displays remain untouched).
// 2. Native macOS-style click-outside-to-dismiss for all SketchyBar popups.
// 3. Window ceiling clamp below SketchyBar on primary display only.
// 4. Native NotificationCenter AX observer: captures incoming system banners,
//    stores 30-minute notification history in /tmp/sketchybar_notifications.json,
//    animates a preview followed by a 7-second Dynamic Island capsule, and cleanly dismisses native banners.
// =============================================================================

let mouseClampMargin: CGFloat = 4.0
let externalBarCeiling: CGFloat = 48.0
let popupStatePath = "/tmp/sketchybar_open_popup"
let islandLastClickPath = "/tmp/sketchybar_island_last_click"
let notifStorePath = "/tmp/sketchybar_notifications.json"
let notifBannerPath = "/tmp/sketchybar_notif_banner.json"
let sketchybarBin = "/opt/homebrew/bin/sketchybar"
let aerospaceBin = "/opt/homebrew/bin/aerospace"
let dynamicIslandScript = "\(NSHomeDirectory())/.config/sketchybar/plugins/dynamic_island.sh"
let aeroSyncQueue = DispatchQueue(label: "menubar-guard.aerospace-sync")
let ignoredActivateBundles: Set<String> = [
    "com.apple.finder", "com.apple.dock", "com.apple.systemuiserver",
    "com.apple.controlcenter", "com.apple.notificationcenterui", "com.apple.loginwindow",
    "bobko.aerospace", "com.vicinae.vicinae", "com.raycast.macos", "org.felixkratz.sketchybar"
]

let allPopups = [
    "deepseek_logo", "front_app", "weather", "dynamic_island",
    "cpu_pct", "wifi", "tray.clash", "tray.wechat", "tray.qq", "tray.wecom", "tray.feishu",
    "tray.aerospace", "tray.orbstack", "bluetooth", "volume",
    "battery", "clock"
]

var globalTap: CFMachPort?
var lastDragClampTime: TimeInterval = 0
var lastWorkspaceSyncTime: TimeInterval = 0

// Notification tracking state
struct NotifItem: Codable {
    var id: String
    var ts: Double
    var timeStr: String
    var app: String
    var title: String
    var body: String
    var bundleID: String?
    var showAt: Double?
    var expiresAt: Double?
}

var ncObserver: AXObserver?
var ncObservedPid: pid_t = 0
var recentNotifHashes: [String: Double] = [:]

let ignoredButtonLabels: Set<String> = [
    "关闭", "清除", "全部清除", "选项", "回复", "打开", "显示", "更多", "忽略", "稍后提醒", "现在",
    "Close", "Clear", "Clear All", "Options", "Reply", "Open", "Show", "More", "Dismiss", "Snooze", "now",
    "Notification Center", "通知中心", "通知", "Notifications"
]

// Eliminate macOS's default 250ms input suppression after CGWarpMouseCursorPosition
if let src = CGEventSource(stateID: .combinedSessionState) {
    src.localEventsSuppressionInterval = 0.0
}

func logMsg(_ msg: String) {
    let line = "\(Date()): \(msg)\n"
    if let data = line.data(using: .utf8) {
        let url = URL(fileURLWithPath: "/tmp/menubar-guard.log")
        if FileManager.default.fileExists(atPath: url.path),
           let fh = try? FileHandle(forWritingTo: url) {
            fh.seekToEndOfFile()
            fh.write(data)
            try? fh.close()
        } else {
            try? data.write(to: url)
        }
    }
}

func isSketchyBarRunning() -> Bool {
    let task = Process()
    task.launchPath = "/usr/bin/pgrep"
    task.arguments = ["-x", "sketchybar"]
    task.standardOutput = Pipe()
    task.standardError = Pipe()
    do {
        try task.run()
        task.waitUntilExit()
        return task.terminationStatus == 0
    } catch {
        return true
    }
}

func mainDisplayInfoCG() -> (frame: CGRect, isBuiltin: Bool) {
    let mainID = CGMainDisplayID()
    let bounds = CGDisplayBounds(mainID)
    let isBuiltin = CGDisplayIsBuiltin(mainID) != 0
    return (bounds, isBuiltin)
}

func isPointInsideDynamicIsland(_ pt: CGPoint) -> Bool {
    let main = mainDisplayInfoCG().frame
    // Center island lives on the top bar of the main display near horizontal center
    guard pt.y >= main.minY && pt.y <= main.minY + 52.0 && abs(pt.x - main.midX) <= 420.0 else {
        return false
    }
    guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else {
        return false
    }
    for win in list {
        guard let owner = win[kCGWindowOwnerName as String] as? String,
              owner.caseInsensitiveCompare("sketchybar") == .orderedSame,
              let layer = win[kCGWindowLayer as String] as? Int,
              layer == 25,
              let boundsDict = win[kCGWindowBounds as String] as? [String: Any],
              let rect = CGRect(dictionaryRepresentation: boundsDict as CFDictionary) else {
            continue
        }
        // Exclude the full-width 2560px bar background window; match only the centered island pill window
        if rect.width >= 30 && rect.width <= 700 && abs(rect.midX - main.midX) <= 380 && rect.contains(pt) {
            return true
        }
    }
    return false
}

func readFileTrimmed(_ path: String) -> String {
    return (try? String(contentsOfFile: path, encoding: .utf8))?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
}

func isPointInsideSketchyBar(_ pt: CGPoint) -> Bool {
    guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else {
        return false
    }
    for win in list {
        guard let owner = win[kCGWindowOwnerName as String] as? String,
              owner.caseInsensitiveCompare("sketchybar") == .orderedSame,
              let boundsDict = win[kCGWindowBounds as String] as? [String: Any],
              let rect = CGRect(dictionaryRepresentation: boundsDict as CFDictionary) else {
            continue
        }
        if rect.width <= 2 || rect.height <= 2 { continue }
        if rect.insetBy(dx: -4, dy: -4).contains(pt) {
            return true
        }
    }
    return false
}

func getDockPid() -> pid_t? {
    return NSWorkspace.shared.runningApplications.first(where: { $0.bundleIdentifier == "com.apple.dock" })?.processIdentifier
}

func isPointInsideDockBar(_ pt: CGPoint) -> Bool {
    guard let dockPid = getDockPid(),
          let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] else {
        return false
    }
    for win in list {
        guard let pid = win[kCGWindowOwnerPID as String] as? pid_t,
              pid == dockPid,
              let layer = win[kCGWindowLayer as String] as? Int,
              layer >= 0 && layer <= 30,
              let boundsDict = win[kCGWindowBounds as String] as? [String: Any],
              let rect = CGRect(dictionaryRepresentation: boundsDict as CFDictionary) else {
            continue
        }
        if rect.insetBy(dx: -6, dy: -6).contains(pt) {
            return true
        }
    }
    return false
}

// Inspect the exact Dock app icon under the click point via Accessibility (works in any macOS language!)
func dockClickedBundleId(at pt: CGPoint) -> String? {
    guard let dockPid = getDockPid() else { return nil }
    let axDock = AXUIElementCreateApplication(dockPid)
    var hitElem: AXUIElement?
    guard AXUIElementCopyElementAtPosition(axDock, Float(pt.x), Float(pt.y), &hitElem) == .success,
          var cur = hitElem else {
        return nil
    }
    for _ in 0..<4 {
        var urlRef: AnyObject?
        if AXUIElementCopyAttributeValue(cur, kAXURLAttribute as CFString, &urlRef) == .success,
           let url = urlRef as? URL,
           let bid = Bundle(url: url)?.bundleIdentifier {
            return bid
        }
        var parentRef: AnyObject?
        if AXUIElementCopyAttributeValue(cur, kAXParentAttribute as CFString, &parentRef) == .success,
           let p = parentRef {
            cur = (p as! AXUIElement)
        } else {
            break
        }
    }
    return nil
}

func runToolCapture(_ path: String, _ args: [String]) -> String? {
    guard FileManager.default.isExecutableFile(atPath: path) else { return nil }
    let task = Process()
    task.launchPath = path
    task.arguments = args
    let outPipe = Pipe()
    task.standardOutput = outPipe
    task.standardError = Pipe()
    do {
        try task.run()
        let data = outPipe.fileHandleForReading.readDataToEndOfFile()
        task.waitUntilExit()
        guard task.terminationStatus == 0 else { return nil }
        return String(data: data, encoding: .utf8)
    } catch {
        return nil
    }
}

func syncActivatedAppWorkspace(targetBundleId: String?, requireFrontmost: Bool = true) {
    aeroSyncQueue.async {
        let frontBid = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
        let bid: String
        if let explicit = targetBundleId, !explicit.isEmpty {
            if requireFrontmost && frontBid != explicit { return }
            bid = explicit
        } else if let fb = frontBid, !fb.isEmpty {
            bid = fb
        } else {
            return
        }
        if ignoredActivateBundles.contains(bid) { return }

        guard let focusedOut = runToolCapture(aerospaceBin, ["list-workspaces", "--focused"]),
              let focusedWS = focusedOut.split(separator: "\n").first.map({ String($0).trimmingCharacters(in: .whitespacesAndNewlines) }),
              !focusedWS.isEmpty else {
            return
        }
        guard let winsOut = runToolCapture(aerospaceBin, ["list-windows", "--all", "--format", "%{workspace}|%{window-id}|%{app-bundle-id}"]) else {
            return
        }

        var targetWinId: String? = nil
        var targetWS: String = ""
        for rawLine in winsOut.split(separator: "\n") {
            let parts = rawLine.split(separator: "|", omittingEmptySubsequences: false)
            if parts.count < 3 { continue }
            let ws = String(parts[0]).trimmingCharacters(in: .whitespacesAndNewlines)
            let wid = String(parts[1]).trimmingCharacters(in: .whitespacesAndNewlines)
            let winBid = String(parts[2]).trimmingCharacters(in: .whitespacesAndNewlines)
            if winBid == bid {
                // App already has a window on the currently focused workspace -> no switch needed
                if ws == focusedWS {
                    return
                }
                if targetWinId == nil && !wid.isEmpty {
                    targetWinId = wid
                    targetWS = ws
                }
            }
        }

        if let wid = targetWinId {
            let now = ProcessInfo.processInfo.systemUptime
            if now - lastWorkspaceSyncTime < 0.6 { return }
            lastWorkspaceSyncTime = now
            logMsg("DOCK SYNC WORKSPACE bundle=\(bid) winId=\(wid) \(focusedWS)->\(targetWS)")
            _ = runToolCapture(aerospaceBin, ["focus", "--window-id", wid])
        }
    }
}

func dismissOpenPopupIfOutside(_ clickPt: CGPoint) {
    guard FileManager.default.fileExists(atPath: popupStatePath) else { return }
    if isPointInsideSketchyBar(clickPt) { return }

    let openItem = (try? String(contentsOfFile: popupStatePath, encoding: .utf8))?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    try? FileManager.default.removeItem(atPath: popupStatePath)

    var args: [String] = []
    if !openItem.isEmpty && allPopups.contains(openItem) {
        args = ["--set", openItem, "popup.drawing=off"]
    } else {
        for p in allPopups {
            args.append(contentsOf: ["--set", p, "popup.drawing=off"])
        }
    }

    let task = Process()
    task.launchPath = sketchybarBin
    task.arguments = args
    task.standardOutput = Pipe()
    task.standardError = Pipe()
    try? task.run()
}

// =============================================================================
// Native Notification Center AX Capture & Auto-Dismiss
// =============================================================================

func getAXString(_ elem: AXUIElement, _ attr: String) -> String? {
    var ref: AnyObject?
    guard AXUIElementCopyAttributeValue(elem, attr as CFString, &ref) == .success, let v = ref else { return nil }
    if let s = v as? String { return s }
    if let attrStr = v as? NSAttributedString { return attrStr.string }
    return nil
}

func collectBannerTexts(_ elem: AXUIElement, depth: Int, out: inout [String]) {
    if depth > 10 { return }
    let role = getAXString(elem, kAXRoleAttribute) ?? ""

    // Skip action buttons' own titles (Close/Reply/Options)
    if role != kAXButtonRole {
        for attr in [kAXValueAttribute, kAXTitleAttribute, kAXDescriptionAttribute, "AXAttributedString"] {
            if let raw = getAXString(elem, attr) {
                let clean = raw
                    .replacingOccurrences(of: "\n", with: " ")
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                if !clean.isEmpty && !ignoredButtonLabels.contains(clean) && clean.count <= 240 {
                    if !out.contains(clean) {
                        out.append(clean)
                    }
                }
            }
        }
    }

    var childrenRef: AnyObject?
    if AXUIElementCopyAttributeValue(elem, kAXChildrenAttribute as CFString, &childrenRef) == .success,
       let children = childrenRef as? [AXUIElement] {
        for child in children {
            collectBannerTexts(child, depth: depth + 1, out: &out)
        }
    }
}

func tryDismissBannerElement(_ elem: AXUIElement, depth: Int = 0) -> Bool {
    if depth > 8 { return false }

    // 1. Check custom actions on the notification banner (macOS exposes "Name:Close" / "AXCancel")
    var actsRef: CFArray?
    if AXUIElementCopyActionNames(elem, &actsRef) == .success, let acts = actsRef as? [String] {
        for act in acts {
            let lower = act.lowercased()
            if lower.contains("close") || lower.contains("关闭") || lower.contains("dismiss") || act == kAXCancelAction {
                if AXUIElementPerformAction(elem, act as CFString) == .success {
                    return true
                }
            }
        }
    }

    // 2. Check explicit Close button
    let role = getAXString(elem, kAXRoleAttribute) ?? ""
    if role == kAXButtonRole {
        let subrole = getAXString(elem, kAXSubroleAttribute) ?? ""
        let title = (getAXString(elem, kAXTitleAttribute) ?? "").lowercased()
        let desc = (getAXString(elem, kAXDescriptionAttribute) ?? "").lowercased()
        if subrole == kAXCloseButtonSubrole || title == "close" || title == "关闭" || desc.contains("close") || desc.contains("关闭") {
            if AXUIElementPerformAction(elem, kAXPressAction as CFString) == .success {
                return true
            }
        }
    }

    var childrenRef: AnyObject?
    if AXUIElementCopyAttributeValue(elem, kAXChildrenAttribute as CFString, &childrenRef) == .success,
       let children = childrenRef as? [AXUIElement] {
        for child in children {
            if tryDismissBannerElement(child, depth: depth + 1) {
                return true
            }
        }
    }
    return false
}

// AX often combines the application and sender in its first description.
func notificationContent(_ texts: [String]) -> (app: String, title: String, body: String) {
    let fields = texts[0].components(separatedBy: CharacterSet(charactersIn: "，,"))
        .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
    var app = fields.first ?? "通知"
    var details = Array(texts.dropFirst())
    if details.isEmpty {
        guard fields.count > 1 else { return ("通知", texts[0], "") }
        details = Array(fields.dropFirst())
    }
    let separators = CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: "·:：-—"))
    let first = details[0]
    if !first.isEmpty, app.hasSuffix(first), app.count > first.count {
        let prefix = app.dropLast(first.count)
        if let last = prefix.unicodeScalars.last, separators.contains(last) {
            app = String(prefix).trimmingCharacters(in: separators)
        }
    }
    if appIDs[app] == nil, let source = appIDs.keys.filter({ app.hasPrefix($0 + " ") }).max(by: { $0.count < $1.count }) {
        let sender = app.dropFirst(source.count).trimmingCharacters(in: separators)
        if !sender.isEmpty && sender != details.first { details.insert(sender, at: 0) }
        app = source
    }
    if details.first == app && details.count > 1 { details.removeFirst() }
    let title = details.removeFirst()
    var body = details.filter { $0 != title && $0 != app }.joined(separator: " · ")
    for sep in ["：", ": "] where body.hasPrefix(title + sep) {
        body = String(body.dropFirst(title.count + sep.count))
    }
    return (app, title, body)
}

// Spotlight provides the localized display names used in Notification Center,
// including system apps whose bundle filename is in English.
func installedApplications() -> [String: String] {
    var names: [String: String] = [:]
    for directory in ["/System/Applications", "/System/Applications/Utilities",
                      "/Applications", NSHomeDirectory() + "/Applications"] {
        let root = URL(fileURLWithPath: directory)
        guard let apps = try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil) else { continue }
        for url in apps where url.pathExtension == "app" {
            guard let id = Bundle(url: url)?.bundleIdentifier else { continue }
            names[url.deletingPathExtension().lastPathComponent] = id
            if let md = MDItemCreate(nil, url.path as CFString),
               let name = MDItemCopyAttribute(md, kMDItemDisplayName) as? String {
                names[name] = id
            }
        }
    }
    return names
}

let appIDs = installedApplications()
func localAppID(_ name: String) -> String? {
    if let id = appIDs[name] { return id }
    return NSWorkspace.shared.runningApplications.first { $0.localizedName == name }?.bundleIdentifier
}

let previewDuration = 1.8
let capsuleDuration = 7.0
var currentPreview: NSPanel?

// A non-activating card above the current workspace. A new notification supersedes
// the previous preview without stealing keyboard focus or dismissing other menus.
func showPreview(_ item: NotifItem) {
    guard let screen = NSScreen.screens.first else { return }
    if let previous = currentPreview {
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = 0.14
            previous.animator().alphaValue = 0
        }, completionHandler: { previous.orderOut(nil) })
    }
    let frame = NSRect(x: screen.frame.midX - 183, y: screen.frame.maxY - 126, width: 366, height: 68)
    let panel = NSPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel],
                        backing: .buffered, defer: false)
    panel.isOpaque = false
    panel.backgroundColor = .clear
    panel.level = .popUpMenu
    panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
    panel.ignoresMouseEvents = true
    panel.hidesOnDeactivate = false
    panel.hasShadow = true
    let content = NSView(frame: NSRect(origin: .zero, size: frame.size))
    content.wantsLayer = true
    content.layer?.cornerRadius = 17
    content.layer?.backgroundColor = NSColor(srgbRed: 0.035, green: 0.075, blue: 0.15, alpha: 0.97).cgColor
    content.layer?.borderColor = NSColor(srgbRed: 0.49, green: 0.77, blue: 1, alpha: 0.65).cgColor
    content.layer?.borderWidth = 1
    panel.contentView = content
    var left: CGFloat = 17
    if let id = item.bundleID, let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) {
        let icon = NSImageView(frame: NSRect(x: 12, y: 12, width: 44, height: 44))
        icon.image = NSWorkspace.shared.icon(forFile: app.path)
        icon.imageScaling = .scaleProportionallyUpOrDown
        content.addSubview(icon)
        left = 65
    }
    func label(_ text: String, y: CGFloat, font: NSFont, color: NSColor) {
        let field = NSTextField(labelWithString: text)
        field.frame = NSRect(x: left, y: y, width: frame.width - left - 16, height: 21)
        field.font = font
        field.textColor = color
        field.lineBreakMode = .byTruncatingTail
        content.addSubview(field)
    }
    let heading = item.body.isEmpty || item.app == item.title ? item.app : item.app + "  ·  " + item.title
    label(heading == item.title && item.body.isEmpty ? "通知" : heading, y: 35, font: .systemFont(ofSize: 14, weight: .semibold),
          color: NSColor(srgbRed: 0.55, green: 0.83, blue: 1, alpha: 1))
    label(item.body.isEmpty ? item.title : item.body, y: 11, font: .systemFont(ofSize: 14), color: .white)

    currentPreview = panel
    let tucked = frame.offsetBy(dx: 0, dy: 28)
    panel.setFrame(tucked, display: false)
    panel.alphaValue = 0
    panel.orderFrontRegardless()
    func animate(to rect: NSRect, alpha: CGFloat) {
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.22
            context.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            panel.animator().setFrame(rect, display: true)
            panel.animator().alphaValue = alpha
        }
    }
    animate(to: frame, alpha: 1)
    DispatchQueue.main.asyncAfter(deadline: .now() + previewDuration - 0.22) {
        guard currentPreview === panel else { return }
        animate(to: tucked, alpha: 0)
    }
    DispatchQueue.main.asyncAfter(deadline: .now() + previewDuration) {
        guard currentPreview === panel else { return }
        panel.orderOut(nil)
        currentPreview = nil
        let task = Process()
        task.executableURL = URL(fileURLWithPath: dynamicIslandScript)
        task.arguments = ["notify"]
        try? task.run()
    }
}

func recordNotification(app: String, title: String, body: String) {
    let now = Date().timeIntervalSince1970
    let sig = "\(app)|\(title)|\(body)"

    // Prune dedup map
    recentNotifHashes = recentNotifHashes.filter { now - $0.value < 8.0 }
    if let lastTs = recentNotifHashes[sig], now - lastTs < 5.0 {
        return
    }
    recentNotifHashes[sig] = now

    let fmt = DateFormatter()
    fmt.dateFormat = "HH:mm"
    let timeStr = fmt.string(from: Date())
    let id = UUID().uuidString

    // Load existing 30-min notifications and prune older than 1800s
    var items: [NotifItem] = []
    if let data = try? Data(contentsOf: URL(fileURLWithPath: notifStorePath)),
       let decoded = try? JSONDecoder().decode([NotifItem].self, from: data) {
        items = decoded.filter { now - $0.ts <= 1800.0 }
    }

    var entry = NotifItem(id: id, ts: now, timeStr: timeStr, app: app, title: title, body: body,
                          bundleID: localAppID(app) ?? "-")
    items.insert(entry, at: 0)
    if items.count > 20 { items = Array(items.prefix(20)) }

    if let encoded = try? JSONEncoder().encode(items) {
        try? encoded.write(to: URL(fileURLWithPath: notifStorePath), options: .atomic)
    }

    let start = Date().timeIntervalSince1970 + previewDuration
    entry.showAt = start
    entry.expiresAt = start + capsuleDuration
    if let data = try? JSONEncoder().encode(entry) {
        try? data.write(to: URL(fileURLWithPath: notifBannerPath), options: .atomic)
    }
    showPreview(entry)
    DispatchQueue.main.asyncAfter(deadline: .now() + previewDuration + capsuleDuration) {
        let url = URL(fileURLWithPath: notifBannerPath)
        guard let data = try? Data(contentsOf: url),
              let banner = try? JSONDecoder().decode(NotifItem.self, from: data),
              banner.id == id else { return }
        try? FileManager.default.removeItem(at: url)
    }
}

func findBannerElements(_ elem: AXUIElement, depth: Int, out: inout [AXUIElement]) {
    if depth > 8 { return }
    let subrole = getAXString(elem, kAXSubroleAttribute) ?? ""
    if subrole == "AXNotificationCenterBanner" || subrole == "AXNotificationCenterAlert" {
        out.append(elem)
        return
    }
    var childrenRef: AnyObject?
    if AXUIElementCopyAttributeValue(elem, kAXChildrenAttribute as CFString, &childrenRef) == .success,
       let children = childrenRef as? [AXUIElement] {
        for child in children {
            findBannerElements(child, depth: depth + 1, out: &out)
        }
    }
}

func processBannerElement(_ bannerElem: AXUIElement) {
    // On the built-in display the island is hidden. Leave native banners alone.
    guard CGDisplayIsBuiltin(CGMainDisplayID()) == 0 else { return }
    var texts: [String] = []
    collectBannerTexts(bannerElem, depth: 0, out: &texts)
    if texts.isEmpty { return }

    let (app, title, body) = notificationContent(texts)
    recordNotification(app: app, title: title, body: body)

    // Dismiss the native top-right banner cleanly after capturing so it doesn't sit under SketchyBar
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
        _ = tryDismissBannerElement(bannerElem)
    }
}

func inspectNotificationWindow(_ win: AXUIElement) {
    // 1. macOS Sequoia often wraps banners inside a tall transparent overlay window with
    //    AXSubrole == "AXNotificationCenterBanner" / "AXNotificationCenterAlert" children.
    var banners: [AXUIElement] = []
    findBannerElements(win, depth: 0, out: &banners)
    if !banners.isEmpty {
        for b in banners {
            processBannerElement(b)
        }
        return
    }

    // 2. Fallback: direct small floating banner window (ignore tall Notification Center sidebar)
    guard let sz = getSize(win, kAXSizeAttribute) else { return }
    if sz.height > 360 || sz.width > 560 || sz.width < 80 || sz.height < 30 {
        return
    }
    processBannerElement(win)
}

func scanNotificationCenterBanners() {
    guard let ncApp = NSWorkspace.shared.runningApplications.first(where: { $0.bundleIdentifier == "com.apple.notificationcenterui" }) else {
        return
    }
    let pid = ncApp.processIdentifier
    if pid != ncObservedPid {
        attachNotificationObserver(pid: pid)
    }
    let axApp = AXUIElementCreateApplication(pid)
    var winsRef: AnyObject?
    guard AXUIElementCopyAttributeValue(axApp, kAXWindowsAttribute as CFString, &winsRef) == .success,
          let wins = winsRef as? [AXUIElement] else {
        return
    }
    for w in wins {
        inspectNotificationWindow(w)
    }
}

func attachNotificationObserver(pid: pid_t) {
    if let old = ncObserver {
        CFRunLoopRemoveSource(CFRunLoopGetCurrent(), AXObserverGetRunLoopSource(old), .commonModes)
        ncObserver = nil
    }
    var obs: AXObserver?
    let cb: AXObserverCallback = { _, elem, _, _ in
        DispatchQueue.main.async {
            // Check both the newly created element and all current NC windows
            inspectNotificationWindow(elem)
            scanNotificationCenterBanners()
        }
    }
    guard AXObserverCreate(pid, cb, &obs) == .success, let created = obs else { return }
    let axApp = AXUIElementCreateApplication(pid)
    AXObserverAddNotification(created, axApp, kAXWindowCreatedNotification as CFString, nil)
    AXObserverAddNotification(created, axApp, kAXCreatedNotification as CFString, nil)
    AXObserverAddNotification(created, axApp, kAXLayoutChangedNotification as CFString, nil)
    CFRunLoopAddSource(CFRunLoopGetCurrent(), AXObserverGetRunLoopSource(created), .commonModes)
    ncObserver = created
    ncObservedPid = pid
    logMsg("ATTACHED NotificationCenter AXObserver pid=\(pid)")
}

// =============================================================================
// Focused Window Ceiling Helpers
// =============================================================================

func getPoint(_ elem: AXUIElement, _ attr: String) -> CGPoint? {
    var ref: AnyObject?
    guard AXUIElementCopyAttributeValue(elem, attr as CFString, &ref) == .success,
          let val = ref else { return nil }
    var pt = CGPoint.zero
    return AXValueGetValue(val as! AXValue, .cgPoint, &pt) ? pt : nil
}

func getSize(_ elem: AXUIElement, _ attr: String) -> CGSize? {
    var ref: AnyObject?
    guard AXUIElementCopyAttributeValue(elem, attr as CFString, &ref) == .success,
          let val = ref else { return nil }
    var sz = CGSize.zero
    return AXValueGetValue(val as! AXValue, .cgSize, &sz) ? sz : nil
}

func isWindowFullscreen(_ elem: AXUIElement) -> Bool {
    var ref: AnyObject?
    if AXUIElementCopyAttributeValue(elem, "AXFullScreen" as CFString, &ref) == .success,
       let flag = ref as? Bool, flag {
        return true
    }
    return false
}

func clampFocusedWindowBelowBar() {
    guard let frontApp = NSWorkspace.shared.frontmostApplication else { return }
    if let bid = frontApp.bundleIdentifier,
       bid == "com.apple.dock" || bid == "com.apple.controlcenter" || bid == "com.apple.notificationcenterui" {
        return
    }
    let appElem = AXUIElementCreateApplication(frontApp.processIdentifier)
    var winObj: AnyObject?
    guard AXUIElementCopyAttributeValue(appElem, kAXFocusedWindowAttribute as CFString, &winObj) == .success,
          let rawWin = winObj else { return }
    let win = rawWin as! AXUIElement

    if isWindowFullscreen(win) { return }
    guard let pos = getPoint(win, kAXPositionAttribute),
          let sz = getSize(win, kAXSizeAttribute) else { return }

    if sz.height < 80 || sz.width < 120 { return }

    let main = mainDisplayInfoCG()
    let f = main.frame
    let centerX = pos.x + sz.width / 2.0

    guard centerX >= f.minX && centerX <= f.maxX && pos.y >= f.minY - 80 && pos.y <= f.maxY else {
        return
    }

    if sz.height >= f.height - 6 && sz.width >= f.width - 6 { return }

    let ceilingY: CGFloat = main.isBuiltin ? (f.minY + 38.0) : (f.minY + externalBarCeiling)
    if pos.y < ceilingY {
        var newPos = CGPoint(x: pos.x, y: ceilingY)
        if let val = AXValueCreate(.cgPoint, &newPos) {
            AXUIElementSetAttributeValue(win, kAXPositionAttribute as CFString, val)
        }
    }
}

// =============================================================================
// Main HID Event Tap
// =============================================================================

let mask: CGEventMask = (1 << CGEventType.mouseMoved.rawValue)
    | (1 << CGEventType.leftMouseDown.rawValue)
    | (1 << CGEventType.rightMouseDown.rawValue)
    | (1 << CGEventType.leftMouseDragged.rawValue)
    | (1 << CGEventType.rightMouseDragged.rawValue)
    | (1 << CGEventType.otherMouseDragged.rawValue)
    | (1 << CGEventType.leftMouseUp.rawValue)

let callback: CGEventTapCallBack = { _, type, event, _ in
    if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
        if let t = globalTap {
            CGEvent.tapEnable(tap: t, enable: true)
        }
        return Unmanaged.passUnretained(event)
    }

    if type == .leftMouseDown || type == .rightMouseDown {
        let pt = event.location
        if FileManager.default.fileExists(atPath: popupStatePath) {
            DispatchQueue.main.async {
                dismissOpenPopupIfOutside(pt)
            }
        }
        if type == .leftMouseDown {
            DispatchQueue.main.async {
                if isPointInsideDynamicIsland(pt) {
                    let beforeStamp = readFileTrimmed(islandLastClickPath)
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) {
                        let afterStamp = readFileTrimmed(islandLastClickPath)
                        if afterStamp == beforeStamp {
                            logMsg("FALLBACK ISLAND CLICK at (\(Int(pt.x)),\(Int(pt.y)))")
                            let task = Process()
                            task.launchPath = "/usr/bin/env"
                            task.arguments = ["bash", dynamicIslandScript, "click"]
                            task.standardOutput = Pipe()
                            task.standardError = Pipe()
                            try? task.run()
                        }
                    }
                    return
                }
                if let clickedBid = dockClickedBundleId(at: pt) {
                    if !ignoredActivateBundles.contains(clickedBid) {
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.14) {
                            syncActivatedAppWorkspace(targetBundleId: clickedBid, requireFrontmost: false)
                        }
                    }
                } else if isPointInsideDockBar(pt) {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.16) {
                        syncActivatedAppWorkspace(targetBundleId: nil, requireFrontmost: true)
                    }
                }
            }
        }
        return Unmanaged.passUnretained(event)
    }

    if type == .mouseMoved || type == .leftMouseDragged || type == .rightMouseDragged || type == .otherMouseDragged {
        if !event.flags.contains(.maskAlternate) {
            let loc = event.location
            let main = mainDisplayInfoCG().frame
            if loc.x >= main.minX && loc.x <= main.maxX {
                let dy = event.getDoubleValueField(.mouseEventDeltaY)
                let minAllowedY = main.minY + mouseClampMargin
                if loc.y < minAllowedY || (loc.y <= minAllowedY + 12.0 && loc.y + dy < minAllowedY) {
                    let clampedX = min(max(loc.x, main.minX), main.maxX - 1.0)
                    let clamped = CGPoint(x: clampedX, y: minAllowedY)
                    CGWarpMouseCursorPosition(clamped)
                    CGAssociateMouseAndMouseCursorPosition(1)
                    event.location = clamped
                    if dy < 0 {
                        event.setDoubleValueField(.mouseEventDeltaY, value: 0.0)
                    }
                    let dx = event.getDoubleValueField(.mouseEventDeltaX)
                    if abs(dx) < 0.5 && dy < 0 {
                        return nil
                    }
                }
            }
        }
    }

    if type == .leftMouseDragged {
        let now = ProcessInfo.processInfo.systemUptime
        if now - lastDragClampTime > 0.04 {
            lastDragClampTime = now
            DispatchQueue.main.async { clampFocusedWindowBelowBar() }
        }
    } else if type == .leftMouseUp {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.03) {
            clampFocusedWindowBelowBar()
        }
    }

    return Unmanaged.passUnretained(event)
}

if CommandLine.arguments.contains("--prompt") {
    let opts = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
    _ = AXIsProcessTrustedWithOptions(opts)
}

var tapMode = "hid"
var createdTap = CGEvent.tapCreate(
    tap: .cghidEventTap,
    place: .headInsertEventTap,
    options: .defaultTap,
    eventsOfInterest: mask,
    callback: callback,
    userInfo: nil
)

if createdTap == nil {
    tapMode = "session"
    createdTap = CGEvent.tapCreate(
        tap: .cgSessionEventTap,
        place: .headInsertEventTap,
        options: .defaultTap,
        eventsOfInterest: mask,
        callback: callback,
        userInfo: nil
    )
}

guard let tap = createdTap else {
    logMsg("FAILED: Accessibility / Input Monitoring permission required.")
    fputs("menubar-guard: Accessibility permission required.\n", stderr)
    exit(2)
}

globalTap = tap
let mainInfo = mainDisplayInfoCG()
logMsg("STARTED tap=\(tapMode) main=\(mainInfo.frame) builtin=\(mainInfo.isBuiltin)")

let runLoopSource = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
CFRunLoopAddSource(CFRunLoopGetCurrent(), runLoopSource, .commonModes)
CGEvent.tapEnable(tap: tap, enable: true)

// Keep the captured notification text private to this user.
umask(0o077)
let nsApp = NSApplication.shared
nsApp.setActivationPolicy(.accessory)

// Attach NotificationCenter AX observer + periodic lightweight scan (0.35s)
// NOTE: AeroSpace workspace sync runs ONLY on explicit Dock clicks (leftMouseDown on Dock),
//       never on didActivateApplicationNotification, to avoid workspace focus ping-pong loops!
scanNotificationCenterBanners()
let notifTimer = Timer.scheduledTimer(withTimeInterval: 0.35, repeats: true) { _ in
    scanNotificationCenterBanners()
}
let monitorTimer = Timer.scheduledTimer(withTimeInterval: 0.6, repeats: true) { _ in
    clampFocusedWindowBelowBar()
}
let watchdog = Timer.scheduledTimer(withTimeInterval: 5.0, repeats: true) { _ in
    if !isSketchyBarRunning() {
        exit(0)
    }
}
RunLoop.current.add(notifTimer, forMode: .common)
RunLoop.current.add(monitorTimer, forMode: .common)
RunLoop.current.add(watchdog, forMode: .common)

clampFocusedWindowBelowBar()
nsApp.run()
