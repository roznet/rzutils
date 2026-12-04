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

    /// Extent of x over every series. A bar series adds half a bar on each side.
    public static func xExtent(_ spec: ChartSpec) -> ClosedRange<Double> {
        let half = { (series: SeriesSpec) in series.mark == .bar ? (series.barWidth ?? 0) / 2 : 0 }
        let first = spec.series.compactMap { s in s.x.storage.first { !$0.isNaN }.map { $0 - half(s) } }.min()
        let last = spec.series.compactMap { s in s.x.storage.last { !$0.isNaN }.map { $0 + half(s) } }.max()
        guard let first, let last else { return 0...1 }
        // One bar, or one point: give it room instead of an empty range.
        guard last > first else { return (first - 0.5)...(first + 0.5) }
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
        return domain(columns, fit: spec.y[yAxis].fit, includesZero: spec.y[yAxis].includesZero, in: window)
    }

    /// - Parameter includesZero: the domain reaches 0, with the margin only on the side
    ///   away from 0, so bars start exactly at 0.
    public static func domain(_ columns: [(x: NumericColumn, y: NumericColumn)], fit: AxisSpec.Fit,
                              includesZero: Bool = false,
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
        if includesZero {
            let low = min(lo, 0), high = max(hi, 0)
            let pad = max((high - low) * 0.06, 1e-3 * max(abs(high), abs(low), 1))
            return (low < 0 ? low - pad : low)...(high > 0 || low == 0 ? high + pad : high)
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

    /// - Parameter calendar: for a date axis only: tick dates and week start.
    public static func ticks(_ domain: ClosedRange<Double>, format: AxisSpec.Format, count: Int = 4,
                             calendar: Calendar = .current) -> [Double] {
        let span = domain.upperBound - domain.lowerBound
        guard span > 0, span.isFinite, count > 0 else { return [] }
        let raw = span / Double(count)
        let step: Double
        switch format {
        case .date(let unit):
            return dateTicks(domain, unit: unit, count: count, calendar: calendar)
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

    /// Rough length of a unit, only to choose how many units go between two ticks.
    static func seconds(_ unit: AxisSpec.DateUnit) -> Double {
        switch unit {
        case .day: return 86_400
        case .week: return 7 * 86_400
        case .month: return 30.44 * 86_400
        case .year: return 365.25 * 86_400
        }
    }

    static func component(_ unit: AxisSpec.DateUnit) -> Calendar.Component {
        switch unit {
        case .day: return .day
        case .week: return .weekOfYear
        case .month: return .month
        case .year: return .year
        }
    }

    /// Starts of `unit` (every 1, 2, 3... units) inside the domain, at most about `count`.
    static func dateTicks(_ domain: ClosedRange<Double>, unit: AxisSpec.DateUnit, count: Int,
                          calendar: Calendar) -> [Double] {
        let multiples: [Int]
        switch unit {
        case .day: multiples = [1, 2, 7, 14, 28]
        case .week: multiples = [1, 2, 4, 8, 13, 26, 52]
        case .month: multiples = [1, 2, 3, 6, 12, 24]
        case .year: multiples = [1, 2, 5, 10, 20, 50]
        }
        let units = (domain.upperBound - domain.lowerBound) / seconds(unit)
        let step = multiples.first { units / Double($0) <= Double(count) } ?? multiples[multiples.count - 1]
        let calendarUnit = component(unit)
        let low = Date(timeIntervalSince1970: domain.lowerBound)
        guard var date = calendar.dateInterval(of: calendarUnit, for: low)?.start else { return [] }
        if date < low, let next = calendar.date(byAdding: calendarUnit, value: 1, to: date) {
            date = next
        }
        var result: [Double] = []
        while date.timeIntervalSince1970 <= domain.upperBound, result.count < 1000 {
            result.append(date.timeIntervalSince1970)
            guard let next = calendar.date(byAdding: calendarUnit, value: step, to: date) else { break }
            date = next
        }
        return result
    }

    /// Value as text, without its unit.
    /// - Parameter calendar: for a date axis only: its locale and time zone write the date.
    public static func text(_ value: Double, format: AxisSpec.Format,
                            calendar: Calendar = .current) -> String {
        guard value.isFinite else { return "" }
        switch format {
        case .date(let unit):
            let template: String
            switch unit {
            case .day, .week: template = "dMMM"
            case .month: template = "MMMyy"
            case .year: template = "y"
            }
            let locale = calendar.locale ?? Locale.current
            let formatter = DateFormatter()
            formatter.calendar = calendar
            formatter.locale = locale
            formatter.timeZone = calendar.timeZone
            formatter.dateFormat = DateFormatter.dateFormat(fromTemplate: template, options: 0, locale: locale) ?? template
            return formatter.string(from: Date(timeIntervalSince1970: value))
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

    // MARK: Log x

    /// The spec a renderer draws when x is on a log scale: every x (and band) replaced by its
    /// log10, rows at x <= 0 dropped. Zoom, pan, thinning and the ruler then work as on a
    /// linear axis; write a tick or the ruler's x with `pow(10, x)`. Other specs unchanged.
    public static func logPlotted(_ spec: ChartSpec) -> ChartSpec {
        guard spec.x.scale == .log else { return spec }
        var rv = spec
        rv.series = spec.series.map { series in
            let kept = series.x.storage.indices.filter { series.x.storage[$0] > 0 }
            var one = series
            one.x = NumericColumn(spec: series.x.spec, values: kept.map { Optional(log10(series.x.storage[$0])) })
            one.y = NumericColumn(spec: series.y.spec, values: kept.map { series.y[$0] })
            if let colorBy = series.colorBy {
                one.colorBy = SeriesSpec.ColorBy(values: NumericColumn(spec: colorBy.values.spec,
                                                                       values: kept.map { $0 < colorBy.values.count ? colorBy.values[$0] : nil }),
                                                 axis: colorBy.axis)
            }
            // A bar width has no meaning on a log axis.
            one.barWidth = nil
            return one
        }
        rv.bands = spec.bands.compactMap { band in
            guard band.end > 0 else { return nil }
            var one = band
            one.start = log10(max(band.start, band.end / 1e6))
            one.end = log10(band.end)
            return one
        }
        return rv
    }

    /// Ticks of a log axis, as log10 values (`domain` is in log10 too): 1, 2, 5 per decade
    /// for numbers, round durations (5 s, 15 s, 1 min, 5 min, 20 min, 1 h...) for a duration,
    /// thinned to about `count`.
    public static func logTicks(_ domain: ClosedRange<Double>, format: AxisSpec.Format, count: Int = 5) -> [Double] {
        guard domain.upperBound > domain.lowerBound, domain.lowerBound.isFinite, domain.upperBound.isFinite,
              count > 0 else { return [] }
        let low: Double = pow(10, domain.lowerBound)
        let high: Double = pow(10, domain.upperBound)
        var candidates: [Double]
        switch format {
        case .duration(let secondsPerUnit):
            let seconds: [Double] = [1, 5, 15, 60, 300, 1200, 3600, 10800, 21600, 43200, 86400]
            candidates = seconds.map { $0 / secondsPerUnit }
        case .number, .date:
            let first = Int(floor(domain.lowerBound)), last = Int(ceil(domain.upperBound))
            candidates = []
            for decade in first...last {
                let base: Double = pow(10, Double(decade))
                candidates += [base, 2 * base, 5 * base]
            }
        }
        let lowest: Double = low * (1 - 1e-9)
        let highest: Double = high * (1 + 1e-9)
        candidates = candidates.filter { $0 >= lowest && $0 <= highest }
        // Keep about `count`, evenly spread in log space.
        while candidates.count > count + 1 {
            let logs: [Double] = candidates.map { log10($0) }
            // Drop the tick closest to its left neighbour (never the first).
            var drop = 1
            var smallest = Double.infinity
            for index in 1..<logs.count {
                let gap: Double = logs[index] - logs[index - 1]
                if gap < smallest {
                    smallest = gap
                    drop = index
                }
            }
            candidates.remove(at: drop)
        }
        return candidates.map { log10($0) }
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
