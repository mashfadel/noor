import WhoopProtocol

/// Off-wrist time on a charger, recovered from the strap's CHARGING_ON/CHARGING_OFF events and gravity.
///
/// A strap left on a charger is the worst case for every wear gate downstream: it lies perfectly still
/// (the gravity spine reads sleep), the optical sensor keeps emitting plausible-looking HR and R-R from
/// ambient light (so the HR-gap off-wrist proxy sees a dense, "worn" stream), and the strap may not raise
/// WRIST_OFF until long after charging ends. One owner's night (2026-10-20) staged 22:28 → 06:39 as sleep
/// with an HRV of 122 ms and a 99.6 recovery while the strap sat on its charger from 22:27 to about 02:28.
///
/// Charging alone is NOT off-wrist evidence: the 5.0/MG battery pack charges the strap while it is worn,
/// and a recorded pack session (2026-10-14) showed real motion and real HR throughout. What separates the
/// two is how still the strap is. Over a week of that owner's worn data the longest run of consecutive
/// 10-minute bins whose gravity moved less than `stillRangeG` on every axis was 50 minutes; the charger
/// produced 240. So an interval is reported only where BOTH hold: the strap is charging, and it is parked
/// (`minParkedS` or more of consecutive still bins). The parked stretch is reported whole, so the time a
/// strap stays on the cradle after the charge completes is covered too.
///
/// A strap with sparse gravity (a WHOOP 4.0 sync) never fills a bin to `minBinSamples`, so this is a no-op
/// there. Kotlin twin: `ChargerParking`.
public enum ChargerParking {
    /// CHARGING_OFF → CHARGING_ON gaps up to this long are one charge: the strap pulse-charges, toggling
    /// the pair every ~6 minutes for the whole session.
    public static let chargePulseGapS = 15 * 60
    /// Width of the stillness bins (seconds), aligned to the unix epoch.
    public static let binS = 600
    /// Fewest gravity samples a bin needs before it can be called still (one per 10 s).
    public static let minBinSamples = 60
    /// A bin is still when every axis of gravity spans less than this (g) inside it.
    public static let stillRangeG = 0.03
    /// Shortest run of consecutive still bins that counts as parked (seconds).
    public static let minParkedS = 60 * 60

    /// Charging `[start, end)` spans from CHARGING_ON/CHARGING_OFF events, pulse gaps coalesced. An ON with
    /// no later OFF closes at `windowEnd`. Kinds are formatted "NAME(n)" and matched by prefix.
    public static func chargingSpans(events: [WhoopEvent], windowEnd: Int) -> [(start: Int, end: Int)] {
        let charge = events
            .filter { $0.ts <= windowEnd && ($0.kind.hasPrefix("CHARGING_ON") || $0.kind.hasPrefix("CHARGING_OFF")) }
            .sorted { ($0.ts, $0.kind) < ($1.ts, $1.kind) }
        var raw: [(start: Int, end: Int)] = []
        var open: Int? = nil
        for e in charge {
            if e.kind.hasPrefix("CHARGING_ON") {
                if open == nil { open = e.ts }
            } else {
                if let s = open, e.ts > s { raw.append((start: s, end: e.ts)) }
                open = nil
            }
        }
        if let s = open, windowEnd > s { raw.append((start: s, end: windowEnd)) }
        var spans: [(start: Int, end: Int)] = []
        for r in raw {
            if let last = spans.last, r.start - last.end <= chargePulseGapS {
                spans[spans.count - 1].end = max(last.end, r.end)
            } else {
                spans.append(r)
            }
        }
        return spans
    }

    /// Runs of consecutive still bins as `[start, end)`, regardless of length.
    public static func stillStretches(gravity: [GravitySample]) -> [(start: Int, end: Int)] {
        struct Bin { var n = 0, x0 = 0.0, x1 = 0.0, y0 = 0.0, y1 = 0.0, z0 = 0.0, z1 = 0.0 }
        var bins: [Int: Bin] = [:]
        for g in gravity {
            let k = g.ts / binS
            if var b = bins[k] {
                b.n += 1
                b.x0 = min(b.x0, g.x); b.x1 = max(b.x1, g.x)
                b.y0 = min(b.y0, g.y); b.y1 = max(b.y1, g.y)
                b.z0 = min(b.z0, g.z); b.z1 = max(b.z1, g.z)
                bins[k] = b
            } else {
                bins[k] = Bin(n: 1, x0: g.x, x1: g.x, y0: g.y, y1: g.y, z0: g.z, z1: g.z)
            }
        }
        let still = bins.filter { _, b in
            b.n >= minBinSamples
                && b.x1 - b.x0 < stillRangeG && b.y1 - b.y0 < stillRangeG && b.z1 - b.z0 < stillRangeG
        }.keys.sorted()
        var out: [(start: Int, end: Int)] = []
        for k in still {
            if let last = out.last, last.end == k * binS {
                out[out.count - 1].end = (k + 1) * binS
            } else {
                out.append((start: k * binS, end: (k + 1) * binS))
            }
        }
        return out
    }

    /// Parked-on-a-charger `[start, end)` intervals: still stretches of at least `minParkedS` that overlap
    /// a charging span. Empty when the strap never charged in the window.
    public static func intervals(events: [WhoopEvent], gravity: [GravitySample],
                                 windowEnd: Int) -> [(start: Int, end: Int)] {
        let charging = chargingSpans(events: events, windowEnd: windowEnd)
        if charging.isEmpty { return [] }
        return stillStretches(gravity: gravity).filter { p in
            p.end - p.start >= minParkedS && charging.contains { c in p.start < c.end && c.start < p.end }
        }
    }

    /// `samples` without those whose timestamp falls inside any interval. Returns the input untouched when
    /// there are no intervals, so a night with no charger time is byte-identical.
    public static func excluding<T>(_ samples: [T], _ intervals: [(start: Int, end: Int)],
                                    ts: (T) -> Int) -> [T] {
        if intervals.isEmpty { return samples }
        return samples.filter { s in
            let t = ts(s)
            return !intervals.contains { t >= $0.start && t < $0.end }
        }
    }

    /// Always-on per-day evidence line, or nil when nothing was excluded. Byte-identical to Kotlin.
    public static func diagLine(day: String, intervals: [(start: Int, end: Int)]) -> String? {
        if intervals.isEmpty { return nil }
        let spans = intervals.map { "\($0.start)-\($0.end)" }.joined(separator: ",")
        let minutes = intervals.reduce(0) { $0 + ($1.end - $1.start) } / 60
        return "chargerParked day=\(day) spans=\(spans) min=\(minutes)"
    }
}
