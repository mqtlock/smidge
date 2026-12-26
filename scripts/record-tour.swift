// Films a scripted tour of the debug build as an animated PNG, on a drawn desktop with a drawn pointer.
//   ./build.sh debug && swiftc -O -parse-as-library scripts/record-tour.swift -lz -o build/record-tour
//   build/record-tour hero docs/hero.png [height in points]
import AppKit
import ScreenCaptureKit

@_silgen_name("compress2") func compress2(_ dst: UnsafeMutablePointer<UInt8>, _ dstLen: UnsafeMutablePointer<UInt>, _ src: UnsafePointer<UInt8>, _ srcLen: UInt, _ level: Int32) -> Int32
@_silgen_name("compressBound") func compressBound(_ n: UInt) -> UInt
@_silgen_name("crc32") func crc32(_ crc: UInt, _ data: UnsafePointer<UInt8>, _ n: UInt32) -> UInt

let fps = 50.0, scale: CGFloat = 2, windowWidth: CGFloat = 540
let sceneWidth: CGFloat = 700

final class Recorder: NSObject, SCStreamOutput, @unchecked Sendable {
    var frames: [(time: Double, image: CGImage)] = []
    let context = CIContext()
    func stream(_ stream: SCStream, didOutputSampleBuffer buffer: CMSampleBuffer, of type: SCStreamOutputType) {
        guard let pixels = buffer.imageBuffer else { return }
        let image = CIImage(cvPixelBuffer: pixels)
        frames.append((buffer.presentationTimeStamp.seconds, context.createCGImage(image, from: image.extent)!))
    }
}

struct APNG {
    var body = Data(), sequence: UInt32 = 0, count: UInt32 = 0
    static func be<T: FixedWidthInteger>(_ v: T) -> Data { withUnsafeBytes(of: v.bigEndian) { Data($0) } }
    static func chunk(_ name: String, _ data: Data) -> Data {
        let tagged = Data(name.utf8) + data
        return be(UInt32(data.count)) + tagged + be(UInt32(truncatingIfNeeded: tagged.withUnsafeBytes { crc32(0, $0.bindMemory(to: UInt8.self).baseAddress!, UInt32(tagged.count)) }))
    }
    static func deflate(_ raw: [UInt8]) -> Data {
        var size = compressBound(UInt(raw.count)), out = [UInt8](repeating: 0, count: Int(size))
        _ = compress2(&out, &size, raw, UInt(raw.count), 9)
        return Data(out.prefix(Int(size)))
    }
    mutating func add(_ raw: [UInt8], x: Int, y: Int, w: Int, h: Int, ticks: Int) {
        var control = Self.be(sequence)
        for v in [w, h, x, y] { control += Self.be(UInt32(v)) }
        control += Self.be(UInt16(ticks)) + Self.be(UInt16(fps)) + Data([0, count == 0 ? 0 : 1]) // keep the last frame, blend over it
        sequence += 1
        body += Self.chunk("fcTL", control)
        if count == 0 { body += Self.chunk("IDAT", Self.deflate(raw)) } else {
            body += Self.chunk("fdAT", Self.be(sequence) + Self.deflate(raw)); sequence += 1
        }
        count += 1
    }
    func file(_ w: Int, _ h: Int) -> Data {
        Data([137, 80, 78, 71, 13, 10, 26, 10]) + Self.chunk("IHDR", Self.be(UInt32(w)) + Self.be(UInt32(h)) + Data([8, 6, 0, 0, 0]))
            + Self.chunk("acTL", Self.be(count) + Self.be(UInt32(0))) + body + Self.chunk("IEND", Data())
    }
}

