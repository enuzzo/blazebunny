import SwiftUI

// Charts for the library summary: refined graphics, not dots. Thin strokes, a soft area, dashed
// guides; the only gradient is on a gauge's bar or under a line; the accent marks the tip or the
// current point. Everything animates once when it appears (Reduce Motion: drawn at rest).
// Each one has to earn its room: a ratio every library has gets the gauge, a ratio only some
// have gets a thin bar, and a table of one row is a line of the details instead.

private struct ChartsDrawInKey: EnvironmentKey { static let defaultValue = true }

extension EnvironmentValues {
    /// Whether a chart that appears draws itself in. The summary turns it off once it has been on
    /// screen for a moment: a chart that comes and goes with a filter or a folder then appears at
    /// rest, so changing the view never pays for an animation (measured, `docs/MILESTONES.md`).
    var chartsDrawIn: Bool {
        get { self[ChartsDrawInKey.self] }
        set { self[ChartsDrawInKey.self] = newValue }
    }
}

/// A compact semicircle gauge for one ratio: an arc whose filled part carries a gradient (graphite
/// to ivory to accent), fine ticks inside (every fifth longer, lit up to the value, the tip in the
/// accent) and the value as a mono number under the arc. `DS.Size.gauge` wide: an instrument beside
/// its caption, not a headline (it used to fill the summary's width for a ratio many libraries
/// do not have).
struct GaugeChart: View {
    /// 0...1
    let value: Double
    /// The value as it is read, without the sign: "63", "0,4".
    let text: String
    @State private var shown = 0.0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.chartsDrawIn) private var drawIn

    var body: some View {
        let stroke = DS.Size.gaugeStroke
        let r = (DS.Size.gauge - stroke) / 2
        ZStack(alignment: .bottom) {
            ZStack {
                // Track, then the filled part of the same arc (upper half of a circle).
                Circle().trim(from: 0.5, to: 1)
                    .stroke(DS.Palette.track, style: StrokeStyle(lineWidth: stroke, lineCap: .round))
                Circle().trim(from: 0.5, to: 0.5 + 0.5 * shown)
                    .stroke(LinearGradient(colors: [DS.Palette.gaugeStart, DS.Palette.ivoryTop, DS.Tint.accentHi, DS.Tint.accent],
                                           startPoint: .leading, endPoint: .trailing),
                            style: StrokeStyle(lineWidth: stroke, lineCap: .round))
                GaugeTicks(lit: shown, radius: r - stroke).foregroundStyle(DS.Palette.dotFile)
                GaugeTicks(lit: shown, radius: r - stroke, onlyLit: true).foregroundStyle(DS.Palette.gaugeLit)
                GaugeTicks(lit: shown, radius: r - stroke, onlyTip: true).foregroundStyle(DS.Tint.accent)
            }
            .frame(width: r * 2, height: r * 2)
            // Only the upper half takes room: the arc's round ends reach half a stroke below it.
            .frame(width: DS.Size.gauge, height: r + stroke, alignment: .top)
            HStack(alignment: .firstTextBaseline, spacing: DS.Space.hairGap) {
                Text(text).dsText(.title, .number)
                Text("%").dsText(.meta, .number).foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(text) percent")
        // Drawn once, briefly: a later change (a filter, a scan) moves it at once. Animating it again
        // on every change kept the main thread busy redrawing the whole summary (measured: about
        // 40 ms a filter).
        .onAppear {
            if reduceMotion || !drawIn { shown = value } else { withAnimation(DS.Motion.gauge) { shown = value } }
        }
        .onChange(of: value) { _, v in shown = v }
    }

    /// A share as people read it: whole numbers from 10 up, one decimal below, and never "100" for
    /// a part or "0" for something ("99", "<0,1").
    static func percentText(_ ratio: Double) -> String {
        let pct = max(0, min(1, ratio)) * 100
        if pct >= 10 { return Int(ratio < 1 ? min(99, pct.rounded()) : 100).formatted() }
        if pct > 0, pct < 0.1 { return "<" + 0.1.formatted(.number.precision(.fractionLength(1))) }
        return pct.formatted(.number.precision(.fractionLength(1)))
    }
}

/// The gauge's ticks along the upper half circle. `lit` (0...1) is animatable, so the ticks light in
/// order as the value arrives. One shape draws all, the lit ones, or only the tip.
struct GaugeTicks: Shape {
    var lit: Double
    let radius: CGFloat
    var onlyLit = false
    var onlyTip = false
    static let count = 41

    var animatableData: Double {
        get { lit }
        set { lit = newValue }
    }

    func path(in rect: CGRect) -> Path {
        var p = Path()
        let c = CGPoint(x: rect.midX, y: rect.midY)
        let litCount = Int((Double(Self.count - 1) * lit).rounded())
        for i in 0..<Self.count {
            if onlyLit && i >= litCount { continue }
            if onlyTip && i != litCount { continue }
            let a = Double.pi + Double.pi * Double(i) / Double(Self.count - 1)
            let end = i == 0 || i == Self.count - 1
            let len: CGFloat = end ? 8 : (i % 5 == 0 ? 6 : 3.5)
            let outer = CGPoint(x: c.x + radius * cos(a), y: c.y + radius * sin(a))
            let inner = CGPoint(x: c.x + (radius - len) * cos(a), y: c.y + (radius - len) * sin(a))
            p.move(to: outer)
            p.addLine(to: inner)
        }
        return p.strokedPath(StrokeStyle(lineWidth: 1.2, lineCap: .round))
    }
}

/// A smooth line over a soft area, dashed guides, a ring on the last point and a crosshair with the
/// value on hover. The line draws itself when it appears.
struct LineAreaChart: View {
    let values: [Int]
    let labels: [String]
    var height: CGFloat = 132
    @State private var drawn = 0.0
    @State private var hover: Int?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.chartsDrawIn) private var drawIn

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width, base = height - 20, top: CGFloat = 10
            let maxV = max(1, Double(values.max() ?? 1) * 1.15)
            let pts = values.enumerated().map { i, v in
                CGPoint(x: values.count > 1 ? 4 + CGFloat(i) * (w - 8) / CGFloat(values.count - 1) : w / 2,
                        y: top + (base - top) * (1 - CGFloat(Double(v) / maxV)))
            }
            ZStack(alignment: .topLeading) {
                // Dashed guides.
                Path { p in
                    for k in 0..<4 { let y = top + CGFloat(k) * (base - top) / 3; p.move(to: CGPoint(x: 0, y: y)); p.addLine(to: CGPoint(x: w, y: y)) }
                }
                .stroke(DS.Palette.dotOff, style: StrokeStyle(lineWidth: 1, dash: [2, 4]))
                // Soft area: the accent fading to nothing.
                SmoothArea(points: pts, base: base)
                    .fill(LinearGradient(colors: [DS.Tint.accent.opacity(0.28), DS.Tint.accent.opacity(0)], startPoint: .top, endPoint: .bottom))
                    .opacity(drawn)
                SmoothLine(points: pts)
                    .trim(from: 0, to: drawn)
                    .stroke(LinearGradient(colors: [Color.white.opacity(0.3), DS.Tint.accent], startPoint: .leading, endPoint: .trailing),
                            style: StrokeStyle(lineWidth: 1.8, lineCap: .round, lineJoin: .round))
                if let last = pts.last {
                    Circle().fill(DS.Palette.cardBottom).overlay(Circle().stroke(DS.Tint.accent, lineWidth: 2))
                        .frame(width: 8, height: 8)
                        .scaleEffect(drawn >= 1 ? 1 : 0.01)
                        .position(last)
                }
                // Labels: every other month when there are many, counted back from the last so it always shows.
                ForEach(Array(labels.enumerated()), id: \.offset) { i, l in
                    if values.count <= 7 || (labels.count - 1 - i) % 2 == 0 {
                        Text(l).dsText(.caption, .number).foregroundStyle(.secondary)
                            .fixedSize()
                            .position(x: min(max(pts[i].x, 12), w - 12), y: height - 6)
                    }
                }
                if let i = hover, i < pts.count {
                    Path { p in p.move(to: CGPoint(x: pts[i].x, y: top)); p.addLine(to: CGPoint(x: pts[i].x, y: base)) }
                        .stroke(Color.secondary, style: StrokeStyle(lineWidth: 1, dash: [2, 3]))
                    Circle().fill(DS.Tint.accent).overlay(Circle().stroke(DS.Palette.cardBottom, lineWidth: 2))
                        .frame(width: 7, height: 7).position(pts[i])
                    Text("\(labels[i]) · \(values[i].formatted())")
                        .dsText(.caption, .number)
                        .padding(.horizontal, DS.Space.iconGap).frame(height: DS.Size.badge)
                        .sunk(radius: DS.Radius.inner, fill: DS.Palette.track)
                        .fixedSize()
                        .position(x: min(max(pts[i].x, 50), w - 50), y: max(pts[i].y - 18, 10))
                }
            }
            .contentShape(Rectangle())
            .onContinuousHover { phase in
                switch phase {
                case .active(let loc):
                    guard values.count > 1 else { return }
                    hover = max(0, min(values.count - 1, Int(((loc.x - 4) / ((w - 8) / CGFloat(values.count - 1))).rounded())))
                case .ended: hover = nil
                }
            }
        }
        .frame(height: height)
        .onAppear {
            if reduceMotion || !drawIn { drawn = 1 } else { withAnimation(.easeOut(duration: 1.3)) { drawn = 1 } }
        }
    }
}

