import Foundation
import RZUtils
import RZUnits
import RZColumns

// Bridges between the Objective-C engine and the typed columns. They exist for the
// migration (designs/columns-and-units.md) and are removed when no app needs them.

extension GCUnit {
    /// By key, not by symbol: symbols collide.
    public var unitKey: UnitKey { UnitKey(rawValue: key) }
}

extension UnitKey {
    /// `nil` when the Objective-C engine does not know the key.
    public var gcUnit: GCUnit? { GCUnit(forKey: rawValue) }
}

extension GCStatsDataSerieWithUnit {
    /// x and y columns, one row per point. A point with no value (a stop, a gap) is missing.
    /// No unit conversion and no averaging: the values are the serie's own.
    public func columns(x: FieldSpec, y: FieldSpec) -> (x: NumericColumn, y: NumericColumn) {
        let data: GCStatsDataSerie = serie
        var xs: [Double?] = []
        var ys: [Double?] = []
        for i in 0..<Int(data.count()) {
            guard let point = data[UInt(i)], point.x_data.isFinite else { continue }
            xs.append(point.x_data)
            ys.append(point.hasValue ? point.y_data : nil)
        }
        return (NumericColumn(spec: x, values: xs), NumericColumn(spec: y, values: ys))
    }
}
