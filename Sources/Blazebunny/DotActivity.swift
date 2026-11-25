import SwiftUI

// Dots are only for activity: what the app is doing right now, told simply. Never for names or
// numbers. Each animation is a pure function of time drawn in one `Canvas`, so it costs a few
// hundred circles a frame while it runs, and nothing when it is paused (done, Reduce Motion).

/// The small activity panel (14 x 6 fine dots) in the status bar.
struct ActivityDots: View {
    enum Mode: Equatable { case scanning, working, done }
    let mode: Mode
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    static let cols = 14, rows = 6
    static let dot: CGFloat = 2, gap: CGFloat = 1.5

    var body: some View {
        let pitch = Self.dot + Self.gap
        TimelineView(.animation(minimumInterval: 1 / 30, paused: mode == .done || reduceMotion)) { tl in
            Canvas { ctx, _ in
                let t = reduceMotion ? 0 : tl.date.timeIntervalSinceReferenceDate
                for y in 0..<Self.rows {
                    for x in 0..<Self.cols {
                        let rect = CGRect(x: CGFloat(x) * pitch, y: CGFloat(y) * pitch, width: Self.dot, height: Self.dot)
                        ctx.fill(Path(ellipseIn: rect), with: .color(Self.color(mode, x, y, t)))
                    }
                }
            }
        }
        .frame(width: CGFloat(Self.cols) * pitch - Self.gap, height: CGFloat(Self.rows) * pitch - Self.gap)
        .padding(4)
        .sunk(radius: DS.Radius.inner, fill: DS.Palette.track)
        .accessibilityLabel(mode == .done ? "Up to date" : mode == .working ? "Making thumbnails" : "Scanning")
    }

    /// A check across the panel, two dots thick.
    static let check: Set<Int> = Set([(3,2),(4,3),(5,4),(6,5),(7,4),(8,3),(9,2),(10,1),(11,0),
                                      (3,3),(4,4),(5,5),(7,5),(8,4),(9,3),(10,2),(11,1)].map { $0.1 * cols + $0.0 })

    static func color(_ mode: Mode, _ x: Int, _ y: Int, _ t: TimeInterval) -> Color {
        switch mode {
        case .done:
            return check.contains(y * cols + x) ? DS.Tint.stableDiffusion : DS.Palette.dotOff
        case .scanning:
            // A beam crosses a field of faint files; the files it has passed are lit.
            let step = 0.085, period = cols + 8
            let n = Int(t / step), beam = n % period, cycle = n / period
            let isFile = hash(cycle, x, y) < 0.34
            if x == beam { return DS.Tint.accent }
            if x < beam { return isFile ? DS.Palette.dotLit : DS.Palette.dotOff }
            return isFile ? DS.Palette.dotFile : DS.Palette.dotOff
        case .working:
            // 2 x 2 thumbnails on a 3-dot pitch: the one being made is in the accent, then it is made.
            guard x % 3 < 2, y % 3 < 2, y < 5 else { return DS.Palette.dotOff }
            let index = (y / 3) * 5 + x / 3, count = 10
            let s = Int(t / 0.24) % (count + 4)
            if s >= count + 3 { return DS.Palette.dotFile }
            if s >= count || index < s { return DS.Palette.dotLit }
            return index == s ? DS.Tint.accent : DS.Palette.dotFile
        }
    }

    /// A stable pseudo-random number in 0..<1 for a cell in a cycle.
    static func hash(_ a: Int, _ b: Int, _ c: Int) -> Double {
        var h = UInt64(truncatingIfNeeded: a &* 73856093 ^ b &* 19349663 ^ c &* 83492791)
        h ^= h >> 33; h = h &* 0xff51afd7ed558ccd; h ^= h >> 33
        return Double(h % 10_000) / 10_000
    }
}

