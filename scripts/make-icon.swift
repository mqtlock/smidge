// swift scripts/make-icon.swift build/AppIcon.iconset && iconutil -c icns build/AppIcon.iconset -o scripts/AppIcon.icns
import AppKit

func color(_ hex: Int) -> NSColor {
    .init(srgbRed: CGFloat(hex >> 16) / 255, green: CGFloat(hex >> 8 & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: 1)
}
let tile = NSRect(x: 100, y: 100, width: 824, height: 824)

/// Hangs from the top edge with the same flared corners as the app.
func notch(width: CGFloat, height: CGFloat, radius r: CGFloat, flare f: CGFloat) -> NSBezierPath {
    let p = NSBezierPath(), left = 512 - width / 2, right = 512 + width / 2, top = tile.maxY + 2, bottom = tile.maxY - height
    func curve(_ x: CGFloat, _ y: CGFloat, _ x1: CGFloat, _ y1: CGFloat, _ x2: CGFloat, _ y2: CGFloat) {
        p.curve(to: .init(x: x, y: y), controlPoint1: .init(x: x1, y: y1), controlPoint2: .init(x: x2, y: y2))
    }
    p.move(to: .init(x: left - f, y: top))
    curve(left, top - f, left - f * 0.4, top, left, top - f * 0.4)
    p.line(to: .init(x: left, y: bottom + r))
    curve(left + r, bottom, left, bottom + r * 0.4, left + r * 0.4, bottom)
    p.line(to: .init(x: right - r, y: bottom))
    curve(right, bottom + r, right - r * 0.4, bottom, right, bottom + r * 0.4)
    p.line(to: .init(x: right, y: top - f))
    curve(right + f, top, right, top - f * 0.4, right + f * 0.4, top)
    p.close()
    return p
}
func wave(_ base: CGFloat, length: CGFloat, phase: CGFloat) -> NSBezierPath {
    let p = NSBezierPath()
    p.move(to: .init(x: 90, y: 90))
    for x in stride(from: 90.0, through: 934, by: 4) { p.line(to: .init(x: x, y: base + 26 * sin(x / length + phase))) }
    p.line(to: .init(x: 934, y: 90))
    p.close()
    return p
}

let out = URL(filePath: CommandLine.arguments[1])
try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
for (points, scale) in [16, 32, 128, 256, 512].flatMap({ p in [(p, 1), (p, 2)] }) {
    let px = points * scale
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    let context = NSGraphicsContext(bitmapImageRep: rep)!
    NSGraphicsContext.current = context
    context.cgContext.scaleBy(x: CGFloat(px) / 1024, y: CGFloat(px) / 1024)
    NSBezierPath(roundedRect: tile, xRadius: 186, yRadius: 186).addClip()
    NSGradient(colors: [color(0xFFC27A), color(0xF2667A), color(0x8C4FA0)])!.draw(in: tile, angle: 90)
    color(0xFFF1D0).setFill(); NSBezierPath(ovalIn: .init(x: 372, y: 300, width: 280, height: 280)).fill()
    color(0x9A3F70).setFill(); wave(400, length: 95, phase: 0.6).fill()
    color(0x4B2560).setFill(); wave(285, length: 110, phase: 2.6).fill()
    NSColor.black.setFill(); notch(width: 380, height: 160, radius: 76, flare: 40).fill()
    try rep.representation(using: .png, properties: [:])!.write(to: out.appending(path: "icon_\(points)x\(points)\(scale == 2 ? "@2x" : "").png"))
}
