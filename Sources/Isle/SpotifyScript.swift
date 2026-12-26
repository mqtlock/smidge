import AppKit

/// Spotify's AppleScript interface, sent as Apple Events to a process ID.
/// Unlike `tell application`, that can never launch Spotify. Blocking: call off the main actor.
nonisolated struct SpotifyScript: Sendable {
    let pid: pid_t

    struct Snapshot: Sendable {
        var playing: Bool
        var position: Double
        var track: Spotify.Track
        var artworkURL: String
    }
    struct Failure: Error { let status: OSStatus }

    func snapshot() throws -> Snapshot? {
        let state = try get("pPlS").enumCodeValue
        guard state != code("kPSS") else { return nil }
        let track = property("pTrk", of: .null())
        func text(_ key: String) throws -> String { try get(key, of: track).stringValue ?? "" }
        return try Snapshot(playing: state == code("kPSP"),
                            position: get("pPos").doubleValue,
                            track: .init(id: text("ID  "), title: text("pnam"), artist: text("pArt"),
                                         duration: get("pDur", of: track).doubleValue / 1000),
                            artworkURL: (try? text("aUrl")) ?? "")
    }

    func command(_ id: String) throws { try send("spfy", id) }

    func seek(to seconds: Double) throws {
        try send("core", "setd", [("----", property("pPos", of: .null())), ("data", .init(double: seconds))])
    }

    /// 0 when allowed, -1744 when macOS has not asked yet, -1743 when refused.
    func permission(ask: Bool) -> OSStatus {
        let target = NSAppleEventDescriptor(processIdentifier: pid)
        return AEDeterminePermissionToAutomateTarget(target.aeDesc, typeWildCard, typeWildCard, ask)
    }

    private func get(_ key: String, of object: NSAppleEventDescriptor = .null()) throws -> NSAppleEventDescriptor {
        try send("core", "getd", [("----", property(key, of: object))])
    }

    @discardableResult
    private func send(_ suite: String, _ id: String, _ params: [(String, NSAppleEventDescriptor)] = []) throws -> NSAppleEventDescriptor {
        let event = NSAppleEventDescriptor(eventClass: code(suite), eventID: code(id), targetDescriptor: .init(processIdentifier: pid),
                                           returnID: AEReturnID(kAutoGenerateReturnID), transactionID: AETransactionID(kAnyTransactionID))
        for (key, value) in params { event.setParam(value, forKeyword: code(key)) }
        let reply = try event.sendEvent(options: [.waitForReply, .neverInteract], timeout: 2)
        if let error = reply.paramDescriptor(forKeyword: code("errn")), error.int32Value != 0 { throw Failure(status: error.int32Value) }
        return reply.paramDescriptor(forKeyword: code("----")) ?? .null()
    }

    private func property(_ key: String, of object: NSAppleEventDescriptor) -> NSAppleEventDescriptor {
        let spec = NSAppleEventDescriptor.record()
        spec.setDescriptor(.init(typeCode: code("prop")), forKeyword: code("want"))
        spec.setDescriptor(.init(enumCode: code("prop")), forKeyword: code("form"))
        spec.setDescriptor(.init(typeCode: code(key)), forKeyword: code("seld"))
        spec.setDescriptor(object, forKeyword: code("from"))
        return spec.coerce(toDescriptorType: code("obj ")) ?? spec
    }

    private func code(_ s: String) -> FourCharCode { s.utf8.reduce(0) { $0 << 8 | FourCharCode($1) } }
}
