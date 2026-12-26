import SwiftUI

struct ClipboardView: View {
    static let rowHeight: CGFloat = 28

    private let clipboard = Clipboard.shared
    @State private var copied: String?

    var body: some View {
        Group {
            switch clipboard.access {
            case .off:
                AccessView(icon: "list.clipboard", text: "Clipboard history", button: "Turn On") { clipboard.turnOn() }
            case .blocked:
                AccessView(icon: "list.clipboard", text: "Clipboard is off", button: "Open Settings") { openPrivacySettings("Pasteboard") }
            case .on where clipboard.items.isEmpty:
                VStack(spacing: 8) {
                    Image(systemName: "list.clipboard").font(.system(size: 22))
                    Text("Nothing Copied").font(.system(size: 12, weight: .medium))
                }
                .foregroundStyle(Color.secondaryText)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            case .on:
                list
            }
        }
        .onAppear { if clipboard.access == .blocked { clipboard.check() } }
    }

    private var list: some View {
        ScrollView {
            VStack(spacing: 0) {
                ForEach(clipboard.items, id: \.self) { text in
                    ClipRow(text: text, copied: copied == text) {
                        clipboard.copy(text)
                        copied = text
                        Task {
                            try? await Task.sleep(for: .seconds(1.2))
                            if copied == text { copied = nil }
                        }
                    }
                }
            }
            .animation(.easeOut(duration: 0.2), value: clipboard.items)
            .padding(.horizontal, NotchState.padding - 10)
            .padding(.top, 4)
            .padding(.bottom, 12)
        }
        .scrollIndicators(.never)
    }
}

private struct ClipRow: View {
    let text: String
    let copied: Bool
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Text(preview).font(.system(size: 13)).lineLimit(1).truncationMode(.tail)
                Spacer(minLength: 0)
                Image(systemName: copied ? "checkmark" : "doc.on.doc")
                    .font(.system(size: 11, weight: copied ? .bold : .regular))
                    .foregroundStyle(copied ? Color.primaryText : .secondaryText)
                    .contentTransition(.symbolEffect(.replace))
                    .opacity(copied || hover ? 1 : 0)
                    .frame(width: 16)
            }
            .padding(.horizontal, 10)
            .frame(height: ClipboardView.rowHeight)
            .background(copied ? Color.fillActive : hover ? Color.fill : .clear, in: .rect(cornerRadius: 9, style: .continuous))
            .contentShape(.rect)
        }
        .buttonStyle(PressStyle())
        .onHover { hover = $0 }
        .animation(.easeOut(duration: 0.15), value: copied)
        .accessibilityLabel(preview)
        .accessibilityHint("Copies this text")
    }

    /// One line; only the start is laid out, however long the text is.
    private var preview: String {
        text.prefix(300).split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }
}
