import AppKit

/// Tells the running Smidge that an assistant, or anything else, has finished or is waiting for an answer:
///   Smidge done Claude             from a script
///   Smidge waiting Claude --hook   from a Claude Code hook, which sends the project folder as JSON
/// The message only ever becomes text on screen, since any app on this Mac could send one.
enum Agent {
    private static let message = Notification.Name("local.smidge.done")

    /// Runs instead of the app when it is started with these arguments.
    static func send(_ arguments: [String]) -> Bool {
        guard arguments.count > 1, ["done", "waiting"].contains(arguments[1]) else { return false }
        let hook = arguments.last == "--hook"
        let words = arguments.dropFirst(2).filter { $0 != "--hook" }
        let detail = hook ? project(from: (try? FileHandle.standardInput.readToEnd()) ?? Data()) : words.dropFirst().joined(separator: " ")
        DistributedNotificationCenter.default().postNotificationName(message, object: nil, userInfo: ["name": words.first ?? "Task", "detail": detail, "kind": arguments[1]], deliverImmediately: true)
        return true
    }

    static func project(from hook: Data) -> String {
        let folder = (try? JSONSerialization.jsonObject(with: hook) as? [String: Any])?["cwd"] as? String
        return folder.map { ($0 as NSString).lastPathComponent } ?? ""
    }

    static func listen() {
        DistributedNotificationCenter.default().addObserver(forName: message, object: nil, queue: .main) { note in
            let name = note.userInfo?["name"] as? String ?? "Task", detail = note.userInfo?["detail"] as? String ?? ""
            let waiting = note.userInfo?["kind"] as? String == "waiting"
            MainActor.assumeIsolated { show(name, detail, waiting: waiting) }
        }
    }

    static func show(_ name: String, _ detail: String, waiting: Bool = false) {
        Peek.shared.show(.note(icon: waiting ? "hand.raised.fill" : "checkmark.circle.fill", title: "\(name.prefix(40)) \(waiting ? "needs you" : "is done")",
                               detail: String(detail.prefix(80))), for: waiting ? 10 : 6)
    }

    // MARK: Claude Code

    private static var settings: URL { URL(filePath: NSHomeDirectory()).appending(path: ".claude/settings.json").resolvingSymlinksInPath() }
    private static var app: String { Bundle.main.executablePath ?? "" }
    /// Claude Code's event, which kinds of it count, and what Smidge is told. The waiting ones come once nothing was typed for about six seconds.
    private static let events: [(name: String, matcher: String?, word: String)] = [
        ("Stop", nil, "done"),
        ("Notification", "permission_prompt|elicitation_dialog|elicitation_url_dialog|agent_needs_input", "waiting"),
    ]

    static var claudeInstalled: Bool { FileManager.default.fileExists(atPath: settings.deletingLastPathComponent().path) }
    static var connected: Bool { (try? Data(contentsOf: settings)).map(isConnected) ?? false }

    /// The hook holds the path of the app, which changes when the app is moved or renamed.
    static func repair() {
        guard connected, let data = try? Data(contentsOf: settings), let new = try? edit(data, app: app), !sameCommands(data, new) else { return }
        try? setConnected(true)
    }

    static func sameCommands(_ a: Data, _ b: Data) -> Bool {
        let roots = [a, b].map { try? JSONSerialization.jsonObject(with: $0) as? NSDictionary }
        return roots[0] == roots[1]
    }

    /// Changes only Smidge's own entry, and keeps a copy of the file as it was.
    static func setConnected(_ on: Bool) throws {
        let old = FileManager.default.fileExists(atPath: settings.path) ? try Data(contentsOf: settings) : nil
        let new = try edit(old ?? Data("{}".utf8), app: on ? app : nil)
        if let old { try old.write(to: settings.appendingPathExtension("before-smidge"), options: .atomic) }
        try new.write(to: settings, options: .atomic)
    }

    private static func isOurs(_ hook: [String: Any]) -> Bool {
        let command = hook["command"] as? String ?? ""
        return events.contains { command.contains("\" \($0.word) Claude --hook") }
    }

    static func isConnected(_ data: Data) -> Bool {
        let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        let groups = (root?["hooks"] as? [String: Any])?["Stop"] as? [[String: Any]] ?? []
        return groups.contains { ($0["hooks"] as? [[String: Any]] ?? []).contains(where: isOurs) }
    }

    static func edit(_ data: Data, app: String?) throws -> Data {
        // Anything of an unexpected shape is left alone rather than replaced.
        guard var root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              var hooks = (root["hooks"] ?? [String: Any]()) as? [String: Any] else { throw CocoaError(.fileReadCorruptFile) }
        for event in events {
            guard var groups = (hooks[event.name] ?? [[String: Any]]()) as? [[String: Any]] else { throw CocoaError(.fileReadCorruptFile) }
            groups = groups.compactMap { group in
                guard let list = group["hooks"] as? [[String: Any]], list.contains(where: isOurs) else { return group }
                var group = group
                let rest = list.filter { !isOurs($0) }
                group["hooks"] = rest
                return rest.isEmpty ? nil : group
            }
            if let app {
                var group: [String: Any] = ["hooks": [["type": "command", "command": "\"\(app)\" \(event.word) Claude --hook 2>/dev/null || true"]]]
                group["matcher"] = event.matcher
                groups.append(group)
            }
            hooks[event.name] = groups.isEmpty ? nil : groups
        }
        root["hooks"] = hooks.isEmpty ? nil : hooks
        return try JSONSerialization.data(withJSONObject: root, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
    }
}
