import SwiftUI
#if DEBUG
import QuartzCore
import Synchronization

/// When and at what height the notch was drawn, for SMIDGE_DEMO=frames.
nonisolated enum FrameLog {
    static let samples = Mutex<[(time: Double, height: Double)]>([])
    static func add(_ rect: CGRect) { samples.withLock { $0.append((CACurrentMediaTime(), rect.height)) } }
}
#endif

/// The notch outline. `flare` is the outward curve where it meets the screen edge;
/// a negative flare rounds the top corners instead, for the floating pill.
nonisolated struct NotchShape: Shape {
    var flare: CGFloat
    var radius: CGFloat

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { .init(flare, radius) }
        set { (flare, radius) = (newValue.first, newValue.second) }
    }

    func path(in rect: CGRect) -> Path {
        #if DEBUG
        FrameLog.add(rect)
        #endif
        if flare < 0 {
            return Path(roundedRect: rect, cornerRadius: min(radius, rect.height / 2), style: .continuous)
        }
        let body = rect.insetBy(dx: flare, dy: 0)
        // One cubic per corner that starts early, close to Apple's continuous corners.
        let start = min(radius * 1.28, body.height, body.width / 2), handle = start * 0.2766
        var p = Path()
        p.move(to: CGPoint(x: rect.minX, y: rect.minY))
        p.addQuadCurve(to: CGPoint(x: body.minX, y: rect.minY + flare), control: CGPoint(x: body.minX, y: rect.minY))
        p.addLine(to: CGPoint(x: body.minX, y: body.maxY - start))
        p.addCurve(to: CGPoint(x: body.minX + start, y: body.maxY),
                   control1: CGPoint(x: body.minX, y: body.maxY - handle),
                   control2: CGPoint(x: body.minX + handle, y: body.maxY))
        p.addLine(to: CGPoint(x: body.maxX - start, y: body.maxY))
        p.addCurve(to: CGPoint(x: body.maxX, y: body.maxY - start),
                   control1: CGPoint(x: body.maxX - handle, y: body.maxY),
                   control2: CGPoint(x: body.maxX, y: body.maxY - handle))
        p.addLine(to: CGPoint(x: body.maxX, y: rect.minY + flare))
        p.addQuadCurve(to: CGPoint(x: rect.maxX, y: rect.minY), control: CGPoint(x: body.maxX, y: rect.minY))
        p.closeSubpath()
        return p
    }
}