/// A smooth curve through points (Catmull-Rom as cubic Béziers).
struct SmoothLine: Shape {
    let points: [CGPoint]
    func path(in rect: CGRect) -> Path { Self.curve(points) }

    static func curve(_ p: [CGPoint]) -> Path {
        var path = Path()
        guard let first = p.first else { return path }
        path.move(to: first)
        for i in 0..<max(0, p.count - 1) {
            let p0 = i > 0 ? p[i - 1] : p[i], p1 = p[i], p2 = p[i + 1], p3 = i + 2 < p.count ? p[i + 2] : p2
            path.addCurve(to: p2,
                          control1: CGPoint(x: p1.x + (p2.x - p0.x) / 6, y: p1.y + (p2.y - p0.y) / 6),
                          control2: CGPoint(x: p2.x - (p3.x - p1.x) / 6, y: p2.y - (p3.y - p1.y) / 6))
        }
        return path
    }
}

struct SmoothArea: Shape {
    let points: [CGPoint]
    let base: CGFloat
    func path(in rect: CGRect) -> Path {
        var p = SmoothLine.curve(points)
        guard let first = points.first, let last = points.last else { return p }
        p.addLine(to: CGPoint(x: last.x, y: base))
        p.addLine(to: CGPoint(x: first.x, y: base))
        p.closeSubpath()
        return p
    }
}

