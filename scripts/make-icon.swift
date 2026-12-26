// swift scripts/make-icon.swift <output.iconset>, then iconutil -c icns
import AppKit
let out = URL(filePath: CommandLine.arguments[1])
try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
for (points, scale) in [16, 32, 128, 256, 512].flatMap({ p in [(p, 1), (p, 2)] }) {
    let px = points * scale, u = CGFloat(px) / 1024
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let tile = NSBezierPath(roundedRect: NSRect(x: 100 * u, y: 100 * u, width: 824 * u, height: 824 * u), xRadius: 185 * u, yRadius: 185 * u)
    NSColor(white: 0.93, alpha: 1).setFill(); tile.fill(); tile.addClip()
    NSColor.black.setFill()
    NSBezierPath(roundedRect: NSRect(x: 282 * u, y: 640 * u, width: 460 * u, height: 400 * u), xRadius: 90 * u, yRadius: 90 * u).fill()
    try rep.representation(using: .png, properties: [:])!.write(to: out.appending(path: "icon_\(points)x\(points)\(scale == 2 ? "@2x" : "").png"))
}
