import AppKit
import ApplicationServices
import CoreGraphics
import Foundation

// menubar-guard (Main-Display HID Guard):
// 1. Intercepts mouse events at the HID layer (cghidEventTap) BEFORE WindowServer's
//    menu bar hot-edge detector sees y <= 2 on the primary (main) display.
//    - SketchyBar sits at y = 4..48 (y_offset=4, height=44), so clamping y >= 4.0
//      keeps 100% of SketchyBar clickable while completely blocking native menu bar reveal!
//    - Hold Option (⌥) while pushing to the top edge of the main screen to intentionally
//      reveal the native macOS menu bar.
//    - Secondary displays are completely untouched (their native menu bar works normally).
// 2. Keeps floating windows below SketchyBar on the primary display only.

let mouseClampMargin: CGFloat = 4.0
let externalBarCeiling: CGFloat = 48.0 // Matches AeroSpace main-display outer.top=48 (crisp 6px below 32px islands)
let popupStatePath = "/tmp/sketchybar_open_popup"
let sketchybarBin = "/opt/homebrew/bin/sketchybar"
let allPopups = [
    "deepseek_logo", "front_app", "weather", "dynamic_island",
    "cpu_pct", "wifi", "tray.clash", "tray.wechat",
    "tray.aerospace", "tray.orbstack", "bluetooth", "volume",
    "battery", "clock"
]
var globalTap: CFMachPort?
var lastDragClampTime: TimeInterval = 0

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
        // Ignore tiny 1x1 hidden helper windows
        if rect.width <= 2 || rect.height <= 2 { continue }
        if rect.insetBy(dx: -4, dy: -4).contains(pt) {
            return true
        }
    }
    return false
}

func dismissOpenPopupIfOutside(_ clickPt: CGPoint) {
    guard FileManager.default.fileExists(atPath: popupStatePath) else { return }
    if isPointInsideSketchyBar(clickPt) { return }

    // Click was outside both the bar and the open popup -> dismiss instantly like native macOS menu bar!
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

func getAXPoint(_ elem: AXUIElement, _ attr: String) -> CGPoint? {
    var ref: AnyObject?
    guard AXUIElementCopyAttributeValue(elem, attr as CFString, &ref) == .success,
          let val = ref else { return nil }
    var pt = CGPoint.zero
    return AXValueGetValue(val as! AXValue, .cgPoint, &pt) ? pt : nil
}

func getAXSize(_ elem: AXUIElement, _ attr: String) -> CGSize? {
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
    guard let pos = getAXPoint(win, kAXPositionAttribute),
          let sz = getAXSize(win, kAXSizeAttribute) else { return }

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

    // Native macOS menu-bar UX: clicking anywhere outside SketchyBar instantly dismisses any open popup
    if type == .leftMouseDown || type == .rightMouseDown {
        if FileManager.default.fileExists(atPath: popupStatePath) {
            let pt = event.location
            DispatchQueue.main.async {
                dismissOpenPopupIfOutside(pt)
            }
        }
        return Unmanaged.passUnretained(event)
    }

    if type == .mouseMoved || type == .leftMouseDragged || type == .rightMouseDragged || type == .otherMouseDragged {
        // Hold Option (⌥) to intentionally reveal the native macOS menu bar on the main screen
        if !event.flags.contains(.maskAlternate) {
            let loc = event.location
            let main = mainDisplayInfoCG().frame
            // Clamp ONLY on the primary (main) display; secondary displays are completely untouched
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
                    // Swallow pure upward push events at the very ceiling so WindowServer never triggers menu bar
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

let monitorTimer = Timer.scheduledTimer(withTimeInterval: 0.6, repeats: true) { _ in
    clampFocusedWindowBelowBar()
}
let watchdog = Timer.scheduledTimer(withTimeInterval: 5.0, repeats: true) { _ in
    if !isSketchyBarRunning() {
        exit(0)
    }
}
RunLoop.current.add(monitorTimer, forMode: .common)
RunLoop.current.add(watchdog, forMode: .common)

clampFocusedWindowBelowBar()
CFRunLoopRun()
