import AppKit
import ApplicationServices
import Carbon
import CoreGraphics
import CoreServices
import Foundation
import IOKit
import IOKit.hidsystem

// =============================================================================
// menubar-guard — Main-Display HID Guard + Instant Popup Dismiss + Dynamic Island
//                 Native Notification Interceptor + Caps Lock IM Toggle
//
// 1. HID-level top-edge clamp on primary display only (blocks native menu bar reveal;
//    hold Option ⌥ to reveal intentionally; secondary displays remain untouched).
// 2. Native macOS-style click-outside-to-dismiss for all SketchyBar popups.
// 3. Window ceiling clamp below SketchyBar on primary display only.
// 4. Native NotificationCenter AX observer: captures incoming system banners,
//    stores 30-minute notification history in /tmp/sketchybar_notifications.json,
//    animates a preview followed by a 7-second Dynamic Island capsule, and cleanly dismisses native banners.
// 5. Hardware-level Caps Lock remap (HID Caps Lock 0x700000039 -> F18 0x70000006D):
//    - Short press (< 1.0s): instant ABC <-> Sogou Pinyin toggle (rapid taps never trigger long press).
//    - Continuous hold (>= 1.0s): toggles real macOS Caps Lock state & keyboard LED.
//    - Auto-reapplies mapping on Bluetooth keyboard reconnect & system wake.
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
    "cpu_pct", "wifi", "tray.sogou", "tray.clash", "tray.wechat", "tray.qq", "tray.wecom", "tray.feishu",
    "tray.aerospace", "tray.orbstack", "bluetooth", "volume",
    "battery", "clock"
]

var globalTap: CFMachPort?
var lastDragClampTime: TimeInterval = 0

// Caps Lock -> F18 short-press (IM toggle) / 1.0s continuous long-press (real Caps Lock)
let capsRemapKeycode: Int64 = 79          // kVK_F18 (HID Usage 0x70000006D)
let capsLongPressSeconds: TimeInterval = 1.0
let imSwitchQueue = DispatchQueue(label: "menubar-guard.im-switch")
let hidRemapQueue = DispatchQueue(label: "menubar-guard.hid-remap")
let macismBin = "/opt/homebrew/bin/macism"
let imSwitchBin = "\(NSHomeDirectory())/.config/sketchybar/im-switch"
let abcInputSourceID = "com.apple.keylayout.ABC"
let sogouInputSourceID = "com.sogou.inputmethod.sogou.pinyin"
// 0x700000039 (Caps Lock) -> 0x70000006D (F18)
let capsHidSetPayload = "{\"UserKeyMapping\":[{\"HIDKeyboardModifierMappingSrc\":30064771129,\"HIDKeyboardModifierMappingDst\":30064771181}]}"
let capsHidClearPayload = "{\"UserKeyMapping\":[]}"

var capsIsDown = false
var capsLongTriggered = false
var capsPressToken: UInt64 = 0
var capsLongWorkItem: DispatchWorkItem?
var capsRemapDebounceWorkItem: DispatchWorkItem?
var lastRequestedIM: String?
var lastRequestedIMTime: TimeInterval = 0
var hidNotifyPort: IONotificationPortRef?
var hidAddedIterator: io_iterator_t = 0
var sigTermSource: DispatchSourceSignal?
var sigIntSource: DispatchSourceSignal?

func runHidutil(_ payload: String, wait: Bool = false) {
    let exec = {
        let task = Process()
        task.launchPath = "/usr/bin/hidutil"
        task.arguments = ["property", "--set", payload]
        task.standardOutput = Pipe()
        task.standardError = Pipe()
        try? task.run()
        task.waitUntilExit()
    }
    if wait {
        exec()
    } else {
        hidRemapQueue.async(execute: exec)
    }
}

func applyCapsLockHidMapping() {
    runHidutil(capsHidSetPayload, wait: false)
}

func clearCapsLockHidMappingSync() {
    runHidutil(capsHidClearPayload, wait: true)
}