/// The first scan of a library, in place of the empty grid. File slots (12 x 12 dots) wait as faint
/// corners; a beam reads the folder column by column and reveals what each file is: kawaii bunnies
/// in six poses (drawn by Codex CLI), pictures, at most one carrot. After the pass a bunny hops now
/// and then, then the next folder is read.
struct BunnyField: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    static let dot: CGFloat = 5, gap: CGFloat = 3, tile = 12, pitchTiles = 14, rows = 26
    static let step = 0.045

    var body: some View {
        GeometryReader { geo in
            let pitch = Self.dot + Self.gap
            let cols = min(Self.maxCols, Int((geo.size.width - 24 + Self.gap) / pitch))
            let width = CGFloat(cols) * pitch - Self.gap, height = CGFloat(Self.rows) * pitch - Self.gap
            TimelineView(.animation(minimumInterval: 1 / 30, paused: reduceMotion)) { tl in
                Canvas { ctx, _ in
                    let t = reduceMotion ? 1e9 : tl.date.timeIntervalSinceReferenceDate
                    let frame = Self.frame(cols: cols, t: t, still: reduceMotion)
                    for y in 0..<Self.rows {
                        for x in 0..<cols {
                            let rect = CGRect(x: CGFloat(x) * pitch, y: CGFloat(y) * pitch, width: Self.dot, height: Self.dot)
                            ctx.fill(Path(ellipseIn: rect), with: .color(frame(x, y)))
                        }
                    }
                }
            }
            .frame(width: width, height: height)
            .frame(maxWidth: .infinity)
            .padding(.vertical, DS.Space.m)
            .sunk(radius: DS.Radius.large, fill: DS.Palette.track)
        }
        .frame(height: CGFloat(Self.rows) * (Self.dot + Self.gap) - Self.gap + 2 * DS.Space.m)
        .accessibilityLabel("Reading the folder")
    }

    static let maxCols = 7 * pitchTiles - 2

    /// What every dot shows at time `t`: a function of the cycle, the beam and the hop schedule.
    static func frame(cols: Int, t: TimeInterval, still: Bool) -> (Int, Int) -> Color {
        let nx = max(1, (cols + 2) / pitchTiles), ny = (rows + 2) / pitchTiles
        let ox = (cols - (nx * pitchTiles - 2)) / 2, oy = (rows - (ny * pitchTiles - 2)) / 2
        let scanTime = Double(cols + 1) * step, idleSteps = 6, idleStep = 1.0, rest = 1.2
        let period = scanTime + Double(idleSteps) * idleStep + rest
        let cycle = Int(t / period), local = t - Double(cycle) * period
        let beam = still ? cols + 1 : Int(local / step)
        // Each slot's file for this cycle: mostly bunnies, some pictures, one carrot at most, some empty.
        var sprites: [String?] = []
        var carrot = false
        for i in 0..<(nx * ny) {
            let r = ActivityDots.hash(cycle, i, 7)
            var name: String? = r < 0.12 ? nil : pool[Int(ActivityDots.hash(cycle, i, 11) * Double(pool.count)) % pool.count]
            if name != nil, !carrot, ActivityDots.hash(cycle, i, 13) < 0.08 { name = "carrot"; carrot = true }
            sprites.append(name)
        }
        // After the pass: one bunny hops for a moment at the start of each idle step.
        var hopper = -1
        if !still, local > scanTime, local < scanTime + Double(idleSteps) * idleStep {
            let k = Int((local - scanTime) / idleStep), into = (local - scanTime) - Double(k) * idleStep
            let candidates = sprites.indices.filter { hoppers.contains(sprites[$0] ?? "") }
            if into < 0.17, !candidates.isEmpty { hopper = candidates[Int(ActivityDots.hash(cycle, k, 17) * Double(candidates.count)) % candidates.count] }
        }
        let clearing = !still && local > period - rest
        return { x, y in
            if x == beam { return DS.Tint.accent }
            let tx = (x - ox), ty = (y - oy)
            guard tx >= 0, ty >= 0, tx % pitchTiles < tile, ty % pitchTiles < tile, tx / pitchTiles < nx, ty / pitchTiles < ny,
                  !clearing else { return DS.Palette.dotOff }
            let i = (ty / pitchTiles) * nx + tx / pitchTiles, c = tx % pitchTiles, r = ty % pitchTiles
            guard let name = sprites[i] else { return DS.Palette.dotOff }
            if x > beam {
                // Not read yet: only the slot's corners show.
                let corner = (c == 0 || c == tile - 1) && (r == 0 || r == tile - 1)
                return corner ? DS.Palette.dotFile : DS.Palette.dotOff
            }
            let row = r + (i == hopper ? 1 : 0)
            guard row < tile, let g = grid[name] else { return DS.Palette.dotOff }
            switch g[row][c] {
            case "#": return DS.Palette.dotLit
            case "o": return DS.Palette.blush
            case "*": return DS.Tint.accent
            case "g": return DS.Tint.stableDiffusion
            default: return DS.Palette.dotOff
            }
        }
    }

    /// The sprites as character grids, made once.
    static let grid: [String: [[Character]]] = sprite.mapValues { $0.map(Array.init) }

    static let pool = ["sit", "sit", "hop", "hop", "front", "front", "front", "wink", "flop", "flop", "sleep", "image", "image"]
    static let hoppers: Set<String> = ["sit", "front", "wink", "flop"]

    /// 12 x 12 sprites. '#' lit, 'o' blush, '*' accent (carrot), 'g' leaf, '.' off.
    /// The bunnies were drawn by Codex CLI on request; the picture and the carrot are ours.
    static let sprite: [String: [String]] = [
        "sit": [".....#..#...", "....##.##...", "....##.##...", "....##.##...", "....######..", "...########.", "...#####.##.", "...####o###.", "...#######..", ".##.#####...", "#########...", ".##.##.###.."],
        "hop": ["............", ".##..##.....", "..###.##....", "...###.##...", "....######..", "....#######.", ".##.####.###", "########o###", "..#########.", ".######..##.", "###.........", "............"],
        "front": ["....#..#....", "...##..##...", "...##..##...", "...##..##...", "...######...", "..########..", ".##########.", ".##.####.##.", ".#o######o#.", "..########..", "...######...", "...##..##..."],
        "wink": ["....#..#....", "...##..##...", "...##..##...", "...##..##...", "...######...", "..########..", ".##########.", ".##.###..##.", ".#o######o#.", "..########..", "...######...", "...##..##..."],
        "flop": ["....#.......", "...##.......", "...##..###..", "...##..#.##.", "...######.#.", "..########..", ".##########.", ".##.####.##.", ".#o######o#.", "..########..", "...######...", "...##..##..."],
        "sleep": ["........###.", ".........#..", "........###.", "............", "...####.....", ".###..####..", "..#########.", "##.#####..##", "########o###", "###########.", ".#########..", "............"],
        "image": ["############", "#..........#", "#.##.......#", "#.##.......#", "#..........#", "#......#...#", "#.....###..#", "#....#####.#", "#..#########", "#.##########", "############", "............"],
        "carrot": [".......g.g..", "........g...", "......gg.g..", ".......**...", "......***...", ".....***....", "....***.....", "...***......", "..***.......", ".**.........", "*...........", "............"],
    ]
}

