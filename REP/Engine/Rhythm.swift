import Foundation

/// Rep counting by rhythm. Learns the clip's own rep tempo, merges the body
/// signals that agree on it, then counts one rep per cycle.
///
/// Why: fixed depth thresholds miss shallow reps and double-count wobbles.
/// Judging each rep against the person's own tempo and swing doesn't.
/// Tested against real clips (front-on push-ups, pull-ups from behind,
/// sped up, slowed down, trimmed mid-rep, cropped, dark) before shipping.
enum Rhythm {
    /// Rep finish times, or nil when nothing repeats clearly.
    static func count(signals raw: [[Double?]], times: [Double]) -> [Double]? {
        guard times.count > 20 else { return nil }
        let dt = times[1] - times[0]
        let smoothW = max(3, Int((0.15 / dt).rounded()) | 1)

        // Prepare each signal and measure its tempo.
        var prepared: [(x: [Double], period: Double, strength: Double)] = []
        for r in raw {
            guard r.compactMap({ $0 }).count >= r.count / 2, let filled = MotionAnalyzer.fillGaps(r) else { continue }
            let x = MotionAnalyzer.movingAverage(filled, window: smoothW)
            guard std(x) > 1e-9, let (p, s) = period(x, dt: dt) else { continue }
            prepared.append((x, p, s))
        }
        guard let lead = prepared.max(by: { $0.strength < $1.strength }), lead.strength >= 0.25 else { return nil }
        let p0 = lead.period

        // Merge the signals that agree on the tempo, weighted by how clearly they repeat.
        let agree = prepared.filter { abs($0.period - p0) / p0 < 0.2 && $0.strength > 0.3 }
            .sorted { $0.strength > $1.strength }.prefix(4)
        var fused = [Double](repeating: 0, count: times.count)
        var base: [Double]? = nil
        var weight = 0.0
        for a in agree {
            var z = detrend(a.x, dt: dt, period: p0)
            let m = z.reduce(0, +) / Double(z.count), sd = std(z) + 1e-9
            z = z.map { ($0 - m) / sd }
            if let base, dot(z, base) < 0 { z = z.map { -$0 } }
            if base == nil { base = z }
            for i in z.indices { fused[i] += z[i] * a.strength }
            weight += a.strength
        }
        guard weight > 0 else { return nil }
        fused = MotionAnalyzer.movingAverage(fused.map { $0 / weight }, window: max(3, Int((p0 / 6 / dt).rounded()) | 1))

        let reps = cycles(fused, times: times, period: p0)
        return fillGaps(reps, period: p0)
    }

    // MARK: Tempo

    /// The rep period from autocorrelation: the first strong peak between
    /// 0.5 and 6 seconds (the first, so a double period isn't picked).
    static func period(_ v: [Double], dt: Double) -> (Double, Double)? {
        let m = v.reduce(0, +) / Double(v.count)
        let x = v.map { $0 - m }
        let e = dot(x, x)
        guard e > 0 else { return nil }
        let lo = max(1, Int(0.5 / dt)), hi = min(x.count / 2, Int(6 / dt))
        guard hi > lo + 2 else { return nil }
        var ac: [Double] = []
        for lag in lo...hi {
            var s = 0.0
            for i in 0..<(x.count - lag) { s += x[i] * x[i + lag] }
            ac.append(s / e * Double(x.count) / Double(x.count - lag))
        }
        let peaks = (1..<(ac.count - 1)).filter { ac[$0] >= ac[$0 - 1] && ac[$0] >= ac[$0 + 1] }
        guard let top = peaks.map({ ac[$0] }).max(), top > 0 else { return nil }
        for p in peaks where ac[p] >= 0.8 * top { return (Double(p + lo) * dt, min(1, ac[p])) }
        return nil
    }

    static func detrend(_ x: [Double], dt: Double, period: Double) -> [Double] {
        let trend = MotionAnalyzer.movingAverage(x, window: max(3, Int((period / dt).rounded()) | 1))
        return zip(x, trend).map { $0 - $1 }
    }

    // MARK: Cycles