/// One thin bar on its sunk track: `fraction` of the width filled, in ivory when `lit` (the largest
/// share, or a ratio on its own), neutral otherwise. It fills once when it appears.
struct ThinBar: View {
    let fraction: Double
    var lit = true
    /// Bars of one table fill one after another.
    var order = 0
    @State private var filled = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.chartsDrawIn) private var drawIn

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(DS.Palette.track)
                    .overlay(Capsule().stroke(Color.black.opacity(0.5), lineWidth: 0.5))
                Capsule()
                    .fill(lit ? AnyShapeStyle(LinearGradient(colors: [DS.Palette.ivoryBottom, DS.Palette.ivoryTop], startPoint: .leading, endPoint: .trailing))
                              : AnyShapeStyle(DS.Palette.barNeutral))
                    .frame(width: filled ? max(3, geo.size.width * CGFloat(max(0, min(1, fraction)))) : 0)
                    .animation(reduceMotion || !drawIn ? nil : .easeOut(duration: 0.9).delay(0.15 + Double(order) * 0.09), value: filled)
            }
        }
        .frame(height: DS.Size.dataBarHeight)
        .onAppear { filled = true }
    }
}

/// Thin bars for shares: the largest in ivory, the rest neutral, each with its count and share.
/// They fill one after another when they appear.
struct ShareBars: View {
    struct Row: Identifiable {
        let id: String
        let name: String
        let count: Int
        var dot: Color?
    }
    let rows: [Row]

    var body: some View {
        let total = max(1, rows.map(\.count).reduce(0, +))
        VStack(spacing: DS.Space.m) {
            ForEach(Array(rows.enumerated()), id: \.element.id) { k, row in
                VStack(spacing: DS.Space.iconGap) {
                    HStack(spacing: DS.Space.s) {
                        if let dot = row.dot { Circle().fill(dot).frame(width: DS.Size.chartDot, height: DS.Size.chartDot) }
                        Text(row.name).dsText(.label).lineLimit(1)
                        Spacer(minLength: DS.Space.s)
                        Text(row.count.formatted()).dsText(.label, .number)
                        Text("\(Int((100 * Double(row.count) / Double(total)).rounded()))%")
                            .dsText(.meta, .number).foregroundStyle(.secondary)
                            .frame(width: DS.Size.percentColumn, alignment: .trailing)
                    }
                    ThinBar(fraction: Double(row.count) / Double(total), lit: k == 0, order: k)
                }
            }
        }
    }
}
