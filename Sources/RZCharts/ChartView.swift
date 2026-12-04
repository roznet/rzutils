import SwiftUI
import Charts
import RZChartSpec
import RZColumns

/// Colours of a chart: the app's theme, not the spec's business.
public struct ChartStyle: Sendable {
    /// By `SeriesSpec.colorIndex`.
    public var palette: [Color]
    /// Low to high, for `SeriesSpec.colorBy`.
    public var gradient: [Color]
    public var secondary: Color
    public var card: Color
    public var border: Color

    public init(palette: [Color], gradient: [Color], secondary: Color, card: Color, border: Color) {
        self.palette = palette
        self.gradient = gradient
        self.secondary = secondary
        self.card = card
        self.border = border
    }

    func color(_ index: Int) -> Color {
        palette.isEmpty ? .accentColor : palette[((index % palette.count) + palette.count) % palette.count]
    }

    /// A blend of the two nearest gradient colours is the renderer's job: stops are close.
    func gradientColor(_ fraction: Double) -> Color {
        guard !gradient.isEmpty else { return .accentColor }
        return gradient[min(Int(fraction * Double(gradient.count)), gradient.count - 1)]
    }
}

/// Renders any `ChartSpec` with Swift Charts: horizontal scroll, pinch zoom on x only, y
/// fitted to what is visible, a ruler on touch and hold, double tap to reset.
/// An x with `AxisSpec.scale == .log` is drawn in log10 space (`ChartLayout.logPlotted`), so
/// zoom and the ruler work the same; `rulerTolerance` and `minimumSpan` are then in decades.
/// With `interactive: false` it is a still picture (a card in a scroll view, which opens
/// the full chart on tap): no scroll, zoom or ruler, so it never takes the scroll view's
/// gestures.
@available(iOS 17, macOS 14, *)
public struct ChartView: View {
    let spec: ChartSpec
    let style: ChartStyle
    /// x distance within which the ruler shows a recorded value.
    let rulerTolerance: Double
    let minimumSpan: Double
    let interactive: Bool
    /// Date axes: tick dates, week start, locale and time zone of the labels.
    let calendar: Calendar

    @State private var span: Double
    @State private var scroll: Double
    @State private var pinchStart: (span: Double, scroll: Double)?
    @State private var selected: Double?
    @State private var plotWidth: Double = 350

    public init(spec: ChartSpec, style: ChartStyle, rulerTolerance: Double = 15, minimumSpan: Double = 30,
                interactive: Bool = true, calendar: Calendar = .current) {
        let logX = spec.x.scale == .log
        let spec = ChartLayout.logPlotted(spec)
        self.spec = spec
        self.style = style
        // The defaults are for seconds; on a log axis they are decades.
        self.rulerTolerance = logX ? min(rulerTolerance, 0.05) : rulerTolerance
        self.minimumSpan = logX ? min(minimumSpan, 0.3) : minimumSpan
        self.interactive = interactive
        self.calendar = calendar
        let full = ChartLayout.xExtent(spec)
        _span = State(initialValue: full.upperBound - full.lowerBound)
        _scroll = State(initialValue: full.lowerBound)
    }