func scheduleCapsLockHidReapply(after delay: TimeInterval = 0.6) {
    capsRemapDebounceWorkItem?.cancel()
    let item = DispatchWorkItem {
        applyCapsLockHidMapping()
    }
    capsRemapDebounceWorkItem = item
    DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: item)
}

func toggleSystemCapsLock() {
    let svc = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching(kIOHIDSystemClass))
    guard svc != 0 else { return }
    var conn: io_connect_t = 0
    let kr = IOServiceOpen(svc, mach_task_self_, UInt32(kIOHIDParamConnectType), &conn)
    IOObjectRelease(svc)
    guard kr == KERN_SUCCESS, conn != 0 else { return }
    defer { IOServiceClose(conn) }
    var state = false
    if IOHIDGetModifierLockState(conn, Int32(kIOHIDCapsLockState), &state) == KERN_SUCCESS {
        let nextState = !state
        IOHIDSetModifierLockState(conn, Int32(kIOHIDCapsLockState), nextState)
        logMsg("CAPSLOCK 1s hold -> \(nextState ? "ON" : "OFF")")
    }
}

func readLiveInputSourceID() -> String {
    let task = Process()
    if FileManager.default.isExecutableFile(atPath: macismBin) {
        task.launchPath = macismBin
        task.arguments = []
    } else {
        task.launchPath = imSwitchBin
        task.arguments = ["get"]
    }
    let pipe = Pipe()
    task.standardOutput = pipe
    task.standardError = Pipe()
    do {
        try task.run()
        task.waitUntilExit()
        let raw = String(data: pipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
        return raw.trimmingCharacters(in: .whitespacesAndNewlines).components(separatedBy: "|").first ?? ""
    } catch {
        return ""
    }
}

func toggleInputSourceFromCaps() {
    imSwitchQueue.async {
        let now = ProcessInfo.processInfo.systemUptime
        let effectiveCurrent: String
        if let recent = lastRequestedIM, (now - lastRequestedIMTime) < 0.25 {
            effectiveCurrent = recent
        } else {
            effectiveCurrent = readLiveInputSourceID()
        }
        let target = (effectiveCurrent.contains("ABC") || effectiveCurrent.hasSuffix(".US"))
            ? sogouInputSourceID
            : abcInputSourceID
        lastRequestedIM = target
        lastRequestedIMTime = now

        let task = Process()
        if FileManager.default.isExecutableFile(atPath: macismBin) {
            task.launchPath = macismBin
            task.arguments = [target]
        } else {
            task.launchPath = imSwitchBin
            task.arguments = ["set", target]
        }
        task.standardOutput = Pipe()
        task.standardError = Pipe()
        try? task.run()
        task.waitUntilExit()
    }
}

func handleCapsRemapEvent(_ type: CGEventType, _ event: CGEvent) -> Bool {
    guard event.getIntegerValueField(.keyboardEventKeycode) == capsRemapKeycode else {
        return false
    }
    if type == .keyDown {
        // Ignore OS key-repeat events while held; only a fresh physical keyDown starts the 1.0s hold timer.
        if event.getIntegerValueField(.keyboardEventAutorepeat) != 0 {
            return true
        }
        capsLongWorkItem?.cancel()
        capsPressToken &+= 1
        let token = capsPressToken
        capsIsDown = true
        capsLongTriggered = false
        let work = DispatchWorkItem {
            guard capsIsDown && capsPressToken == token && !capsLongTriggered else { return }
            capsLongTriggered = true
            toggleSystemCapsLock()
        }
        capsLongWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + capsLongPressSeconds, execute: work)
        return true
    }
    if type == .keyUp {
        capsLongWorkItem?.cancel()
        capsLongWorkItem = nil
        let shouldToggleIM = capsIsDown && !capsLongTriggered
        capsIsDown = false
        capsLongTriggered = false
        capsPressToken &+= 1
        if shouldToggleIM {
            toggleInputSourceFromCaps()
        }
        return true
    }
    return false
}

