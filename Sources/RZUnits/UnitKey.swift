/// Identifies a unit. The string is the existing `GCUnit` key ("mps", "minperkm", "bpm", ...),
/// which is stored in app databases and used by servers, so it never changes.
public struct UnitKey: RawRepresentable, Hashable, Sendable, Codable, ExpressibleByStringLiteral {
    public let rawValue: String

    public init(rawValue: String) { self.rawValue = rawValue }
    public init(stringLiteral value: String) { self.rawValue = value }
}

extension UnitKey {
    public static let mps: UnitKey = "mps"
    public static let minPerKm: UnitKey = "minperkm"
    public static let bpm: UnitKey = "bpm"
    public static let watt: UnitKey = "watt"
    public static let meter: UnitKey = "meter"
    public static let second: UnitKey = "second"
    public static let dimensionless: UnitKey = "dimensionless"
}
