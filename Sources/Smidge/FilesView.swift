import SwiftUI

struct FilesView: View {
    let state: NotchState
    private let shelf = Shelf.shared

    var body: some View {
        HStack(spacing: 8) {
            shelfArea
            Button { AirDrop.send(shelf.items.map(\.url)) } label: {
                VStack(spacing: 6) {
                    Image(systemName: "dot.radiowaves.left.and.right").font(.system(size: 20))
                    Text("AirDrop").font(.system(size: 12, weight: .medium))
                }
                .foregroundStyle(state.dropZone == .airDrop || !shelf.items.isEmpty ? Color.primaryText : .secondaryText)
                .frame(width: NotchState.airDropWidth)
                .frame(maxHeight: .infinity)
                .background(zoneFill(.airDrop), in: .rect(cornerRadius: 14, style: .continuous))
                .contentShape(.rect)
            }
            .buttonStyle(PressStyle())
            .disabled(shelf.items.isEmpty)
            .accessibilityLabel("AirDrop all files on the shelf")
        }
        .animation(.easeOut(duration: 0.15), value: state.dropZone)
        .padding(.top, 4)
        .padding(.bottom, 12)
        .padding(.horizontal, NotchState.padding)
    }

    private var shelfArea: some View {
        ZStack {
            if shelf.items.isEmpty {
                VStack(spacing: 6) {
                    Image(systemName: "tray").font(.system(size: 20))
                    Text("Drop Files").font(.system(size: 12, weight: .medium))
                }
                .foregroundStyle(state.dropZone == .shelf ? Color.primaryText : .secondaryText)
            } else {
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    ScrollView(.horizontal) {
                        HStack(spacing: 3) {
                            ForEach(shelf.items) { FileTile(item: $0, now: context.date).transition(.opacity) }
                            if shelf.working > 0 { ProgressView().controlSize(.small).frame(width: 64) }
                        }
                        .padding(.horizontal, 8)
                        .frame(maxHeight: .infinity)
                    }
                    .scrollIndicators(.never)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(zoneFill(.shelf), in: .rect(cornerRadius: 14, style: .continuous))
        .clipShape(.rect(cornerRadius: 14, style: .continuous))
        .animation(.easeOut(duration: 0.2), value: shelf.items.map(\.id))
    }

    private func zoneFill(_ zone: DropZone) -> Color { state.dropZone == zone ? .fillActive : .fill }
}

private struct FileTile: View {
    let item: Shelf.Item
    let now: Date
    @State private var hover = false

    var body: some View {
        VStack(spacing: 2) {
            Group {
                if let image = item.thumbnail {
                    Image(nsImage: image).resizable().scaledToFit().clipShape(.rect(cornerRadius: 4, style: .continuous))
                } else {
                    Color.clear
                }
            }
            .frame(width: 50, height: 36)
            Text(item.name).font(.system(size: 10.5)).lineLimit(1).truncationMode(.middle)
            Group {
                if let expires = item.expires { Text(remaining(until: expires)) } else { Image(systemName: "pin.fill") }
            }
            .font(.system(size: 10).monospacedDigit())
            .foregroundStyle(Color.secondaryText)
            .frame(height: 12)
        }
        .frame(width: 64)
        .padding(.vertical, 3)
        .overlay { FileDragSource(item: item) }
        .overlay(alignment: .top) {
            if hover {
                HStack(spacing: 0) {
                    badge("ellipsis", "Actions for \(item.name)") { FileMenu.show(for: item) }
                    Spacer(minLength: 0)
                    badge(item.expires == nil ? "pin.slash.fill" : "pin.fill", item.expires == nil ? "Stop keeping \(item.name)" : "Keep \(item.name)") { Shelf.shared.toggleKept(item) }
                    Spacer(minLength: 0)
                    badge("xmark", "Remove \(item.name)") { Shelf.shared.remove(item) }
                }
                .padding(.top, 2)
            }
        }
        .onHover { hover = $0 }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(item.name)
        .accessibilityAction(named: "Remove") { Shelf.shared.remove(item) }
        .accessibilityAction(named: item.expires == nil ? "Stop keeping" : "Keep") { Shelf.shared.toggleKept(item) }
        .accessibilityAction(named: "Actions") { FileMenu.show(for: item) }
        .accessibilityAction(named: "AirDrop") { AirDrop.send([item.url]) }
    }

    private func remaining(until expires: Date) -> String {
        Duration.seconds(max(expires.timeIntervalSince(now), 0).rounded(.up)).formatted(.time(pattern: .minuteSecond))
    }

    private func badge(_ icon: String, _ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 8, weight: .bold))
                .frame(width: 19, height: 19)
                .foregroundStyle(.white)
                .background(Color(white: 0.3), in: .circle)
                .contentShape(.circle)
        }
        .buttonStyle(PressStyle())
        .accessibilityLabel(label)
    }
}

/// AppKit drag source, because it can promise that a drag only ever copies, never moves.
private struct FileDragSource: NSViewRepresentable {
    let item: Shelf.Item
    func makeNSView(context: Context) -> ShelfDragSource { ShelfDragSource(item: item) }
    func updateNSView(_ view: ShelfDragSource, context: Context) { view.item = item }
}

final class ShelfDragSource: NSView, NSDraggingSource {
    var item: Shelf.Item

    init(item: Shelf.Item) {
        self.item = item
        super.init(frame: .zero)
    }
    required init?(coder: NSCoder) { fatalError() }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) {}
    override func rightMouseDown(with event: NSEvent) { FileMenu.show(for: item) }
    override func mouseDragged(with event: NSEvent) {
        guard FileManager.default.fileExists(atPath: item.url.path) else { return Shelf.shared.remove(item) }
        let image = item.thumbnail ?? NSWorkspace.shared.icon(forFile: item.url.path)
        let scale = min(56 / max(image.size.width, image.size.height, 1), 1)
        let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        let p = convert(event.locationInWindow, from: nil)
        let drag = NSDraggingItem(pasteboardWriter: item.url as NSURL)
        drag.setDraggingFrame(CGRect(x: p.x - size.width / 2, y: p.y - size.height / 2, width: size.width, height: size.height), contents: image)
        Shelf.shared.draggingOut = true
        beginDraggingSession(with: [drag], event: event, source: self)
    }

    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation { .copy }
    func ignoreModifierKeys(for session: NSDraggingSession) -> Bool { true }
    func draggingSession(_ session: NSDraggingSession, movedTo screenPoint: NSPoint) {
        Main.delegate.controllers.forEach { $0.track(screenPoint, fileDrag: true) }
    }
    func draggingSession(_ session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation) {
        Shelf.shared.draggingOut = false
        Shelf.shared.removeExpired()
        Main.delegate.controllers.forEach { $0.track(screenPoint) }
    }
}
