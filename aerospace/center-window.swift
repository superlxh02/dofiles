import AppKit
import ApplicationServices
import CoreGraphics
import Foundation

// =============================================================================
// center-window — AeroSpace Floating Center Manager with Persistence
//
// Usage:
//   center-window cycle [external_bar_height]
//     Cycles the focused window cleanly through 3 centered presets:
//       1) Medium (Default first press): 74% W x 84% H
//       2) Small  (Compact):             56% W x 67% H
//       3) Large  (Expanded focus):      88% W x 92% H
//     Persists the window's centered preset so switching AeroSpace workspaces
//     never resets or squashes it back to a stale cached floating frame.
//
//   center-window restore <workspace> [external_bar_height]
//     Called from AeroSpace exec-on-workspace-change to keep floating centered
//     windows at their exact saved preset when returning to a workspace.
//
//   center-window untrack
//     Removes the focused window from centered tracking (called on layout tiling).
//
//   center-window <wRatio> [hRatio] [external_bar_height]
//     Sets an explicit centered ratio directly and tracks it.
// =============================================================================

struct Preset {
    let w: CGFloat
    let h: CGFloat
}

struct TrackedWindow: Codable {
    var pid: Int32
    var workspace: String
    var wRatio: Double
    var hRatio: Double
    var title: String
}

let stateFilePath = "/tmp/aerospace_centered_windows.json"
let aerospaceBin = "/opt/homebrew/bin/aerospace"

let presets: [Preset] = [
    Preset(w: 0.74, h: 0.84),   // 0: 中档（首次居中默认黄金比例）
    Preset(w: 0.56, h: 0.67),   // 1: 小档（缩小紧凑尺寸）
    Preset(w: 0.88, h: 0.92),   // 2: 大档（最大居中尺寸）
]

func loadState() -> [String: TrackedWindow] {
    guard let data = try? Data(contentsOf: URL(fileURLWithPath: stateFilePath)),
          let dict = try? JSONDecoder().decode([String: TrackedWindow].self, from: data) else {
        return [:]
    }
    return dict
}

func saveState(_ state: [String: TrackedWindow]) {
    // Prune entries whose process no longer exists
    let alive = state.filter { (_, entry) in
        kill(entry.pid, 0) == 0 || errno == EPERM
    }
    if let data = try? JSONEncoder().encode(alive) {
        try? data.write(to: URL(fileURLWithPath: stateFilePath), options: .atomic)
    }
}

func runAeroSpace(_ args: [String]) -> String {
    let task = Process()
    task.launchPath = FileManager.default.isExecutableFile(atPath: aerospaceBin) ? aerospaceBin : "/usr/bin/env"
    task.arguments = FileManager.default.isExecutableFile(atPath: aerospaceBin) ? args : (["aerospace"] + args)
    let pipe = Pipe()
    task.standardOutput = pipe
    task.standardError = Pipe()
    do {
        try task.run()
        task.waitUntilExit()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        return String(data: data, encoding: .utf8) ?? ""
    } catch {
        return ""
    }
}

struct AeroWindowInfo {
    let id: String
    let pid: Int32
    let workspace: String
    let layout: String
    let title: String
}

func parseAeroLines(_ output: String) -> [AeroWindowInfo] {
    var result: [AeroWindowInfo] = []
    for raw in output.split(separator: "\n") {
        let parts = raw.split(separator: "|", maxSplits: 4, omittingEmptySubsequences: false)
        guard parts.count >= 4, let pid = Int32(parts[1]) else { continue }
        let title = parts.count >= 5 ? String(parts[4]) : ""
        result.append(AeroWindowInfo(
            id: String(parts[0]),
            pid: pid,
            workspace: String(parts[2]),
            layout: String(parts[3]),
            title: title
        ))
    }
    return result
}

func getFocusedAeroWindow() -> AeroWindowInfo? {
    let out = runAeroSpace(["list-windows", "--focused", "--format", "%{window-id}|%{app-pid}|%{workspace}|%{window-layout}|%{window-title}"])
    return parseAeroLines(out).first
}

func getWorkspaceAeroWindows(_ workspace: String) -> [AeroWindowInfo] {
    let out = runAeroSpace(["list-windows", "--workspace", workspace, "--format", "%{window-id}|%{app-pid}|%{workspace}|%{window-layout}|%{window-title}"])
    return parseAeroLines(out)
}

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

func getString(_ elem: AXUIElement, _ attr: String) -> String? {
    var ref: AnyObject?
    guard AXUIElementCopyAttributeValue(elem, attr as CFString, &ref) == .success else { return nil }
    return ref as? String
}

func setPoint(_ elem: AXUIElement, _ pt: CGPoint) {
    var p = pt
    if let val = AXValueCreate(.cgPoint, &p) {
        AXUIElementSetAttributeValue(elem, kAXPositionAttribute as CFString, val)
    }
}

