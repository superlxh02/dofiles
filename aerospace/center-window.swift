import AppKit
import ApplicationServices
import Foundation

// Usage:
//   center-window cycle [external_bar_height]
//     Cycles the focused window cleanly through 3 centered presets:
//       1) Medium (Default sweet spot):    74% W x 84% H
//       2) Small  (Compact):               56% W x 67% H
//       3) Large  (Expanded focus):        88% W x 92% H
//   center-window <wRatio> [hRatio] [external_bar_height]
//     Sets an explicit centered ratio directly.

struct Preset {
    let w: CGFloat
    let h: CGFloat
}

let presets: [Preset] = [
    Preset(w: 0.74, h: 0.84),   // 0: 中档（首次居中默认黄金比例）
    Preset(w: 0.56, h: 0.67),   // 1: 小档（缩小紧凑尺寸）
    Preset(w: 0.88, h: 0.92),   // 2: 大档（最大居中尺寸）
]

let args = CommandLine.arguments
let isCycle = (args.count <= 1 || args[1] == "cycle")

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
usleep(45_000)

guard let frontApp = NSWorkspace.shared.frontmostApplication else { exit(0) }
let appElement = AXUIElementCreateApplication(frontApp.processIdentifier)

var windowObj: AnyObject?
guard AXUIElementCopyAttributeValue(appElement, kAXFocusedWindowAttribute as CFString, &windowObj) == .success,
      let rawWin = windowObj else {
    exit(0)
}
let window = rawWin as! AXUIElement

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

guard let primaryScreen = NSScreen.screens.first else { exit(0) }
let primaryHeight = primaryScreen.frame.height

let curPos = getPoint(window, kAXPositionAttribute) ?? CGPoint.zero
let curSize = getSize(window, kAXSizeAttribute) ?? CGSize(width: 800, height: 600)
let winCenterCG = CGPoint(x: curPos.x + curSize.width / 2.0, y: curPos.y + curSize.height / 2.0)

func screenFrameCG(_ s: NSScreen) -> CGRect {
    let f = s.frame
    return CGRect(x: f.minX, y: primaryHeight - f.maxY, width: f.width, height: f.height)
}

func screenVisibleCG(_ s: NSScreen) -> CGRect {
    let vf = s.visibleFrame
    return CGRect(x: vf.minX, y: primaryHeight - vf.maxY, width: vf.width, height: vf.height)
}

let targetScreen = NSScreen.screens.first { screenFrameCG($0).contains(winCenterCG) }
    ?? NSScreen.main
    ?? primaryScreen

let fullCG = screenFrameCG(targetScreen)
let visCG = screenVisibleCG(targetScreen)

var hasNotch = false
if #available(macOS 12.0, *) {
    hasNotch = targetScreen.safeAreaInsets.top > 0
}

let usableTop = hasNotch ? visCG.minY : max(visCG.minY, fullCG.minY + externalBarHeight)
let usableLeft = visCG.minX
let usableWidth = visCG.width
let usableHeight = visCG.maxY - usableTop
let usableCenterX = usableLeft + usableWidth / 2.0
let usableCenterY = usableTop + usableHeight / 2.0

let chosen: Preset = {
    if !isCycle, let wArg = Double(args[1]), wArg > 0.2, wArg <= 1.0 {
        let hArg = (args.count > 2 && (Double(args[2]) ?? 2.0) <= 1.0) ? (Double(args[2]) ?? wArg) : wArg
        return Preset(w: CGFloat(wArg), h: CGFloat(hArg))
    }

    let curWRatio = curSize.width / usableWidth
    let curHRatio = curSize.height / usableHeight
    let isCentered = abs(winCenterCG.x - usableCenterX) <= 45.0 && abs(winCenterCG.y - usableCenterY) <= 45.0

    func matches(_ p: Preset) -> Bool {
        return abs(curWRatio - p.w) <= 0.045 && abs(curHRatio - p.h) <= 0.045
    }

    if isCentered {
        if matches(presets[0]) { return presets[1] } // 中 -> 小
        if matches(presets[1]) { return presets[2] } // 小 -> 大
        if matches(presets[2]) { return presets[0] } // 大 -> 中
    }
    // Default first press (from tiled or uncentered): 中档（黄金比例）
    return presets[0]
}()

let targetW = round(usableWidth * chosen.w)
let targetH = round(usableHeight * chosen.h)
let targetX = round(usableLeft + (usableWidth - targetW) / 2.0)
let targetY = round(usableTop + (usableHeight - targetH) / 2.0)

setPoint(window, CGPoint(x: targetX, y: targetY))
setSize(window, CGSize(width: targetW, height: targetH))

if let actualSize = getSize(window, kAXSizeAttribute) {
    let adjX = round(usableLeft + (usableWidth - actualSize.width) / 2.0)
    let adjY = round(usableTop + (usableHeight - actualSize.height) / 2.0)
    setPoint(window, CGPoint(x: adjX, y: adjY))
}
