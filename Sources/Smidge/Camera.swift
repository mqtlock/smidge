import AVFoundation
import Observation
import SwiftUI

/// A mirror, not a recorder: pictures go straight to the screen and nowhere else.
@Observable final class Camera {
    static let shared = Camera()

    var access = AVCaptureDevice.authorizationStatus(for: .video)
    private(set) var missing = false
    @ObservationIgnored nonisolated(unsafe) let session = AVCaptureSession()
    // Starting and stopping block, so they take turns here.
    @ObservationIgnored private let queue = DispatchQueue(label: "smidge.camera", qos: .userInitiated)

    func refresh() {
        #if DEBUG
        if Demo.active { return }
        #endif
        access = AVCaptureDevice.authorizationStatus(for: .video)
    }

    func start() {
        #if DEBUG
        if Demo.active { return }
        #endif
        if session.inputs.isEmpty {
            // The Mac's own camera first; the system's choice may be a nearby iPhone.
            guard let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .unspecified) ?? .default(for: .video),
                  let input = try? AVCaptureDeviceInput(device: device), session.canAddInput(input) else { return missing = true }
            missing = false
            session.addInput(input)
        }
        queue.async { [session] in
            for connection in session.connections where connection.isVideoMirroringSupported {
                connection.automaticallyAdjustsVideoMirroring = false
                connection.isVideoMirrored = true
            }
            session.startRunning()
        }
    }

    func stop() { queue.async { [session] in if session.isRunning { session.stopRunning() } } }

    /// The user asked for it: the one place that may show the macOS prompt.
    func connect() {
        Task {
            _ = await AVCaptureDevice.requestAccess(for: .video)
            refresh()
        }
    }
}

struct CameraView: View {
    static let height: CGFloat = 224
    let state: NotchState
    private let camera = Camera.shared

    var body: some View {
        Group {
            switch camera.access {
            case .authorized where camera.missing:
                Text("No Camera").font(.system(size: 14, weight: .medium)).foregroundStyle(Color.secondaryText).frame(maxWidth: .infinity, maxHeight: .infinity)
            case .authorized:
                Color.fill
                    .overlay { picture }
                    .clipShape(.rect(cornerRadius: 14, style: .continuous))
                    .allowsHitTesting(false) // clipping hides what sticks out, but it would still catch clicks on the tabs
                    .accessibilityElement()
                    .accessibilityLabel("Camera preview")
                    // Off the moment the panel starts to close, not once it has gone.
                    .onChange(of: state.expanded, initial: true) { if state.expanded { camera.start() } else { camera.stop() } }
                    .onDisappear { camera.stop() }
            case .notDetermined:
                AccessView(icon: "video.fill", text: "See yourself before a call", button: "Turn On") { camera.connect() }
            default:
                AccessView(icon: "video.fill", text: "Camera is off", button: "Open Settings") { openPrivacySettings("Camera") }
            }
        }
        .padding(.horizontal, NotchState.padding)
        .padding(.bottom, NotchState.padding)
        .onAppear { camera.refresh() }
    }

    @ViewBuilder private var picture: some View {
        #if DEBUG
        if Demo.active { Image(nsImage: Tour.cover(false)).resizable().scaledToFill() } else { Mirror(session: camera.session) }
        #else
        Mirror(session: camera.session)
        #endif
    }
}

private struct Mirror: NSViewRepresentable {
    let session: AVCaptureSession

    func makeNSView(context: Context) -> NSView {
        let view = NSView(), layer = AVCaptureVideoPreviewLayer(session: session)
        layer.videoGravity = .resizeAspectFill
        view.layer = layer
        view.wantsLayer = true
        return view
    }
    func updateNSView(_ view: NSView, context: Context) {}
}
