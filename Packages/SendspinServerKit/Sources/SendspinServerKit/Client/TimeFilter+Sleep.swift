extension TimeFilter {
    /// Whether the Mac slept between two readings of `ServerClock.sleptMicros()`: its clock
    /// stood still, so what the filter measured before no longer holds. A sleep takes far
    /// longer than 1 ms; less is the readings' own error.
    static func sleptBetween(_ before: Int64, _ after: Int64) -> Bool {
        abs(after - before) > 1_000
    }
}