    public var body: some View {
        let full = ChartLayout.xExtent(spec)
        let window = scroll...(scroll + span)
        // One screen more on each side, so a pan never shows an empty edge.
        let drawn = max(full.lowerBound, scroll - span)...max(full.lowerBound, min(full.upperBound, scroll + 2 * span))
        let screens = max(1, (drawn.upperBound - drawn.lowerBound) / span)
        let buckets = Int(plotWidth * screens)
        let main = ChartLayout.domain(spec, yAxis: 0, in: window) ?? 0...1
        let other = spec.y.count > 1 ? ChartLayout.domain(spec, yAxis: 1, in: window) : nil

        return Chart {
            ForEach(spec.bands) { band in
                RectangleMark(xStart: .value("start", band.start), xEnd: .value("end", band.end))
                    .foregroundStyle(style.color(band.colorIndex).opacity(0.12))
            }
            ForEach(spec.series) { series in
                let points = ChartLayout.points(series, in: drawn, buckets: buckets)
                    .map { position($0, series: series, main: main, other: other) }
                marks(points, series: series, window: window, main: main)
            }
            if let selected {
                RuleMark(x: .value("x", selected))
                    .foregroundStyle(style.secondary)
                    .lineStyle(StrokeStyle(lineWidth: 1))
                    .annotation(position: .top, spacing: 0,
                                overflowResolution: .init(x: .fit(to: .chart), y: .fit(to: .chart))) {
                        ruler(at: selected)
                    }
            }
        }
        .chartXScale(domain: full)
        .chartYScale(domain: .automatic(includesZero: false, reversed: spec.y.first?.reversed ?? false,
                                        dataType: Double.self) { $0 = [main.lowerBound, main.upperBound] })
        .chartScrollableAxes(interactive ? .horizontal : [])
        .chartXVisibleDomain(length: span)
        .chartScrollPosition(x: $scroll)
        .modifier(Selection(enabled: interactive, selected: $selected))
        .chartXAxis {
            AxisMarks(values: xTicks(drawn, count: Int(4 * screens))) { value in
                AxisGridLine()
                AxisValueLabel {
                    Text(xText(value.as(Double.self) ?? 0))
                }
            }
        }
        .chartYAxis {
            if let axis = spec.y.first {
                AxisMarks(position: .leading, values: ChartLayout.ticks(main, format: axis.format)) { value in
                    AxisGridLine()
                    AxisValueLabel { Text(ChartLayout.text(value.as(Double.self) ?? 0, format: axis.format)) }
                }
            }
            if let other, spec.y.count > 1 {
                let axis = spec.y[1]
                let real = ChartLayout.ticks(other, format: axis.format)
                let mapped = real.map { onFirst($0, axis: axis, from: other, main: main) }
                AxisMarks(position: .trailing, values: mapped) { value in
                    AxisValueLabel {
                        if value.index < real.count {
                            Text(ChartLayout.text(real[value.index], format: axis.format))
                                .foregroundStyle(style.color(spec.series.first { $0.yAxis == 1 }?.colorIndex ?? 1))
                        }
                    }
                }
            }
        }
        .chartLegend(.hidden)
        .chartOverlay { proxy in
            GeometryReader { geo in
                Color.clear
                    .onAppear { plotWidth = Double(proxy.plotFrame.map { geo[$0].width } ?? geo.size.width) }
                    .allowsHitTesting(false)
            }
        }
        .simultaneousGesture(
            MagnifyGesture(minimumScaleDelta: 0.01)
                .onChanged { value in
                    let start = pinchStart ?? (span, scroll)
                    pinchStart = start
                    let zoomed = ChartLayout.zoom(span: start.span, scroll: start.scroll, by: value.magnification,
                                                  anchor: value.startAnchor.x, full: full, minimumSpan: minimumSpan)
                    span = zoomed.span
                    scroll = zoomed.scroll
                }
                .onEnded { _ in pinchStart = nil },
            including: interactive ? .all : .subviews
        )
        // Simultaneous: the chart's own selection gesture would win over `onTapGesture`.
        .simultaneousGesture(
            TapGesture(count: 2).onEnded {
                withAnimation {
                    span = full.upperBound - full.lowerBound
                    scroll = full.lowerBound
                }
            },
            including: interactive ? .all : .subviews
        )
    }

    // MARK: x axis

    private var logX: Bool { spec.x.scale == .log }

    private func xTicks(_ drawn: ClosedRange<Double>, count: Int) -> [Double] {
        logX ? ChartLayout.logTicks(drawn, format: spec.x.format, count: count + 1)
            : ChartLayout.ticks(drawn, format: spec.x.format, count: count, calendar: calendar)
    }

    /// The x as written: a log axis holds log10 values.
    private func xText(_ x: Double) -> String {
        ChartLayout.text(logX ? pow(10, x) : x, format: spec.x.format, calendar: calendar)
    }

    // MARK: Positions

    private func onFirst(_ value: Double, axis: AxisSpec, from: ClosedRange<Double>, main: ClosedRange<Double>) -> Double {
        ChartLayout.onFirstAxis(value, from: from, reversed: axis.reversed, to: main,
                                firstReversed: spec.y.first?.reversed ?? false)
    }

    /// Clipping the plot would also clip the x labels of a scrollable chart, so a value
    /// outside the fitted domain is drawn at its edge. The ruler shows the real value.
    private func position(_ p: ChartLayout.Point, series: SeriesSpec, main: ClosedRange<Double>,
                          other: ClosedRange<Double>?) -> Positioned {
        var y = p.y
        if series.yAxis == 1, let other, spec.y.count > 1 {
            y = onFirst(y, axis: spec.y[1], from: other, main: main)
        }
        return Positioned(id: p.id, x: p.x, y: min(max(y, main.lowerBound), main.upperBound), segment: p.segment)
    }

    /// A selection gesture, even on a constant binding, would take drags from a scroll view.
    private struct Selection: ViewModifier {
        let enabled: Bool
        @Binding var selected: Double?

        func body(content: Content) -> some View {
            if enabled {
                content.chartXSelection(value: $selected)
            } else {
                content
            }
        }
    }

    struct Positioned: Identifiable {
        let id: Int
        let x: Double
        let y: Double
        let segment: Int
    }

    // MARK: Marks

    @ChartContentBuilder
    private func marks(_ points: [Positioned], series: SeriesSpec, window: ClosedRange<Double>,
                       main: ClosedRange<Double>) -> some ChartContent {
        if let colorBy = series.colorBy {
            let domain = ChartLayout.domain([(x: series.x, y: colorBy.values)], fit: colorBy.axis.fit, in: window) ?? 0...1
            let segments = Dictionary(grouping: points, by: \.segment).sorted { $0.key < $1.key }
            ForEach(segments, id: \.key) { segment, line in
                gradientLine(line, id: "\(series.id)\(segment)",
                             gradient: LinearGradient(stops: stops(line, colorBy: colorBy, domain: domain),
                                                      startPoint: .leading, endPoint: .trailing))
            }
        } else {
            ForEach(points) { p in
                mark(p, series: series, base: base(main))
            }
        }
    }

