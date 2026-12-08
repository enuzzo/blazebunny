import SwiftUI
import BlazebunnyCore

/// The flight log: the back of the inspector card. The pilot's portrait, then what the last scan
/// did, the library's records and how far the grid was scrolled. Found by clicking the status bar's
/// "Up to date" (or ⌥⌘L); it goes away the same way, with Done, or as soon as an image is selected.
/// Nothing here is read until it is opened, and nothing is read on the main thread.
struct FlightLogView: View {
    let model: LibraryModel

    private var state: FlightLogState { model.flight }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: DS.Space.l) {
                PilotPortrait()
                header
                flights
                if let facts = state.facts, model.counts.total > 0 { cargo(facts) }
                SessionRows(model: model)
            }
            .padding(DS.Space.l)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .environment(\.chartsDrawIn, true)
    }

    private var header: some View {
        HStack(alignment: .top, spacing: DS.Space.m) {
            VStack(alignment: .leading, spacing: DS.Space.xs) {
                SectionTitle("Flight log")
                Text(model.currentLibraryName).dsText(.title).lineLimit(1).truncationMode(.middle)
                Text(FlightLogText.quip(state, total: model.counts.total))
                    .dsText(.label).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            Button("Done") { model.flightLogShown = false }
                .buttonStyle(.key)
                .help("Back to the inspector (⌥⌘L)")
        }
    }

    @ViewBuilder private var flights: some View {
        InfoTable(title: "Flights") {
            if let last = state.last {
                InfoRow(label: "Last flight") { RichText(FlightLogText.lap(last), .label) }
                if last.read > 0 {
                    InfoRow(label: "") {
                        RichText("\(FlightLogText.speed(last.perSecond)) · \(FlightLogText.when(last.at))", .label)
                            .foregroundStyle(.secondary)
                    }
                }
            } else if state.check == nil {
                InfoRow(label: "Last flight") { Text("None yet. ⌘R scans the folder.").foregroundStyle(.secondary) }
            }
            if let check = state.check {
                InfoRow(label: "Last check") { RichText(FlightLogText.lap(check) + ", nothing new", .label) }
            }
            if let best = state.best {
                if best == state.last {
                    // The record is the flight just named: no need to say its numbers twice.
                    InfoRow(label: "Top speed") { Text("That one.") }
                } else {
                    InfoRow(label: "Top speed") {
                        RichText("\(FlightLogText.speed(best.perSecond)) · \(FlightLogText.when(best.at))", .label)
                    }
                    // The last flight against the record: one thin bar.
                    if let last = state.last, last.countsForRecord, best.perSecond > 0 {
                        let share = min(1, last.perSecond / best.perSecond)
                        ThinBar(fraction: share)
                            .padding(.top, DS.Space.s)
                            .help("The last flight reached \(GaugeChart.percentText(share))% of the top speed")
                            .accessibilityLabel("The last flight reached \(GaugeChart.percentText(share))% of the top speed")
                    }
                }
            }
        }
    }

    private func cargo(_ f: FlightFacts) -> some View {
        InfoTable(title: "Cargo") {
            if let a = f.oldest, let b = f.newest {
                InfoRow(label: "First to last") { RichText(FlightLogText.span(from: a, to: b), .label) }
            }
            if let day = f.busiestDay, f.activeDays > 1 {
                InfoRow(label: "Busiest day") {
                    RichText("\(FlightLogText.day(day.day)) · \(FlightLogText.count(day.count)) \(day.count == 1 ? "image" : "images")", .label)
                }
            }
            if let w = f.largestWidth, let h = f.largestHeight {
                InfoRow(label: "Biggest image") { RichText(FlightLogText.pixels(width: w, height: h), .label) }
            }
            if let words = f.longestPromptWords, words > 0 {
                InfoRow(label: "Wordiest") { RichText("a prompt of \(FlightLogText.count(words)) \(words == 1 ? "word" : "words")", .label) }
            }
        }
    }
}

/// How far the grid was scrolled since the app was opened, as a length on this display. Its own
/// small view: it looks again once a second while the log is open, and nothing else is redrawn.
private struct SessionRows: View {
    let model: LibraryModel

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { _ in
            if let text = FlightLogText.distance(points: model.scrolledPoints, millimetresPerPoint: Odometer.millimetresPerPoint()) {
                InfoTable(title: "This session") {
                    InfoRow(label: "Scrolled") { RichText("\(text) of thumbnails", .label) }
                        .help("How far the grid has travelled under your fingers on this display since the app was opened")
                }
            }
        }
    }
}

/// The pilot, framed: the one picture of the log. It settles into its frame once, when the log opens.
private struct PilotPortrait: View {
    @State private var image: CGImage?
    @State private var settled = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Color.clear
            .aspectRatio(DS.Size.portraitAspect, contentMode: .fit)
            .overlay {
                if let image {
                    Image(decorative: image, scale: 2)
                        .resizable()
                        .scaledToFill()
                        .scaleEffect(settled || reduceMotion ? 1 : 1.06)
                        .animation(reduceMotion ? nil : DS.Motion.gauge, value: settled)
                        .onAppear { settled = true }
                } else {
                    // A bare executable has no bundle to take the portrait from.
                    Image(systemName: "hare").dsIcon(DS.Size.iconTitle * 2).foregroundStyle(.secondary)
                }
            }
            .framed()
            .task { image = await PilotArt.image() }
            .accessibilityLabel("The Blazebunny pilot")
    }
}

/// A card with two faces that turns over on its vertical axis: the front until it is edge-on, the
/// back from there. `angle` is 0 (front) or 180 (back) and is what gets animated. The turn is drawn
/// flat (the card narrows to its edge and widens again, no perspective): one affine transform of a
/// layer, which Core Animation composites and the bench's pictures can show.
struct FlipCard<Front: View, Back: View>: View, Animatable {
    var angle: Double
    let front: Front
    let back: Back

    init(flipped: Bool, @ViewBuilder front: () -> Front, @ViewBuilder back: () -> Back) {
        angle = flipped ? 180 : 0
        self.front = front()
        self.back = back()
    }

    nonisolated var animatableData: Double {
        get { angle }
        set { angle = newValue }
    }

    var body: some View {
        ZStack {
            if angle < 90 { front } else { back }
        }
        .scaleEffect(x: max(0.001, abs(cos(angle * .pi / 180))), y: 1)
    }
}
