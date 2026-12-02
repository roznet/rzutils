import RZUnits

/// What a column measures. Carries what a statistic needs to be right.
public struct FieldSpec: Hashable, Sendable, Codable {

    /// What a mean is weighted by.
    public enum Weight: String, Hashable, Sendable, Codable {
        case time, distance, count
    }

    public enum Aggregation: Hashable, Sendable, Codable {
        case sum
        case mean(weight: Weight)
        case max
        case last
        case none
    }

    /// "WeightedMeanSpeed", a FIT developer field name, ...
    public let key: String
    /// Unit of the stored values.
    public let unit: UnitKey
    public let aggregation: Aggregation
    /// A recorded 0 means "not recorded" (power, heart rate).
    public let zeroIsMissing: Bool

    public init(key: String, unit: UnitKey, aggregation: Aggregation = .none, zeroIsMissing: Bool = false) {
        self.key = key
        self.unit = unit
        self.aggregation = aggregation
        self.zeroIsMissing = zeroIsMissing
    }
}
