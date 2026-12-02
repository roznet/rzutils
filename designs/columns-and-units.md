# Columns and Units (planned)

> New pure-Swift targets for typed, unit-aware columns and a value-type unit model. Planned, not
> built. They sit next to `RZData.DataFrame` and the Objective-C `GCUnit` / `GCStatsDataSerie`,
> which stay as they are for the apps that use them.

**Status:** plan agreed for ConnectStats on 2026-12-02. Nothing is built here yet.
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

## Open

- Target names (`RZUnits` and `RZColumns`, or new types inside `RZData`).
- What FlightLog1000 and the other apps use of `DataFrame` and which aviation units and
  quantities they need. Not reviewed: those repositories were not available.
