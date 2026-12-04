import XCTest
import Foundation
import RZUnits
import RZColumns
import RZChartSpec

final class RZColumnsTests: XCTestCase {

    let seconds = FieldSpec(key: "elapsed", unit: .second)
    let hr = FieldSpec(key: "WeightedMeanHeartRate", unit: .bpm, aggregation: .mean(weight: .time), zeroIsMissing: true)
    let pace = FieldSpec(key: "WeightedMeanSpeed", unit: .minPerKm)

    func column(_ spec: FieldSpec, _ values: [Double?]) -> NumericColumn {
        NumericColumn(spec: spec, values: values)
    }

    func series(_ x: [Double], _ y: [Double?], spec: FieldSpec? = nil) -> SeriesSpec {
        SeriesSpec(id: "s", name: "s", x: column(seconds, x), y: column(spec ?? hr, y))
    }

    func chart(_ series: [SeriesSpec], fit: AxisSpec.Fit = .all) -> ChartSpec {
        ChartSpec(title: "t",
                  x: AxisSpec(label: "time", unit: .second, unitLabel: "", format: .duration(secondsPerUnit: 1)),
                  y: [AxisSpec(label: "HR", unit: .bpm, unitLabel: "bpm", fit: fit)],
                  series: series)
    }

    // MARK: - Column

    func testMissingIsNeverZero() {
        let c = column(hr, [150, nil, 0, .nan, .infinity])
        XCTAssertEqual(c[0], 150)
        for i in 1..<5 { XCTAssertNil(c[i]) }
        XCTAssertEqual(column(seconds, [0])[0], 0, "0 is a value unless the field says otherwise")
    }

    func testJSONUsesNullForMissing() throws {
        let c = column(hr, [150, nil, 152])
        let data = try JSONEncoder().encode(c)
        XCTAssertTrue(String(decoding: data, as: UTF8.self).contains("[150,null,152]"))
        XCTAssertEqual(try JSONDecoder().decode(NumericColumn.self, from: data), c)
    }

    func testChartSpecRoundTrip() throws {
        var s = series([0, 1, 2], [150, nil, 152])
        s.colorBy = .init(values: column(pace, [5, nil, 6]),
                          axis: AxisSpec(label: "Pace", unit: .minPerKm, unitLabel: "min/km",
                                         format: .duration(secondsPerUnit: 60), reversed: true))
        var spec = chart([s], fit: .upTo(quantile: 0.98))
        spec.bands = [BandSpec(id: "1", name: "Lap 1", start: 0, end: 2)]
        let data = try JSONEncoder().encode(spec)
        XCTAssertEqual(try JSONDecoder().decode(ChartSpec.self, from: data), spec)
    }

    // MARK: - Layout

    func testLineBreaksAtMissing() {
        let s = series([0, 1, 2, 3, 4], [150, 151, nil, 152, 153])
        let points = ChartLayout.points(s, in: 0...4, buckets: 100)
        XCTAssertEqual(points.map(\.y), [150, 151, 152, 153])
        XCTAssertEqual(points.map(\.segment), [0, 0, 1, 1])
    }

    func testThinningKeepsPeaksAndRecordedValues() {
        var y = [Double?](repeating: 140, count: 10_000)
        y[5_432] = 199
        y[7_777] = 90
        let s = series((0..<10_000).map(Double.init), y)
        let points = ChartLayout.points(s, in: 0...9_999, buckets: 300)
        XCTAssertLessThanOrEqual(points.count, 602)
        XCTAssertTrue(points.contains { $0.x == 5_432 && $0.y == 199 })
        XCTAssertTrue(points.contains { $0.x == 7_777 && $0.y == 90 })
        XCTAssertEqual(points.map(\.x), points.map(\.x).sorted())
        XCTAssertEqual(Set(points.map(\.id)).count, points.count)
    }

    func testDomainFitsTheVisibleWindowOnly() throws {
        let spec = chart([series([0, 10, 12, 18, 20, 30], [100, 140, 145, 150, 150, 200])])
        let d = try XCTUnwrap(ChartLayout.domain(spec, yAxis: 0, in: 12...18))
        XCTAssertGreaterThan(d.lowerBound, 130)
        XCTAssertLessThan(d.upperBound, 160)
        XCTAssertNil(ChartLayout.domain(chart([series([0, 1], [nil, nil])]), yAxis: 0, in: 0...1))
    }

    func testDomainQuantileClipsNearStops() throws {
        let y: [Double?] = (0..<100).map { _ in 5.0 } + [60]
        let x = (0..<101).map(Double.init)
        let s = series(x, y, spec: pace)
        let all = try XCTUnwrap(ChartLayout.domain(chart([s]), yAxis: 0, in: 0...100))
        let clipped = try XCTUnwrap(ChartLayout.domain(chart([s], fit: .upTo(quantile: 0.98)), yAxis: 0, in: 0...100))
        XCTAssertGreaterThan(all.upperBound, 60)
        XCTAssertLessThan(clipped.upperBound, 6)
    }

