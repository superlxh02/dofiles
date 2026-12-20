import AppKit
import ApplicationServices
import CoreGraphics
import Foundation

// =============================================================================
// center-window — AeroSpace workspace layouts and centered windows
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
//   center-window startup
//     Rebuild the grid after AeroSpace has recreated its layout trees.
//
//   center-window admit
//     Insert the routed AEROSPACE_WINDOW_ID into its final layout in one batch.
//
//   center-window reflow / focus
//     Rebuild layouts only for workspaces whose membership changed.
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

enum CenterOrigin: String, Codable {
    case tile, floating, overflow, pending
}

struct TrackedWindow: Codable, Equatable {
    var pid: Int32
    var workspace: String
    var wRatio: Double
    var hRatio: Double
    var origin: CenterOrigin?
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

func runCommand(_ args: [String]) -> String? {
    let task = Process()
    task.launchPath = FileManager.default.isExecutableFile(atPath: aerospaceBin) ? aerospaceBin : "/usr/bin/env"
    task.arguments = FileManager.default.isExecutableFile(atPath: aerospaceBin) ? args : (["aerospace"] + args)
    let pipe = Pipe()
    task.standardOutput = pipe
    task.standardError = FileHandle.nullDevice
    do {
        let finished = DispatchSemaphore(value: 0)
        task.terminationHandler = { _ in finished.signal() }
        try task.run()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        finished.wait()
        guard task.terminationStatus == 0 else { return nil }
        return String(data: data, encoding: .utf8) ?? ""
    } catch {
        return nil
    }
}

func getFocusedAeroWindow() -> LayoutWindow? {
    snapshot(focused: true)?.first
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

func applyCenteredPreset(_ window: AXUIElement, member: Member, wRatio: CGFloat, hRatio: CGFloat,
                         externalBarHeight: CGFloat, animate: Bool = false, arriving: Bool = false) {
    let curPos = getPoint(window, kAXPositionAttribute) ?? CGPoint.zero
    let curSize = getSize(window, kAXSizeAttribute) ?? CGSize(width: 800, height: 600)
    let center = CGPoint(x: curPos.x + curSize.width / 2.0, y: curPos.y + curSize.height / 2.0)

    let m = screenMetricsForPoint(center, externalBarHeight: externalBarHeight)
    let targetW = round(m.width * wRatio)
    let targetH = round(m.height * hRatio)
    let targetX = round(m.left + (m.width - targetW) / 2.0)
    let targetY = round(m.top + (m.height - targetH) / 2.0)

    let from = CGRect(origin: curPos, size: curSize)
    let to = CGRect(x: targetX, y: targetY, width: targetW, height: targetH)
    let motion = animate && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    let start = motion && arriving ? entrance(window, from: from, to: to) : from
    if start == to { return }
    let move = TileMove(member: member, window: window, from: start, to: to)
    if motion && move.changed {
        AXUIElementSetMessagingTimeout(window, 0.035)
        guard animateMoves([move]) else { return }
    } else {
        move.apply(1)
    }

    if let actualSize = getSize(window, kAXSizeAttribute), actualSize != to.size {
        let adjX = round(m.left + (m.width - actualSize.width) / 2.0)
        let adjY = round(m.top + (m.height - actualSize.height) / 2.0)
        setPoint(window, CGPoint(x: adjX, y: adjY))
    }
}

func snapshot(focused: Bool = false) -> [LayoutWindow]? {
    let format = "%{window-id}|%{app-pid}|%{workspace}|%{window-layout}|%{workspace-is-visible}|%{window-is-fullscreen}|%{monitor-appkit-nsscreen-screens-id}"
    guard let output = runCommand(["list-windows", focused ? "--focused" : "--all", "--format", format]) else { return nil }
    return output.split(separator: "\n").compactMap { line in
        let parts = line.split(separator: "|", omittingEmptySubsequences: false)
        guard parts.count == 7, UInt32(parts[0]) != nil, let pid = Int32(parts[1]) else { return nil }
        return LayoutWindow(member: Member(id: String(parts[0]), pid: pid), workspace: String(parts[2]),
                            floating: parts[3] == "floating", visible: parts[4] == "true",
                            screenIndex: (Int(parts[6]) ?? 0) - 1, fullscreen: parts[5] == "true")
    }
}

// Operate on the target workspace by ID, never by switching the user's focus.
func arrange(_ ws: String, ordered: [Member], keepGrid: Bool, windows: [LayoutWindow],
             state: inout [String: TrackedWindow]) -> Bool {
    guard !ws.contains("'"), !ordered.isEmpty else { return false }
    let target = "--workspace '\(ws)'"
    let tiles = Array(ordered.prefix(4))
    var commands: [String] = []
    for win in windows {
        let shouldFloat = !tiles.contains(win.member)
        guard win.floating != shouldFloat else { continue }
        commands.append("layout --window-id \(win.member.id) " + (win.floating ? "tiling" : "floating"))
    }
    // With one tile AeroSpace already fills the available area.
    if tiles.count == 1 && commands.isEmpty { return true }
    if tiles.count > 1 && !(keepGrid && commands.isEmpty) {
        commands += ["flatten-workspace-tree \(target)", "layout \(target) --root h_tiles"]
        // The row [1, 3, 2, 4] becomes two vertical columns [1, 3] and [2, 4].
        // Flattening preserves tree order, which can differ from creation order.
        // Move each desired head to the left boundary before building the two columns.
        var row = tiles
        if row.count >= 3 { row.swapAt(1, 2) }
        for win in row.dropLast().reversed() {
            commands += Array(repeating: "swap --window-id \(win.id) left", count: row.count - 1)
        }
        if row.count >= 3 {
            commands.append("join-with --window-id \(row[0].id) right")
        }
        if row.count == 4 {
            commands.append("join-with --window-id \(row[2].id) right")
        }
        commands.append("balance-sizes \(target)")
    }
    if !commands.isEmpty && runCommand(["eval", commands.joined(separator: "; ")]) == nil {
        return false
    }

    for win in tiles { state.removeValue(forKey: win.id) }
    for win in ordered.dropFirst(4) {
        if state[win.id]?.origin == .overflow { continue }
        state[win.id] = TrackedWindow(pid: win.pid, workspace: ws, wRatio: Double(presets[0].w),
                                     hRatio: Double(presets[0].h), origin: .overflow)
    }
    return true
}

// macOS can clamp an offscreen window to the shorter adjacent display. Only
// repair a visible, full-width tile that is still too short after switching.
// Read the actual frame first so the normal case requires no AX calls.
func repairShortTile(_ member: Member, workspace: String) {
    guard let frame = visibleFrame(member) else { return }
    var display = CGDirectDisplayID()
    var count: UInt32 = 0
    guard CGGetDisplaysWithPoint(CGPoint(x: frame.midX, y: frame.midY), 1, &display, &count) == .success,
          count == 1 else { return }
    let screen = CGDisplayBounds(display)
    // The configured left, right and bottom gaps are equal.
    let gap = frame.minX - screen.minX
    let height = screen.maxY - gap - frame.minY
    guard (0...64).contains(gap), abs(screen.maxX - frame.maxX - gap) <= 2,
          (0...100).contains(frame.minY - screen.minY), height > frame.height + 8,
          let visible = snapshot()?.filter({ $0.workspace == workspace && !$0.floating }),
          visible.count == 1, visible[0].member == member, visible[0].visible, !visible[0].fullscreen,
          let window = findAXWindow(pid: member.pid, id: member.id),
          getPoint(window, kAXPositionAttribute) == frame.origin,
          getSize(window, kAXSizeAttribute) == frame.size else { return }
    AXUIElementSetMessagingTimeout(window, 0.15)
    setSize(window, CGSize(width: frame.width, height: height))
}

// Callbacks for a group of windows can start out of order. Publish each ID
// before acquiring the lock so one snapshot can admit the whole group.
func admissionFile(_ id: String) -> URL {
    orderPath.appendingPathExtension("admit-" + id)
}

func reflow(startup: Bool = false, restoring: String? = nil, admitting: String? = nil, barHeight: CGFloat = 48) {
    let previous = loadOrder()
    let saved = loadState()
    if let ws = restoring, let members = previous[ws], members.count == 1,
       !saved.values.contains(where: { $0.workspace == ws }) {
        repairShortTile(members[0], workspace: ws)
        return
    }
    guard let all = snapshot() else { return }
    if let restoring, !all.contains(where: { $0.workspace == restoring }),
       let port = CFMessagePortCreateRemote(nil, "local.dofiles.layout-events.\(getuid())" as CFString) {
        CFMessagePortSendRequest(port, 2, Data(restoring.utf8) as CFData, 0, 0, nil, nil)
    }
    var state = saved.filter { id, entry in
        all.contains { $0.member.id == id && $0.member.pid == entry.pid && $0.floating }
    }
    var batch: [URL] = []
    if let admitting {
        for win in all {
            let id = win.member.id
            let marker = admissionFile(id)
            guard id == admitting || FileManager.default.fileExists(atPath: marker.path) else { continue }
            batch.append(marker)
            // Keep waiting windows in state while a peer is fullscreen.
            if win.floating && state[id] == nil {
                state[id] = TrackedWindow(pid: win.member.pid, workspace: win.workspace,
                                          wRatio: 0, hRatio: 0, origin: .pending)
            }
        }
    }
    var next: [String: [Member]] = [:]
    // Ignore native floating dialogs, popovers and deliberately floated tools.
    let managed = all.filter { window in
        if !window.floating { return true }
        guard let entry = state[window.member.id] else { return false }
        return entry.origin == .tile || entry.origin == .overflow || entry.origin == .pending
    }
    var animateCenter = Set<String>()
    var toCenter = Set<String>()
    var raise = Set<String>()
    if let restoring { toCenter.insert(restoring) }
    for (ws, windows) in Dictionary(grouping: managed, by: { $0.workspace }) {
        let old = previous[ws] ?? []
        let members = windows.map(\.member)
        let kept = old.filter { members.contains($0) }
        let added = members.filter { !kept.contains($0) }.sorted { UInt32($0.id)! < UInt32($1.id)! }
        let ordered = kept + added
        next[ws] = old
        if windows.contains(where: { $0.fullscreen }) { continue }
        if startup || ordered != old || windows.contains(where: { state[$0.member.id]?.origin == .pending }) {
            // A lone manually centered window stays centered until a peer arrives.
            let manual = ordered.count == 1 && state[ordered[0].id]?.origin == .tile
            if !manual {
                let keepGrid = !startup && old.count >= 4 && ordered.prefix(4) == old.prefix(4)
                if !startup && windows[0].visible && ordered != old {
                    if !keepGrid && !added.isEmpty {
                        animateLayout(ordered, windows: windows, arriving: added, screenIndex: windows[0].screenIndex)
                    }
                    if ordered.count > 4, let last = added.last { animateCenter.insert(last.id) }
                }
                guard arrange(ws, ordered: ordered, keepGrid: keepGrid, windows: windows,
                              state: &state) else { continue }
            }
            next[ws] = ordered
            toCenter.insert(ws)
        }
        // Raise only the newest overflow window, without fighting future clicks.
        if ordered.count > 4, let last = ordered.last { raise.insert(last.id) }
    }
    // Restore manually centered native floats without including them in the grid.
    for win in all where win.visible && !win.fullscreen && toCenter.contains(win.workspace) {
        let member = win.member
        guard var entry = state[member.id], entry.origin != .pending else { continue }
        entry.workspace = win.workspace
        state[member.id] = entry
        if let window = findAXWindow(pid: member.pid, id: member.id) {
            applyCenteredPreset(window, member: member, wRatio: entry.wRatio, hRatio: entry.hRatio,
                                externalBarHeight: barHeight, animate: animateCenter.contains(member.id), arriving: true)
            if raise.contains(member.id) && entry.origin == .overflow {
                AXUIElementPerformAction(window, kAXRaiseAction as CFString)
            }
        }
    }
    if next != previous, let data = try? JSONEncoder().encode(next) {
        try? data.write(to: orderPath, options: .atomic)
    }
    if saved != state { saveState(state) }
    for marker in batch { try? FileManager.default.removeItem(at: marker) }
    if let ws = restoring, let members = next[ws], members.count == 1, state[members[0].id] == nil {
        repairShortTile(members[0], workspace: ws)
    }
}

// IPC carries only transaction, layout, and direction metadata. No pixels.
// An unavailable or slow helper must not prevent a real AeroSpace command.
struct Motion {
    let port: CFMessagePort
    let data: Data

    static func begin(screen: Int, direction: Int) -> Motion? {
        let name = "local.dofiles.workspace-motion.\(getuid())" as CFString
        guard screen > 0, let port = CFMessagePortCreateRemote(nil, name) else { return nil }
        let request: [String: Any] = [
            "token": UUID().uuidString, "screen": screen, "direction": direction,
            "windows": [Int]()
        ]
        guard let data = try? JSONSerialization.data(withJSONObject: request) else { return nil }
        let scene = Motion(port: port, data: data)
        if scene.send(1) { return scene }
        // A late reply must not leave a stale panel until the watchdog fires.
        CFMessagePortSendRequest(port, 3, data as CFData, 0, 0, nil, nil)
        return nil
    }

    @discardableResult
    func send(_ action: Int32) -> Bool {
        var answer: Unmanaged<CFData>?
        let status = CFMessagePortSendRequest(port, action, data as CFData, 0.01, 0.125,
                                             CFRunLoopMode.defaultMode.rawValue, &answer)
        guard let answer else { return false }
        let bytes = answer.takeRetainedValue() as Data
        return status == 0 && bytes.first == 1
    }
}

func switchWorkspace(_ args: [String]) -> Int32 {
    guard let verb = args.first else { return 2 }
    let command: [String]
    switch verb {
    case "workspace-back-and-forth" where args.count == 1: command = args
    case "workspace", "summon-workspace":
        guard args.count == 2 else { return 2 }
        command = args
    case "focus" where args.count == 3 && UInt32(args[1]) != nil:
        command = ["focus", "--window-id", args[1]]
    default: return 2
    }
    var scene: Motion?
    let format = "%{workspace}|%{workspace-is-focused}|%{monitor-appkit-nsscreen-screens-id}|%{workspace-is-visible}"
    if let list = runCommand(["list-workspaces", "--all", "--format", format]) {
        let rows = list.split(separator: "\n").map { $0.split(separator: "|") }.filter { $0.count == 4 }
        let current = rows.first { $0[1] == "true" }
        let dest = args.count > 1 ? args[args.count - 1] : nil
        let target = dest.flatMap { ws in rows.first { $0[0] == ws } }
        let screen = verb == "summon-workspace" ? current : target ?? current
        if target?[1] != "true", target?[3] != "true" || verb == "summon-workspace",
           let current, let screen, let index = Int(screen[2]) {
            let direction = dest.map { String(current[0]).localizedStandardCompare($0) == .orderedAscending ? 1 : -1 } ?? 0
            scene = Motion.begin(screen: index, direction: direction)
        }
    }
    let ok = runCommand(command) != nil
    scene?.send(ok ? 2 : 3)
    return ok ? 0 : 1
}

let args = CommandLine.arguments
let mode = args.count > 1 ? args[1] : "cycle"
// kitty still owns the native window here, even when the shell used exit.
if mode == "kitty-close" || mode == "kitty-open" {
    guard args.count == 3, UInt32(args[2]) != nil,
          let port = CFMessagePortCreateRemote(nil, "local.dofiles.layout-events.\(getuid())" as CFString) else { exit(0) }
    let payload = Data("\(getppid())|\(args[2])".utf8)
    var reply: Unmanaged<CFData>?
    CFMessagePortSendRequest(port, mode == "kitty-close" ? 1 : 3, payload as CFData, 0, 0.032, CFRunLoopMode.defaultMode.rawValue, &reply)
    reply?.release()
    exit(0)
}
if mode == "switch" { exit(switchWorkspace(Array(args.dropFirst(2)))) }

// -----------------------------------------------------------------------------
// Window callbacks run after routing. Only opportunistic focus refreshes can
// be skipped when a layout update is already running.
let isLayoutEvent = ["reflow", "restore", "startup", "admit", "focus"].contains(mode)
let eventID = ProcessInfo.processInfo.environment["AEROSPACE_WINDOW_ID"]
if mode == "focus" {
    // New windows have their own routed callback. Only check for a closed peer
    // when focus returns to a previously known group of tiles.
    guard let eventID, let peers = loadOrder().values.first(where: { group in
        group.count > 1 && group.contains { $0.id == eventID }
    }) else { exit(0) }
    guard peers.contains(where: { $0.id != eventID && visibleFrame($0) == nil }) else { exit(0) }
}
var ticket: URL?
if mode == "admit", let eventID, UInt32(eventID) != nil {
    let marker = admissionFile(eventID)
    if FileManager.default.createFile(atPath: marker.path, contents: nil) { ticket = marker }
}
let lockFile = orderPath.appendingPathExtension("lock")
let lockFD = open(lockFile.path, O_CREAT | O_RDWR | O_NOFOLLOW, 0o600)
guard lockFD >= 0 else { exit(1) }
if mode == "focus" {
    guard flock(lockFD, LOCK_EX | LOCK_NB) == 0 else { exit(0) }
} else if flock(lockFD, LOCK_EX) != 0 { exit(1) }

if isLayoutEvent {
    // A previous callback may already have applied this window's layout.
    if let ticket, !FileManager.default.fileExists(atPath: ticket.path) { exit(0) }
    reflow(startup: mode == "startup", restoring: mode == "restore" && args.count > 2 ? args[2] : nil,
           admitting: mode == "admit" ? eventID : nil,
           barHeight: args.count > 3 ? Double(args[3]) ?? 48 : 48)
    if let ticket { try? FileManager.default.removeItem(at: ticket) }
    exit(0)
}

// untrack (called when switching window back to tiling)
// -----------------------------------------------------------------------------
if mode == "untrack" {
    var state = loadState()
    if !state.isEmpty, let info = getFocusedAeroWindow() {
        state.removeValue(forKey: info.member.id)
        saveState(state)
    }
    exit(0)
}

// -----------------------------------------------------------------------------
// cycle [external_bar_height] or explicit <wRatio> [hRatio] [barH]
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

// Remember whether the window was tiled before centering it. A native float
// should never become a grid member just because the user pressed Ctrl+Option+C.
guard let info = getFocusedAeroWindow(), !info.fullscreen else { exit(0) }
let member = info.member
guard let window = findAXWindow(pid: member.pid, id: member.id) else { exit(0) }
var state = loadState()
let previous = state[member.id].flatMap { $0.pid == member.pid ? $0 : nil }
if !info.floating {
    guard runCommand(["layout", "--window-id", member.id, "floating"]) != nil else { exit(1) }
    usleep(50_000)
}

let chosen: Preset = {
    if !isCycle, let wArg = Double(args[1]), wArg > 0.2, wArg <= 1.0 {
        let hArg = (args.count > 2 && (Double(args[2]) ?? 2.0) <= 1.0) ? (Double(args[2]) ?? wArg) : wArg
        return Preset(w: CGFloat(wArg), h: CGFloat(hArg))
    }

    // Newly centered windows start at the medium preset.
    if let prev = previous {
        func matchesPrev(_ p: Preset) -> Bool {
            return abs(CGFloat(prev.wRatio) - p.w) <= 0.03 && abs(CGFloat(prev.hRatio) - p.h) <= 0.03
        }
        if matchesPrev(presets[0]) { return presets[1] } // 中 -> 小
        if matchesPrev(presets[1]) { return presets[2] } // 小 -> 大
        if matchesPrev(presets[2]) { return presets[0] } // 大 -> 中
    }

    return presets[0]
}()

applyCenteredPreset(window, member: member, wRatio: chosen.w, hRatio: chosen.h,
                    externalBarHeight: externalBarHeight, animate: true)

state[member.id] = TrackedWindow(pid: member.pid, workspace: info.workspace,
                                 wRatio: Double(chosen.w), hRatio: Double(chosen.h),
                                 origin: info.floating ? (previous?.origin ?? .floating) : .tile)
saveState(state)
