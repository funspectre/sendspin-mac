import Testing
@testable import SendspinServerKit

struct SleepTests {
    @Test func awakeTheReadingsAgree() {
        let first = ServerClock.sleptMicros()
        for _ in 0..<10_000 {
            #expect(!TimeFilter.sleptBetween(first, ServerClock.sleptMicros()))
        }
    }

    @Test func aShortSleepCounts() {
        #expect(TimeFilter.sleptBetween(5_000_000, 5_100_000))
    }

    /// Why the filter starts over: it takes a jump of its clock for noise, for minutes.
    @Test func aFilterThatStartsOverIsRightAtOnce() {
        var filter = TimeFilter()
        for burst in 1...40 {
            filter.update(measurement: 5_000_000, maxError: 1_500, timeAdded: Int64(burst) * 9_000_000)
        }
        let sleptUs: Int64 = 300_000
        let nowUs: Int64 = 41 * 9_000_000
        var kept = filter, restarted = TimeFilter()
        kept.update(measurement: 5_000_000 + sleptUs, maxError: 1_500, timeAdded: nowUs)
        restarted.update(measurement: 5_000_000 + sleptUs, maxError: 1_500, timeAdded: nowUs)
        let expected = nowUs + 5_000_000 + sleptUs
        #expect(abs(kept.serverTime(fromClient: nowUs) - expected) > 200_000)
        #expect(restarted.serverTime(fromClient: nowUs) == expected)
    }
}