    func testTicks() {
        XCTAssertEqual(ChartLayout.ticks(139...161, format: .number(decimals: 0)), [140, 150, 160])
        XCTAssertEqual(ChartLayout.ticks(4.9...7.1, format: .duration(secondsPerUnit: 60)), [5, 6, 7])
        XCTAssertEqual(ChartLayout.ticks(0...3_600, format: .duration(secondsPerUnit: 1)), [0, 900, 1800, 2700, 3600])
        XCTAssertEqual(ChartLayout.ticks(1...1, format: .number(decimals: 0)), [])
    }

    func testText() {
        XCTAssertEqual(ChartLayout.text(5.5, format: .duration(secondsPerUnit: 60)), "5:30")
        XCTAssertEqual(ChartLayout.text(3_725, format: .duration(secondsPerUnit: 1)), "1:02:05")
        XCTAssertEqual(ChartLayout.text(5.9999, format: .duration(secondsPerUnit: 60)), "6:00")
        XCTAssertEqual(ChartLayout.text(150.4, format: .number(decimals: 0)), "150")
        XCTAssertEqual(ChartLayout.text(-0.0, format: .number(decimals: 0)), "0")
        XCTAssertEqual(ChartLayout.text(-0.04, format: .number(decimals: 1)), "0.0")
        XCTAssertEqual(ChartLayout.text(-0.6, format: .number(decimals: 1)), "-0.6")
    }

    func testSecondAxisPutsBetterUp() {
        XCTAssertEqual(ChartLayout.onFirstAxis(4, from: 4...8, reversed: true, to: 100...180, firstReversed: false), 180)
        XCTAssertEqual(ChartLayout.onFirstAxis(8, from: 4...8, reversed: true, to: 100...180, firstReversed: false), 100)
        XCTAssertEqual(ChartLayout.colorFraction(4, domain: 4...8, reversed: true), 1)
    }

    func testZoomHoldsTheAnchor() {
        let z = ChartLayout.zoom(span: 1_000, scroll: 0, by: 2, anchor: 0.5, full: 0...1_000, minimumSpan: 30)
        XCTAssertEqual(z.span, 500)
        XCTAssertEqual(z.scroll, 250)
        let out = ChartLayout.zoom(span: 500, scroll: 400, by: 0.1, anchor: 0.5, full: 0...1_000, minimumSpan: 30)
        XCTAssertEqual(out.span, 1_000)
        XCTAssertEqual(out.scroll, 0)
        let least = ChartLayout.zoom(span: 100, scroll: 0, by: 100, anchor: 0, full: 0...1_000, minimumSpan: 30)
        XCTAssertEqual(least.span, 30)
    }

    func testNearestIgnoresMissingAndFarValues() {
        let s = series([0, 10, 20], [150, nil, 160])
        XCTAssertEqual(ChartLayout.nearest(s, to: 4, tolerance: 15), 0)
        XCTAssertNil(ChartLayout.nearest(s, to: 100, tolerance: 15))
    }

    // MARK: - Dates, bars, zero

