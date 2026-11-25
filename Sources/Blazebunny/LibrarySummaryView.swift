import SwiftUI
import BlazebunnyCore

/// The inspector when no image is selected: what the current library, view or
/// saved search holds. Follows the active filters, so it always matches the grid.
struct LibrarySummaryView: View {
    let model: LibraryModel

    private var s: LibrarySummary { model.summary }
    private var isWholeLibrary: Bool {
        if case .library = model.sidebarSelection { return true }
        return false
    }
    private var folderPath: String? { model.currentLibrary?.path }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: DS.Space.l) {
                hero
                if s.total > 0 {
                    block("With a prompt", note: "of \(s.total.formatted())") {
                        GaugeChart(value: Double(s.withPrompt) / Double(max(1, s.total)),
                                   caption: "\(s.withPrompt.formatted()) of \(s.total.formatted()) images")
                    }
                }
                if months.count > 1 {
                    block("Added per month", note: monthsNote) {
                        LineAreaChart(values: months.map(\.count), labels: months.map { Self.monthLabel($0.month) })
                    }
                }
                if !s.sources.isEmpty {
                    block("Sources", note: nil) {
                        ShareBars(rows: s.sources.prefix(6).map { .init(id: $0.value, name: sourceTitle($0.value), count: $0.count, dot: sourceDot($0.value)) })
                    }
                }
                if !s.kinds.isEmpty {
                    block("Types", note: nil) {
                        ShareBars(rows: s.kinds.prefix(6).map { .init(id: $0.value, name: $0.value.uppercased(), count: $0.count) })
                    }
                }
                details
            }
            .padding(DS.Space.l)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    /// The last twelve months that have images.
    private var months: [MonthCount] { Array(model.summaryMonths.suffix(12)) }
    private var monthsNote: String? {
        guard let a = months.first, let b = months.last else { return nil }
        return a.month.prefix(4) == b.month.prefix(4) ? String(a.month.prefix(4)) : "\(a.month.prefix(4))–\(b.month.prefix(4))"
    }

    /// "2025-03" → "Mar".
    static func monthLabel(_ key: String) -> String {
        let parts = key.split(separator: "-")
        guard parts.count == 2, let m = Int(parts[1]), (1...12).contains(m) else { return key }
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = .current
        return calendar.shortMonthSymbols[m - 1]
    }

    /// A titled block of the summary, set apart from the one above by a hairline.
    func block(_ title: String, note: String?, @ViewBuilder _ content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: DS.Space.m) {
            HStack(alignment: .firstTextBaseline) {
                Text(title).dsText(.headline)
                Spacer()
                if let note { Text(note.uppercased()).dsText(.caption, .number).foregroundStyle(.secondary) }
            }
            content()
        }
        .padding(.top, DS.Space.l)
        .overlay(alignment: .top) { Rectangle().fill(DS.Palette.rowRule).frame(height: 1) }
    }

    func sourceDot(_ raw: String) -> Color {
        switch ItemSource(rawValue: raw) {
        case .midjourney: return DS.Tint.midjourney
        case .stableDiffusion: return DS.Tint.stableDiffusion
        case .camera: return DS.Tint.camera
        default: return Color(white: 0.4)
        }
    }

    var hero: some View {
        VStack(alignment: .leading, spacing: DS.Space.xs) {
            if model.currentIsGhost {
                GhostBadge().padding(.bottom, DS.Space.s)
            }
            Text(model.viewTitle)
                .dsText(.label)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            // Number and unit read as one phrase on one baseline. The mono's separator takes a
            // whole character cell, so it is pulled in to keep "23.193" from reading as "23 . 193".
            HStack(alignment: .firstTextBaseline, spacing: DS.Space.s) {
                Text(Self.tightened(s.total.formatted(), kern: -0.3 * DS.TextStyle.display.size))
                    .dsText(.display, .number)
                    // The total rolls its digits when it changes (a scan, a filter).
                    .contentTransition(.numericText(value: Double(s.total)))
                    .animation(DS.Motion.roll, value: s.total)
                Text(s.total == 1 ? "image" : "images")
                    .dsText(.body)
                    .foregroundStyle(.secondary)
            }
        }
    }

    /// A number with its group separators pulled in. The mono gives a separator a whole
    /// character cell; the squeeze is split before and after it so the dot stays centred
    /// in the narrower gap instead of touching the next digit.
    static func tightened(_ number: String, kern: CGFloat) -> AttributedString {
        let chars = Array(number)
        var out = AttributedString()
        for (i, ch) in chars.enumerated() {
            var piece = AttributedString(String(ch))
            let nextIsSeparator = i + 1 < chars.count && !chars[i + 1].isNumber
            if !ch.isNumber || nextIsSeparator { piece.kern = kern / 2 }
            out += piece
        }
        return out
    }

    var details: some View {
        InfoTable(title: "Details") {
            InfoRow(label: "Size") { Text(ByteCountFormatter.string(fromByteCount: s.totalBytes, countStyle: .file)).dsText(.label, .number) }
            if let range = dateRange { InfoRow(label: "Dates") { Text(range).dsText(.label, .number) } }
            InfoRow(label: "With prompt") { Text(s.withPrompt.formatted()).dsText(.label, .number) }
            if model.currentIsGhost {
                InfoRow(label: "Ghost") { Text("Temporary index").foregroundStyle(DS.Tint.ghost).help(GhostText.explanation) }
            }
            if isWholeLibrary, !model.currentIsGhost, let created = model.libraryCreatedAt {
                InfoRow(label: "Added") { Text(created.formatted(date: .abbreviated, time: .omitted)).dsText(.label, .number) }
            }
            if isWholeLibrary, let path = folderPath {
                InfoRow(label: "Folder") {
                    Text(path).lineLimit(1).truncationMode(.head).help(path)
                }
            }
        }
    }

    var dateRange: String? {
        guard let a = s.oldest, let b = s.newest else { return nil }
        let f = Date.FormatStyle().month(.abbreviated).year()
        let from = a.formatted(f), to = b.formatted(f)
        return from == to ? from : "\(from) – \(to)"
    }

    func sourceTitle(_ raw: String) -> String {
        ItemSource(rawValue: raw)?.title ?? raw.capitalized
    }
}
