import AppKit
import CoreGraphics
import QuartzCore

// One-shot, in-memory stills. No stream, audio, files, or frame data over IPC.
// Use the synchronous CoreGraphics API when available. Each transaction must
// capture the old tree before AeroSpace is allowed to commit the new one.
private typealias Snapshot = @convention(c) (CGRect, CGWindowListOption, CGWindowID, CGWindowImageOption) -> Unmanaged<CGImage>?
private let snapshot = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGWindowListCreateImage").map {
    unsafeBitCast($0, to: Snapshot.self)
}
private func capture(_ rect: CGRect, _ option: CGWindowListOption, _ id: CGWindowID = 0) -> CGImage? {
    guard CGPreflightScreenCaptureAccess() else { return nil }
    return snapshot?(rect, option, id, [.boundsIgnoreFraming, .bestResolution])?.takeRetainedValue()
}

private struct Request: Decodable {
    let token: String
    let screen: Int
    let direction: Int
    let windows: [CGWindowID]
    let waitForRelease: Bool?
}

private func frames(_ ids: [CGWindowID], in area: CGRect) -> [(CGWindowID, CGRect)] {
    let windows = CGWindowListCopyWindowInfo(.optionOnScreenOnly, 0) as? [[String: Any]] ?? []
    return windows.compactMap { info in
        guard let id = info[kCGWindowNumber as String] as? CGWindowID, ids.contains(id),
              let bounds = info[kCGWindowBounds as String] as? NSDictionary,
              let frame = CGRect(dictionaryRepresentation: bounds),
              area.contains(CGPoint(x: frame.midX, y: frame.midY)) else { return nil }
        return (id, frame)
    }
}

private final class Scene {
    let request: Request
    let area: CGRect
    let panel: NSPanel
    let root = CALayer()
    let direction: CGFloat
    var tiles: [CGWindowID: CALayer] = [:]
    var outgoing: CALayer?

    init(_ request: Request, screen: NSScreen, direction: CGFloat) {
        self.request = request
        self.direction = direction
        var rect = screen.frame
        let top = request.screen == 1 ? max(46, screen.safeAreaInsets.top) : screen.frame.maxY - screen.visibleFrame.maxY
        rect.size.height -= top
        area = CGRect(x: rect.minX, y: NSScreen.screens[0].frame.maxY - rect.maxY, width: rect.width, height: rect.height)
        panel = NSPanel(contentRect: rect, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle, .transient]
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        panel.animationBehavior = .none
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.isReleasedWhenClosed = false
        let view = NSView(frame: CGRect(origin: .zero, size: rect.size))
        view.layer = root
        view.wantsLayer = true
        root.masksToBounds = true
        root.contentsScale = screen.backingScaleFactor
        panel.contentView = view
    }

    func local(_ frame: CGRect) -> CGRect {
        CGRect(x: frame.minX-area.minX, y: area.maxY-frame.maxY, width: frame.width, height: frame.height)
    }

    func layer(_ image: CGImage, _ frame: CGRect) -> CALayer {
        let tile = CALayer()
        tile.contents = image
        tile.contentsScale = root.contentsScale
        tile.frame = frame
        root.addSublayer(tile)
        return tile
    }

    func prepare() -> Bool {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit(); CATransaction.flush() }
        if request.windows.isEmpty {
            guard let image = capture(area, .optionOnScreenOnly) else { return false }
            outgoing = layer(image, local(area))
        } else {
            // Only cover the closing windows. Use their on-screen appearance
            // so that translucent terminals keep their original blur.
            for (id, rect) in frames(request.windows, in: area).reversed() {
                let frame = rect.intersection(area)
                guard !frame.isEmpty, let image = capture(frame, .optionOnScreenOnly) else { continue }
                let tile = layer(image, local(frame))
                tile.masksToBounds = true
                tile.cornerRadius = 10
                tiles[id] = tile
            }
            guard !tiles.isEmpty else { return false }
            // Present an identical still before the OS removes the window.
            // Waiting for destruction here exposes the desktop for 1–2 frames.
            // Only the actual disappearance starts a shrink animation.
        }
        panel.orderFrontRegardless()
        panel.displayIfNeeded()
        return true
    }

    func play() -> Bool {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        let slide = outgoing != nil
        let duration = slide ? 0.18 : 0.24
        var start = CACurrentMediaTime()
        func move(_ layer: CALayer, _ key: String, from: Any, to: Any) {
            let anim = CABasicAnimation(keyPath: key)
            anim.fromValue = from
            anim.toValue = to
            anim.duration = duration
            anim.beginTime = start
            anim.timingFunction = slide ? CAMediaTimingFunction(controlPoints: 0.22, 0.78, 0.21, 1)
                                        : CAMediaTimingFunction(controlPoints: 0.32, 0.05, 0.25, 1)
            layer.add(anim, forKey: key)
        }
        if let outgoing {
            guard let next = capture(area, .optionOnScreenBelowWindow, CGWindowID(panel.windowNumber)) else { return false }
            let incoming = layer(next, local(area))
            start = CACurrentMediaTime()
            let x = area.width/2
            let distance = (area.width + 7) * direction
            outgoing.position.x = x - distance
            move(outgoing, "position.x", from: x, to: x - distance)
            move(incoming, "position.x", from: x + distance, to: x)
            return true
        }
        let remaining = Set(tiles.keys.filter { id in
            let info = CGWindowListCopyWindowInfo(.optionIncludingWindow, id) as? [[String: Any]]
            return info?.first != nil
        })
        guard tiles.keys.contains(where: { !remaining.contains($0) }) else { return false }
        for (id, tile) in tiles {
            if remaining.contains(id) { tile.removeFromSuperlayer() }
        }
        start = CACurrentMediaTime()
        for tile in tiles.values {
            let y = tile.position.y
            tile.position.y -= 20
            tile.transform = CATransform3DMakeScale(0.78, 0.78, 1)
            tile.opacity = 0
            move(tile, "transform.scale", from: 1.0, to: 0.78)
            move(tile, "position.y", from: y, to: y - 20)
            let fade = CABasicAnimation(keyPath: "opacity")
            fade.fromValue = 1
            fade.toValue = 0
            fade.beginTime = start
            fade.duration = duration
            fade.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            tile.add(fade, forKey: "opacity")
        }
        return true
    }

    func clear() {
        panel.orderOut(nil)
        root.contents = nil
        root.sublayers = nil
        tiles.removeAll()
        outgoing = nil
    }
}