    /// UTC, week starting Monday, English: the tests do not depend on the machine.
    var utcMonday: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        c.firstWeekday = 2
        c.locale = Locale(identifier: "en_GB")
        return c
    }

    func date(_ y: Int, _ m: Int, _ d: Int) -> Double {
        utcMonday.date(from: DateComponents(year: y, month: m, day: d))!.timeIntervalSince1970
    }

    func testDateTicksFallOnUnitStarts() {
        let months = ChartLayout.ticks(date(2026, 1, 15)...date(2026, 12, 20), format: .date(unit: .month),
                                       count: 12, calendar: utcMonday)
        XCTAssertEqual(months.first, date(2026, 2, 1), "first start inside the domain")
        XCTAssertEqual(months.count, 11)
        let fewer = ChartLayout.ticks(date(2026, 1, 1)...date(2026, 12, 31), format: .date(unit: .month),
                                      count: 4, calendar: utcMonday)
        XCTAssertEqual(fewer, [date(2026, 1, 1), date(2026, 4, 1), date(2026, 7, 1), date(2026, 10, 1)])
        // 2026-12-03 is a Thursday: the week starts on Monday 2026-11-30.
        let weeks = ChartLayout.ticks(date(2026, 11, 30)...date(2026, 12, 13), format: .date(unit: .week),
                                      count: 4, calendar: utcMonday)
        XCTAssertEqual(weeks, [date(2026, 11, 30), date(2026, 12, 7)])
        var sunday = utcMonday
        sunday.firstWeekday = 1
        XCTAssertEqual(ChartLayout.ticks(date(2026, 11, 29)...date(2026, 12, 6), format: .date(unit: .week),
                                         count: 4, calendar: sunday).first, date(2026, 11, 29))
    }

    func testDateText() {
        XCTAssertEqual(ChartLayout.text(date(2026, 3, 1), format: .date(unit: .year), calendar: utcMonday), "2026")
        XCTAssertTrue(ChartLayout.text(date(2026, 3, 9), format: .date(unit: .week), calendar: utcMonday).contains("9"))
        XCTAssertTrue(ChartLayout.text(date(2026, 3, 9), format: .date(unit: .month), calendar: utcMonday).contains("26"))
    }

    func testZeroIsIncludedForBars() throws {
        let s = series([0, 1, 2], [120, 150, 140])
        var spec = chart([s])
        XCTAssertGreaterThan(try XCTUnwrap(ChartLayout.domain(spec, yAxis: 0, in: 0...2)).lowerBound, 100)
        spec.y[0].includesZero = true
        let d = try XCTUnwrap(ChartLayout.domain(spec, yAxis: 0, in: 0...2))
        XCTAssertEqual(d.lowerBound, 0, "bars start exactly at 0")
        XCTAssertGreaterThan(d.upperBound, 150)
        let negative = try XCTUnwrap(ChartLayout.domain([(x: column(seconds, [0, 1]), y: column(seconds, [-5, -2]))],
                                                        fit: .all, includesZero: true, in: 0...1))
        XCTAssertEqual(negative.upperBound, 0)
        XCTAssertLessThan(negative.lowerBound, -5)
    }

    func testBarWidthWidensTheExtent() {
        var s = series([10, 20, 30], [1, 2, 3])
        XCTAssertEqual(ChartLayout.xExtent(chart([s])), 10...30)
        s.mark = .bar
        s.barWidth = 10
        XCTAssertEqual(ChartLayout.xExtent(chart([s])), 5...35)
        var one = series([10], [1])
        one.mark = .bar
        one.barWidth = 4
        XCTAssertEqual(ChartLayout.xExtent(chart([one])), 8...12)
    }

    func testOldSpecWithoutIncludesZeroDecodes() throws {
        let json = #"{"label":"HR","unit":"bpm","unitLabel":"bpm","format":{"number":{"decimals":0}},"reversed":false,"fit":{"all":{}}}"#
        let axis = try JSONDecoder().decode(AxisSpec.self, from: Data(json.utf8))
        XCTAssertFalse(axis.includesZero)
        var withDate = axis
        withDate.format = .date(unit: .month)
        withDate.includesZero = true
        XCTAssertEqual(try JSONDecoder().decode(AxisSpec.self, from: JSONEncoder().encode(withDate)), withDate)
    }

    // MARK: - Log x

    func testLogPlottedDropsNonPositiveRowsAndTakesLog10() throws {
        var spec = chart([series([0, 1, 10, 100], [150, 140, 130, 120])])
        spec.x.scale = .log
        let plotted = ChartLayout.logPlotted(spec)
        let one = try XCTUnwrap(plotted.series.first)
        XCTAssertEqual(Array(one.x.storage), [0, 1, 2])
        XCTAssertEqual(one.y[0], 140, "rows stay aligned after the drop")
        XCTAssertEqual(ChartLayout.xExtent(plotted), 0...2)
        XCTAssertEqual(ChartLayout.logPlotted(chart([series([0, 1], [1, 2])])), chart([series([0, 1], [1, 2])]),
                       "a linear spec is unchanged")
    }

    func testLogTicks() {
        // 1 s to 5 h of a power curve.
        let ticks = ChartLayout.logTicks(0...log10(18_000), format: .duration(secondsPerUnit: 1), count: 5)
        XCTAssertLessThanOrEqual(ticks.count, 6)
        let seconds: [Double] = ticks.map { (value: Double) -> Double in pow(10, value) }
        XCTAssertEqual(seconds.first ?? 0, 1, accuracy: 1e-9)
        XCTAssertTrue(seconds.contains { abs($0 - 60) < 1e-6 }, "1 min")
        XCTAssertEqual(zip(ticks, ticks.dropFirst()).allSatisfy { $0 < $1 }, true)
        let numbers = ChartLayout.logTicks(log10(3)...log10(400), format: .number(decimals: 0), count: 10)
        let values: [Double] = numbers.map { (value: Double) -> Double in
            let real: Double = pow(10, value)
            return (real * 1000).rounded() / 1000
        }
        XCTAssertEqual(values, [5, 10, 20, 50, 100, 200])
        XCTAssertEqual(ChartLayout.logTicks(1...1, format: .number(decimals: 0)), [])
    }

    func testOldSpecWithoutScaleDecodesAsLinear() throws {
        let json = #"{"label":"HR","unit":"bpm","unitLabel":"bpm","format":{"number":{"decimals":0}},"reversed":false,"fit":{"all":{}}}"#
        let axis = try JSONDecoder().decode(AxisSpec.self, from: Data(json.utf8))
        XCTAssertEqual(axis.scale, .linear)
        var log = axis
        log.scale = .log
        XCTAssertEqual(try JSONDecoder().decode(AxisSpec.self, from: JSONEncoder().encode(log)), log)
    }
}
