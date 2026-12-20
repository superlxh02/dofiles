// Run manually for the external main display + right-hand MacBook screen setup.
// Keep AeroSpace's lower-right hiding position outside the shorter display.
import CoreGraphics
import Foundation

func require(_ condition: Bool, _ message: String) {
    guard condition else {
        FileHandle.standardError.write(Data((message + "\n").utf8))
        exit(1)
    }
}

let args = CommandLine.arguments.dropFirst()
let action = args.first ?? "status"
require(args.count <= 1 && ["status", "apply", "reset"].contains(action),
        "用法  swift aerospace/align-displays.swift [status|apply|reset]")

let mainID = CGMainDisplayID()
let main = CGDisplayBounds(mainID)
var ids = [CGDirectDisplayID](repeating: 0, count: 16)
var count: UInt32 = 0
require(CGGetActiveDisplayList(UInt32(ids.count), &ids, &count) == .success, "无法读取显示器列表")
let screens = ids.prefix(Int(count))
let candidates = screens.filter { CGDisplayIsBuiltin($0) != 0 && CGDisplayBounds($0).minX == main.maxX }
require(candidates.count == 1 && CGDisplayIsBuiltin(mainID) == 0,
        "仅适用于 MacBook 内屏在外接主屏右侧的排列")

let laptop = candidates[0]
let current = CGDisplayBounds(laptop)
let offset = main.maxY - current.maxY
let clearance: CGFloat = 32
print("内屏下沿比主屏下沿高 \(Int(offset)) 点")
if action == "status" { exit(0) }
require(offset == 0 || offset == clearance, "检测到其他自定义偏移，已保留原有排列")
let target: CGFloat = action == "apply" ? clearance : 0
if offset == target { exit(0) }
let next = current.offsetBy(dx: 0, dy: offset - target)
require(screens.allSatisfy { $0 == laptop || next.intersection(CGDisplayBounds($0)).isEmpty },
        "调整后会与其他显示器重叠，已取消")

var transaction: CGDisplayConfigRef?
require(CGBeginDisplayConfiguration(&transaction) == .success, "无法开始调整显示器排列")
if CGConfigureDisplayOrigin(transaction, laptop, Int32(next.minX), Int32(next.minY)) != .success {
    CGCancelDisplayConfiguration(transaction)
    require(false, "无法设置内屏位置")
}
require(CGCompleteDisplayConfiguration(transaction, .permanently) == .success, "无法保存显示器排列")
print("已保存，内屏下沿比主屏下沿高 \(Int(target)) 点")
