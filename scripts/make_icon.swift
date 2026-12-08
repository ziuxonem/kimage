// Draws the Kimage app icon: writes Resources/AppIcon.icns and pics/icon.png (for the README).
// Run from the project folder:
//   swift -module-cache-path "$HOME/may/app/swift-module-cache" scripts/make_icon.swift
import AppKit

let S: CGFloat = 1024
let cs = CGColorSpace(name: CGColorSpace.sRGB)!

func rgb(_ hex: UInt32, _ a: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: CGFloat((hex >> 16) & 255) / 255, green: CGFloat((hex >> 8) & 255) / 255,
            blue: CGFloat(hex & 255) / 255, alpha: a)
}

func gradient(_ ctx: CGContext, _ colors: [CGColor], from a: CGPoint, to b: CGPoint) {
    let g = CGGradient(colorsSpace: cs, colors: colors as CFArray, locations: nil)!
    ctx.drawLinearGradient(g, start: a, end: b, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
}

func draw(_ ctx: CGContext) {
    // Squircle tile with drop shadow (macOS icon grid: 824pt tile in a 1024 canvas).
    let tile = CGRect(x: 100, y: 100, width: 824, height: 824)
    let tilePath = CGPath(roundedRect: tile, cornerWidth: 185, cornerHeight: 185, transform: nil)
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -12), blur: 28, color: rgb(0x000000, 0.35))
    ctx.addPath(tilePath); ctx.setFillColor(rgb(0x1A1D24)); ctx.fillPath()
    ctx.restoreGState()
    ctx.saveGState()
    ctx.addPath(tilePath); ctx.clip()
    gradient(ctx, [rgb(0x343946), rgb(0x0F1115)], from: CGPoint(x: 512, y: 924), to: CGPoint(x: 512, y: 100))

    // Tilted photo.
    let photo = CGRect(x: -260, y: -195, width: 520, height: 390)
    ctx.saveGState()
    ctx.translateBy(x: 512, y: 512)
    ctx.rotate(by: 9 * .pi / 180)
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -10), blur: 30, color: rgb(0x000000, 0.55))
    ctx.setFillColor(rgb(0xF4F1EA))
    ctx.fill(photo.insetBy(dx: -16, dy: -16))  // white print border
    ctx.restoreGState()
    ctx.clip(to: photo)
    gradient(ctx, [rgb(0xFFB25B), rgb(0xF0627A), rgb(0x6B4FA8)],
             from: CGPoint(x: 0, y: -40), to: CGPoint(x: 0, y: 195))
    // Sun
    ctx.setFillColor(rgb(0xFFE7A3)); ctx.fillEllipse(in: CGRect(x: 40, y: -40, width: 130, height: 130))
    // Far mountains
    let far = CGMutablePath()
    far.move(to: CGPoint(x: -260, y: -60))
    far.addLines(between: [CGPoint(x: -260, y: -60), CGPoint(x: -150, y: 60), CGPoint(x: -60, y: -10),
                           CGPoint(x: 30, y: 80), CGPoint(x: 150, y: -20), CGPoint(x: 260, y: 30),
                           CGPoint(x: 260, y: -195), CGPoint(x: -260, y: -195)])
    ctx.addPath(far); ctx.setFillColor(rgb(0x7A4A8C)); ctx.fillPath()
    // Near mountains
    let near = CGMutablePath()
    near.addLines(between: [CGPoint(x: -260, y: -110), CGPoint(x: -190, y: -50), CGPoint(x: -90, y: -120),
                            CGPoint(x: 60, y: -20), CGPoint(x: 260, y: -130),
                            CGPoint(x: 260, y: -195), CGPoint(x: -260, y: -195)])
    ctx.addPath(near); ctx.setFillColor(rgb(0x2E2950)); ctx.fillPath()
    ctx.restoreGState()

    // Level line (yellow) along the photo's horizon direction -> shows the "align" gesture.
    ctx.saveGState()
    ctx.translateBy(x: 512, y: 512)
    ctx.rotate(by: 9 * .pi / 180)
    ctx.setStrokeColor(rgb(0xFFD23F)); ctx.setLineWidth(12); ctx.setLineCap(.round)
    ctx.setLineDash(phase: 0, lengths: [34, 22])
    ctx.move(to: CGPoint(x: -330, y: -78)); ctx.addLine(to: CGPoint(x: 330, y: -78)); ctx.strokePath()
    ctx.restoreGState()

    // Axis-aligned crop brackets.
    let crop = CGRect(x: 512 - 290, y: 512 - 225, width: 580, height: 450)
    let L: CGFloat = 92
    ctx.setStrokeColor(rgb(0xFFFFFF)); ctx.setLineWidth(26); ctx.setLineCap(.round); ctx.setLineJoin(.round)
    for (x, y, dx, dy) in [(crop.minX, crop.minY, 1.0, 1.0), (crop.maxX, crop.minY, -1.0, 1.0),
                           (crop.minX, crop.maxY, 1.0, -1.0), (crop.maxX, crop.maxY, -1.0, -1.0)] {
        ctx.move(to: CGPoint(x: x, y: y + dy * L))
        ctx.addLine(to: CGPoint(x: x, y: y))
        ctx.addLine(to: CGPoint(x: x + dx * L, y: y))
    }
    ctx.strokePath()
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
