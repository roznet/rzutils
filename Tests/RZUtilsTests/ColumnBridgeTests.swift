import XCTest
import RZUtils
import RZUtilsSwift
import RZUnits
import RZColumns

final class ColumnBridgeTests: XCTestCase {

    func testEveryNamedKeyRoundTrips() {
        for key in [UnitKey.mps, .minPerKm, .bpm, .watt, .meter, .second, .dimensionless] {
            XCTAssertEqual(key.gcUnit?.unitKey, key, key.rawValue)
        }
    }

    func testSerieKeepsMissingPoints() throws {
        let serie = try XCTUnwrap(GCStatsDataSerie())
        serie.add(GCStatsDataPoint(x: 0, andY: 150))
        serie.addDataPointNoValueWith(x: 1)
        serie.add(GCStatsDataPoint(x: 2, andY: 152))
        let withUnit = try XCTUnwrap(GCStatsDataSerieWithUnit(GCUnit(forKey: "bpm"), xUnit: GCUnit(forKey: "second"), andSerie: serie))
        let columns = withUnit.columns(x: FieldSpec(key: "elapsed", unit: .second),
                                       y: FieldSpec(key: "WeightedMeanHeartRate", unit: .bpm))
        XCTAssertEqual((0..<3).map { columns.x[$0] }, [0, 1, 2])
        XCTAssertEqual((0..<3).map { columns.y[$0] }, [150, nil, 152])
    }
}
