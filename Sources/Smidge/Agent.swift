import AppKit

/// Tells the running Smidge that an assistant, or anything else, has finished:
///   Smidge done Claude          from a script
///   Smidge done Claude --hook   from a Claude Code hook, which sends the project folder as JSON
/// The message only ever becomes text on screen, since any app on this Mac could send one.
enum Agent {
    private static let message = Notification.Name("local.smidge.done")

    /// Runs instead of the app when it is started with these arguments.
    static func send(_ arguments: [String]) -> Bool {
        guard arguments.count > 1, arguments[1] == "done" else { return false }
        let hook = arguments.last == "--hook"
        let words = arguments.dropFirst(2).filter { $0 != "--hook" }
        let detail = hook ? project(from: (try? FileHandle.standardInput.readToEnd()) ?? Data()) : words.dropFirst().joined(separator: " ")
        DistributedNotificationCenter.default().postNotificationName(message, object: nil, userInfo: ["name": words.first ?? "Task", "detail": detail], deliverImmediately: true)
        return true
    }

    static func project(from hook: Data) -> String {
        let folder = (try? JSONSerialization.jsonObject(with: hook) as? [String: Any])?["cwd"] as? String
        return folder.map { ($0 as NSString).lastPathComponent } ?? ""
    }

    static func listen() {
        DistributedNotificationCenter.default().addObserver(forName: message, object: nil, queue: .main) { note in
            let name = note.userInfo?["name"] as? String ?? "Task", detail = note.userInfo?["detail"] as? String ?? ""
            MainActor.assumeIsolated { show(name, detail) }
        }
    }

    static func show(_ name: String, _ detail: String) {
        Peek.shared.show(.note(icon: "checkmark.circle.fill", title: "\(name.prefix(40)) is done", detail: String(detail.prefix(80))), for: 6)
    }

    // MARK: Claude Code

    private static var settings: URL { URL(filePath: NSHomeDirectory()).appending(path: ".claude/settings.json").resolvingSymlinksInPath() }
    private static var command: String { "\"\(Bundle.main.executablePath ?? "")\" done Claude --hook 2>/dev/null || true" }

    static var claudeInstalled: Bool { FileManager.default.fileExists(atPath: settings.deletingLastPathComponent().path) }
    static var connected: Bool { (try? Data(contentsOf: settings)).map(isConnected) ?? false }

    /// The hook holds the path of the app, which changes when the app is moved or renamed.
    static func repair() {
        guard connected, let data = try? Data(contentsOf: settings), let new = try? edit(data, command: command), !sameCommands(data, new) else { return }
        try? setConnected(true)
    }

    static func sameCommands(_ a: Data, _ b: Data) -> Bool {
        let roots = [a, b].map { try? JSONSerialization.jsonObject(with: $0) as? NSDictionary }
        return roots[0] == roots[1]
    }

    /// Changes only Smidge's own entry, and keeps a copy of the file as it was.
    static func setConnected(_ on: Bool) throws {
        let old = FileManager.default.fileExists(atPath: settings.path) ? try Data(contentsOf: settings) : nil
        let new = try edit(old ?? Data("{}".utf8), command: on ? command : nil)
        if let old { try old.write(to: settings.appendingPathExtension("before-smidge"), options: .atomic) }
        try new.write(to: settings, options: .atomic)
    }

    private static func isOurs(_ hook: [String: Any]) -> Bool { (hook["command"] as? String)?.contains("\" done Claude --hook") ?? false }

    static func isConnected(_ data: Data) -> Bool {
        let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        let groups = (root?["hooks"] as? [String: Any])?["Stop"] as? [[String: Any]] ?? []
        return groups.contains { ($0["hooks"] as? [[String: Any]] ?? []).contains(where: isOurs) }
    }

    static func edit(_ data: Data, command: String?) throws -> Data {
        // Anything of an unexpected shape is left alone rather than replaced.
        guard var root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              var hooks = (root["hooks"] ?? [String: Any]()) as? [String: Any],
              var stop = (hooks["Stop"] ?? [[String: Any]]()) as? [[String: Any]] else { throw CocoaError(.fileReadCorruptFile) }
        stop = stop.compactMap { group in
            guard let list = group["hooks"] as? [[String: Any]], list.contains(where: isOurs) else { return group }
            var group = group
            let rest = list.filter { !isOurs($0) }
            group["hooks"] = rest
            return rest.isEmpty ? nil : group
        }
        if let command { stop.append(["hooks": [["type": "command", "command": command]]]) }
        hooks["Stop"] = stop.isEmpty ? nil : stop
        root["hooks"] = hooks.isEmpty ? nil : hooks
        return try JSONSerialization.data(withJSONObject: root, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
    }
}
