import Foundation
import RZColumns

/// The numbers behind a rendering: what is visible, the fitted y domain, ticks, thinning and
/// the second axis. Pure functions, so the renderer stays thin and this is tested on Linux.
public enum ChartLayout {

    public struct Point: Equatable, Sendable, Identifiable {
        /// Row in the series.
        public let id: Int
        public let x: Double
        public let y: Double
        /// Changes at every missing value, so a line breaks instead of crossing a gap.
        public let segment: Int
    }

    // MARK: Rows

    /// First row with x >= value.
    static func index(_ x: ContiguousArray<Double>, at value: Double) -> Int {
        var lo = 0, hi = x.count
        while lo < hi {
            let mid = (lo + hi) / 2
            if x[mid] < value { lo = mid + 1 } else { hi = mid }
        }
        return lo
    }

    /// Rows in the window, plus one on each side so a line reaches the edges.
    public static func rows(_ x: NumericColumn, in window: ClosedRange<Double>) -> Range<Int> {
        let a = max(0, index(x.storage, at: window.lowerBound) - 1)
        let b = min(x.count, index(x.storage, at: window.upperBound) + 1)
        return a..<max(a, b)
    }

    /// Extent of x over every series.
    public static func xExtent(_ spec: ChartSpec) -> ClosedRange<Double> {
        let first = spec.series.compactMap { $0.x.storage.first { !$0.isNaN } }.min()
        let last = spec.series.compactMap { $0.x.storage.last { !$0.isNaN } }.max()
        guard let first, let last, last > first else { return 0...1 }
        return first...last
    }

    /// The recorded row nearest to x, if one with a value is within `tolerance`.
    public static func nearest(_ series: SeriesSpec, to at: Double, tolerance: Double) -> Int? {
        let i = index(series.x.storage, at: at)
        return [i - 1, i]
            .filter { $0 >= 0 && $0 < series.x.count && series.y[$0] != nil }
            .min { abs(series.x.storage[$0] - at) < abs(series.x.storage[$1] - at) }
            .flatMap { abs(series.x.storage[$0] - at) <= tolerance ? $0 : nil }
    }

    // MARK: Domain

    /// y domain of the values of one axis in the window, with a margin. `nil` when none.
    public static func domain(_ spec: ChartSpec, yAxis: Int, in window: ClosedRange<Double>) -> ClosedRange<Double>? {
        guard spec.y.indices.contains(yAxis) else { return nil }
        let columns = spec.series.filter { $0.yAxis == yAxis }.map { (x: $0.x, y: $0.y) }
        return domain(columns, fit: spec.y[yAxis].fit, in: window)
    }

    public static func domain(_ columns: [(x: NumericColumn, y: NumericColumn)], fit: AxisSpec.Fit,
                              in window: ClosedRange<Double>) -> ClosedRange<Double>? {
        var values: [Double] = []
        for (x, y) in columns {
            for row in rows(x, in: window) where !y.storage[row].isNaN {
                values.append(y.storage[row])
            }
        }
        guard !values.isEmpty else { return nil }
        values.sort()
        let lo = values[0]
        var hi = values[values.count - 1]
        if case .upTo(let quantile) = fit {
            hi = values[Int(Double(values.count - 1) * min(max(quantile, 0), 1))]
        }
        let pad = max((hi - lo) * 0.06, 1e-3 * max(abs(hi), 1))
        return (lo - pad)...(hi + pad)
    }

    // MARK: Thinning

    /// The smallest and largest value of each bucket, so peaks survive. Every point is a
    /// recorded one: nothing is averaged, an averaged pace is a wrong pace.
    public static func points(_ series: SeriesSpec, in window: ClosedRange<Double>, buckets: Int) -> [Point] {
        let all = rows(series.x, in: window)
        guard !all.isEmpty else { return [] }
        let x = series.x.storage, y = series.y.storage
        let step = max(1, Int((Double(all.count) / Double(max(buckets, 1))).rounded(.up)))
        var result: [Point] = []
        var segment = 0
        var lo = -1, hi = -1
        func flush() {
            if lo >= 0 {
                for row in (lo == hi ? [lo] : [min(lo, hi), max(lo, hi)]) {
                    result.append(Point(id: row, x: x[row], y: y[row], segment: segment))
                }
            }
            lo = -1
            hi = -1
        }
        for (offset, row) in all.enumerated() {
            if offset % step == 0 { flush() }
            if y[row].isNaN || x[row].isNaN {
                flush()
                segment += 1
            } else {
                if lo < 0 || y[row] < y[lo] { lo = row }
                if hi < 0 || y[row] > y[hi] { hi = row }
            }
        }
        flush()
        return result
    }

