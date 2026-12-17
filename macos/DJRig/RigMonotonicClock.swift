import Darwin

/// The producer's CPython time.monotonic() uses mach_absolute_time() on Darwin.
enum RigMonotonicClock {
    private static let millisecondsPerTick: Double = {
        var timebase = mach_timebase_info_data_t()
        mach_timebase_info(&timebase)
        return Double(timebase.numer) / Double(timebase.denom) / 1_000_000
    }()

    static func now() -> Double {
        Double(mach_absolute_time()) * millisecondsPerTick
    }
}