func setupCapsLockRemapWatchers() {
    applyCapsLockHidMapping()
    // Re-apply shortly after startup in case a previous menubar-guard cleared mapping on SIGTERM during restart.
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
        applyCapsLockHidMapping()
    }

    let wsnc = NSWorkspace.shared.notificationCenter
    _ = wsnc.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { _ in
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { applyCapsLockHidMapping() }
        DispatchQueue.main.asyncAfter(deadline: .now() + 4.5) { applyCapsLockHidMapping() }
    }
    _ = wsnc.addObserver(forName: NSWorkspace.screensDidWakeNotification, object: nil, queue: .main) { _ in
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { applyCapsLockHidMapping() }
    }

    // Re-apply mapping whenever a HID device (e.g. Bluetooth Rainy 75 waking/reconnecting) attaches.
    if let port = IONotificationPortCreate(kIOMainPortDefault) {
        hidNotifyPort = port
        let src = IONotificationPortGetRunLoopSource(port).takeUnretainedValue()
        CFRunLoopAddSource(CFRunLoopGetMain(), src, .commonModes)
        let match = IOServiceMatching("IOHIDEventService")
        let kr = IOServiceAddMatchingNotification(
            port,
            kIOMatchedNotification,
            match,
            { _, iter in
                var matched = false
                while case let svc = IOIteratorNext(iter), svc != 0 {
                    matched = true
                    IOObjectRelease(svc)
                }
                if matched {
                    DispatchQueue.main.async {
                        scheduleCapsLockHidReapply(after: 0.6)
                    }
                }
            },
            nil,
            &hidAddedIterator
        )
        if kr == KERN_SUCCESS {
            while case let svc = IOIteratorNext(hidAddedIterator), svc != 0 {
                IOObjectRelease(svc)
            }
        }
    }

    // Restore native Caps Lock cleanly when menubar-guard is terminated.
    signal(SIGTERM, SIG_IGN)
    signal(SIGINT, SIG_IGN)
    let handleTerm = {
        clearCapsLockHidMappingSync()
        exit(0)
    }
    let termSrc = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)
    termSrc.setEventHandler(handler: handleTerm)
    termSrc.resume()
    sigTermSource = termSrc
    let intSrc = DispatchSource.makeSignalSource(signal: SIGINT, queue: .main)
    intSrc.setEventHandler(handler: handleTerm)
    intSrc.resume()
    sigIntSource = intSrc
}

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
    task.standardError = FileHandle.nullDevice
    do {
        let finished = DispatchSemaphore(value: 0)
        task.terminationHandler = { _ in finished.signal() }
        try task.run()
        let data = outPipe.fileHandleForReading.readDataToEndOfFile()
        finished.wait()
        guard task.terminationStatus == 0 else { return nil }
        return String(data: data, encoding: .utf8)
    } catch {
        return nil
    }
}

// Prepare the outgoing scene on press. On release, Dock may already have
// focused the destination, in which case we still need to play the slide.
struct DockWindow {
    let workspace: String
    let id: String
    let screen: Int
    let visible: Bool

    static func matches(_ rows: [Substring], bundle: String) -> [Self] {
        rows.compactMap { row in
            let parts = row.split(separator: "|", omittingEmptySubsequences: false)
            guard parts.count >= 5, parts[2] == bundle, UInt32(parts[1]) != nil,
                  let screen = Int(parts[3]) else { return nil }
            return Self(workspace: String(parts[0]), id: String(parts[1]), screen: screen, visible: parts[4] == "true")
        }
    }
}

struct DockSlide {
    let port: CFMessagePort
    let data: Data
    let target: DockWindow

    init?(_ target: DockWindow, source: String) {
        let name = "local.dofiles.workspace-motion.\(getuid())" as CFString
        let request: [String: Any] = [
            "token": UUID().uuidString, "screen": target.screen,
            "direction": source.localizedStandardCompare(target.workspace) == .orderedAscending ? 1 : -1,
            "windows": [Int]()
        ]
        guard let port = CFMessagePortCreateRemote(nil, name),
              let data = try? JSONSerialization.data(withJSONObject: request) else { return nil }
        self.port = port
        self.data = data
        self.target = target
        send(1)
    }

