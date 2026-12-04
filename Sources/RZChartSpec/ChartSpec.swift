import RZColumns
import RZUnits

/// What a chart shows, with no drawing: built by an app from an analysis, testable without
/// pixels, encodable for a server. `ChartView` (RZCharts) renders any of them.
public struct ChartSpec: Equatable, Sendable, Codable {
    public var title: String
    public var x: AxisSpec
    /// One or two.
    public var y: [AxisSpec]
    public var series: [SeriesSpec]
    public var bands: [BandSpec]

    public init(title: String, x: AxisSpec, y: [AxisSpec], series: [SeriesSpec], bands: [BandSpec] = []) {
        self.title = title
        self.x = x
        self.y = y
        self.series = series
        self.bands = bands
    }
}

public struct AxisSpec: Equatable, Sendable, Codable {

    /// How values are written, and the base of the ticks.
    public enum Format: Equatable, Sendable, Codable {
        case number(decimals: Int)
        /// Base 60, "m:ss" or "h:mm:ss". 1 for elapsed seconds, 60 for a pace in minutes.
        case duration(secondsPerUnit: Double)
        /// Values are seconds since 1970 (`Date.timeIntervalSince1970`). Ticks fall on the
        /// start of a calendar `unit` (or a multiple of it), in the calendar the renderer is
        /// given, so a week starts on the user's first weekday.
        case date(unit: DateUnit)
    }

    /// Calendar unit of a date axis: where its ticks fall and how they are written.
    public enum DateUnit: String, Equatable, Sendable, Codable, CaseIterable {
        case day, week, month, year
    }

    /// How values are placed along the axis. Only for x.
    public enum Scale: String, Equatable, Sendable, Codable {
        case linear
        /// Base 10: a power curve, where 5 s and 5 min both matter. Values must be above 0;
        /// rows at 0 or below are not drawn.
        case log
    }

    /// How a domain is fitted to the visible values.
    public enum Fit: Equatable, Sendable, Codable {
        case all
        /// Drops the values above this quantile (0...1): a pace near a stop would flatten
        /// the line. The ruler still shows the real value.
        case upTo(quantile: Double)
    }

    public var label: String
    public var unit: UnitKey
    /// Unit as shown, "bpm".
    public var unitLabel: String
    public var format: Format
    /// Lower is better (pace): low values at the top.
    public var reversed: Bool
    public var fit: Fit
    /// The domain always reaches 0: a bar of totals must start at 0, or the smallest bar
    /// reads as nothing.
    public var includesZero: Bool
    public var scale: Scale

    public init(label: String, unit: UnitKey, unitLabel: String, format: Format = .number(decimals: 0),
                reversed: Bool = false, fit: Fit = .all, includesZero: Bool = false, scale: Scale = .linear) {
        self.label = label
        self.unit = unit
        self.unitLabel = unitLabel
        self.format = format
        self.reversed = reversed
        self.fit = fit
        self.includesZero = includesZero
        self.scale = scale
    }

    enum CodingKeys: String, CodingKey {
        case label, unit, unitLabel, format, reversed, fit, includesZero, scale
    }

    /// A spec encoded before `includesZero` or `scale` existed still decodes.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        label = try c.decode(String.self, forKey: .label)
        unit = try c.decode(UnitKey.self, forKey: .unit)
        unitLabel = try c.decode(String.self, forKey: .unitLabel)
        format = try c.decode(Format.self, forKey: .format)
        reversed = try c.decode(Bool.self, forKey: .reversed)
        fit = try c.decode(Fit.self, forKey: .fit)
        includesZero = try c.decodeIfPresent(Bool.self, forKey: .includesZero) ?? false
        scale = try c.decodeIfPresent(Scale.self, forKey: .scale) ?? .linear
    }
}

public struct SeriesSpec: Equatable, Sendable, Codable, Identifiable {

    public enum Mark: String, Equatable, Sendable, Codable {
        case line, step, area, bar, point
    }

    /// Draws the mark in colours taken from another field.
    public struct ColorBy: Equatable, Sendable, Codable {
        /// Same rows as the series.
        public var values: NumericColumn
        public var axis: AxisSpec

        public init(values: NumericColumn, axis: AxisSpec) {
            self.values = values
            self.axis = axis
        }
    }

    public enum Role: String, Equatable, Sendable, Codable {
        case main, compare, background, highlight
    }

    public var id: String
    public var name: String
    public var mark: Mark
    /// Increasing.
    public var x: NumericColumn
    public var y: NumericColumn
    /// Index in `ChartSpec.y`.
    public var yAxis: Int
    /// Index in the view's palette.
    public var colorIndex: Int
    public var colorBy: ColorBy?
    public var role: Role
    /// Width of each bar in x units (a bucket of a week is 7 days of seconds). `nil`: the
    /// renderer's default. Only for `.bar`; the x extent grows by half of it on each side
    /// so the first and last bars are not cut.
    public var barWidth: Double?

    public init(id: String, name: String, mark: Mark = .line, x: NumericColumn, y: NumericColumn,
                yAxis: Int = 0, colorIndex: Int = 0, colorBy: ColorBy? = nil, role: Role = .main,
                barWidth: Double? = nil) {
        self.id = id
        self.name = name
        self.mark = mark
        self.x = x
        self.y = y
        self.yAxis = yAxis
        self.colorIndex = colorIndex
        self.colorBy = colorBy
        self.role = role
        self.barWidth = barWidth
    }
}

/// A span of x shaded behind the series: a lap, a zone.
public struct BandSpec: Equatable, Sendable, Codable, Identifiable {
    public var id: String
    public var name: String
    public var start: Double
    public var end: Double
    public var colorIndex: Int

    public init(id: String, name: String, start: Double, end: Double, colorIndex: Int = 0) {
        self.id = id
        self.name = name
        self.start = start
        self.end = end
        self.colorIndex = colorIndex
    }
}