@main struct Main {
    static func main() async throws {
        let args = CommandLine.arguments, height = CGFloat(args.count > 3 ? Double(args[3])! : 260)
        let app = Process(), pipe = Pipe()
        app.executableURL = URL(filePath: "build/Smidge.app/Contents/MacOS/Smidge")
        app.environment = ProcessInfo.processInfo.environment.merging(["SMIDGE_DEMO": "tour,few,dark,\(args[1])tour"]) { $1 }
        app.standardOutput = pipe
        try app.run()
        try await Task.sleep(for: .seconds(0.7))
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        let window = content.windows.first { $0.owningApplication?.processID == app.processIdentifier && $0.frame.width == windowWidth }!
        let config = SCStreamConfiguration()
        (config.width, config.height) = (Int(window.frame.width * scale), Int(window.frame.height * scale))
        config.pixelFormat = kCVPixelFormatType_32BGRA // the default has no transparency
        config.minimumFrameInterval = CMTime(value: 1, timescale: 60)
        (config.showsCursor, config.backgroundColor, config.colorSpaceName) = (false, .clear, CGColorSpace.sRGB)
        let recorder = Recorder(), stream = SCStream(filter: SCContentFilter(desktopIndependentWindow: window), configuration: config, delegate: nil)
        try stream.addStreamOutput(recorder, type: .screen, sampleHandlerQueue: DispatchQueue(label: "frames"))
        try await stream.startCapture()
        let log = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        try? await stream.stopCapture()
        try render(recorder.frames, log.split(separator: "\n").filter { $0.hasPrefix("TOUR") }.map { $0.split(separator: " ", maxSplits: 3).map(String.init) }, height, args[2])
    }

