import AppKit

// MARK: - Blackout: B swaps the whole window for a harmless landscape picture, B again brings it back

final class Blackout {
    private unowned let window: NSWindow
    private var cover: CoverView?
    private var savedContent: NSView?
    private var savedResponder: NSResponder?
    private var savedTitle = ""

    init(window: NSWindow) { self.window = window }

    var isOn: Bool { cover != nil }

    func toggle() { isOn ? off() : on() }

    private func on() {
        guard let content = window.contentView else { return }
        savedContent = content
        savedResponder = window.firstResponder
        savedTitle = window.title
        let c = CoverView(frame: content.frame)
        cover = c
        // Detaching the real view also stops its tooltips, hover and edge-reveal tracking.
        window.contentView = c
        window.makeFirstResponder(c)
        window.title = "Kimage"     // the Dock's window list shows the title
    }

    private func off() {
        guard let content = savedContent else { return }
        cover = nil
        window.contentView = content
        window.title = savedTitle
        if let r = savedResponder as? NSView, r.window === window { window.makeFirstResponder(r) }
        else { window.makeFirstResponder(content) }
        savedContent = nil
        savedResponder = nil
    }

    /// Handles B in the main window; while covered, swallows every other key except ⌘Q / ⌘H / ⌘M.
    func handle(_ e: NSEvent) -> NSEvent? {
        let mods = e.modifierFlags.intersection([.command, .option, .control])
        let key = e.charactersIgnoringModifiers?.lowercased() ?? ""
        if mods.isEmpty, key == "b", e.window === window {
            if !e.isARepeat { toggle() }
            return nil
        }
        guard isOn else { return e }
        return mods == .command && ["q", "h", "m"].contains(key) ? e : nil
    }
}

/// Looks like Kimage showing an ordinary photo: black background, picture fitted and centered.
final class CoverView: NSView {
    private static let picture = drawLandscape(width: 1800, height: 1200)

    override var acceptsFirstResponder: Bool { true }
    override var isOpaque: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.black.setFill()
        bounds.fill()
        guard let img = Self.picture, let ctx = NSGraphicsContext.current?.cgContext else { return }
        let s = min(bounds.width / CGFloat(img.width), bounds.height / CGFloat(img.height))
        let w = CGFloat(img.width) * s, h = CGFloat(img.height) * s
        ctx.interpolationQuality = .high
        ctx.draw(img, in: CGRect(x: (bounds.width - w) / 2, y: (bounds.height - h) / 2, width: w, height: h))
    }

    override func mouseDown(with e: NSEvent) {}       // nothing behind the cover reacts
    override func rightMouseDown(with e: NSEvent) {}
}

// MARK: - The decoy picture: a calm lake at dusk, drawn once

