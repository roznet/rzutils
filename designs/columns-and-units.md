# Columns and Units (planned)

> New pure-Swift targets for typed, unit-aware columns and a value-type unit model. Partly
> built. They sit next to `RZData.DataFrame` and the Objective-C `GCUnit` / `GCStatsDataSerie`,
> which stay as they are for the apps that use them.

**Status:** plan agreed for ConnectStats on 2026-12-02. Built: `RZUnits` (`UnitKey` only),
`RZColumns` (`FieldSpec`, `NumericColumn`), `RZChartSpec` (`ChartSpec`, `ChartLayout`), `RZCharts`
(`ChartView`), and the bridges in `RZUtilsSwift/ColumnBridges.swift`. No conversions or kernels yet.

`ChartLayout` holds everything about a chart that is not drawing: rows in a window, fitted y
domain, min-max thinning (recorded points only, never an average), ticks, second-axis mapping,
zoom. Date axes (`Format.date(unit:)`, x in seconds since 1970) tick on calendar unit
starts in a calendar the renderer is given (the app's week start), `includesZero` keeps
bars of totals anchored at 0, and a bar series can carry its bucket width. `ChartView(interactive: false)`
is a still picture for cards inside a scroll view (no scroll, zoom, ruler or selection gesture).
No log axis yet. `ChartView` is thin on purpose, and needs iOS 17 / macOS 14. `swift test` on Linux builds
only the pure targets (`#if !os(Linux)` in `Package.swift`).
**Why, review and decisions:** `designs/stats-graphs-modernization.md` in the
[connectstats](https://github.com/roznet/connectstats/blob/master/designs/stats-graphs-modernization.md)
repository. That document is the source for the reasoning (§2 review of this library, §4 data
model, §5 units, §9 decisions). This page only records what the library itself commits to.

## Intent

ConnectStats is replacing its statistics and graph engine. The rules that make its numbers
right (pace is not averaged like speed, missing is not zero, each field has its own way to
aggregate) should be carried by the data types, so they cannot be skipped. The types have to be
shared by the apps and by a command-line tool on a Linux server, so they cannot depend on
Objective-C, CoreLocation or Accelerate.

## What is added

| Target (name open) | Content | Depends on |
|---|---|---|
| `RZUnits` | `UnitKey` (value type, `Sendable`, `Codable` as the existing `GCUnit` string key), `Quantity`, converters (linear, inverse, log), canonical unit per quantity. Later: `UnitFormat`, unit system as a value, axis ticks. | Foundation only |
| `RZCharts` (or in `RZUtilsSwiftUI`) | `ChartSpec` (axes with unit and ticks, series with mark, colour and role, bands) as a `Codable` value, and `ChartView`, which renders any spec with Swift Charts. Apple platforms only for the view. | `RZColumns`, SwiftUI, Charts |
| `RZColumns` | `FieldSpec` (key, canonical unit, aggregation rule, zero-is-missing), `NumericColumn` (contiguous doubles, NaN as missing inside, optional at the API, `null` in JSON), `CategoryColumn`, `Table` with a shared index and segments. Later: kernels (resample, rolling by time or distance, cumulative, histogram, quantiles, regression, calendar buckets, downsampling) and `SummaryStats`. | `RZUnits` |

Bridges live in `RZUtilsSwift`, which may depend on Objective-C: `GCUnit` to and from `UnitKey`
**by key** (not by symbol, as `Unit.gcUnit` does today), and `GCStatsDataSerieWithUnit` to and
from `NumericColumn`. They exist for the migration and are removed when no app needs them.

## What the library commits to

- **Nothing existing changes.** `DataFrame`, `ValueStats`, `GCUnit`, `GCNumberWithUnit`,
  `GCStatsDataSerie` and the simple-graph classes keep their API and behaviour. Apps that do not
  adopt the new targets are not affected. Removing the Objective-C classes is a later, separate
  decision, taken per app.
- **Unit keys are stable.** `UnitKey` uses the same strings as `GCUnit` (`mps`, `minperkm`,
  `meter`, ...). They are stored in app databases and used by the ConnectStats server.
- **Pure Swift and portable.** No Objective-C, no CoreLocation, no required Accelerate
  (an optional fast path behind `#if canImport(Accelerate)` is fine). A Linux job in CI from the
  first commit. Today CI is macOS only.
- **Swift 6 language mode** with strict concurrency for the new targets. Everything public is a
  value type and `Sendable`. No global mutable state: the unit system is passed in, unlike
  `GCUnit.setGlobalSystem`. The existing targets stay in Swift 5 mode. The package
  `swift-tools-version` goes from 5.7 to 6.x to allow per-target modes.
- **Domain-neutral.** Fitness field definitions stay in ConnectStats and aviation ones in the
  flying apps. The library provides the types and the kernels.
- **Tests.** Swift Testing or XCTest, run on macOS and Linux. `RZUtilsTestsUnits.m` is ported to
  the new types, with a round-trip test of every key against `GCUnit` while both exist.

## Order of work

1. `UnitKey`, `FieldSpec`, `NumericColumn` as storage and metadata only, plus the bridges. This is
   what the ConnectStats chart work needs first (its issue #122, second PR).
2. Conversions, formatting, unit system and axis ticks in `RZUnits`. Unit tests ported.
3. Kernels in `RZColumns`, added one analysis at a time as ConnectStats ports them, each checked
   against a recorded output of the Objective-C implementation.
4. `Codable` column JSON shared with `fitjson` and the server.

## Known issues in the current code, found during the review

Not part of this plan, listed so they are not lost:

- `ValueStats.update(double:)`: one `NaN` makes sum and average `NaN` for the rest of the group.
- `Unit.gcUnit` maps by symbol and symbols collide: `""` (percent-per-one and scalar) and `"%"`
  (percent and climb gradient).
- `GCUnitInverseLinear` and `UnitConverterInverseLinear` invert `m/x + o` as `m/y - o`. The
  inverse is `m/(y - o)`. Harmless while every offset is 0.
- `GCUnit.sumWeightBy` is inferred from the unit, so power (watt) is weighted by count. Decided in
  ConnectStats on 2026-12-02: power is weighted by time.
- `designs/INDEX.md` gives the install URL as `github.com/nickinade/rzutils`. The repository is
  `github.com/roznet/rzutils`.

## What FlightLogStats needs (reviewed at `f057764`, 2026-12-02)

FlightLogStats is the main user of `DataFrame` today (17 typed uses in 5 files) and it shows both
what works and what the new types must cover:

- **Three parallel frames per flight** in `FlightData`: `DataFrame<Date, Double, Field>`,
  `DataFrame<Date, String, Field>` and `DataFrame<Date, CLLocationCoordinate2D, Field>`, kept in
  step by hand. This is the single-value-type limit worked around. `Table` must hold numeric,
  categorical (string values, not only small integer codes) and position columns on one index.
  Position is two numeric columns in the core, with a CoreLocation convenience in an Apple-only
  extension.
- **Legs are the core analysis**: cut the flight where a categorical value changes
  (`dataFrameForValueChange`) or on a schedule, then `extractValueStats` and
  `extractCategoricalStats` per segment. Segmentation by category change and by fixed interval,
  with numeric and categorical summaries per segment, is a first-class operation of `Table`.
  It is the same shape as laps in ConnectStats.
- **Units come from the file** (the log's units line) and are passed to the statistics as a side
  dictionary. With a unit on each column this dictionary disappears.
- **Both unit systems are in use**: `GCUnit` (39 references) and Foundation `Measurement` (26),
  with the aviation dimensions of `RZUtilsSwift` (fuel flow, fuel efficiency, climb gradient,
  angular velocity, pressure, aviation gallon). `RZUnits` must cover these quantities and vend a
  Foundation `Dimension` for each.
- **Graphs use `GCSimpleGraphView`** here as well. The chart description planned for ConnectStats
  (`ChartSpec` and a Swift Charts view, connectstats doc §6.2) therefore lives in this
  package, not in ConnectStats (decided 2026-12-02, S10 in the connectstats doc). Each app keeps
  the builders that turn its own analyses into a spec.
- A 60 s bucket table with a versioned config exists (`AggregatedDataOrganizer`, disabled). It is
  the same idea as the versioned derived cache planned for ConnectStats.

FlightLogStats does not have to migrate. `DataFrame` stays.

## Open

- Target names (`RZUnits` and `RZColumns`, or new types inside `RZData`).
- Whether `ChartSpec` and its view go in `RZUtilsSwiftUI` or a new target.