    /// Alternating peaks and troughs at least a third of a rep apart.
    static func extremes(_ x: [Double], dt: Double, period: Double) -> [(i: Int, high: Bool)] {
        let sep = max(1, Int(0.35 * period / dt))
        var out: [(i: Int, high: Bool)] = []
        for i in 1..<max(1, x.count - 1) {
            let a = max(0, i - sep), b = min(x.count - 1, i + sep)
            let window = x[a...b]
            let high: Bool
            if x[i] == window.max() { high = true } else if x[i] == window.min() { high = false } else { continue }
            if let last = out.last, last.high == high {
                if (high && x[i] > x[last.i]) || (!high && x[i] < x[last.i]) { out[out.count - 1] = (i, high) }
                continue
            }
            out.append((i, high))
        }
        return out
    }

    /// One rep = leaving the start position, reaching the far point, coming back.
    static func cycles(_ x: [Double], times: [Double], period p: Double) -> [Double] {
        let dt = times[1] - times[0]
        var ex = extremes(x, dt: dt, period: p)
        guard ex.count >= 2 else { return [] }
        // Clip edges count as turning points: clips often start or end mid-rep.
        if ex[0].i > 0 { ex.insert((0, !ex[0].high), at: 0) }
        if ex[ex.count - 1].i < x.count - 1 { ex.append((x.count - 1, !ex[ex.count - 1].high)) }

        var swing = [Double?](repeating: nil, count: ex.count)
        for n in 1..<(ex.count - 1) {
            let v = x[ex[n].i]
            swing[n] = min(abs(v - x[ex[n - 1].i]), abs(v - x[ex[n + 1].i]))
        }
        let inner = swing.compactMap { $0 }.sorted()
        guard !inner.isEmpty else { return [] }
        let med = inner[inner.count / 2]
        guard med > 0 else { return [] }

        // Start side: where the body is in the first half second, or where it
        // spends more time when that's unclear.
        let sorted = x.sorted()
        let lo = sorted[Int(Double(sorted.count - 1) * 0.1)], hi = sorted[Int(Double(sorted.count - 1) * 0.9)]
        let headN = max(3, Int(0.5 / dt))
        let head = x.prefix(headN).reduce(0, +) / Double(min(headN, x.count))
        let midLevel = (lo + hi) / 2
        let startHigh = abs(head - midLevel) > 0.15 * (hi - lo) ? head > midLevel : sorted[sorted.count / 2] > midLevel
        let farHigh = !startHigh

        var reps: [Double] = []
        for n in 1..<(ex.count - 1) where ex[n].high == farHigh {
            guard let s = swing[n], s >= 0.35 * med else { continue }
            let next = ex[n + 1].i
            reps.append(next < x.count - 1 ? times[next] : min(times[times.count - 1], times[ex[n].i] + 0.25 * p))
        }
        // A far point right at the end: the rep was done even if the clip cut the return.
        if let last = ex.last, last.high == farHigh, ex.count >= 2, abs(x[last.i] - x[ex[ex.count - 2].i]) >= 0.6 * med {
            reps.append(times[last.i])
        }
        // Two reps can't be closer than about half the tempo.
        var out: [Double] = []
        for r in reps where out.last.map({ r - $0 >= 0.55 * p }) ?? true { out.append(r) }
        return out
    }

    /// A gap of about two reps means one was missed in between.
    static func fillGaps(_ reps: [Double], period p: Double) -> [Double] {
        var out: [Double] = []
        for r in reps {
            if let a = out.last, (1.6 * p)...(2.6 * p) ~= (r - a) { out.append((a + r) / 2) }
            out.append(r)
        }
        return out
    }

    // MARK: Maths

    static func dot(_ a: [Double], _ b: [Double]) -> Double { zip(a, b).reduce(0) { $0 + $1.0 * $1.1 } }
    static func std(_ x: [Double]) -> Double {
        guard !x.isEmpty else { return 0 }
        let m = x.reduce(0, +) / Double(x.count)
        return sqrt(x.reduce(0) { $0 + ($1 - m) * ($1 - m) } / Double(x.count))
    }
}
