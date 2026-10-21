package com.noop.analytics

import com.noop.data.EventRow
import com.noop.data.GravitySample
import com.noop.data.HrSample
import com.noop.data.RrInterval
import org.junit.Assert.*
import org.junit.Test

/** Swift twin: `ChargerParkingTests`. The expected literals are the Swift suite's, verbatim. */
class ChargerParkingTest {
    private val t0 = 1_800_000_000L   // bin-aligned (divisible by 600)

    private fun ev(dt: Long, on: Boolean) =
        EventRow("test", t0 + dt, if (on) "CHARGING_ON(7)" else "CHARGING_OFF(8)", "{}")
    /** Gravity from [from] to [to] (exclusive) every [step] s; odd samples are offset by [wobble] g on x. */
    private fun grav(from: Long, to: Long, step: Long = 5, wobble: Double = 0.0) =
        (t0 + from until t0 + to step step).map {
            GravitySample("test", it, if ((it / step) % 2 == 0L) 0.0 else wobble, 0.02, 1.0)
        }
    private fun fmt(spans: List<Pair<Long, Long>>) = spans.map { "${it.first - t0}:${it.second - t0}" }

    @Test fun chargingSpansCoalescePulsesAndCloseAnOpenTailAtWindowEnd() {
        val events = listOf(ev(5000, true), ev(300, true), ev(700, false), ev(1000, true), ev(3000, false))
        assertEquals(listOf("300:3000", "5000:9000"), fmt(ChargerParking.chargingSpans(events, t0 + 9000)))
        assertEquals(emptyList<String>(),
            fmt(ChargerParking.chargingSpans(listOf(ev(100, false), ev(9500, true)), t0 + 9000)))
    }

    @Test fun stillStretchesSplitOnAMovingBinAndIgnoreSparseBins() {
        val moving = grav(0, 3600) + grav(3600, 4200, wobble = 0.05) + grav(4200, 14400)
        assertEquals(listOf("0:3600", "4200:14400"), fmt(ChargerParking.stillStretches(moving)))
        assertEquals(emptyList<String>(), fmt(ChargerParking.stillStretches(grav(0, 14400, step = 20))))
    }

    @Test fun parkedNeedsChargingOverlapAndAnHour() {
        val events = listOf(ev(600, true), ev(2400, false))
        assertEquals(listOf("0:14400"), fmt(ChargerParking.intervals(events, grav(0, 14400), t0 + 20000)))
        assertEquals(listOf("0:3600"), fmt(ChargerParking.intervals(events, grav(0, 3600), t0 + 20000)))
        assertEquals(emptyList<String>(), fmt(ChargerParking.intervals(events, grav(0, 3000), t0 + 20000)))
        assertEquals(emptyList<String>(), fmt(ChargerParking.intervals(emptyList(), grav(0, 14400), t0 + 20000)))
        assertEquals(emptyList<String>(),
            fmt(ChargerParking.intervals(events, grav(0, 14400, wobble = 0.05), t0 + 20000)))
    }

    @Test fun excludingAndDiagLine() {
        val spans = listOf(t0 + 100 to t0 + 200)
        val hr = listOf(99L, 100L, 199L, 200L).map { HrSample("test", t0 + it, 60) }
        assertEquals(listOf(99L, 200L), ChargerParking.excluding(hr, spans) { it.ts }.map { it.ts - t0 })
        assertSame(hr, ChargerParking.excluding(hr, emptyList()) { it.ts })
        assertNull(ChargerParking.diagLine("2026-10-21", emptyList()))
        assertEquals("chargerParked day=2026-10-21 spans=1000-4600,9000-9600 min=70",
            ChargerParking.diagLine("2026-10-21", listOf(1000L to 4600L, 9000L to 9600L)))
    }

    /** End to end through analyzeDay: a strap parked on its charger overnight, streaming phantom HR and
     *  R-R, is staged as sleep without `chargerParked` and is gone with it. */
    @Test fun analyzeDayDropsAParkedChargerNight() {
        val start = 1_792_530_000L - 1_792_530_000L % 600
        val end = start + 4 * 3600
        val grav = (start until end).map { GravitySample("test", it, 0.01, 0.02, 1.01) }
        val hr = (start until end).map { HrSample("test", it, (55 + it % 3).toInt()) }
        val rr = (start until end).map { RrInterval("test", it, (1050 + (it % 7) * 20).toInt()) }
        val events = listOf(EventRow("test", start + 60, "CHARGING_ON(7)", "{}"),
            EventRow("test", start + 9000, "CHARGING_OFF(8)", "{}"))
        val parked = ChargerParking.intervals(events, grav, end)
        assertEquals(listOf("0:14400"), parked.map { "${it.first - start}:${it.second - start}" })
        val before = AnalyticsEngine.analyzeDay(day = "2026-10-21", hr = hr, rr = rr, gravity = grav,
            profile = UserProfile())
        assertFalse("precondition: the parked strap reads as sleep", before.sleepSessions.isEmpty())
        val after = AnalyticsEngine.analyzeDay(day = "2026-10-21", hr = hr, rr = rr, gravity = grav,
            profile = UserProfile(), chargerParked = parked)
        assertTrue(after.sleepSessions.isEmpty())
        assertNull(after.daily.avgHrv)
    }
}
