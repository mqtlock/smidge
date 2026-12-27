import Foundation
import Observation

/// Timed lyrics from lrclib.net, a free public collection. Off until the user turns it on, since it sends the song's name there.
@Observable final class Lyrics {
    static let shared = Lyrics()
    static let key = "lockLyrics"
    static var enabled: Bool { UserDefaults.standard.bool(forKey: key) }

    nonisolated struct Line: Equatable, Sendable { var time: Double, text: String }
    nonisolated struct Song: Decodable, Sendable { var duration: Double?, syncedLyrics: String? }

    var lines: [Line] = []
    /// Why there are no lines, in place of them.
    var note = ""
    @ObservationIgnored private var loaded: Player.Track?
    /// Keeps nothing on disk.
    @ObservationIgnored private let session = URLSession(configuration: .ephemeral)

    /// Called only while the lock screen shows a song.
    func load(_ track: Player.Track) async {
        #if DEBUG
        if Demo.active, !Demo.flags.contains("live") { return }
        #endif
        guard Self.enabled else { return (lines, note) = ([], "") }
        guard loaded != track else { return }
        (lines, note, loaded) = ([], "", nil)
        guard let url = Self.address(track) else { return }
        let answer = try? await session.data(from: url)
        guard !Task.isCancelled else { return }
        guard let (data, response) = answer, (response as? HTTPURLResponse)?.statusCode == 200, let songs = try? JSONDecoder().decode([Song].self, from: data) else {
            return note = "Couldn’t load lyrics"
        }
        (lines, loaded) = (Self.choose(songs, duration: track.duration), track)
        if lines.isEmpty { note = "No timed lyrics for this song" }
    }

    static func address(_ track: Player.Track) -> URL? {
        guard !track.title.isEmpty, !track.artist.isEmpty else { return nil }
        // "Song - Remastered 2011" and "Song (feat. X)" are listed as "Song".
        let title = track.title.replacing(/\ - .*$/, with: "").replacing(/\ [(\[](feat|ft|with|remaster).*$/.ignoresCase(), with: "")
        var parts = URLComponents()
        parts.queryItems = [.init(name: "track_name", value: title), .init(name: "artist_name", value: track.artist)]
        // A plus would otherwise arrive as a space.
        let query = (parts.percentEncodedQuery ?? "").replacing("+", with: "%2B")
        return URL(string: "https://lrclib.net/api/search?" + query)
    }

    /// The version closest in length, since the times of another version would be off.
    static func choose(_ songs: [Song], duration: Double) -> [Line] {
        func gap(_ song: Song) -> Double { abs((song.duration ?? .infinity) - duration) }
        let fitting = songs.filter { $0.syncedLyrics?.isEmpty == false && gap($0) <= 3 }
        return fitting.min { gap($0) < gap($1) }.map { parse($0.syncedLyrics ?? "") } ?? []
    }

    /// Lines such as `[01:02.50] words`; one line may carry several times.
    static func parse(_ text: String) -> [Line] {
        text.split(whereSeparator: \.isNewline).flatMap { row -> [Line] in
            let times = row.matches(of: /\[(\d+):(\d+(?:\.\d+)?)\]/)
            let words = row.replacing(/\[[^\]]*\]/, with: "").trimmingCharacters(in: .whitespaces)
            return times.compactMap { m in Double(m.1).flatMap { min in Double(m.2).map { Line(time: min * 60 + $0, text: words) } } }
        }.sorted { $0.time < $1.time }
    }

    /// The line being sung; none before the first.
    static func index(_ lines: [Line], at seconds: Double) -> Int? { lines.lastIndex { $0.time <= seconds } }
}
