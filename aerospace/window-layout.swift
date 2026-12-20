// Shared geometry and AX operations for the creation observer and AeroSpace
// callbacks. scripts/sync.sh builds each executable with this source first.
import AppKit
import ApplicationServices
import CoreGraphics
import Foundation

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

// Match exact AeroSpace window IDs even if several windows have the same title.
@_silgen_name("_AXUIElementGetWindow")
func axWindowID(_ window: AXUIElement, _ id: UnsafeMutablePointer<CGWindowID>) -> AXError

func findAXWindow(pid: Int32, id: String) -> AXUIElement? {
    let app = AXUIElementCreateApplication(pid)
    AXUIElementSetMessagingTimeout(app, 0.15)
    var list: AnyObject?
    guard let target = UInt32(id),
          AXUIElementCopyAttributeValue(app, kAXWindowsAttribute as CFString, &list) == .success,
          let windows = list as? [AXUIElement] else { return nil }
    return windows.first { window in
        var number: CGWindowID = 0
        return axWindowID(window, &number) == .success && number == target
    }
}

// Remember arrival order independently of AeroSpace's changing tree traversal order.
// A window brought from another workspace is a new arrival here, even with an older ID.
struct Member: Codable, Equatable {
    let id: String
    let pid: Int32
}

struct LayoutWindow {
    let member: Member
    let workspace: String
    let floating: Bool
    let visible: Bool
    let screenIndex: Int
    let fullscreen: Bool
}

let orderPath = FileManager.default.temporaryDirectory.appendingPathComponent("aerospace-layout-order.json")

// Use the same order and gap values as the tree built by arrange(). Keep the
// window manager responsible for the final pixel rounding and minimum sizes.
func tileFrames(_ screen: NSScreen, count: Int) -> [CGRect] {
    let visible = screen.visibleFrame
    let top = NSScreen.screens[0].frame.maxY - visible.maxY
    let inset: CGFloat = screen.safeAreaInsets.top > 0 ? 10 : (screen == NSScreen.screens[0] ? 48 : 15)
    let gap: CGFloat = 15
    let area = CGRect(x: visible.minX + gap, y: top + inset, width: visible.width - 2*gap,
                      height: visible.height - inset - gap - 1)
    if count == 1 { return [area] }
    let w = (area.width - gap) / 2, h = (area.height - gap) / 2
    return (0..<min(count,4)).map { i in
        let split = count == 4 || (count == 3 && i != 1)
        return CGRect(x: i % 2 == 0 ? area.minX : area.maxX - w,
                      y: i < 2 ? area.minY : area.maxY - h,
                      width: w, height: split ? h : area.height).integral
    }
}

struct TileMove {
    let member: Member
    let window: AXUIElement
    let from: CGRect
    let to: CGRect
    var changed: Bool {
        max(abs(from.minX-to.minX), abs(from.minY-to.minY),
            abs(from.width-to.width), abs(from.height-to.height)) > 3
    }

    func apply(_ fraction: CGFloat) {
        func mix(_ a: CGFloat, _ b: CGFloat) -> CGFloat { round(a + (b - a) * fraction) }
        let point = CGPoint(x: mix(from.minX, to.minX), y: mix(from.minY, to.minY))
        let size = CGSize(width: mix(from.width, to.width), height: mix(from.height, to.height))
        if from.width > to.width || from.height > to.height { setSize(window, size) }
        if from.origin != to.origin { setPoint(window, point) }
        if from.size != to.size && from.width <= to.width && from.height <= to.height { setSize(window, size) }
    }
}