    static func render(_ frames: [(time: Double, image: CGImage)], _ log: [[String]], _ height: CGFloat, _ out: String) throws {
        func time(_ name: String) -> Double? { log.first { $0[2] == name }.map { Double($0[1])! } }
        let start = time("start")!, end = time("end")!, grab = time("grab"), drop = time("drop")
        let clicks = log.filter { $0[2] == "click" }.map { Double($0[1])! }
        let moves = log.filter { $0[2] == "move" }.map { line in (at: Double(line[1])!, v: line[3].split(separator: " ").map { Double($0)! }) }
        let file = log.first { $0[2] == "grab" }.flatMap { NSImage(contentsOfFile: $0[3]) }
        let W = Int(sceneWidth * scale), H = Int(height * scale), offset = (sceneWidth - windowWidth) / 2
        let home = CGPoint(x: grab == nil ? 430 : 60, y: height - 45)

        func pointer(_ t: Double) -> CGPoint {
            var p = home
            for m in moves where m.at <= t {
                let k = min((t - m.at) / m.v[0], 1), e = k * k * (3 - 2 * k)
                p = CGPoint(x: p.x + (m.v[1] - p.x) * e, y: p.y + (m.v[2] - p.y) * e)
            }
            return p
        }
        func context() -> CGContext {
            CGContext(data: nil, width: W, height: H, bitsPerComponent: 8, bytesPerRow: W * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        }
        func drawing(_ c: CGContext, _ work: () -> Void) {
            c.saveGState(); c.translateBy(x: 0, y: CGFloat(H)); c.scaleBy(x: scale, y: -scale)
            NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = NSGraphicsContext(cgContext: c, flipped: true)
            work()
            NSGraphicsContext.restoreGraphicsState(); c.restoreGState()
        }
        let screen = CGRect(x: 0, y: 0, width: sceneWidth, height: height)
        let back = context()
        drawing(back) {
            NSBezierPath(roundedRect: screen, xRadius: 14, yRadius: 14).addClip()
            NSGradient(colors: [NSColor(srgbRed: 0.36, green: 0.47, blue: 0.68, alpha: 1), NSColor(srgbRed: 0.72, green: 0.60, blue: 0.70, alpha: 1), NSColor(srgbRed: 0.95, green: 0.74, blue: 0.62, alpha: 1)])!.draw(in: screen, angle: 90)
            func text(_ s: String, _ x: CGFloat, bold: Bool = false, right: Bool = false) {
                let a = NSAttributedString(string: s, attributes: [.font: NSFont.systemFont(ofSize: 13, weight: bold ? .semibold : .regular), .foregroundColor: NSColor.white])
                a.draw(at: .init(x: right ? x - a.size().width : x, y: 10))
            }
            text("Finder", 20, bold: true); text("File", 76); text("Edit", 112); text("View", 151)
            text("Sat 9:41", sceneWidth - 20, right: true)
        }
        let backdrop = back.makeImage()!

        func scene(_ t: Double) -> [UInt8] {
            let c = context()
            c.draw(backdrop, in: CGRect(x: 0, y: 0, width: W, height: H))
            if let f = frames.last(where: { $0.time <= t }) ?? frames.first {
                c.draw(f.image, in: CGRect(x: offset * scale, y: CGFloat(H - f.image.height), width: CGFloat(f.image.width), height: CGFloat(f.image.height)))
            }
            drawing(c) {
                guard !moves.isEmpty else { return }
                var p = pointer(t); p.x += offset
                if let file, t < drop! {
                    let r = CGRect(x: p.x - 22, y: p.y - 22, width: 48, height: 48)
                    NSGraphicsContext.saveGraphicsState()
                    NSBezierPath(roundedRect: r, xRadius: 6, yRadius: 6).addClip()
                    file.draw(in: r, from: .zero, operation: .sourceOver, fraction: 0.95, respectFlipped: true, hints: nil)
                    NSGraphicsContext.restoreGraphicsState()
                }
                if let at = clicks.last(where: { $0 <= t }), t - at < 0.3 {
                    let k = (t - at) / 0.3, r = 5 + 11 * k
                    NSColor(white: 0.75, alpha: 0.55 * (1 - k)).setFill()
                    NSBezierPath(ovalIn: .init(x: p.x - r, y: p.y - r, width: 2 * r, height: 2 * r)).fill()
                }
                let arrow = NSBezierPath()
                for (n, q) in [(0.0, 0.0), (0, 16.5), (3.9, 13), (6.4, 18.8), (9.2, 17.6), (6.7, 11.9), (11.8, 11.6)].enumerated() {
                    let at = CGPoint(x: p.x + q.0, y: p.y + q.1)
                    if n == 0 { arrow.move(to: at) } else { arrow.line(to: at) }
                }
                arrow.close(); arrow.lineJoinStyle = .round; arrow.lineWidth = 2.4
                NSColor.white.setStroke(); arrow.stroke(); NSColor.black.setFill(); arrow.fill()
            }
            return [UInt8](UnsafeRawBufferPointer(start: c.data!, count: W * H * 4))
        }

        var png = APNG(), shown = [UInt8](), pending: (raw: [UInt8], x: Int, y: Int, w: Int, h: Int)?, ticks = 0
        // It loops, so it can begin at the moment that makes the best still picture.
        let total = Int((end - start) * fps), first = Int(((time("poster") ?? start) - start) * fps)
        for n in 0..<total {
            let next = autoreleasepool { scene(start + Double((n + first) % total) / fps) }
            var (x0, y0, x1, y1) = (W, H, -1, -1)
            if shown.isEmpty { (x0, y0, x1, y1) = (0, 0, W - 1, H - 1) } else {
                next.withUnsafeBytes { a in shown.withUnsafeBytes { b in
                    let a = a.bindMemory(to: UInt32.self), b = b.bindMemory(to: UInt32.self)
                    for y in 0..<H { for x in 0..<W where a[y * W + x] != b[y * W + x] { x0 = min(x0, x); x1 = max(x1, x); y0 = min(y0, y); y1 = y } }
                } }
            }
            guard x1 >= 0 else { ticks += 1; continue }
            if let p = pending { png.add(p.raw, x: p.x, y: p.y, w: p.w, h: p.h, ticks: ticks) }
            var raw = [UInt8](); raw.reserveCapacity((x1 - x0 + 2) * (y1 - y0 + 1) * 4)
            for y in y0...y1 {
                raw.append(0)
                for x in x0...x1 {
                    let i = (y * W + x) * 4
                    if !shown.isEmpty, next[i] == shown[i], next[i + 1] == shown[i + 1], next[i + 2] == shown[i + 2], next[i + 3] == shown[i + 3] { raw += [0, 0, 0, 0] } else {
                        // PNG wants plain, not premultiplied, color. Only the rounded corners are see-through.
                        let a = Int(next[i + 3]); func plain(_ v: UInt8) -> UInt8 { a == 0 ? 0 : UInt8(min(255, Int(v) * 255 / a)) }
                        raw += [plain(next[i]), plain(next[i + 1]), plain(next[i + 2]), UInt8(a)]
                    }
                }
            }
            (pending, shown, ticks) = ((raw, x0, y0, x1 - x0 + 1, y1 - y0 + 1), next, 1)
        }
        if let p = pending { png.add(p.raw, x: p.x, y: p.y, w: p.w, h: p.h, ticks: ticks) }
        try png.file(W, H).write(to: URL(filePath: out))
        print(out, "\(png.count) frames", "\(frames.count) captured", "\(png.file(W, H).count / 1024) KB", String(format: "%.1f s", end - start))
    }
}
