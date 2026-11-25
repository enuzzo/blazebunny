import SwiftUI

// Charts for the library summary: refined graphics, not dots. Thin strokes, a soft area, dashed
// guides; the only gradient is on a gauge's bar or under a line; the accent marks the tip or the
// current point. Everything animates once when it appears (Reduce Motion: drawn at rest).

/// A semicircle gauge for one ratio: a thick arc whose filled part carries a gradient (graphite to
/// ivory to accent), fine ticks inside (every fifth longer, lit up to the value, the tip in the
/// accent), and the value as a big mono number inside the arc.
struct GaugeChart: View {
    /// 0...1
    let value: Double
    let caption: String
    @State private var shown = 0.0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let r = w / 2 - 8
            let center = CGPoint(x: w / 2, y: r + 8)
            ZStack {
                // Track, then the filled part of the same arc (upper half of a circle).
                Circle().trim(from: 0.5, to: 1)
                    .stroke(DS.Palette.track, style: StrokeStyle(lineWidth: 11, lineCap: .round))
                Circle().trim(from: 0.5, to: 0.5 + 0.5 * shown)
                    .stroke(LinearGradient(colors: [Color(white: 0.36), DS.Palette.ivoryTop, DS.Tint.accentHi, DS.Tint.accent],
                                           startPoint: .leading, endPoint: .trailing),
                            style: StrokeStyle(lineWidth: 11, lineCap: .round))
                GaugeTicks(lit: shown, radius: r - 16).foregroundStyle(DS.Palette.dotFile)
                GaugeTicks(lit: shown, radius: r - 16, onlyLit: true).foregroundStyle(Color(white: 0.79))
                GaugeTicks(lit: shown, radius: r - 16, onlyTip: true).foregroundStyle(DS.Tint.accent)
            }
            .frame(width: r * 2, height: r * 2)
            .position(center)
            // The number sits inside the arc, its baseline a little above the arc's ends.
            VStack(spacing: DS.Space.xs) {
                HStack(alignment: .firstTextBaseline, spacing: 2) {
                    Text((value * 100).formatted(.number.precision(.fractionLength(1))))
                        .dsText(.display, .number)
                        .contentTransition(.numericText(value: value))
                    Text("%").dsText(.body, .number).foregroundStyle(.secondary)
                }
                Text(caption).dsText(.meta).foregroundStyle(.secondary).lineLimit(1)
            }
            .position(x: center.x, y: center.y - 24)
        }
        .aspectRatio(2 / 1.1, contentMode: .fit)
        .onAppear {
            if reduceMotion { shown = value } else { withAnimation(.easeOut(duration: 1.2)) { shown = value } }
        }
        .onChange(of: value) { _, v in withAnimation(reduceMotion ? nil : .easeOut(duration: 0.6)) { shown = v } }
    }
}

/// The gauge's ticks along the upper half circle. `lit` (0...1) is animatable, so the ticks light in
/// order as the value arrives. One shape draws all, the lit ones, or only the tip.
struct GaugeTicks: Shape {
    var lit: Double
    let radius: CGFloat
    var onlyLit = false
    var onlyTip = false
    static let count = 61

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
            let len: CGFloat = end ? 14 : (i % 5 == 0 ? 10 : 6)
            let outer = CGPoint(x: c.x + radius * cos(a), y: c.y + radius * sin(a))
            let inner = CGPoint(x: c.x + (radius - len) * cos(a), y: c.y + (radius - len) * sin(a))
            p.move(to: outer)
            p.addLine(to: inner)
        }
        return p.strokedPath(StrokeStyle(lineWidth: 1.4, lineCap: .round))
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
            if reduceMotion { drawn = 1 } else { withAnimation(.easeOut(duration: 1.3)) { drawn = 1 } }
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
    @State private var filled = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let total = max(1, rows.map(\.count).reduce(0, +))
        VStack(spacing: DS.Space.m) {
            ForEach(Array(rows.enumerated()), id: \.element.id) { k, row in
                VStack(spacing: 7) {
                    HStack(spacing: DS.Space.s) {
                        if let dot = row.dot { Circle().fill(dot).frame(width: 6, height: 6) }
                        Text(row.name).dsText(.label).lineLimit(1)
                        Spacer(minLength: DS.Space.s)
                        Text(row.count.formatted()).dsText(.label, .number)
                            .contentTransition(.numericText(value: Double(row.count)))
                        Text("\(Int((100 * Double(row.count) / Double(total)).rounded()))%")
                            .dsText(.meta, .number).foregroundStyle(.secondary)
                            .frame(width: 32, alignment: .trailing)
                    }
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Capsule().fill(DS.Palette.track)
                                .overlay(Capsule().stroke(Color.black.opacity(0.5), lineWidth: 0.5))
                            Capsule()
                                .fill(k == 0 ? AnyShapeStyle(LinearGradient(colors: [DS.Palette.ivoryBottom, DS.Palette.ivoryTop], startPoint: .leading, endPoint: .trailing))
                                             : AnyShapeStyle(Color(white: 0.42)))
                                .frame(width: filled ? max(3, geo.size.width * CGFloat(row.count) / CGFloat(total)) : 0)
                                .animation(reduceMotion ? nil : .easeOut(duration: 0.9).delay(0.15 + Double(k) * 0.09), value: filled)
                        }
                    }
                    .frame(height: 4)
                }
            }
        }
        .onAppear { filled = true }
    }
}