    func send(_ action: Int32) {
        // Never wait for a capture in the mouse event handler.
        CFMessagePortSendRequest(port, action, data as CFData, 0, 0, nil, nil)
    }
}

final class DockPress {
    let point: CGPoint
    let bundle: String?
    let slide: DockSlide?

    init(point: CGPoint, bundle: String?, slide: DockSlide?) {
        self.point = point
        self.bundle = bundle
        self.slide = slide
    }
}

var dockPress: DockPress?

func beginDockPress(_ point: CGPoint) {
    let bundle = dockClickedBundleId(at: point)
    if let bundle {
        guard !ignoredActivateBundles.contains(bundle) else { return }
    } else if !isPointInsideDockBar(point) { return }

    var slide: DockSlide?
    let cache = FileManager.default.temporaryDirectory.appendingPathComponent("sketchybar-dock-windows-\(getuid())")
    if let bundle, let text = try? String(contentsOf: cache, encoding: .utf8) {
        let rows = text.split(separator: "\n")
        let matches = DockWindow.matches(Array(rows.dropFirst()), bundle: bundle)
        if let source = rows.first, let target = matches.first, target.workspace != source,
           !matches.contains(where: { $0.visible }) {
            slide = DockSlide(target, source: String(source))
        }
    }
    let press = DockPress(point: point, bundle: bundle, slide: slide)
    dockPress = press
    // Long-press menus and drags belong to Dock.
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
        if dockPress === press {
            dockPress = nil
            press.slide?.send(3)
        }
    }
}