// Some apps restore their last full-size frame. Bound the entrance to the
// destination tile, preserving a smaller native window's actual size.
func entrance(_ window: AXUIElement, from: CGRect, to: CGRect, first: Bool = false) -> CGRect {
    // An already-painted maximized launch may arrive too late for the
    // creation observer. Avoid collapsing it to a tiny window and back.
    let restored = first && from.width >= to.width * 0.95 && from.height >= to.height * 0.95
    let scale: CGFloat = restored ? 0.93 : 0.79
    let size = CGSize(width: min(from.width, round(to.width * scale)),
                      height: min(from.height, round(to.height * scale)))
    // Don't teleport small windows across the desktop before interpolating.
    if size == from.size { return from }
    let origin = CGPoint(x: round(to.midX - size.width/2), y: round(to.midY - size.height/2 + (restored ? 0 : to.height * 0.035)))
    setSize(window, size)
    if from.origin != origin { setPoint(window, origin) }
    return CGRect(origin: getPoint(window, kAXPositionAttribute) ?? origin,
                  size: getSize(window, kAXSizeAttribute) ?? size)
}

func animateLayout(_ ordered: [Member], windows: [LayoutWindow], arriving: [Member], screenIndex: Int) {
    guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion,
          NSScreen.screens.indices.contains(screenIndex) else { return }
    let screen = NSScreen.screens[screenIndex]
    let targets = tileFrames(screen, count: ordered.count)
    var moves: [TileMove] = []
    // AeroSpace periodically reapplies the current tile tree. Moving an
    // existing tile via AX would make it snap back mid-animation. Move the
    // incoming floats, then commit all tile sizes together in arrange().
    for (member, to) in zip(ordered, targets) where windows.contains(where: { $0.member == member && $0.floating }) {
        guard let window = findAXWindow(pid: member.pid, id: member.id) else { continue }
        AXUIElementSetMessagingTimeout(window, 0.035)
        guard let p = getPoint(window, kAXPositionAttribute), let s = getSize(window, kAXSizeAttribute) else { continue }
        let from = CGRect(origin: p, size: s)
        let center = CGPoint(x: from.midX, y: NSScreen.screens[0].frame.maxY - from.midY)
        guard screen.frame.contains(center) else { continue }
        // The creation callback may have already reached this tile.
        guard TileMove(member: member, window: window, from: from, to: to).changed else { continue }
        let start = arriving.contains(member) ? entrance(window, from: from, to: to, first: ordered.count == 1) : from
        let move = TileMove(member: member, window: window, from: start, to: to)
        if move.changed { moves.append(move) }
    }
    if !moves.isEmpty { _ = animateMoves(moves) }
}

// Keep translucent windows composited by macOS throughout the resize. Stop
// writing frames when AeroSpace parks a window during a workspace switch.
func animateMoves(_ moves: [TileMove]) -> Bool {
    let displays = NSScreen.screens.map { $0.frame }
    let start = ProcessInfo.processInfo.systemUptime
    let duration = 0.155
    var t: Double = 0
    repeat {
        let now = ProcessInfo.processInfo.systemUptime
        t = min(1, (now-start+0.009)/duration)
        let progress = 1 - pow(1 - t, 3)
        for move in moves {
            guard let frame = visibleFrame(move.member),
                  let screen = displays.first(where: { $0.contains(CGPoint(x: move.to.midX, y: displays[0].maxY - move.to.midY)) }),
                  screen.contains(CGPoint(x: frame.midX, y: displays[0].maxY - frame.midY)) else { return false }
            move.apply(progress)
        }
        let delay = 1.0/60 - (ProcessInfo.processInfo.systemUptime-now)
        if t < 1 && delay > 0 { usleep(useconds_t(delay*1e6)) }
    } while t < 1
    return true
}

func loadOrder() -> [String: [Member]] {
    guard let data = try? Data(contentsOf: orderPath) else { return [:] }
    return (try? JSONDecoder().decode([String: [Member]].self, from: data)) ?? [:]
}

func visibleFrame(_ member: Member) -> CGRect? {
    guard let id = UInt32(member.id),
          let info = (CGWindowListCopyWindowInfo(.optionIncludingWindow, id) as? [[String: Any]])?.first,
          let bounds = info[kCGWindowBounds as String] as? NSDictionary else { return nil }
    return CGRect(dictionaryRepresentation: bounds)
}