/// The first scan of a library: what it is doing, the files found so far, the bunny field.
struct FirstScanView: View {
    let libraryName: String
    let found: Int
    @State private var shown = 0
    @State private var pending: Task<Void, Never>?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: DS.Space.l) {
            HStack(alignment: .lastTextBaseline) {
                VStack(alignment: .leading, spacing: DS.Space.xs) {
                    Text("New library · reading folders, nothing is written").dsText(.meta).foregroundStyle(.secondary)
                    Text("Scanning \(libraryName)").dsText(.title).lineLimit(1)
                }
                Spacer(minLength: DS.Space.l)
                HStack(alignment: .firstTextBaseline, spacing: DS.Space.s) {
                    Text(shown.formatted())
                        .dsText(.display, .number)
                        .contentTransition(.numericText(value: Double(shown)))
                        .animation(reduceMotion ? nil : DS.Motion.roll, value: shown)
                    Text(shown == 1 ? "image found" : "images found").dsText(.meta).foregroundStyle(.secondary)
                }
            }
            BunnyField()
            Text("Thumbnails appear here as soon as the first folder is read.").dsText(.meta).foregroundStyle(.secondary)
        }
        .padding(DS.Space.xl)
        .frame(maxWidth: 900)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear { shown = found }
        // The count follows the scan at most once a second.
        .onChange(of: found) { _, _ in
            guard pending == nil else { return }
            pending = Task { @MainActor in
                try? await Task.sleep(for: .seconds(1))
                shown = found
                pending = nil
            }
        }
    }
}
