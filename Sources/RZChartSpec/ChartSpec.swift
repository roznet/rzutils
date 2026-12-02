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

    public init(label: String, unit: UnitKey, unitLabel: String, format: Format = .number(decimals: 0),
                reversed: Bool = false, fit: Fit = .all) {
        self.label = label
        self.unit = unit
        self.unitLabel = unitLabel
        self.format = format
        self.reversed = reversed
        self.fit = fit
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

    public init(id: String, name: String, mark: Mark = .line, x: NumericColumn, y: NumericColumn,
                yAxis: Int = 0, colorIndex: Int = 0, colorBy: ColorBy? = nil, role: Role = .main) {
        self.id = id
        self.name = name
        self.mark = mark
        self.x = x
        self.y = y
        self.yAxis = yAxis
        self.colorIndex = colorIndex
        self.colorBy = colorBy
        self.role = role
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