    // MARK: Ticks

    public static func ticks(_ domain: ClosedRange<Double>, format: AxisSpec.Format, count: Int = 4) -> [Double] {
        let span = domain.upperBound - domain.lowerBound
        guard span > 0, span.isFinite, count > 0 else { return [] }
        let raw = span / Double(count)
        let step: Double
        switch format {
        case .number:
            let magnitude = pow(10, floor(log10(raw)))
            step = ([1, 2, 5, 10].first { $0 * magnitude >= raw } ?? 10) * magnitude
        case .duration(let secondsPerUnit):
            let nice: [Double] = [1, 2, 5, 10, 15, 30, 60, 120, 300, 600, 900, 1800, 3600, 7200, 14400]
            step = (nice.first { $0 >= raw * secondsPerUnit } ?? 28800) / secondsPerUnit
        }
        let first = (domain.lowerBound / step).rounded(.up) * step
        return Array(stride(from: first, through: domain.upperBound, by: step))
    }

    /// Value as text, without its unit.
    public static func text(_ value: Double, format: AxisSpec.Format) -> String {
        guard value.isFinite else { return "" }
        switch format {
        case .number(let decimals):
            let text = String(format: "%.\(max(0, decimals))f", value)
            // Never "-0".
            return text.hasPrefix("-") && !text.contains(where: { ("1"..."9").contains($0) }) ? String(text.dropFirst()) : text
        case .duration(let secondsPerUnit):
            let total = Int((abs(value) * secondsPerUnit).rounded())
            let sign = value < 0 && total > 0 ? "-" : ""
            let seconds = String(format: "%02d", total % 60)
            if total >= 3600 {
                return "\(sign)\(total / 3600):" + String(format: "%02d", total / 60 % 60) + ":\(seconds)"
            }
            return "\(sign)\(total / 60):\(seconds)"
        }
    }

    // MARK: Second axis

    /// Where a value of the second axis sits on the first one. When only one of the two is
    /// reversed it is flipped, so "better" is up for both.
    public static func onFirstAxis(_ value: Double, from: ClosedRange<Double>, reversed: Bool,
                                   to: ClosedRange<Double>, firstReversed: Bool) -> Double {
        var fraction = (value - from.lowerBound) / (from.upperBound - from.lowerBound)
        if reversed != firstReversed { fraction = 1 - fraction }
        return to.lowerBound + min(max(fraction, 0), 1) * (to.upperBound - to.lowerBound)
    }

    // MARK: Colour and zoom

    /// Position 0...1 of a value on a colour scale, high = better when reversed too.
    public static func colorFraction(_ value: Double, domain: ClosedRange<Double>, reversed: Bool) -> Double {
        let fraction = min(max((value - domain.lowerBound) / (domain.upperBound - domain.lowerBound), 0), 1)
        return reversed ? 1 - fraction : fraction
    }

    /// Zoomed span and scroll position that keep the x under the fingers in place.
    public static func zoom(span: Double, scroll: Double, by magnification: Double, anchor: Double,
                            full: ClosedRange<Double>, minimumSpan: Double) -> (span: Double, scroll: Double) {
        let total = full.upperBound - full.lowerBound
        guard magnification > 0 else { return (span, scroll) }
        let newSpan = min(max(span / magnification, min(minimumSpan, total)), total)
        let held = scroll + anchor * span
        let newScroll = min(max(held - anchor * newSpan, full.lowerBound), full.upperBound - newSpan)
        return (newSpan, newScroll)
    }
}