private final class Motion {
    var port: CFMessagePort?
    var scenes: [Int: Scene] = [:]
    var lastDirection: CGFloat = -1

    func start() {
        let name = "local.dofiles.workspace-motion.\(getuid())" as CFString
        let callback: CFMessagePortCallBack = { _, action, raw, _ in
            let ok = raw.map { motion.receive(action, $0 as Data) } ?? false
            return Unmanaged.passRetained(Data([ok ? 1 : 0]) as CFData)
        }
        guard let local = CFMessagePortCreateLocal(nil, name, callback, nil, nil) else { exit(0) }
        port = local
        CFMessagePortSetDispatchQueue(local, DispatchQueue.main)
    }

    func close(_ scene: Scene) {
        let index = scene.request.screen
        guard scenes[index] === scene else { return }
        scenes.removeValue(forKey: index)
        scene.clear()
    }

    func watchClose(_ scene: Scene, until deadline: CFTimeInterval) {
        guard scenes[scene.request.screen] === scene else { return }
        if scene.play() {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.245) { self.close(scene) }
        } else if CACurrentMediaTime() < deadline {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.012) { self.watchClose(scene, until: deadline) }
        } else {
            close(scene)
        }
    }

    func receive(_ action: Int32, _ data: Data) -> Bool {
        if action == 0 { return CGPreflightScreenCaptureAccess() && snapshot != nil }
        guard data.count < 4096, let request = try? JSONDecoder().decode(Request.self, from: data),
              request.screen > 0, request.screen <= NSScreen.screens.count,
              request.windows.count <= 12 else { return false }
        let index = request.screen
        if action == 1 || action == 4 {
            guard (action == 4) == !request.windows.isEmpty else { return false }
            if action == 4, scenes[index]?.outgoing != nil { return false }
            guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion,
                  CGPreflightScreenCaptureAccess(), NSWorkspace.shared.frontmostApplication?.bundleIdentifier != "com.apple.loginwindow" else { return false }
            if let old = scenes[index] { close(old) }
            if request.windows.isEmpty {
                lastDirection = request.direction == 0 ? -lastDirection : (request.direction > 0 ? 1 : -1)
            }
            let scene = Scene(request, screen: NSScreen.screens[index-1], direction: lastDirection)
            guard scene.prepare() else { return false }
            scenes[index] = scene
            if action == 4 {
                // A tab close or an unsaved document may keep the window alive.
                // Release the still quickly and never animate a canceled exit.
                let timeout = request.waitForRelease == true ? 0.28 : 0.12
                watchClose(scene, until: CACurrentMediaTime() + timeout)
                return true
            }
            DispatchQueue.main.asyncAfter(deadline: .now()+0.6) { [weak scene] in
                if let scene { self.close(scene) }
            }
            return true
        }
        guard let scene = scenes[index], scene.request.token == request.token else { return false }
        if action != 2 { close(scene); return true }
        DispatchQueue.main.asyncAfter(deadline: .now()+0.022) { [weak scene] in
            guard let scene, self.scenes[index] === scene else { return }
            guard scene.play() else { self.close(scene); return }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.185) {
                self.close(scene)
            }
        }
        return true
    }
}

private let motion = Motion()
let app = NSApplication.shared
app.setActivationPolicy(.accessory)
motion.start()
if CommandLine.arguments.contains("--request-access") && !CGPreflightScreenCaptureAccess() {
    CGRequestScreenCaptureAccess()
}
app.run()
