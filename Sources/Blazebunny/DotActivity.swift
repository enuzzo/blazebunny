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

/// The first scan of a library, in place of the empty grid. File slots (20 x 20 dots) wait as faint
/// corners; a beam reads the folder column by column and reveals what each file is: the pilot bunny in
/// six poses, pictures, at most one carrot. After the pass a bunny leaps now and then while the flames
/// on the ears flicker, then the next folder is read.
struct BunnyField: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    static let dot: CGFloat = 3.5, gap: CGFloat = 1.5, tile = 20, pitchTiles = 22, rows = 42
    static let step = 0.03

    /// What a dot shows. The field draws each ink as one path, and the unlit dots once, underneath.
    enum Ink: Int, CaseIterable { case off, file, lit, body, accent, accentHi, smoke, leaf }

    var body: some View {
        GeometryReader { geo in
            let pitch = Self.dot + Self.gap
            let cols = min(Self.maxCols, Int((geo.size.width - 24 + Self.gap) / pitch))
            let width = CGFloat(cols) * pitch - Self.gap, height = CGFloat(Self.rows) * pitch - Self.gap
            ZStack {
                // The unlit dots never change: drawn once, not every frame.
                Canvas { ctx, _ in ctx.fill(Self.dots(cols: cols) { _, _ in true }, with: .color(DS.Palette.dotOff)) }
                TimelineView(.animation(minimumInterval: 1 / 30, paused: reduceMotion)) { tl in
                    Canvas { ctx, _ in
                        let t = reduceMotion ? 1e9 : tl.date.timeIntervalSinceReferenceDate
                        let frame = Self.frame(cols: cols, t: t, still: reduceMotion)
                        var paths = [Path](repeating: Path(), count: Ink.allCases.count)
                        for y in 0..<Self.rows {
                            for x in 0..<cols {
                                let ink = frame(x, y)
                                guard ink != .off else { continue }
                                paths[ink.rawValue].addEllipse(in: Self.rect(x, y))
                            }
                        }
                        for ink in Ink.allCases where ink != .off { ctx.fill(paths[ink.rawValue], with: .color(Self.color(ink))) }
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

    static func rect(_ x: Int, _ y: Int) -> CGRect {
        let pitch = dot + gap
        return CGRect(x: CGFloat(x) * pitch, y: CGFloat(y) * pitch, width: dot, height: dot)
    }

    static func dots(cols: Int, where keep: (Int, Int) -> Bool) -> Path {
        var path = Path()
        for y in 0..<rows { for x in 0..<cols where keep(x, y) { path.addEllipse(in: rect(x, y)) } }
        return path
    }

    static func color(_ ink: Ink) -> Color {
        switch ink {
        case .off: return DS.Palette.dotOff
        case .file: return DS.Palette.dotFile
        case .lit: return DS.Palette.dotLit
        case .body: return DS.Palette.dotBody
        case .accent: return DS.Tint.accent
        case .accentHi: return DS.Tint.accentHi
        case .smoke: return DS.Palette.dotSmoke
        case .leaf: return DS.Tint.stableDiffusion
        }
    }

    /// What every dot shows at time `t`: a function of the cycle, the beam and the hop schedule.
    static func frame(cols: Int, t: TimeInterval, still: Bool) -> (Int, Int) -> Ink {
        let nx = max(1, (cols + 2) / pitchTiles), ny = (rows + 2) / pitchTiles
        let ox = (cols - (nx * pitchTiles - 2)) / 2, oy = (rows - (ny * pitchTiles - 2)) / 2
        let scanTime = Double(cols + 1) * step, idleSteps = 6, idleStep = 1.0, rest = 1.2
        let period = scanTime + Double(idleSteps) * idleStep + rest
        let cycle = Int(t / period), local = t - Double(cycle) * period
        let beam = still ? cols + 1 : Int(local / step)
        // Flames flicker in steps of 0.12 s while the field moves; still, they stay as drawn.
        let flicker = still ? -1 : Int(t / 0.12)
        // Each slot's file for this cycle: mostly bunnies, some pictures, one carrot at most, some empty.
        var sprites: [String?] = []
        var carrot = false
        for i in 0..<(nx * ny) {
            let r = ActivityDots.hash(cycle, i, 7)
            var name: String? = r < 0.12 ? nil : pool[Int(ActivityDots.hash(cycle, i, 11) * Double(pool.count)) % pool.count]
            if name != nil, !carrot, ActivityDots.hash(cycle, i, 13) < 0.08 { name = "carrot"; carrot = true }
            sprites.append(name)
        }
        // After the pass: a bunny that sits or is ready to race leaps for a moment at the start of each idle step.
        var hopper = -1
        if !still, local > scanTime, local < scanTime + Double(idleSteps) * idleStep {
            let k = Int((local - scanTime) / idleStep), into = (local - scanTime) - Double(k) * idleStep
            let candidates = sprites.indices.filter { hoppers.contains(sprites[$0] ?? "") }
            if into < 0.22, !candidates.isEmpty { hopper = candidates[Int(ActivityDots.hash(cycle, k, 17) * Double(candidates.count)) % candidates.count] }
        }
        let clearing = !still && local > period - rest
        return { x, y in
            if x == beam { return .accent }
            let tx = (x - ox), ty = (y - oy)
            guard tx >= 0, ty >= 0, tx % pitchTiles < tile, ty % pitchTiles < tile, tx / pitchTiles < nx, ty / pitchTiles < ny,
                  !clearing else { return .off }
            let i = (ty / pitchTiles) * nx + tx / pitchTiles, c = tx % pitchTiles, r = ty % pitchTiles
            guard let name = sprites[i] else { return .off }
            if x > beam {
                // Not read yet: only the slot's corners show.
                let corner = (c == 0 || c == tile - 1) && (r == 0 || r == tile - 1)
                return corner ? .file : .off
            }
            // The hopper takes off: for a moment it is drawn in the hop pose.
            guard let g = grid[i == hopper ? "hop" : name] else { return .off }
            switch g[r][c] {
            case "#": return .lit
            case "d": return .body
            case "*", "+":
                // A flame dot swaps its two Embers now and then; drawn light dots stay the light ones more often.
                let light = g[r][c] == "+"
                guard flicker >= 0, ActivityDots.hash(flicker, x, y) < 0.3 else { return light ? .accentHi : .accent }
                return light ? .accent : .accentHi
            case "~": return .smoke
            case "g": return .leaf
            default: return .off
            }
        }
    }

    /// The sprites as character grids, made once.
    static let grid: [String: [[Character]]] = sprite.mapValues { $0.map(Array.init) }

    static let pool = ["sit", "sit", "hop", "hop", "front", "front", "front", "ready", "ready", "cross", "cross", "sleep", "image", "image"]
    static let hoppers: Set<String> = ["sit", "ready"]

    /// 20 x 20 sprites: '#' ivory (outline and features), 'd' graphite body, '*' Ember, '+' light Ember,
    /// '~' smoke, 'g' leaf, '.' off. The pilot's six poses were drawn by hand, dot by dot, after the dark-faced
    /// pixel sheet Codex made (`docs/design/bunny-sprites/2026-12-08/b-pixel24-dark.png`); the picture and the
    /// carrot are ours.
    static let sprite: [String: [String]] = [
        "front": [
            ".....+........+.....",
            "....+*+......+*+....",
            "....****....****....",
            "....#**#....#**#....",
            "....#dd#....#dd#....",
            "....#dd#....#dd#....",
            "...##dd######dd##...",
            "..#dd##dddddd##dd#..",
            "..###**######**###..",
            ".#dd#**#dddd#**#dd#.",
            ".#ddd##dddddd##ddd#.",
            ".#dddddddddddddddd#.",
            ".#dd##dddddddd##dd#.",
            ".#ddd##dddddd##ddd#.",
            ".#ddddddd##ddddddd#.",
            "..#ddd#ddddd##ddd#..",
            "...#ddd######ddd#...",
            "....##ddd##ddd##....",
            "...#dd#dddddd#dd#...",
            "...##############...",
        ],
        "sit": [
            ".......+....+.......",
            "......+*+..+*+......",
            "......****.****.....",
            "......#**#.#**#.....",
            "......#dd#.#dd#.....",
            "......#dd#.#dd#.....",
            ".....##dd###dd##....",
            "....#ddddd####dd#...",
            "...########**#ddd#..",
            "..#ddddddd####dddd#.",
            "..#ddddddddddd##dd#.",
            "..#dddddddddddd##d##",
            "..#dddddddddddddddd#",
            "..#dddddddddd####d#.",
            "...#dddddddddd##d#..",
            "..##ddddddddddd##...",
            "##.#dddddddddd#.....",
            "#d##dddddd#dddd#....",
            ".##ddddddd#dd#d#....",
            "..##############....",
        ],
        "hop": [
            "....................",
            "..+..+**+...........",
            "+...+****##.........",
            "..+.****dd##........",
            ".....**#dddd##......",
            ".......##ddddd####..",
            ".........#dd#**#dd#.",
            "........#ddd####ddd#",
            ".......#ddddddd##dd#",
            "..##..#ddddddddd##d#",
            ".#dd##ddddddddd####.",
            ".#ddddddddddddd##d#.",
            "..#dddddddddddd###..",
            "..#ddddd#dddddddd###",
            ".#dddd#.##########..",
            "#dddd#..............",
            "#ddd#...............",
            ".##.................",
            "....................",
            "....................",
        ],
        "ready": [
            ".....+........+.....",
            "....+*+......+*+....",
            "....****....****....",
            "....#**#....#**#....",
            "....#dd#....#dd#....",
            "....#dd#....#dd#....",
            "....#dd#....#dd#....",
            "...##dd######dd##...",
            "..#dddddddddddddd#..",
            ".#dddddddddddddddd#.",
            ".#ddd##dddddd##ddd#.",
            ".####**######**####.",
            ".#dd#**#dddd#**#dd#.",
            ".#ddd##dddddd##ddd#.",
            ".#ddddddd##ddddddd#.",
            "..#ddd#ddddd##ddd#..",
            "...#ddd######ddd#...",
            ".#dd##ddd##ddd##dd#.",
            "#dd#dddddddddddd#dd#",
            "####################",
        ],
        "cross": [
            ".....+..............",
            "....+*+.............",
            "....****............",
            "....#**#....###.....",
            "....#dd#...#ddd##...",
            "....#dd#...#ddddd#..",
            "...##dd######dd#d#..",
            "..#dd##dddddd##d#*#.",
            "..###**######**##+*+",
            ".#dd#**#dddd#**#dd#.",
            ".#ddd##dddddd##ddd#.",
            ".#dd###dddddd###dd#.",
            ".#dddddddddddddddd#.",
            ".#ddddddd##ddddddd#.",
            "..#dddd####dddddd#..",
            "...#dddd##dddddd#...",
            "..#dd##########dd#..",
            "..#d#dddd##dddd#d#..",
            "..#d############d#..",
            "..################..",
        ],
        "sleep": [
            "............~..~....",
            "...........~..~.....",
            "............~..~....",
            "...........~..~.....",
            "....................",
            ".......##########...",
            ".....##dddddddddd#..",
            "....#d##########dd#.",
            "...#ddddddddddddddd#",
            "..#d##d##dddddddddd#",
            ".###**#**###ddddddd#",
            ".#dd##d##ddddddddd#.",
            ".#dddddddddddddddd#.",
            "#dd##d##dddddddddd#.",
            "#dddd##ddddddddddd#.",
            ".#dd#dd#ddddddddddd#",
            ".##dddd#dddddddddd#.",
            "...###########dddd#.",
            "..............####..",
            "....................",
        ],
        "image": [
            "....................",
            "....................",
            ".##################.",
            ".#................#.",
            ".#..++............#.",
            ".#.+**+...........#.",
            ".#..++............#.",
            ".#................#.",
            ".#...........#....#.",
            ".#..........###...#.",
            ".#.........#####..#.",
            ".#.....#..#######.#.",
            ".#....###.#######.#.",
            ".#...##############.",
            ".#..###############.",
            ".##################.",
            "....................",
            "....................",
            "....................",
            "....................",
        ],
        "carrot": [
            "....................",
            ".............g.g....",
            "..............g.....",
            "............gg.g....",
            ".............g......",
            "...........*+*......",
            "..........****......",
            ".........*+**.......",
            "........****........",
            ".......**+*.........",
            "......****..........",
            ".....*+**...........",
            "....****............",
            "...***..............",
            "...**...............",
            "..*.................",
            "....................",
            "....................",
            "....................",
            "....................",
        ],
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
