import Foundation

/// A paired reading of the wall clock and a clock that keeps counting while the phone sleeps.
/// Comparing the two is how a changed device clock is noticed.
struct ClockReading: Codable, Hashable, Sendable {
    var wall: Date
    /// Seconds since the device started, including sleep.
    var monotonic: Double
}

/// Injected time. Production uses the device; tests pass a clock they control.
struct AppClock: Sendable {
    var read: @Sendable () -> ClockReading
    var timeZone: @Sendable () -> TimeZone

    var now: Date { read().wall }
    var today: LocalDay { LocalDay(now, in: timeZone()) }

    static let system = AppClock(
        read: {
            // Whole milliseconds keep stored and exported dates identical.
            let ms = (Date().timeIntervalSinceReferenceDate * 1000).rounded()
            var spec = timespec()
            clock_gettime(CLOCK_MONOTONIC, &spec)
            return ClockReading(wall: Date(timeIntervalSinceReferenceDate: ms / 1000),
                                monotonic: Double(spec.tv_sec) + Double(spec.tv_nsec) / 1e9)
        },
        timeZone: { TimeZone.autoupdatingCurrent })
}

/// Deterministic generator (SplitMix64). The same seed always yields the same schedule.
struct SeededGenerator: RandomNumberGenerator, Sendable {
    private var state: UInt64
    init(seed: UInt64) { state = seed }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}
