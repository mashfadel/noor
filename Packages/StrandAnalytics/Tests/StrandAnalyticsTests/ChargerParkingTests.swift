import XCTest
import WhoopProtocol
@testable import StrandAnalytics

/// Kotlin twin: `ChargerParkingTest`. The expected literals are shared verbatim between the two.
final class ChargerParkingTests: XCTestCase {
    private let t0 = 1_800_000_000   // bin-aligned (divisible by 600)

    private func ev(_ dt: Int, _ on: Bool) -> WhoopEvent {
        WhoopEvent(ts: t0 + dt, kind: on ? "CHARGING_ON(7)" : "CHARGING_OFF(8)", payload: [:])
    }
    /// Gravity from `from` to `to` (exclusive) every `step` s; odd samples are offset by `wobble` g on x.
    private func grav(_ from: Int, _ to: Int, step: Int = 5, wobble: Double = 0) -> [GravitySample] {
        stride(from: t0 + from, to: t0 + to, by: step).map {
            GravitySample(ts: $0, x: ($0 / step) % 2 == 0 ? 0 : wobble, y: 0.02, z: 1.0)
        }
    }
    private func fmt(_ spans: [(start: Int, end: Int)]) -> [String] {
        spans.map { "\($0.start - t0):\($0.end - t0)" }
    }

    func testChargingSpansCoalescePulsesAndCloseAnOpenTailAtWindowEnd() {
        let events = [ev(5000, true), ev(300, true), ev(700, false), ev(1000, true), ev(3000, false)]
        XCTAssertEqual(fmt(ChargerParking.chargingSpans(events: events, windowEnd: t0 + 9000)),
                       ["300:3000", "5000:9000"])
        // An OFF with no ON, and events past the window, contribute nothing.
        XCTAssertEqual(fmt(ChargerParking.chargingSpans(events: [ev(100, false), ev(9500, true)],
                                                        windowEnd: t0 + 9000)), [])
    }

    func testStillStretchesSplitOnAMovingBinAndIgnoreSparseBins() {
        let moving = grav(0, 3600) + grav(3600, 4200, wobble: 0.05) + grav(4200, 14400)
        XCTAssertEqual(fmt(ChargerParking.stillStretches(gravity: moving)), ["0:3600", "4200:14400"])
        XCTAssertEqual(fmt(ChargerParking.stillStretches(gravity: grav(0, 14400, step: 20))), [])
    }

    func testParkedNeedsChargingOverlapAndAnHour() {
        let events = [ev(600, true), ev(2400, false)]
        // A 4 h parked stretch overlapping the charge is reported whole, past the charge's end.
        XCTAssertEqual(fmt(ChargerParking.intervals(events: events, gravity: grav(0, 14400),
                                                    windowEnd: t0 + 20000)), ["0:14400"])
        // Exactly one hour qualifies; 50 minutes does not.
        XCTAssertEqual(fmt(ChargerParking.intervals(events: events, gravity: grav(0, 3600),
                                                    windowEnd: t0 + 20000)), ["0:3600"])
        XCTAssertEqual(fmt(ChargerParking.intervals(events: events, gravity: grav(0, 3000),
                                                    windowEnd: t0 + 20000)), [])
        // Still, but never charging: not a charger.
        XCTAssertEqual(fmt(ChargerParking.intervals(events: [], gravity: grav(0, 14400),
                                                    windowEnd: t0 + 20000)), [])
        // Charging while worn (the battery pack): the strap moves, so nothing is parked.
        XCTAssertEqual(fmt(ChargerParking.intervals(events: events, gravity: grav(0, 14400, wobble: 0.05),
                                                    windowEnd: t0 + 20000)), [])
    }

    func testExcludingAndDiagLine() {
        let spans = [(start: t0 + 100, end: t0 + 200)]
        let hr = [99, 100, 199, 200].map { HRSample(ts: t0 + $0, bpm: 60) }
        XCTAssertEqual(ChargerParking.excluding(hr, spans) { $0.ts }.map { $0.ts - t0 }, [99, 200])
        XCTAssertEqual(ChargerParking.excluding(hr, []) { $0.ts }, hr)
        XCTAssertNil(ChargerParking.diagLine(day: "2026-10-21", intervals: []))
        XCTAssertEqual(ChargerParking.diagLine(day: "2026-10-21",
                                               intervals: [(start: 1000, end: 4600), (start: 9000, end: 9600)]),
                       "chargerParked day=2026-10-21 spans=1000-4600,9000-9600 min=70")
    }

    /// End to end through analyzeDay: a strap parked on its charger overnight, streaming phantom HR and
    /// R-R, is staged as sleep without `chargerParked` and is gone with it.
    func testAnalyzeDayDropsAParkedChargerNight() {
        let start = 1_792_530_000 - 1_792_530_000 % 600   // 2026-10-20 ~22:20 UTC, bin-aligned
        let end = start + 4 * 3600
        let grav = stride(from: start, to: end, by: 1).map { GravitySample(ts: $0, x: 0.01, y: 0.02, z: 1.01) }
        let hr = stride(from: start, to: end, by: 1).map { HRSample(ts: $0, bpm: 55 + $0 % 3) }
        let rr = stride(from: start, to: end, by: 1).map { RRInterval(ts: $0, rrMs: 1050 + ($0 % 7) * 20) }
        let events = [WhoopEvent(ts: start + 60, kind: "CHARGING_ON(7)", payload: [:]),
                      WhoopEvent(ts: start + 9000, kind: "CHARGING_OFF(8)", payload: [:])]
        let parked = ChargerParking.intervals(events: events, gravity: grav, windowEnd: end)
        XCTAssertEqual(parked.map { "\($0.start - start):\($0.end - start)" }, ["0:14400"])
        let before = AnalyticsEngine.analyzeDay(day: "2026-10-21", hr: hr, rr: rr, gravity: grav,
                                                profile: UserProfile())
        XCTAssertFalse(before.sleepSessions.isEmpty, "precondition: the parked strap reads as sleep")
        let after = AnalyticsEngine.analyzeDay(day: "2026-10-21", hr: hr, rr: rr, gravity: grav,
                                               profile: UserProfile(), chargerParked: parked)
        XCTAssertTrue(after.sleepSessions.isEmpty)
        XCTAssertNil(after.daily.avgHrv)
    }
}
