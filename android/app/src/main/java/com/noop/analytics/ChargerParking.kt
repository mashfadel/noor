package com.noop.analytics

import com.noop.data.EventRow
import com.noop.data.GravitySample

/**
 * Off-wrist time on a charger, recovered from the strap's CHARGING_ON/CHARGING_OFF events and gravity.
 *
 * A strap left on a charger is the worst case for every wear gate downstream: it lies perfectly still
 * (the gravity spine reads sleep), the optical sensor keeps emitting plausible-looking HR and R-R from
 * ambient light (so the HR-gap off-wrist proxy sees a dense, "worn" stream), and the strap may not raise
 * WRIST_OFF until long after charging ends. One owner's night (2026-10-20) staged 22:28 → 06:39 as sleep
 * with an HRV of 122 ms and a 99.6 recovery while the strap sat on its charger from 22:27 to about 02:28.
 *
 * Charging alone is NOT off-wrist evidence: the 5.0/MG battery pack charges the strap while it is worn,
 * and a recorded pack session (2026-10-14) showed real motion and real HR throughout. What separates the
 * two is how still the strap is. Over a week of that owner's worn data the longest run of consecutive
 * 10-minute bins whose gravity moved less than [STILL_RANGE_G] on every axis was 50 minutes; the charger
 * produced 240. So an interval is reported only where BOTH hold: the strap is charging, and it is parked
 * ([MIN_PARKED_S] or more of consecutive still bins). The parked stretch is reported whole, so the time a
 * strap stays on the cradle after the charge completes is covered too.
 *
 * A strap with sparse gravity (a WHOOP 4.0 sync) never fills a bin to [MIN_BIN_SAMPLES], so this is a
 * no-op there. Swift twin: `ChargerParking`.
 */
object ChargerParking {
    /** CHARGING_OFF → CHARGING_ON gaps up to this long are one charge (the strap pulse-charges). */
    const val CHARGE_PULSE_GAP_S = 15L * 60
    /** Width of the stillness bins (seconds), aligned to the unix epoch. */
    const val BIN_S = 600L
    /** Fewest gravity samples a bin needs before it can be called still (one per 10 s). */
    const val MIN_BIN_SAMPLES = 60
    /** A bin is still when every axis of gravity spans less than this (g) inside it. */
    const val STILL_RANGE_G = 0.03
    /** Shortest run of consecutive still bins that counts as parked (seconds). */
    const val MIN_PARKED_S = 60L * 60

    /**
     * Charging [start, end) spans from CHARGING_ON/CHARGING_OFF events, pulse gaps coalesced. An ON with
     * no later OFF closes at [windowEnd]. Kinds are formatted "NAME(n)" and matched by prefix.
     */
    fun chargingSpans(events: List<EventRow>, windowEnd: Long): List<Pair<Long, Long>> {
        val charge = events
            .filter { it.ts <= windowEnd && (it.kind.startsWith("CHARGING_ON") || it.kind.startsWith("CHARGING_OFF")) }
            .sortedWith(compareBy({ it.ts }, { it.kind }))
        val raw = ArrayList<Pair<Long, Long>>()
        var open: Long? = null
        for (e in charge) {
            if (e.kind.startsWith("CHARGING_ON")) {
                if (open == null) open = e.ts
            } else {
                val s = open
                if (s != null && e.ts > s) raw.add(s to e.ts)
                open = null
            }
        }
        val s = open
        if (s != null && windowEnd > s) raw.add(s to windowEnd)
        val spans = ArrayList<Pair<Long, Long>>()
        for (r in raw) {
            val last = spans.lastOrNull()
            if (last != null && r.first - last.second <= CHARGE_PULSE_GAP_S) {
                spans[spans.size - 1] = last.first to maxOf(last.second, r.second)
            } else {
                spans.add(r)
            }
        }
        return spans
    }

    private class Bin(var n: Int, var x0: Double, var x1: Double, var y0: Double, var y1: Double,
                      var z0: Double, var z1: Double)

    /** Runs of consecutive still bins as [start, end), regardless of length. */
    fun stillStretches(gravity: List<GravitySample>): List<Pair<Long, Long>> {
        val bins = HashMap<Long, Bin>()
        for (g in gravity) {
            val b = bins[g.ts / BIN_S]
            if (b == null) {
                bins[g.ts / BIN_S] = Bin(1, g.x, g.x, g.y, g.y, g.z, g.z)
            } else {
                b.n += 1
                b.x0 = minOf(b.x0, g.x); b.x1 = maxOf(b.x1, g.x)
                b.y0 = minOf(b.y0, g.y); b.y1 = maxOf(b.y1, g.y)
                b.z0 = minOf(b.z0, g.z); b.z1 = maxOf(b.z1, g.z)
            }
        }
        val still = bins.filter { (_, b) ->
            b.n >= MIN_BIN_SAMPLES &&
                b.x1 - b.x0 < STILL_RANGE_G && b.y1 - b.y0 < STILL_RANGE_G && b.z1 - b.z0 < STILL_RANGE_G
        }.keys.sorted()
        val out = ArrayList<Pair<Long, Long>>()
        for (k in still) {
            val last = out.lastOrNull()
            if (last != null && last.second == k * BIN_S) {
                out[out.size - 1] = last.first to (k + 1) * BIN_S
            } else {
                out.add(k * BIN_S to (k + 1) * BIN_S)
            }
        }
        return out
    }

    /**
     * Parked-on-a-charger [start, end) intervals: still stretches of at least [MIN_PARKED_S] that overlap a
     * charging span. Empty when the strap never charged in the window.
     */
    fun intervals(events: List<EventRow>, gravity: List<GravitySample>, windowEnd: Long): List<Pair<Long, Long>> {
        val charging = chargingSpans(events, windowEnd)
        if (charging.isEmpty()) return emptyList()
        return stillStretches(gravity).filter { p ->
            p.second - p.first >= MIN_PARKED_S && charging.any { c -> p.first < c.second && c.first < p.second }
        }
    }

    /**
     * [samples] without those whose timestamp falls inside any interval. Returns the input untouched when
     * there are no intervals, so a night with no charger time is byte-identical.
     */
    fun <T> excluding(samples: List<T>, intervals: List<Pair<Long, Long>>, ts: (T) -> Long): List<T> {
        if (intervals.isEmpty()) return samples
        return samples.filter { s ->
            val t = ts(s)
            intervals.none { t >= it.first && t < it.second }
        }
    }

    /** Always-on per-day evidence line, or null when nothing was excluded. Byte-identical to Swift. */
    fun diagLine(day: String, intervals: List<Pair<Long, Long>>): String? {
        if (intervals.isEmpty()) return null
        val spans = intervals.joinToString(",") { "${it.first}-${it.second}" }
        val minutes = intervals.sumOf { it.second - it.first } / 60
        return "chargerParked day=$day spans=$spans min=$minutes"
    }
}