func finishDockPress(_ point: CGPoint, release: Bool) {
    guard let press = dockPress else { return }
    if hypot(point.x - press.point.x, point.y - press.point.y) > 8 {
        dockPress = nil
        press.slide?.send(3)
        return
    }
    guard release else { return }
    dockPress = nil
    aeroSyncQueue.asyncAfter(deadline: .now() + 0.015) {
        let slide = press.slide
        var switched = false
        defer { slide?.send(switched ? 2 : 3) }
        guard let bid = press.bundle ?? NSWorkspace.shared.frontmostApplication?.bundleIdentifier,
              !ignoredActivateBundles.contains(bid) else { return }
        let format = "%{workspace}|%{window-id}|%{app-bundle-id}|%{monitor-appkit-nsscreen-screens-id}|%{workspace-is-visible}"
        guard let text = runToolCapture(aerospaceBin, ["list-windows", "--all", "--format", format]) else { return }
        let matches = DockWindow.matches(text.split(separator: "\n"), bundle: bid)
        if let visible = matches.first(where: { $0.visible }) {
            switched = visible.workspace == slide?.target.workspace && visible.screen == slide?.target.screen
            return
        }
        guard let target = matches.first else { return }
        if let slide {
            guard matches.contains(where: { $0.id == slide.target.id && $0.workspace == slide.target.workspace }) else { return }
            switched = runToolCapture(aerospaceBin, ["focus", "--window-id", slide.target.id]) != nil
        } else {
            let helper = NSHomeDirectory() + "/.config/aerospace/center-window"
            if runToolCapture(helper, ["switch", "focus", target.id, target.workspace]) == nil {
                _ = runToolCapture(aerospaceBin, ["focus", "--window-id", target.id])
            }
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

// Only arm the transition for explicit close/quit gestures on managed
// windows. No key text, titles, or snapshots pass through the guard.
// Keep macOS from falling back to the last app on a hidden workspace.
// Never activate Finder if it could bring another window along.
func focusEmptyDesktop(_ workspace: String, closing: Set<UInt32>) {
    let cache = FileManager.default.temporaryDirectory.appendingPathComponent("sketchybar-dock-windows-\(getuid())")
    guard let text = try? String(contentsOf: cache, encoding: .utf8) else { return }
    let rows = text.split(separator: "\n")
    guard let current = rows.first, current == workspace else { return }
    let visible = Set((CGWindowListCopyWindowInfo(.optionOnScreenOnly, 0) as? [[String: Any]] ?? []).compactMap {
        $0[kCGWindowNumber as String] as? UInt32
    })
    var finderHasWindows = false
    for line in rows.dropFirst() {
        let fields = line.split(separator: "|", omittingEmptySubsequences: false)
        guard fields.count >= 3, let id = UInt32(fields[1]) else { continue }
        if fields[0] == workspace && visible.contains(id) && !closing.contains(id) { return }
        if fields[2] == "com.apple.finder" { finderHasWindows = true }
    }
    if !finderHasWindows, let finder = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.finder").first,
       finder.activate(options: []) { return }
    NSApp.activate(ignoringOtherApps: true)
}

var recentExit: (id: UInt32, time: TimeInterval)?

func prepareExit(quit: Bool, click: CGPoint? = nil, kitty: (pid_t, UInt32)? = nil) {
    guard let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], 0) as? [[String: Any]]
    else { return }
    let front = NSWorkspace.shared.frontmostApplication?.processIdentifier
    for win in windows {
        guard win[kCGWindowLayer as String] as? Int == 0,
              let pid = win[kCGWindowOwnerPID as String] as? pid_t,
              let id = win[kCGWindowNumber as String] as? UInt32,
              let bounds = win[kCGWindowBounds as String] as? NSDictionary,
              let rect = CGRect(dictionaryRepresentation: bounds),
              let screen = NSScreen.screens.firstIndex(where: {
                  $0.frame.contains(CGPoint(x: rect.midX, y: NSScreen.screens[0].frame.maxY - rect.midY))
              }) else { continue }
        if let kitty {
            guard kitty.0 == pid, kitty.1 == id, front == pid,
                  NSRunningApplication(processIdentifier: pid)?.bundleIdentifier == "net.kovidgoyal.kitty" else { continue }
        } else if let click {
            guard rect.contains(click) else { continue }
            guard click.x - rect.minX < 90, click.y - rect.minY < 65 else { return }
            let app = AXUIElementCreateApplication(pid)
            AXUIElementSetMessagingTimeout(app, 0.035)
            var element: AXUIElement?
            guard AXUIElementCopyElementAtPosition(app, Float(click.x), Float(click.y), &element) == .success,
                  let element, getAXString(element, kAXSubroleAttribute) == kAXCloseButtonSubrole else { return }
        } else if pid != front { continue }
        guard let (workspace, peers) = loadOrder().first(where: { $0.value.contains { $0.pid == pid && $0.id == String(id) } }) else { return }
        let now = ProcessInfo.processInfo.systemUptime
        let targets = quit ? peers.filter { $0.pid == pid }.compactMap { UInt32($0.id) } : [id]
        // A kitty on_close callback is a confirmed native close, unlike an
        // accelerator which might close a tab or open a save sheet.
        defer {
            if kitty != nil {
                focusEmptyDesktop(workspace, closing: Set(targets))
            }
        }
        if let recentExit, recentExit.id == id && now - recentExit.time < 0.18 { return }
        recentExit = (id, now)
        let request: [String: Any] = [
            "token": UUID().uuidString, "screen": screen + 1, "direction": 0,
            "windows": targets, "waitForRelease": click != nil || quit
        ]
        guard let body = try? JSONSerialization.data(withJSONObject: request),
              let port = CFMessagePortCreateRemote(nil, "local.dofiles.workspace-motion.\(getuid())" as CFString) else { return }
        if click != nil {
            CFMessagePortSendRequest(port, 4, body as CFData, 0, 0, nil, nil)
        } else {
            // Give the helper a bounded head start before a shortcut destroys
            // the window. Always forward the original event, even on timeout.
            var reply: Unmanaged<CFData>?
            CFMessagePortSendRequest(port, 4, body as CFData, 0, 0.014, CFRunLoopMode.defaultMode.rawValue, &reply)
            reply?.release()
        }
        return
    }
}

// Window identity only. No shell input or terminal contents are sent.
let layoutPort = CFMessagePortCreateLocal(nil, "local.dofiles.layout-events.\(getuid())" as CFString, { _, action, raw, _ in
    if let raw, CFDataGetLength(raw) <= 32, let str = String(data: raw as Data, encoding: .utf8) {
        let fields = str.split(separator: "|")
        if action == 2 {
            // Make the desktop, rather than an app hidden on another
            // workspace, the previous frontmost application.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.065) {
                focusEmptyDesktop(str, closing: [])
            }
        } else if fields.count == 2, let pid = pid_t(fields[0]), let id = UInt32(fields[1]) {
            if action == 1 {
                prepareExit(quit: false, kitty: (pid, id))
            } else if action == 3, let ws = routedWorkspaces[pid],
                      NSRunningApplication(processIdentifier: pid)?.bundleIdentifier == "net.kovidgoyal.kitty" {
                beginEntrance(pid: pid, id: id, workspace: ws)
            }
        }
    }
    return Unmanaged.passRetained(Data([1]) as CFData)
}, nil, nil)
if let layoutPort { CFMessagePortSetDispatchQueue(layoutPort, DispatchQueue.main) }