func setSize(_ elem: AXUIElement, _ sz: CGSize) {
    var s = sz
    if let val = AXValueCreate(.cgSize, &s) {
        AXUIElementSetAttributeValue(elem, kAXSizeAttribute as CFString, val)
    }
}

func findAXWindow(pid: Int32, preferredTitle: String) -> AXUIElement? {
    let appElem = AXUIElementCreateApplication(pid)

    var listRef: AnyObject?
    if AXUIElementCopyAttributeValue(appElem, kAXWindowsAttribute as CFString, &listRef) == .success,
       let wins = listRef as? [AXUIElement], !wins.isEmpty {
        if !preferredTitle.isEmpty {
            if let exact = wins.first(where: { getString($0, kAXTitleAttribute) == preferredTitle }) {
                return exact
            }
        }
        // Fallback to standard non-tiny window
        if let std = wins.first(where: {
            let role = getString($0, kAXSubroleAttribute) ?? ""
            let sz = getSize($0, kAXSizeAttribute) ?? .zero
            return (role == kAXStandardWindowSubrole || role.isEmpty) && sz.width > 120 && sz.height > 80
        }) {
            return std
        }
        return wins.first
    }

    var focusedObj: AnyObject?
    if AXUIElementCopyAttributeValue(appElem, kAXFocusedWindowAttribute as CFString, &focusedObj) == .success,
       let raw = focusedObj {
        return (raw as! AXUIElement)
    }
    return nil
}

func screenMetricsForPoint(_ pt: CGPoint, externalBarHeight: CGFloat) -> (left: CGFloat, top: CGFloat, width: CGFloat, height: CGFloat) {
    var displayCount: UInt32 = 0
    CGGetActiveDisplayList(0, nil, &displayCount)
    var displays = [CGDirectDisplayID](repeating: 0, count: Int(displayCount))
    CGGetActiveDisplayList(displayCount, &displays, &displayCount)

    let mainID = CGMainDisplayID()
    var targetID = mainID
    for d in displays {
        if CGDisplayBounds(d).contains(pt) {
            targetID = d
            break
        }
    }

    let bounds = CGDisplayBounds(targetID)
    let isMain = (targetID == mainID)
    let isBuiltin = CGDisplayIsBuiltin(targetID) != 0

    // Only main display hosts SketchyBar (48px); built-in notch is ~38px; secondary displays have full height
    let topOffset: CGFloat
    if isMain {
        topOffset = isBuiltin ? 38.0 : externalBarHeight
    } else {
        topOffset = isBuiltin ? 38.0 : 25.0
    }

    return (
        left: bounds.minX,
        top: bounds.minY + topOffset,
        width: bounds.width,
        height: bounds.height - topOffset
    )
}

func applyCenteredPreset(_ window: AXUIElement, wRatio: CGFloat, hRatio: CGFloat, externalBarHeight: CGFloat) {
    let curPos = getPoint(window, kAXPositionAttribute) ?? CGPoint.zero
    let curSize = getSize(window, kAXSizeAttribute) ?? CGSize(width: 800, height: 600)
    let center = CGPoint(x: curPos.x + curSize.width / 2.0, y: curPos.y + curSize.height / 2.0)

    let m = screenMetricsForPoint(center, externalBarHeight: externalBarHeight)
    let targetW = round(m.width * wRatio)
    let targetH = round(m.height * hRatio)
    let targetX = round(m.left + (m.width - targetW) / 2.0)
    let targetY = round(m.top + (m.height - targetH) / 2.0)

    setPoint(window, CGPoint(x: targetX, y: targetY))
    setSize(window, CGSize(width: targetW, height: targetH))

    if let actualSize = getSize(window, kAXSizeAttribute) {
        let adjX = round(m.left + (m.width - actualSize.width) / 2.0)
        let adjY = round(m.top + (m.height - actualSize.height) / 2.0)
        setPoint(window, CGPoint(x: adjX, y: adjY))
    }
}

let args = CommandLine.arguments
let mode = args.count > 1 ? args[1] : "cycle"

// -----------------------------------------------------------------------------
// Mode 1: untrack (called when switching window back to tiling)
// -----------------------------------------------------------------------------
if mode == "untrack" {
    var state = loadState()
    if !state.isEmpty, let info = getFocusedAeroWindow() {
        state.removeValue(forKey: info.id)
        saveState(state)
    }
    exit(0)
}

