import AppKit
import ApplicationServices
import CoreGraphics
import Foundation

// menubar-guard:
// 1. Suppresses accidental macOS native menu bar hover-reveal WITHOUT calling
//    CGWarpMouseCursorPosition (eliminating the 250ms cursor freeze bug!).
//    Hold Option (⌥) while pushing to top edge to intentionally summon macOS bar.
// 2. Enforces a solid top ceiling right below SketchyBar (y = barHeight + 2)
//    so no floating app window can cover SketchyBar or get trapped behind it!

let mouseClampMargin: CGFloat = 2.0
let externalBarCeiling: CGFloat = 50.0 // 44px bar + 4px y_offset + 2px breathing room
var globalTap: CFMachPort?
var lastDragClampTime: TimeInterval = 0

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

func screenMetricsCG() -> [(screen: NSScreen, frame: CGRect, visible: CGRect, hasNotch: Bool)] {
    guard let primary = NSScreen.screens.first else { return [] }
    let primaryH = primary.frame.height
    return NSScreen.screens.map { s in
        let f = s.frame
        let vf = s.visibleFrame
        let fCG = CGRect(x: f.minX, y: primaryH - f.maxY, width: f.width, height: f.height)
        let vCG = CGRect(x: vf.minX, y: primaryH - vf.maxY, width: vf.width, height: vf.height)
        var notch = false
        if #available(macOS 12.0, *) {
            notch = s.safeAreaInsets.top > 0
        }
        return (s, fCG, vCG, notch)
    }
}

func screenTopInCG(for pt: CGPoint) -> CGFloat? {
    // SketchyBar only lives on the primary (main) display now
    guard let m = screenMetricsCG().first else { return nil }
    let f = m.frame
    if pt.x >= f.minX && pt.x <= f.maxX && pt.y >= f.minY - 25 && pt.y <= f.minY + 30 {
        return f.minY
    }
    return nil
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

// Keep the focused window's top edge safely below SketchyBar so it never covers or gets trapped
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

    // Ignore tiny utility popovers/menus
    if sz.height < 80 || sz.width < 120 { return }

    let centerX = pos.x + sz.width / 2.0
    // Only enforce SketchyBar top ceiling on the primary (main) display
    guard let m = screenMetricsCG().first,
          centerX >= m.frame.minX && centerX <= m.frame.maxX && pos.y >= m.frame.minY - 80 && pos.y <= m.frame.maxY else {
        return
    }

    // Ignore borderless fullscreen windows covering the entire monitor
    if sz.height >= m.frame.height - 6 && sz.width >= m.frame.width - 6 { return }

    let ceilingY: CGFloat = m.hasNotch ? m.visible.minY : (m.frame.minY + externalBarCeiling)
    if pos.y < ceilingY {
        var newPos = CGPoint(x: pos.x, y: ceilingY)
        if let val = AXValueCreate(.cgPoint, &newPos) {
            AXUIElementSetAttributeValue(win, kAXPositionAttribute as CFString, val)
        }
    }
}

let mask: CGEventMask = (1 << CGEventType.mouseMoved.rawValue)
    | (1 << CGEventType.leftMouseDragged.rawValue)
    | (1 << CGEventType.leftMouseUp.rawValue)

let callback: CGEventTapCallBack = { _, type, event, _ in
    if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
        if let t = globalTap {
            CGEvent.tapEnable(tap: t, enable: true)
        }
        return Unmanaged.passUnretained(event)
    }

    if type == .mouseMoved {
        // Hold Option (⌥) to intentionally reveal the native macOS menu bar
        if !event.flags.contains(.maskAlternate) {
            let loc = event.location
            if let topY = screenTopInCG(for: loc), loc.y < topY + mouseClampMargin {
                // Clamp event location directly (NO CGWarpMouseCursorPosition -> ZERO cursor freeze!)
                event.location = CGPoint(x: loc.x, y: topY + mouseClampMargin)
            }
        }
    } else if type == .leftMouseDragged {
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

guard let tap = CGEvent.tapCreate(
    tap: .cgSessionEventTap,
    place: .headInsertEventTap,
    options: .defaultTap,
    eventsOfInterest: mask,
    callback: callback,
    userInfo: nil
) else {
    fputs("menubar-guard: Accessibility permission required.\n", stderr)
    exit(2)
}

globalTap = tap
let runLoopSource = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
CFRunLoopAddSource(CFRunLoopGetCurrent(), runLoopSource, .commonModes)
CGEvent.tapEnable(tap: tap, enable: true)

// Periodic gentle check: rescue any window that spawned/moved above SketchyBar + exit if SketchyBar stops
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

// Immediately rescue any currently trapped window on startup
clampFocusedWindowBelowBar()
CFRunLoopRun()