let monitoredEvents: [CGEventType] = [
    .mouseMoved, .keyDown, .keyUp,
    .leftMouseDown, .rightMouseDown,
    .leftMouseDragged, .rightMouseDragged, .otherMouseDragged,
    .leftMouseUp
]
let mask: CGEventMask = monitoredEvents.reduce(0) { $0 | (CGEventMask(1) << $1.rawValue) }

let callback: CGEventTapCallBack = { _, type, event, _ in
    if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
        if let t = globalTap {
            CGEvent.tapEnable(tap: t, enable: true)
        }
        return Unmanaged.passUnretained(event)
    }

    if type == .keyDown || type == .keyUp {
        if handleCapsRemapEvent(type, event) {
            return nil
        }
        if type == .keyDown,
           event.flags.contains(.maskCommand),
           event.flags.intersection([.maskControl, .maskAlternate, .maskShift]).isEmpty,
           event.getIntegerValueField(.keyboardEventAutorepeat) == 0 {
            let code = event.getIntegerValueField(.keyboardEventKeycode)
            if code == 12 || code == 13 { prepareExit(quit: code == 12) } // Cmd Q / W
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
            let plainClick = event.flags.intersection([.maskCommand, .maskAlternate, .maskControl, .maskShift]).isEmpty
            if plainClick { prepareExit(quit: false, click: pt) }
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
                if plainClick { beginDockPress(pt) }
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

    if type == .leftMouseUp || type == .leftMouseDragged {
        let point = event.location
        DispatchQueue.main.async { finishDockPress(point, release: type == .leftMouseUp) }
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

// An app can restore a maximized window before AeroSpace launches the
// admission script. Listen for creation in routed apps, never resize
// existing windows when activating an app or switching workspaces.
var launchObservers: [pid_t: AXObserver] = [:]

// Animate on window creation while AeroSpace is still doing app detection.
// Only a visible, known destination is eligible. The normal admit callback
// owns the tree and reconciles any concurrent openings using a fresh snapshot.
let entranceQueue = DispatchQueue(label: "menubar-guard.entrance", qos: .userInteractive)

func prime(pid: pid_t, id: UInt32, workspace ws: String) {
    let lock = open(orderPath.appendingPathExtension("lock").path, O_CREAT | O_RDWR | O_NOFOLLOW, 0o600)
    guard lock >= 0 else { return }
    defer { close(lock) }
    guard flock(lock, LOCK_EX | LOCK_NB) == 0 else { return }
    let cache = orderPath.deletingLastPathComponent().appendingPathComponent("sketchybar-dock-windows-\(getuid())")
    let member = Member(id: String(id), pid: pid)
    let peers = loadOrder()[ws] ?? []
    guard peers.count < 4, !peers.contains(member),
          let text = try? String(contentsOf: cache, encoding: .utf8),
          let current = text.split(separator: "\n").first, current == ws,
          let frame = visibleFrame(member), let screen = NSScreen.screens.firstIndex(where: {
              $0.frame.contains(CGPoint(x: frame.midX, y: NSScreen.screens[0].frame.maxY - frame.midY))
          }),
          let window = findAXWindow(pid: pid, id: member.id) else { return }
    var full: AnyObject?
    guard AXUIElementCopyAttributeValue(window, "AXFullScreen" as CFString, &full) == .success,
          full as? Bool == false else { return }
    let incoming = LayoutWindow(member: member, workspace: ws, floating: true, visible: true,
                                screenIndex: screen, fullscreen: false)
    animateLayout(peers + [member], windows: [incoming], arriving: [member], screenIndex: screen)
}

var routedWorkspaces: [pid_t: String] = [:]
var lastPrime: [pid_t: CGWindowID] = [:]

func beginEntrance(pid: pid_t, id: CGWindowID, workspace: String) {
    guard lastPrime[pid] != id else { return }
    lastPrime[pid] = id
    entranceQueue.async { prime(pid: pid, id: id, workspace: workspace) }
}

// A cold launch can activate before its AX tree exists. Watch only this
// process and only during startup, stopping as soon as the window arrives.
func firstWindow(_ pid: pid_t, workspace: String, attempts: Int = 16) {
    guard attempts > 0, lastPrime[pid] == nil, routedWorkspaces[pid] == workspace,
          NSWorkspace.shared.frontmostApplication?.processIdentifier == pid else { return }
    let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], 0) as? [[String: Any]] ?? []
    for row in list where row[kCGWindowOwnerPID as String] as? pid_t == pid {
        guard row[kCGWindowLayer as String] as? Int == 0,
              let bounds = row[kCGWindowBounds as String] as? NSDictionary,
              let rect = CGRect(dictionaryRepresentation: bounds), rect.width >= 300, rect.height >= 200,
              let id = row[kCGWindowNumber as String] as? CGWindowID else { continue }
        beginEntrance(pid: pid, id: id, workspace: workspace)
        return
    }
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.012) {
        firstWindow(pid, workspace: workspace, attempts: attempts - 1)
    }
}

