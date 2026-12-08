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
    /// True once the summary has been on screen for a moment: charts that appear after that (the
    /// gauge of a folder, the bars of a view with two sources) are drawn at rest.
    @State private var settled = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: DS.Space.l) {
                hero
                // The gauge is for the one ratio every library has: how much of it this view is.
                // The whole library has nothing to compare itself with, so it shows no gauge.
                if let share {
                    block("Share of the library", note: nil) { shareGauge(share) }
                }
                if months.count > 1 {
                    block("Images per month", note: monthsNote) {
                        LineAreaChart(values: months.map(\.count), labels: months.map { Self.monthLabel($0.month) })
                    }
                }
                // A table of one row says nothing a line of the details does not say.
                if s.sources.count > 1 {
                    block("Sources", note: nil) {
                        ShareBars(rows: s.sources.prefix(6).map { .init(id: $0.value, name: sourceTitle($0.value), count: $0.count, dot: sourceDot($0.value)) })
                    }
                }
                if s.kinds.count > 1 {
                    block("Types", note: nil) {
                        ShareBars(rows: s.kinds.prefix(6).map { .init(id: $0.value, name: $0.value.uppercased(), count: $0.count) })
                    }
                }
                // Prompts are something only some libraries have: one thin bar, and nothing at all
                // for a library of photos.
                if s.withPrompt > 0, s.total > 0 {
                    let ratio = Double(s.withPrompt) / Double(s.total)
                    block("With a prompt", note: "\(s.withPrompt.formatted()) · \(GaugeChart.percentText(ratio))%") {
                        ThinBar(fraction: ratio)
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("With a prompt: \(s.withPrompt.formatted()) of \(s.total.formatted()) images")
                }
                // The details are a block like the others: the same rule and the same air above.
                details
                    .padding(.top, DS.Space.l)
                    .overlay(alignment: .top) { Rectangle().fill(DS.Palette.rowRule).frame(height: 1) }
            }
            .padding(DS.Space.l)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .environment(\.chartsDrawIn, !settled)
        .task {
            try? await Task.sleep(for: .seconds(1.5))
            if !Task.isCancelled { settled = true }
        }
    }

    /// How much of the library the view holds (0...1), when the view is a part of it: a folder, a
    /// built-in view, a saved search, filters or a search. Both numbers are already in the model.
    private var share: Double? {
        let whole = model.counts.total
        let scoped = !isWholeLibrary || !model.query.filter.isEmpty || !model.query.text.isEmpty || model.query.folder != nil
        guard scoped, whole > 0, s.total > 0, s.total < whole else { return nil }
        return Double(s.total) / Double(whole)
    }

    private func shareGauge(_ share: Double) -> some View {
        HStack(alignment: .bottom, spacing: DS.Space.l) {
            GaugeChart(value: share, text: GaugeChart.percentText(share))
            VStack(alignment: .leading, spacing: DS.Space.xs) {
                RichText("\(s.total.formatted()) of \(model.counts.total.formatted())", .label)
                Text("images in \(model.currentLibrary?.name ?? "the library")")
                    .dsText(.meta).foregroundStyle(.secondary)
                    .lineLimit(2)
            }
            .padding(.bottom, DS.Space.hairGap)
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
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
        default: return DS.Palette.barNeutral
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
                // The total rolls its digits when it changes (a scan, a filter).
                RollingNumber(text: s.total.formatted(), role: .display, separatorKern: -0.3 * DS.TextStyle.display.size)
                Text(s.total == 1 ? "image" : "images")
                    .dsText(.body)
                    .foregroundStyle(.secondary)
            }
        }
    }

    var details: some View {
        InfoTable(title: "Details") {
            // Nothing in the view: no "Zero KB".
            if s.total > 0 {
                InfoRow(label: "Size") { Text(ByteCountFormatter.string(fromByteCount: s.totalBytes, countStyle: .file)).dsText(.label, .number) }
            }
            if let range = dateRange { InfoRow(label: "Dates") { Text(range).dsText(.label, .number) } }
            // One type or one source is a fact, not a chart. "Unknown" alone is not worth a line.
            if s.kinds.count == 1, let kind = s.kinds.first { InfoRow(label: "Type") { Text(kind.value.uppercased()) } }
            if s.sources.count == 1, let source = s.sources.first, ItemSource(rawValue: source.value) != .unknown {
                InfoRow(label: "Source") { Text(sourceTitle(source.value)) }
            }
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
