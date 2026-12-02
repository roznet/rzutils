import RZUnits

/// Contiguous doubles with what they measure. Missing is NaN inside, `nil` at the API and
/// `null` in JSON, and never 0. Storage and metadata only: kernels come later.
public struct NumericColumn: Sendable {

    public let spec: FieldSpec
    /// NaN = missing.
    public let storage: ContiguousArray<Double>

    /// `nil`, a non-finite value, and 0 when `spec.zeroIsMissing` are stored as missing.
    public init<S: Sequence>(spec: FieldSpec, values: S) where S.Element == Double? {
        self.spec = spec
        self.storage = ContiguousArray(values.map { value in
            guard let value, value.isFinite, !(spec.zeroIsMissing && value == 0) else { return .nan }
            return value
        })
    }

    public var count: Int { storage.count }
    public var isEmpty: Bool { storage.isEmpty }

    /// The value, `nil` when missing.
    public subscript(index: Int) -> Double? {
        let value = storage[index]
        return value.isNaN ? nil : value
    }
}

extension NumericColumn: Equatable {
    /// Missing equals missing (unlike NaN).
    public static func == (a: NumericColumn, b: NumericColumn) -> Bool {
        guard a.spec == b.spec, a.count == b.count else { return false }
        return zip(a.storage, b.storage).allSatisfy { $0 == $1 || ($0.isNaN && $1.isNaN) }
    }
}

extension NumericColumn: Codable {
    private enum CodingKeys: String, CodingKey {
        case spec, values
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let spec = try container.decode(FieldSpec.self, forKey: .spec)
        self.init(spec: spec, values: try container.decode([Double?].self, forKey: .values))
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(spec, forKey: .spec)
        try container.encode(storage.map { $0.isNaN ? nil : $0 } as [Double?], forKey: .values)
    }
}
