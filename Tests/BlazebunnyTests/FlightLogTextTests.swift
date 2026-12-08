import Testing
import Foundation
@testable import Blazebunny
import BlazebunnyCore

struct FlightLogTextTests {
    let us = Locale(identifier: "en_US")
    let at = Date(timeIntervalSince1970: 1_800_000_000)

    func lap(read: Int = 0, thumbnails: Int = 0, checked: Int = 0, seconds: Double) -> ScanLap {
        ScanLap(read: read, thumbnails: thumbnails, checked: checked, seconds: seconds, at: at)
    }

    @Test func durations() {
        #expect(FlightLogText.duration(0.04, locale: us) == "0.0 s")
        #expect(FlightLogText.duration(1.84, locale: us) == "1.8 s")
        #expect(FlightLogText.duration(9.96, locale: us) == "10 s")
        #expect(FlightLogText.duration(42.4, locale: us) == "42 s")
        #expect(FlightLogText.duration(120, locale: us) == "2 min")
        #expect(FlightLogText.duration(125.2, locale: us) == "2 min 5 s")
    }

    @Test func aLapSaysWhatTheScanDid() {
        #expect(FlightLogText.lap(lap(read: 3012, thumbnails: 3012, checked: 3012, seconds: 1.8), locale: us) == "3,012 images in 1.8 s")
        #expect(FlightLogText.lap(lap(read: 1, thumbnails: 1, checked: 9, seconds: 0.2), locale: us) == "1 image in 0.2 s")
        #expect(FlightLogText.lap(lap(thumbnails: 412, checked: 3012, seconds: 0.9), locale: us) == "412 thumbnails in 0.9 s")
        #expect(FlightLogText.lap(lap(checked: 3012, seconds: 0.12), locale: us) == "3,012 files checked in 0.1 s")
    }

    @Test func theStatusBarSpeaksOnlyWhenSomethingWasRead() {
        #expect(FlightLogText.note(lap(checked: 3012, seconds: 0.1), record: false, locale: us) == nil)
        #expect(FlightLogText.note(lap(read: 3012, checked: 3012, seconds: 1.8), record: false, locale: us)
                == LapNote(text: "3,012 images in 1.8 s", record: false))
        #expect(FlightLogText.note(lap(read: 3012, checked: 3012, seconds: 1.8), record: true, locale: us)?.text
                == "3,012 images in 1.8 s · new record")
    }

    @Test func speeds() {
        #expect(FlightLogText.speed(1673.3, locale: us) == "1,673 a second")
        #expect(FlightLogText.speed(4.24, locale: us) == "4.2 a second")
    }

    @Test func spans() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        func date(_ y: Int, _ m: Int, _ d: Int) -> Date { calendar.date(from: DateComponents(year: y, month: m, day: d, hour: 9))! }
        #expect(FlightLogText.span(from: date(2019, 3, 2), to: date(2026, 12, 8), calendar: calendar) == "7 years, 9 months")
        #expect(FlightLogText.span(from: date(2025, 12, 8), to: date(2026, 12, 8), calendar: calendar) == "1 year")
        #expect(FlightLogText.span(from: date(2026, 9, 1), to: date(2026, 12, 8), calendar: calendar) == "3 months")
        #expect(FlightLogText.span(from: date(2026, 12, 1), to: date(2026, 12, 8), calendar: calendar) == "8 days")
        #expect(FlightLogText.span(from: date(2026, 12, 8), to: date(2026, 12, 8), calendar: calendar) == "one day")
    }

    @Test func daysPixelsAndDistances() {
        #expect(FlightLogText.day("2026-08-14", locale: us) == "Aug 14, 2026")
        #expect(FlightLogText.day("nonsense", locale: us) == "nonsense")
        #expect(FlightLogText.pixels(width: 2400, height: 1600, locale: us) == "2,400 × 1,600 · 3.8 MP")
        #expect(FlightLogText.pixels(width: 8192, height: 5464, locale: us) == "8,192 × 5,464 · 45 MP")
        // 0.25 mm a point: 3,000 points are 75 cm, not worth a line.
        #expect(FlightLogText.distance(points: 3_000, millimetresPerPoint: 0.25, locale: us) == nil)
        #expect(FlightLogText.distance(points: 16_800, millimetresPerPoint: 0.25, locale: us) == "4.2 m")
        #expect(FlightLogText.distance(points: 152_000, millimetresPerPoint: 0.25, locale: us) == "38 m")
        #expect(FlightLogText.distance(points: 4_800_000, millimetresPerPoint: 0.25, locale: us) == "1.2 km")
    }

    @Test func thePilotOnlySaysWhatTheNumbersSay() {
        var state = FlightLogState()
        #expect(FlightLogText.quip(state, total: 0, locale: us) == "Nothing in the hold yet.")
        #expect(FlightLogText.quip(state, total: 10, locale: us) == "Engines warm. Nothing logged yet.")
        state.check = lap(checked: 10, seconds: 0.1)
        #expect(FlightLogText.quip(state, total: 10, locale: us) == "Nothing new since the last flight. I checked.")
        state.last = lap(read: 3, checked: 3, seconds: 0.1)
        #expect(FlightLogText.quip(state, total: 3, locale: us) == "Short hop. Give me a real folder.")
        state.best = lap(read: 400, checked: 400, seconds: 1)
        #expect(FlightLogText.quip(state, total: 400, locale: us) == "400 a second. Didn't even lower the goggles.")
        state.best = lap(read: 3012, checked: 3012, seconds: 1.8)
        #expect(FlightLogText.quip(state, total: 3012, locale: us) == "1,673 images a second. Try to keep up.")
    }
}

@Suite("Flight log in the model", .serialized) @MainActor
struct FlightLogModelTests {
    @Test func aScanLandsInTheLogAndSelectingAnImageClosesIt() async throws {
        let helper = ModelTests()
        let folder = try helper.makeFolder(count: 6)
        defer { try? FileManager.default.removeItem(at: folder) }
        let model = LibraryModel()
        model.open(folder, ghost: true)
        defer { model.closeAllGhosts() }
        try await helper.wait("the scan") { model.scanFinished && model.grid.items.count == 6 && !model.isPartialPage }
        // The scan that read the folder says so in the status bar, and is the log's last flight.
        try await helper.wait("the lap") { model.lapNote != nil }
        #expect(model.flight.last?.read == 6)
        #expect(model.flight.last?.checked == 6)
        #expect(model.lapNote?.record == false)
        #expect(model.lapNote?.text.hasPrefix("6") == true)
        // Six images are too few for a speed record.
        #expect(model.flight.best == nil)

        // Opening the log reads the library's facts off the main thread.
        #expect(model.flight.facts == nil)
        model.flightLogShown = true
        try await helper.wait("the facts") { model.flight.facts != nil }
        #expect(model.flight.facts?.largestWidth == 40)
        #expect(model.flight.facts?.longestPromptWords == nil)

        // A second scan finds nothing new: no line in the status bar, a check in the log.
        model.rescan()
        try await helper.wait("the check") { model.flight.check != nil }
        #expect(model.lapNote == nil)
        #expect(model.flight.check?.checked == 6)
        #expect(model.flight.last?.read == 6)

        // Choosing an image turns the card back; closing the library forgets the log.
        model.selection = [model.grid.items[0].id]
        #expect(!model.flightLogShown)
        model.flightLogShown = true
        let ghost = try #require(model.ghosts.first)
        model.closeGhost(ghost)
        #expect(!model.flightLogShown)
        #expect(model.flight == FlightLogState())
    }
}