    @ChartContentBuilder
    private func gradientLine(_ line: [Positioned], id: String, gradient: LinearGradient) -> some ChartContent {
        ForEach(line) { p in
            LineMark(x: .value("x", p.x), y: .value("y", p.y), series: .value("s", id))
                .foregroundStyle(gradient)
                .lineStyle(StrokeStyle(lineWidth: 2))
        }
    }

    /// One point of a series without a colour gradient. Split from `marks` so each builder
    /// stays small enough for the type checker.
    @ChartContentBuilder
    private func mark(_ p: Positioned, series: SeriesSpec, base: Double) -> some ChartContent {
        let id = "\(series.id)\(p.segment)"
        let color: Color = self.color(series)
        switch series.mark {
        case .point:
            PointMark(x: .value("x", p.x), y: .value("y", p.y))
                .foregroundStyle(color)
                .symbolSize(12)
        case .bar:
            barMark(p, width: series.barWidth, base: base, color: color)
        case .area:
            AreaMark(x: .value("x", p.x), yStart: .value("base", base), yEnd: .value("y", p.y),
                     series: .value("s", id))
                .foregroundStyle(color.opacity(0.3))
        case .line, .step:
            let interpolation: InterpolationMethod = series.mark == .step ? .stepEnd : .linear
            let lineWidth: CGFloat = series.role == .highlight ? 2.5 : 1.5
            LineMark(x: .value("x", p.x), y: .value("y", p.y), series: .value("s", id))
                .interpolationMethod(interpolation)
                .foregroundStyle(color)
                .lineStyle(StrokeStyle(lineWidth: lineWidth))
        }
    }

    @ChartContentBuilder
    private func barMark(_ p: Positioned, width: Double?, base: Double, color: Color) -> some ChartContent {
        if let width, width > 0 {
            // BarMark has no form with both x and y ranges: a rectangle over 80% of the
            // bucket, a gap of a fifth between bars.
            RectangleMark(xStart: .value("start", p.x - width * 0.4), xEnd: .value("end", p.x + width * 0.4),
                          yStart: .value("base", base), yEnd: .value("y", p.y))
                .foregroundStyle(color)
                .cornerRadius(3)
        } else {
            BarMark(x: .value("x", p.x), yStart: .value("base", base), yEnd: .value("y", p.y))
                .foregroundStyle(color)
        }
    }

    /// Where bars and areas start: 0 when the axis includes it, else the bottom.
    private func base(_ main: ClosedRange<Double>) -> Double {
        spec.y.first?.includesZero == true && main.contains(0) ? 0 : main.lowerBound
    }

    private func color(_ series: SeriesSpec) -> Color {
        switch series.role {
        case .main, .highlight: return style.color(series.colorIndex)
        case .compare, .background: return style.secondary.opacity(0.6)
        }
    }

    /// A gradient over the line's own extent, at most about 150 stops. A row with no colour
    /// value keeps the previous colour.
    private func stops(_ line: [Positioned], colorBy: SeriesSpec.ColorBy, domain: ClosedRange<Double>) -> [Gradient.Stop] {
        guard let a = line.first?.x, let b = line.last?.x, b > a else {
            return [.init(color: style.gradientColor(0), location: 0)]
        }
        let step = max(1, line.count / 150)
        var last = style.gradientColor(0)
        return stride(from: 0, to: line.count, by: step).map { i in
            let p = line[i]
            if p.id < colorBy.values.count, let value = colorBy.values[p.id] {
                last = style.gradientColor(ChartLayout.colorFraction(value, domain: domain, reversed: colorBy.axis.reversed))
            }
            return Gradient.Stop(color: last, location: (p.x - a) / (b - a))
        }
    }

    // MARK: Ruler

    private func ruler(at x: Double) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(xText(x)).foregroundStyle(style.secondary)
            ForEach(spec.series) { series in
                if let row = ChartLayout.nearest(series, to: x, tolerance: rulerTolerance) {
                    if spec.y.indices.contains(series.yAxis), let value = series.y[row] {
                        Text(line(value, spec.y[series.yAxis])).foregroundStyle(color(series))
                    }
                    if let colorBy = series.colorBy, row < colorBy.values.count, let value = colorBy.values[row] {
                        Text(line(value, colorBy.axis))
                    }
                }
            }
        }
        .font(.caption)
        .padding(6)
        .background(RoundedRectangle(cornerRadius: 6).fill(style.card))
        .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(style.border))
    }

    private func line(_ value: Double, _ axis: AxisSpec) -> String {
        let text = ChartLayout.text(value, format: axis.format)
        return axis.unitLabel.isEmpty ? text : "\(text) \(axis.unitLabel)"
    }
}
