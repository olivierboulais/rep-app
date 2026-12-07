import Foundation

/// Rep counting by rhythm. Learns the clip's own rep tempo, merges the body
/// signals that agree on it, then counts one rep per cycle.
///
/// Why: fixed depth thresholds miss shallow reps and double-count wobbles.
/// Judging each rep against the person's own tempo and swing doesn't.
/// Tested against real clips (front-on push-ups, pull-ups from behind,
/// sped up, slowed down, trimmed mid-rep, cropped, dark) before shipping.
enum Rhythm {
    /// Rep times, or nil when nothing repeats clearly.
    /// `heights`: indices of body-height signals (head, shoulders, hips), best
    /// first. When given, a rep lands as the body nears the top of each rise,
    /// the end of the effort; otherwise as it returns to its resting position.
    static func count(signals raw: [[Double?]], heights: [Int] = [], times: [Double]) -> [Double]? {
        guard times.count > 20 else { return nil }
        let dt = times[1] - times[0]
        let smoothW = max(3, Int((0.15 / dt).rounded()) | 1)

        // Prepare each signal and measure its tempo.
        var prepared: [(x: [Double], period: Double, strength: Double, source: Int)] = []
        var smoothed: [Int: [Double]] = [:]
        for (index, r) in raw.enumerated() {
            guard r.compactMap({ $0 }).count >= r.count / 2, let filled = MotionAnalyzer.fillGaps(r) else { continue }
            let x = MotionAnalyzer.movingAverage(filled, window: smoothW)
            guard std(x) > 1e-9 else { continue }
            smoothed[index] = x
            guard let (p, s) = period(x, dt: dt) else { continue }
            prepared.append((x, p, s, index))
        }
        guard let lead = prepared.max(by: { $0.strength < $1.strength }), lead.strength >= 0.25 else { return nil }
        let p0 = lead.period

        // Merge the signals that agree on the tempo, weighted by how clearly they repeat.
        let agree = prepared.filter { abs($0.period - p0) / p0 < 0.2 && $0.strength > 0.3 }
            .sorted { $0.strength > $1.strength }.prefix(4)
        var fused = [Double](repeating: 0, count: times.count)
        var restLevel = [Double](repeating: 0, count: times.count)   // same mix, not detrended
        var base: [Double]? = nil
        var weight = 0.0
        for a in agree {
            var z = zscore(detrend(a.x, dt: dt, period: p0))
            var flip = false
            if let base, dot(z, base) < 0 { z = z.map { -$0 }; flip = true }
            if base == nil { base = z }
            let r = zscore(a.x)
            for i in z.indices {
                fused[i] += z[i] * a.strength
                restLevel[i] += (flip ? -r[i] : r[i]) * a.strength
            }
            weight += a.strength
        }
        guard weight > 0 else { return nil }
        let w2 = max(3, Int((p0 / 6 / dt).rounded()) | 1)
        fused = MotionAnalyzer.movingAverage(fused.map { $0 / weight }, window: w2)
        let startHigh = restsHigh(MotionAnalyzer.movingAverage(restLevel, window: w2), dt: dt)

        // Which way is "up" for the body, from the clearest height signal.
        var peakHigh: Bool? = nil
        for h in heights {
            guard let x = smoothed[h] else { continue }
            let c = correlation(detrend(x, dt: dt, period: p0), fused)
            if abs(c) > 0.4 { peakHigh = c > 0; break }
        }

        let reps = cycles(fused, times: times, period: p0, startHigh: startHigh, peakHigh: peakHigh)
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

    /// Where the person rests: where the clip starts, or where they pause longest.
    static func restsHigh(_ x: [Double], dt: Double) -> Bool {
        let sorted = x.sorted()
        guard !sorted.isEmpty else { return true }
        let lo = sorted[Int(Double(sorted.count - 1) * 0.1)], hi = sorted[Int(Double(sorted.count - 1) * 0.9)]
        let range = hi - lo
        guard range > 0 else { return true }
        let n = max(3, Int(0.5 / dt))
        let head = x.prefix(n).reduce(0, +) / Double(min(n, x.count))
        let mid = (lo + hi) / 2
        if abs(head - mid) > 0.25 * range { return head > mid }
        let nearHi = x.filter { $0 > hi - 0.2 * range }.count, nearLo = x.filter { $0 < lo + 0.2 * range }.count
        return nearHi >= nearLo
    }

    /// When x first comes `frac` of the way from index a to index b, to a fraction of a frame.
    static func crossing(_ x: [Double], _ times: [Double], from a: Int, to b: Int, frac: Double) -> Double {
        guard b > a else { return times[b] }
        let target = x[a] + frac * (x[b] - x[a])
        let up = x[b] > x[a]
        for i in a..<b {
            let (p, q) = (x[i], x[i + 1])
            if (up && p <= target && target <= q) || (!up && p >= target && target >= q) {
                let f = q != p ? (target - p) / (q - p) : 0
                return times[i] + f * (times[i + 1] - times[i])
            }
        }
        return times[b]
    }

    /// Finds the reps and when each one lands.
    static func cycles(_ x: [Double], times: [Double], period p: Double, startHigh: Bool? = nil, peakHigh: Bool? = nil) -> [Double] {
        let dt = times[1] - times[0]
        var ex = extremes(x, dt: dt, period: p)
        guard ex.count >= 2 else { return [] }
        // Clip edges count as turning points: clips often start or end mid-rep.
        if ex[0].i > 0 { ex.insert((0, !ex[0].high), at: 0) }
        let endEdge = ex[ex.count - 1].i < x.count - 1
        if endEdge { ex.append((x.count - 1, !ex[ex.count - 1].high)) }

        var swing = [Double?](repeating: nil, count: ex.count)
        for n in 1..<(ex.count - 1) {
            let v = x[ex[n].i]
            swing[n] = min(abs(v - x[ex[n - 1].i]), abs(v - x[ex[n + 1].i]))
        }
        let inner = swing.compactMap { $0 }.sorted()
        guard !inner.isEmpty else { return [] }
        let med = inner[inner.count / 2]
        guard med > 0 else { return [] }

        var reps: [Double] = []
        if let peakHigh {
            // A rep lands near the top of each rise: the end of the effort.
            for n in 1..<ex.count where ex[n].high == peakHigh {
                let i = ex[n].i
                let rise = abs(x[i] - x[ex[n - 1].i])
                if rise > 2.2 * med { continue }   // standing up or sitting down, not a rep
                if n == ex.count - 2 && endEdge {
                    // The clip stops soon after this rep (a rower's last finish):
                    // there's no full return to judge it by. A full rise that
                    // really levelled off, not one still under way, counts.
                    if rise < 0.6 * med || i > x.count - 1 - max(2, Int(0.1 * p / dt)) { continue }
                } else if n < ex.count - 1 {
                    guard let s = swing[n], s >= 0.35 * med else { continue }
                } else {
                    // The clip ends here: only a rep if the body has settled, not still moving.
                    let back = max(1, Int(0.25 * p / dt))
                    if rise < 0.6 * med || abs(x[i] - x[max(0, i - back)]) > 0.3 * med { continue }
                }
                reps.append(crossing(x, times, from: ex[n - 1].i, to: i, frac: 0.8))
            }
        } else {
            // No body height: a rep lands on the way back to the resting position.
            let farHigh = !(startHigh ?? restsHigh(x, dt: dt))
            for n in 1..<(ex.count - 1) where ex[n].high == farHigh {
                guard let s = swing[n], s >= 0.35 * med, s <= 2.2 * med else { continue }
                reps.append(crossing(x, times, from: ex[n].i, to: ex[n + 1].i, frac: 0.7))
            }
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
    static func zscore(_ x: [Double]) -> [Double] {
        let m = x.reduce(0, +) / Double(max(1, x.count)), sd = std(x) + 1e-9
        return x.map { ($0 - m) / sd }
    }
    static func correlation(_ a: [Double], _ b: [Double]) -> Double {
        let za = zscore(a), zb = zscore(b)
        return dot(za, zb) / Double(max(1, za.count))
    }
    static func std(_ x: [Double]) -> Double {
        guard !x.isEmpty else { return 0 }
        let m = x.reduce(0, +) / Double(x.count)
        return sqrt(x.reduce(0) { $0 + ($1 - m) * ($1 - m) } / Double(x.count))
    }
}