func compactNewWindow(_ window: AXUIElement) {
    guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return }
    AXUIElementSetMessagingTimeout(window, 0.025)
    guard getAXString(window, kAXSubroleAttribute) == kAXStandardWindowSubrole,
          let origin = getPoint(window, kAXPositionAttribute), let size = getSize(window, kAXSizeAttribute)
    else { return }
    var pid: pid_t = 0
    var id: CGWindowID = 0
    guard AXUIElementGetPid(window, &pid) == .success, let ws = routedWorkspaces[pid],
          axWindowID(window, &id) == .success, lastPrime[pid] != id,
          !isWindowFullscreen(window) else { return }
    let rect = CGRect(origin: origin, size: size)
    var display = CGDirectDisplayID()
    var count: UInt32 = 0
    guard CGGetDisplaysWithPoint(CGPoint(x: rect.midX, y: rect.midY), 1, &display, &count) == .success,
          count == 1 else { return }
    let screen = CGDisplayBounds(display)
    beginEntrance(pid: pid, id: id, workspace: ws)
    guard size.width > screen.width * 0.85, size.height > screen.height * 0.85,
          screen.insetBy(dx: -1, dy: -1).contains(rect) else { return }
    var small = CGSize(width: round(screen.width * 0.37), height: round(screen.height * 0.35))
    var point = CGPoint(x: round(screen.midX - small.width/2), y: round(screen.midY - small.height/2))
    if let value = AXValueCreate(.cgSize, &small),
       AXUIElementSetAttributeValue(window, kAXSizeAttribute as CFString, value) == .success,
       let position = AXValueCreate(.cgPoint, &point) {
        AXUIElementSetAttributeValue(window, kAXPositionAttribute as CFString, position)
    }
}

