// Draws the Kimage app icon: writes Resources/AppIcon.icns and pics/icon.png (for the README).
// A tilted photo card on a graphite tile, with crop corners and a level line to straighten it by.
// Run from the project folder:
//   swift -module-cache-path "$HOME/may/app/swift-module-cache" scripts/make_icon.swift
import AppKit

let S: CGFloat = 1024
let cs = CGColorSpace(name: CGColorSpace.sRGB)!
let tilt: CGFloat = 9 * .pi / 180

func rgb(_ hex: UInt32, _ a: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: CGFloat((hex >> 16) & 255) / 255, green: CGFloat((hex >> 8) & 255) / 255,
            blue: CGFloat(hex & 255) / 255, alpha: a)
}

func linear(_ ctx: CGContext, _ colors: [CGColor], from a: CGPoint, to b: CGPoint) {
    let g = CGGradient(colorsSpace: cs, colors: colors as CFArray, locations: nil)!
    ctx.drawLinearGradient(g, start: a, end: b, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
}

func draw(_ ctx: CGContext) {
    // Graphite tile (macOS icon grid: 824pt tile in a 1024 canvas) with a drop shadow and a sheen at the top.
    let tile = CGPath(roundedRect: CGRect(x: 100, y: 100, width: 824, height: 824), cornerWidth: 185, cornerHeight: 185, transform: nil)
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -14), blur: 30, color: rgb(0x000000, 0.38))
    ctx.addPath(tile); ctx.setFillColor(rgb(0x121318)); ctx.fillPath()
    ctx.restoreGState()
    ctx.saveGState()
    ctx.addPath(tile); ctx.clip()
    linear(ctx, [rgb(0x3E4350), rgb(0x23262E), rgb(0x121318)], from: CGPoint(x: 180, y: 924), to: CGPoint(x: 844, y: 100))
    linear(ctx, [rgb(0xFFFFFF, 0.16), rgb(0xFFFFFF, 0)], from: CGPoint(x: 512, y: 924), to: CGPoint(x: 512, y: 700))

    // The photo: a tilted white card with a sun and two mountains.
    ctx.saveGState()
    ctx.translateBy(x: 512, y: 512); ctx.rotate(by: tilt)
    let card = CGPath(roundedRect: CGRect(x: -250, y: -190, width: 500, height: 380), cornerWidth: 46, cornerHeight: 46, transform: nil)
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -18), blur: 40, color: rgb(0x000000, 0.55))
    ctx.addPath(card); ctx.setFillColor(rgb(0xFFFFFF)); ctx.fillPath()
    ctx.restoreGState()
    ctx.addPath(card); ctx.clip()
    ctx.setFillColor(rgb(0xFFB45E)); ctx.fillEllipse(in: CGRect(x: 40, y: 20, width: 120, height: 120))
    let back = CGMutablePath()
    back.addLines(between: [CGPoint(x: -270, y: -200), CGPoint(x: -270, y: -70), CGPoint(x: -110, y: 90),
                            CGPoint(x: 40, y: -60), CGPoint(x: 40, y: -200)])
    let front = CGMutablePath()
    front.addLines(between: [CGPoint(x: -80, y: -200), CGPoint(x: -80, y: -110), CGPoint(x: 90, y: 50),
                             CGPoint(x: 270, y: -100), CGPoint(x: 270, y: -200)])
    ctx.addPath(back); ctx.setFillColor(rgb(0xF4607E)); ctx.fillPath()
    ctx.addPath(front); ctx.setFillColor(rgb(0x7A4CC0)); ctx.fillPath()
    ctx.restoreGState()
    ctx.restoreGState()

    // Crop corners, square to the tile.
    let T: CGFloat = 34, L: CGFloat = 110
    let crop = CGRect(x: 512 - 300, y: 512 - 248, width: 600, height: 496).insetBy(dx: -T / 2 + 2, dy: -T / 2 + 2)
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -3), blur: 10, color: rgb(0x000000, 0.45))
    ctx.setStrokeColor(rgb(0xFFFFFF)); ctx.setLineWidth(T); ctx.setLineCap(.butt); ctx.setLineJoin(.miter)
    for (x, y, dx, dy) in [(crop.minX, crop.minY, 1.0, 1.0), (crop.maxX, crop.minY, -1.0, 1.0),
                           (crop.minX, crop.maxY, 1.0, -1.0), (crop.maxX, crop.maxY, -1.0, -1.0)] as [(CGFloat, CGFloat, CGFloat, CGFloat)] {
        ctx.move(to: CGPoint(x: x, y: y + dy * L))
        ctx.addLine(to: CGPoint(x: x, y: y))
        ctx.addLine(to: CGPoint(x: x + dx * L, y: y))
    }
    ctx.strokePath()
    ctx.restoreGState()

    // Straighten: a glowing level line along the tilted horizon, with a drag handle at each end.
    ctx.saveGState()
    ctx.translateBy(x: 512, y: 512); ctx.rotate(by: tilt)
    let yellow = rgb(0xFFD23F)
    let a = CGPoint(x: -335, y: -60), b = CGPoint(x: 335, y: -60)
    ctx.setShadow(offset: .zero, blur: 22, color: yellow.copy(alpha: 0.85)!)
    ctx.setStrokeColor(yellow); ctx.setLineWidth(16); ctx.setLineCap(.round)
    ctx.move(to: a); ctx.addLine(to: b); ctx.strokePath()
    ctx.setShadow(offset: CGSize(width: 0, height: -3), blur: 8, color: rgb(0x000000, 0.5))
    for c in [a, b] {
        ctx.setFillColor(rgb(0xFFFFFF)); ctx.fillEllipse(in: CGRect(x: c.x - 28, y: c.y - 28, width: 56, height: 56))
        ctx.setFillColor(yellow); ctx.fillEllipse(in: CGRect(x: c.x - 18, y: c.y - 18, width: 36, height: 36))
    }
    ctx.restoreGState()
    ctx.restoreGState()
}

let ctx = CGContext(data: nil, width: Int(S), height: Int(S), bitsPerComponent: 8, bytesPerRow: 0,
                    space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
draw(ctx)
let master = ctx.makeImage()!

let iconset = FileManager.default.temporaryDirectory.appendingPathComponent("AppIcon.iconset")
try? FileManager.default.removeItem(at: iconset)
try FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)

func png(_ px: Int) -> Data {
    let c = CGContext(data: nil, width: px, height: px, bitsPerComponent: 8, bytesPerRow: 0,
                      space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    c.interpolationQuality = .high
    c.draw(master, in: CGRect(x: 0, y: 0, width: px, height: px))
    return NSBitmapImageRep(cgImage: c.makeImage()!).representation(using: .png, properties: [:])!
}

for base in [16, 32, 128, 256, 512] {
    try png(base).write(to: iconset.appendingPathComponent("icon_\(base)x\(base).png"))
    try png(base * 2).write(to: iconset.appendingPathComponent("icon_\(base)x\(base)@2x.png"))
}
try png(1024).write(to: URL(fileURLWithPath: "pics/icon.png"))

let p = Process()
p.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
p.arguments = ["-c", "icns", iconset.path, "-o", "Resources/AppIcon.icns"]
try p.run(); p.waitUntilExit()
try? FileManager.default.removeItem(at: iconset)
print("wrote Resources/AppIcon.icns and pics/icon.png")