// -----------------------------------------------------------------------------
// Mode 2: restore <workspace> [external_bar_height] (called on workspace switch)
// -----------------------------------------------------------------------------
if mode == "restore" {
    let targetWS = args.count > 2 ? args[2] : ""
    guard !targetWS.isEmpty else { exit(0) }
    let barH: CGFloat = (args.count > 3 && (Double(args[3]) ?? -1) >= 0) ? CGFloat(Double(args[3])!) : 48.0

    var state = loadState()
    if state.isEmpty { exit(0) }

    // Fast exit if no tracked window is associated with this workspace or if we should verify live windows
    let wsWindows = getWorkspaceAeroWindows(targetWS)
    let matches = wsWindows.filter { state[$0.id] != nil }
    if matches.isEmpty { exit(0) }

    // Wait briefly so AeroSpace finishes unhiding and placing windows on the workspace
    usleep(70_000)

    var stateChanged = false
    for winInfo in matches {
        guard var tracked = state[winInfo.id] else { continue }
        if winInfo.layout != "floating" {
            // Window was tiled externally -> stop tracking it
            state.removeValue(forKey: winInfo.id)
            stateChanged = true
            continue
        }
        if tracked.workspace != targetWS {
            tracked.workspace = targetWS
            state[winInfo.id] = tracked
            stateChanged = true
        }
        if let axWin = findAXWindow(pid: winInfo.pid, preferredTitle: winInfo.title) {
            applyCenteredPreset(axWin, wRatio: CGFloat(tracked.wRatio), hRatio: CGFloat(tracked.hRatio), externalBarHeight: barH)
        }
    }

    if stateChanged {
        saveState(state)
    }
    exit(0)
}

// -----------------------------------------------------------------------------
// Mode 3: cycle [external_bar_height] or explicit <wRatio> [hRatio] [barH]
// -----------------------------------------------------------------------------
let isCycle = (mode == "cycle")
let externalBarHeight: CGFloat = {
    if isCycle {
        if args.count > 2, let v = Double(args[2]), v >= 0 { return CGFloat(v) }
        return 48.0
    } else {
        if args.count > 3, let v = Double(args[3]), v >= 0 { return CGFloat(v) }
        if args.count > 2, let v = Double(args[2]), v > 1.0 { return CGFloat(v) }
        return 48.0
    }
}()

// Brief pause so AeroSpace finishes transitioning a tiled window into floating mode
usleep(50_000)

guard let frontApp = NSWorkspace.shared.frontmostApplication else { exit(0) }
let appElement = AXUIElementCreateApplication(frontApp.processIdentifier)

var windowObj: AnyObject?
guard AXUIElementCopyAttributeValue(appElement, kAXFocusedWindowAttribute as CFString, &windowObj) == .success,
      let rawWin = windowObj else {
    exit(0)
}
let window = rawWin as! AXUIElement

let aeroInfo = getFocusedAeroWindow()
var state = loadState()

let chosen: Preset = {
    if !isCycle, let wArg = Double(args[1]), wArg > 0.2, wArg <= 1.0 {
        let hArg = (args.count > 2 && (Double(args[2]) ?? 2.0) <= 1.0) ? (Double(args[2]) ?? wArg) : wArg
        return Preset(w: CGFloat(wArg), h: CGFloat(hArg))
    }

    // If this window was NOT previously tracked as centered (e.g., freshly floated from tiling),
    // always start cleanly on Medium (presets[0])!
    if let info = aeroInfo, let prev = state[info.id] {
        func matchesPrev(_ p: Preset) -> Bool {
            return abs(CGFloat(prev.wRatio) - p.w) <= 0.03 && abs(CGFloat(prev.hRatio) - p.h) <= 0.03
        }
        if matchesPrev(presets[0]) { return presets[1] } // 中 -> 小
        if matchesPrev(presets[1]) { return presets[2] } // 小 -> 大
        if matchesPrev(presets[2]) { return presets[0] } // 大 -> 中
    }

    // Fallback check against current geometry if no AeroSpace ID available
    let curPos = getPoint(window, kAXPositionAttribute) ?? CGPoint.zero
    let curSize = getSize(window, kAXSizeAttribute) ?? CGSize(width: 800, height: 600)
    let center = CGPoint(x: curPos.x + curSize.width / 2.0, y: curPos.y + curSize.height / 2.0)
    let m = screenMetricsForPoint(center, externalBarHeight: externalBarHeight)
    let isCentered = abs(center.x - (m.left + m.width / 2.0)) <= 45.0 && abs(center.y - (m.top + m.height / 2.0)) <= 45.0

    if aeroInfo == nil && isCentered {
        let curW = curSize.width / m.width
        let curH = curSize.height / m.height
        func matchesCur(_ p: Preset) -> Bool {
            return abs(curW - p.w) <= 0.045 && abs(curH - p.h) <= 0.045
        }
        if matchesCur(presets[0]) { return presets[1] }
        if matchesCur(presets[1]) { return presets[2] }
        if matchesCur(presets[2]) { return presets[0] }
    }

    return presets[0]
}()

applyCenteredPreset(window, wRatio: chosen.w, hRatio: chosen.h, externalBarHeight: externalBarHeight)

if let info = aeroInfo {
    state[info.id] = TrackedWindow(
        pid: info.pid,
        workspace: info.workspace,
        wRatio: Double(chosen.w),
        hRatio: Double(chosen.h),
        title: info.title
    )
    saveState(state)
}