private func drawLandscape(width W: Int, height H: Int) -> CGImage? {
    guard let ctx = CGContext(data: nil, width: W, height: H, bitsPerComponent: 8, bytesPerRow: 0,
                              space: CGColorSpace(name: CGColorSpace.sRGB)!,
                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
    let w = CGFloat(W), h = CGFloat(H)
    let horizon = h * 0.36
    let space = CGColorSpace(name: CGColorSpace.sRGB)!
    func rgb(_ hex: UInt32, _ a: CGFloat = 1) -> CGColor {
        CGColor(srgbRed: CGFloat(hex >> 16 & 0xFF) / 255, green: CGFloat(hex >> 8 & 0xFF) / 255,
                blue: CGFloat(hex & 0xFF) / 255, alpha: a)
    }
    func gradient(_ stops: [(UInt32, CGFloat)], alphas: [CGFloat]? = nil) -> CGGradient {
        CGGradient(colorsSpace: space,
                   colors: stops.indices.map { rgb(stops[$0].0, alphas?[$0] ?? 1) } as CFArray,
                   locations: stops.map(\.1))!
    }
    var seed: UInt64 = 7
    func rand() -> CGFloat {
        seed = seed &* 6364136223846793005 &+ 1442695040888963407
        return CGFloat(seed >> 33) / CGFloat(1 << 31)
    }

    // Sky.
    ctx.saveGState()
    ctx.clip(to: CGRect(x: 0, y: horizon, width: w, height: h - horizon))
    ctx.drawLinearGradient(gradient([(0xF6C9A2, 0), (0xC9B8C8, 0.25), (0x7E98C2, 0.6), (0x34507F, 1)]),
                           start: CGPoint(x: 0, y: horizon), end: CGPoint(x: 0, y: h), options: [])
    let sun = CGPoint(x: w * 0.68, y: horizon + h * 0.13)
    ctx.drawRadialGradient(gradient([(0xFFF1D2, 0), (0xFFD9A8, 0.12), (0xFFC890, 0.35), (0xF6C9A2, 1)], alphas: [1, 0.9, 0.35, 0]),
                           startCenter: sun, startRadius: 0, endCenter: sun, endRadius: h * 0.55, options: [])
    ctx.restoreGState()

    // Mountain ridges, far to near: (base height, roughness, colour).
    struct Ridge { var points: [CGPoint]; var color: CGColor }
    var ridges: [Ridge] = []
    for (base, amp, color) in [(0.22, 0.10, rgb(0x8E9CC0)), (0.14, 0.08, rgb(0x667BA3)), (0.07, 0.05, rgb(0x3E5077))] as [(CGFloat, CGFloat, CGColor)] {
        let phases = (0..<4).map { _ in rand() * 6.28 }
        var pts: [CGPoint] = []
        var x: CGFloat = 0
        while x <= w + 12 {
            let t = x / w
            var y = sin(t * 3.1 + phases[0]) * 0.5 + sin(t * 7.3 + phases[1]) * 0.28
                  + sin(t * 17 + phases[2]) * 0.12 + sin(t * 41 + phases[3]) * 0.05
            y += (rand() - 0.5) * 0.06
            pts.append(CGPoint(x: x, y: horizon + h * (base + amp * y)))
            x += 12
        }
        ridges.append(Ridge(points: pts, color: color))
    }
    func fill(_ r: Ridge, mirrored: Bool) {
        let p = CGMutablePath()
        p.move(to: CGPoint(x: 0, y: horizon))
        for q in r.points { p.addLine(to: CGPoint(x: q.x, y: mirrored ? 2 * horizon - q.y : q.y)) }
        p.addLine(to: CGPoint(x: w, y: horizon))
        p.closeSubpath()
        ctx.addPath(p)
        ctx.setFillColor(r.color)
        ctx.fillPath()
    }
    ridges.forEach { fill($0, mirrored: false) }

    // Lake: the sky and hills mirrored, darker and softened.
    ctx.saveGState()
    ctx.clip(to: CGRect(x: 0, y: 0, width: w, height: horizon))
    ctx.drawLinearGradient(gradient([(0xE9BFA0, 0), (0x8A93B4, 0.45), (0x2A3A5C, 1)]),
                           start: CGPoint(x: 0, y: horizon), end: CGPoint(x: 0, y: 0), options: [])
    ctx.setAlpha(0.35)
    ridges.forEach { fill($0, mirrored: true) }
    ctx.setAlpha(1)
    // Sun glitter and faint ripples.
    for _ in 0..<160 {
        let y = horizon - pow(rand(), 1.6) * horizon
        let near = 1 - y / horizon
        let spread = 40 + near * 260
        let x = sun.x + (rand() - 0.5) * spread * 2
        let len = 8 + rand() * (20 + near * 90)
        ctx.setFillColor(rgb(0xFFE6C4, 0.10 + rand() * 0.35 * (1 - near * 0.6)))
        ctx.fill(CGRect(x: x - len / 2, y: y, width: len, height: 1.5 + near * 2.5))
    }
    for _ in 0..<90 {
        let y = rand() * horizon * 0.95
        let len = 30 + rand() * 220
        ctx.setFillColor(rgb(0xFFFFFF, 0.04 + rand() * 0.05))
        ctx.fill(CGRect(x: rand() * w, y: y, width: len, height: 1.2))
    }
    ctx.restoreGState()

    // Dark shore with pines in the corners.
    let shore = CGMutablePath()
    shore.move(to: .zero)
    shore.addLine(to: CGPoint(x: 0, y: h * 0.17))
    shore.addCurve(to: CGPoint(x: w * 0.30, y: h * 0.02), control1: CGPoint(x: w * 0.12, y: h * 0.15),
                   control2: CGPoint(x: w * 0.20, y: h * 0.04))
    shore.addLine(to: CGPoint(x: w * 0.30, y: 0))
    shore.closeSubpath()
    shore.move(to: CGPoint(x: w, y: 0))
    shore.addLine(to: CGPoint(x: w, y: h * 0.10))
    shore.addCurve(to: CGPoint(x: w * 0.80, y: 0), control1: CGPoint(x: w * 0.92, y: h * 0.08),
                   control2: CGPoint(x: w * 0.86, y: h * 0.02))
    shore.closeSubpath()
    ctx.addPath(shore)
    ctx.setFillColor(rgb(0x18202E))
    ctx.fillPath()

    func pine(x: CGFloat, ground: CGFloat, height t: CGFloat) {
        let p = CGMutablePath()
        let tiers = 6
        for i in 0..<tiers {
            let f = CGFloat(i) / CGFloat(tiers)
            let y0 = ground + t * (0.12 + f * 0.78)
            let half = t * 0.22 * (1 - f * 0.85)
            p.move(to: CGPoint(x: x - half, y: y0))
            p.addLine(to: CGPoint(x: x, y: y0 + t * 0.26))
            p.addLine(to: CGPoint(x: x + half, y: y0))
            p.closeSubpath()
        }
        ctx.setFillColor(rgb(0x121925))
        ctx.addPath(p)
        ctx.fillPath()
        ctx.fill(CGRect(x: x - t * 0.015, y: ground, width: t * 0.03, height: t * 0.2))
    }
    for (x, g, t) in [(0.03, 0.10, 0.42), (0.08, 0.11, 0.30), (0.13, 0.09, 0.36), (0.19, 0.05, 0.22),
                      (0.24, 0.02, 0.16), (0.91, 0.06, 0.24), (0.96, 0.07, 0.33)] as [(CGFloat, CGFloat, CGFloat)] {
        pine(x: w * x, ground: h * g, height: h * t)
    }
    return ctx.makeImage()
}

