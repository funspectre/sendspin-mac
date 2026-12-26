import Foundation
import Testing
@testable import SendspinServerKit

@Suite("Now playing")
struct NowPlayingTests {
    private func track(_ title: String, at timestamp: Int64) -> MetadataReceived {
        MetadataReceived(timestamp: timestamp, title: title)
    }

    private func nowPlaying(commands: Set<NowPlaying.Command> = [.play, .pause], speed: Double = 1) -> NowPlaying {
        NowPlaying(title: "Song", durationMs: 10_000, positionMs: 4_000, measuredAtUs: 1_000_000, speed: speed,
                   commands: commands)
    }

    private func status(playing: Bool, streaming: Bool = false, _ nowPlaying: NowPlaying?) -> SourceStatus {
        var status = SourceStatus()
        status.playingFormat = playing ? PlayerStream.supportedFormats[0] : nil
        status.streaming = streaming
        status.nowPlaying = nowPlaying
        return status
    }

    @Test("The position runs on at its speed, within the track") func position() {
        #expect(nowPlaying().positionMs(atUs: 3_000_000) == 6_000)
        #expect(nowPlaying(speed: 0).positionMs(atUs: 3_000_000) == 4_000)
        #expect(nowPlaying().positionMs(atUs: 60_000_000) == 10_000)
        #expect(nowPlaying().positionMs(atUs: -60_000_000) == 0)
        var radio = nowPlaying()
        radio.durationMs = nil
        #expect(radio.positionMs(atUs: 60_000_000) == 63_000)
    }

    @Test("It shows once the server plays here, and stays while that's paused") func showsWhilePaused() {
        #expect(!status(playing: false, nowPlaying()).showsNowPlaying(shown: false))
        #expect(status(playing: true, nowPlaying()).showsNowPlaying(shown: false))
        #expect(status(playing: false, nowPlaying()).showsNowPlaying(shown: true))
        #expect(!status(playing: false, nil).showsNowPlaying(shown: true))
    }

    /// Otherwise the media keys would leave the app that really plays.
    @Test("The Mac's own sound coming back isn't shown") func ownSoundIsntShown() {
        #expect(!status(playing: true, streaming: true, nowPlaying(commands: [.play])).showsNowPlaying(shown: true))
        #expect(status(playing: true, streaming: true, nowPlaying()).showsNowPlaying(shown: false))
    }

    @Test("A later track waits for its time; a new one replaces it") func scheduledMetadata() {
        var timeline = MetadataTimeline()
        timeline.receive(track("First", at: 900), nowUs: 0)
        #expect(timeline.current?.title == "First")  // the first applies at once
        timeline.receive(track("Second", at: 2_000), nowUs: 1_000)
        #expect(timeline.current?.title == "First")
        timeline.receive(track("Third", at: 3_000), nowUs: 1_500)
        let early = timeline.advance(toUs: 2_999)
        let due = timeline.advance(toUs: 3_000)
        #expect(!early && due && timeline.current?.title == "Third" && timeline.pending == nil)
    }

    @Test("A present update cancels the one that waits") func presentCancelsScheduled() {
        var timeline = MetadataTimeline()
        timeline.receive(track("First", at: 0), nowUs: 0)
        timeline.receive(track("Second", at: 2_000), nowUs: 1_000)
        timeline.receive(track("First", at: 1_100), nowUs: 1_100)
        #expect(timeline.pending == nil && timeline.current?.title == "First")
    }

    private func announce(_ size: UInt32, at timestamp: Int64 = 0) -> Data {
        var data = Data([2])
        withUnsafeBytes(of: timestamp.bigEndian) { data.append(contentsOf: $0) }
        withUnsafeBytes(of: size.bigEndian) { data.append(contentsOf: $0) }
        return data
    }

    @Test("An image shows when it's complete and due; an empty one clears it") func artwork() throws {
        var receiver = ArtworkReceiver()
        try receiver.receive(announce(4, at: 1_000))
        try receiver.receive(Data([0, 1, 2]))
        let partly = receiver.advance(toUs: 5_000)
        try receiver.receive(Data([0, 3, 4]))
        #expect(receiver.dueUs == 1_000)
        let early = receiver.advance(toUs: 999)
        let due = receiver.advance(toUs: 1_000)
        #expect(!partly && !early && due)
        #expect(receiver.current == Data([1, 2, 3, 4]))
        try receiver.receive(announce(0, at: 2_000))
        let cleared = receiver.advance(toUs: 2_000)
        #expect(cleared && receiver.current == nil)
    }

    @Test("A cancelled image never shows, also partly received") func cancelledArtwork() throws {
        var receiver = ArtworkReceiver()
        try receiver.receive(announce(4))
        try receiver.receive(Data([0, 1]))
        try receiver.receive(Data([1]))
        try receiver.receive(announce(1))
        try receiver.receive(Data([0, 9]))
        let shown = receiver.advance(toUs: 0)
        #expect(shown && receiver.current == Data([9]))
    }

    @Test("Malformed artwork is a protocol error") func malformedArtwork() throws {
        func receive(_ bodies: [Data]) throws {
            var receiver = ArtworkReceiver()
            for body in bodies { try receiver.receive(body) }
        }
        for body in [Data(), Data([0, 1]), Data([1, 0]), Data([2, 0]), Data([3]), Data([4])] {
            #expect(throws: ArtworkReceiver.Failure.self) { try receive([body]) }
        }
        #expect(throws: ArtworkReceiver.Failure.self) { try receive([announce(2), announce(2)]) }
        #expect(throws: ArtworkReceiver.Failure.self) { try receive([announce(2), Data([0, 1, 2, 3])]) }
    }

    @Test("Commands go out as the spec writes them") func commands() throws {
        let seek = try MessageCoding.encode(type: "client/command", payload: ClientCommandMessage(.seek, positionMs: 1_500))
        let json = try #require(try JSONSerialization.jsonObject(with: seek) as? [String: Any])
        let controller = try #require((json["payload"] as? [String: Any])?["controller"] as? [String: Any])
        #expect(controller["command"] as? String == "seek" && controller["position_ms"] as? Int == 1_500)
    }
}
