import Foundation

/// What a server's group plays, for macOS's Now Playing (roles/metadata, artwork and controller).
public struct NowPlaying: Equatable, Sendable {
    public enum Command: String, Sendable {
        case play, pause, next, previous, seek
    }

    public var title: String
    public var artist: String?
    public var album: String?
    /// Nil when unknown, as for live radio.
    public var durationMs: Int?
    /// At `measuredAtUs`; nil without a position to show.
    public var positionMs: Int?
    /// On this Mac's clock (`ServerClock`).
    public var measuredAtUs: Int64
    /// 1 is normal, 0 paused.
    public var speed: Double
    /// A JPEG.
    public var artwork: Data?
    /// What the server takes now.
    public var commands: Set<Command> = []
    public var seekMaxMs: Int?

    /// The position now (roles/metadata/v1.md, Calculating current track position).
    public func positionMs(atUs nowUs: Int64) -> Int? {
        guard let positionMs else { return nil }
        let position = max(0, Double(positionMs) + Double(nowUs - measuredAtUs) / 1_000 * speed)
        return Int(durationMs.map { min(position, Double($0)) } ?? position)
    }
}

extension SourceStatus {
    /// Whether macOS should show what the server plays, and send it the media keys. It starts
    /// when the server plays on this Mac, and stays while that's paused, so it can go on.
    public func showsNowPlaying(shown: Bool) -> Bool {
        guard let nowPlaying else { return false }
        // The Mac's own sound comes back here: the app it's from has the media keys. A server
        // can't pause a source, which tells it from the server's own music.
        if streaming && !nowPlaying.commands.contains(.pause) { return false }
        return playing || shown
    }

    /// It plays on this Mac now, not paused.
    public var nowPlayingIsRunning: Bool { playing && nowPlaying?.speed != 0 }
}

/// The metadata role's state on the client: the current one, and at most one that takes effect
/// later (roles/metadata/v1.md, Scheduled metadata updates).
struct MetadataTimeline {
    private(set) var current: MetadataReceived?
    private(set) var pending: MetadataReceived?

    /// `nowUs` is the server's time, nil before the clock is measured.
    mutating func receive(_ metadata: MetadataReceived, nowUs: Int64?) {
        if current != nil, let nowUs, metadata.timestamp > nowUs {
            pending = metadata
        } else {
            current = metadata
            pending = nil
        }
    }

    /// Apply the pending update once it's due; true when it was.
    mutating func advance(toUs nowUs: Int64) -> Bool {
        guard let pending, pending.timestamp <= nowUs else { return false }
        current = pending
        self.pending = nil
        return true
    }
}

/// One artwork channel on the client: images come as an announce and then parts, and show at
/// their time (roles/artwork/v1.md, Artwork (binary)).
struct ArtworkReceiver {
    enum Failure: Error { case malformed(String) }

    /// Larger images are counted, not kept: a 512-pixel JPEG is far smaller.
    static let maxImageBytes = 4 << 20

    private struct Image {
        var timestampUs: Int64
        var size: Int
        var received = 0
        var data = Data()
        var isComplete: Bool { received == size }
    }

    private(set) var current: Data?
    private var pending: Image?

    /// When a complete image is to show, on the server's clock.
    var dueUs: Int64? { pending.flatMap { $0.isComplete ? $0.timestampUs : nil } }

    /// An artwork message without its type byte.
    mutating func receive(_ body: Data) throws {
        guard let flags = body.first else { throw Failure.malformed("no flags") }
        let rest = body.dropFirst()
        switch flags {
        case 0:
            guard var image = pending, !image.isComplete else { throw Failure.malformed("a part without a transfer") }
            image.received += rest.count
            guard image.received <= image.size else { throw Failure.malformed("more data than announced") }
            if image.size <= Self.maxImageBytes { image.data.append(rest) }
            pending = image
        case 1:
            guard rest.isEmpty else { throw Failure.malformed("a cancel with data") }
            pending = nil
        case 2:
            guard rest.count == 12 else { throw Failure.malformed("an announce of \(body.count + 1) bytes") }
            if let pending, !pending.isComplete { throw Failure.malformed("an announce during a transfer") }
            let timestamp = rest.prefix(8).reduce(UInt64(0)) { $0 << 8 | UInt64($1) }
            let size = rest.suffix(4).reduce(0) { $0 << 8 | Int($1) }
            pending = Image(timestampUs: Int64(bitPattern: timestamp), size: size)
        default:
            throw Failure.malformed("flags \(flags)")
        }
    }

    /// Show the pending image once it's complete and due; true when it was. An empty one clears.
    mutating func advance(toUs nowUs: Int64) -> Bool {
        guard let pending, pending.isComplete, pending.timestampUs <= nowUs else { return false }
        current = pending.data.isEmpty ? nil : pending.data
        self.pending = nil
        return true
    }
}