func observeRoutedApp(_ app: NSRunningApplication, launching: Bool = false) {
    let pid = app.processIdentifier
    guard app.activationPolicy == .regular, (launching || launchObservers[pid] == nil),
          let config = try? String(contentsOfFile: NSHomeDirectory() + "/.aerospace.toml", encoding: .utf8)
    else { return }
    // Follow only explicit admit rules. Native floating apps and apps
    // relying on AeroSpace dialog detection must keep their own sizes.
    let routed = config.components(separatedBy: "[[on-window-detected]]").first { rule in
        guard rule.contains("center-window\" admit") else { return false }
        if let id = app.bundleIdentifier, rule.contains("if.app-id = '\(id)'") { return true }
        guard let name = app.localizedName, let start = rule.range(of: "if.app-name-regex-substring = '"),
              let pattern = rule[start.upperBound...].split(separator: "'").first else { return false }
        return name.range(of: String(pattern), options: [.regularExpression, .caseInsensitive]) != nil
    }
    guard let routed, let route = routed.range(of: "move-node-to-workspace "),
          let target = routed[route.upperBound...].split(separator: "'").first else { return }
    routedWorkspaces[pid] = String(target)
    let element = AXUIElementCreateApplication(pid)
    AXUIElementSetMessagingTimeout(element, 0.035)
    // A process may already have created its first window when macOS
    // delivers didLaunch. Never scan on normal reactivation.
    if launching || (launchObservers[pid] == nil && (app.launchDate?.timeIntervalSinceNow ?? -10) > -1) {
        var list: AnyObject?
        if AXUIElementCopyAttributeValue(element, kAXWindowsAttribute as CFString, &list) == .success,
           let windows = list as? [AXUIElement] {
            for window in windows { compactNewWindow(window) }
        }
    }
    guard launchObservers[pid] == nil else { return }
    var observer: AXObserver?
    guard AXObserverCreate(pid, { _, window, _, _ in compactNewWindow(window) }, &observer) == .success,
          let observer, AXObserverAddNotification(observer, element,
              kAXWindowCreatedNotification as CFString, nil) == .success else { return }
    launchObservers[pid] = observer
    CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes)
}

func watchRoutedApps() {
    let workspace = NSWorkspace.shared
    for app in workspace.runningApplications { observeRoutedApp(app) }
    for name in [NSWorkspace.willLaunchApplicationNotification, NSWorkspace.didLaunchApplicationNotification,
                 NSWorkspace.didActivateApplicationNotification,
                 NSWorkspace.didTerminateApplicationNotification] {
        _ = workspace.notificationCenter.addObserver(forName: name, object: nil, queue: .main) { note in
            guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
            if note.name == NSWorkspace.didTerminateApplicationNotification {
                routedWorkspaces.removeValue(forKey: app.processIdentifier)
                lastPrime.removeValue(forKey: app.processIdentifier)
                if let observer = launchObservers.removeValue(forKey: app.processIdentifier) {
                    CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes)
                }
            } else {
                observeRoutedApp(app, launching: note.name == NSWorkspace.didLaunchApplicationNotification)
                if note.name == NSWorkspace.didActivateApplicationNotification,
                   let ws = routedWorkspaces[app.processIdentifier], lastPrime[app.processIdentifier] == nil {
                    firstWindow(app.processIdentifier, workspace: ws)
                }
            }
        }
    }
}
watchRoutedApps()

// Live input source change observer -> instantly updates SketchyBar Sogou/ABC indicator
let imChangeObserver = DistributedNotificationCenter.default().addObserver(
    forName: NSNotification.Name("com.apple.Carbon.TISNotifySelectedKeyboardInputSourceChanged"),
    object: nil,
    queue: .main
) { _ in
    let task = Process()
    task.launchPath = sketchybarBin
    task.arguments = ["--trigger", "input_source_change"]
    task.standardOutput = Pipe()
    task.standardError = Pipe()
    try? task.run()
}
_ = imChangeObserver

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
        clearCapsLockHidMappingSync()
        exit(0)
    }
}
RunLoop.current.add(notifTimer, forMode: .common)
RunLoop.current.add(monitorTimer, forMode: .common)
RunLoop.current.add(watchdog, forMode: .common)

setupCapsLockRemapWatchers()
clampFocusedWindowBelowBar()
nsApp.run()
