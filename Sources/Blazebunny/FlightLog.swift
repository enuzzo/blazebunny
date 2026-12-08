import AppKit
import BlazebunnyCore
import ImageIO

// The flight log: the pilot's own account of what the app did and what the library holds. It is the
// back of the inspector card (`FlightLogView`); the status bar says a scan's time for a few seconds
// when it lands (`LapNote`). Everything here is the part that is not UI: state and wording.

/// What the flight log shows.
struct FlightLogState: Equatable {
    /// The last scan that read something, and the fastest one. Kept with the library's index.
    var last: ScanLap?
    var best: ScanLap?
    /// The latest scan of this session when it found nothing new.
    var check: ScanLap?
    /// nil until read (off the main thread, when the log is opened).
    var facts: FlightFacts?
}

/// The status bar's line when a scan that read something has just ended.
struct LapNote: Equatable {
    var text: String
    var record: Bool
}

/// The log's wording. Plain functions of their arguments, so they can be tested.
enum FlightLogText {
    /// "0.4 s", "1.8 s", "42 s", "2 min 5 s".
    static func duration(_ seconds: Double, locale: Locale = .current) -> String {
        if seconds < 9.95 { return seconds.formatted(.number.precision(.fractionLength(1)).locale(locale)) + " s" }
        let whole = Int(seconds.rounded())
        if whole < 60 { return "\(whole) s" }
        return whole % 60 == 0 ? "\(whole / 60) min" : "\(whole / 60) min \(whole % 60) s"
    }

    static func count(_ n: Int, locale: Locale = .current) -> String { n.formatted(.number.locale(locale)) }

    /// "1,673 a second"; one decimal under ten.
    static func speed(_ perSecond: Double, locale: Locale = .current) -> String {
        let number = perSecond < 9.95
            ? perSecond.formatted(.number.precision(.fractionLength(1)).locale(locale))
            : count(Int(perSecond.rounded()), locale: locale)
        return number + " a second"
    }

    /// What a scan did, in its own words: what it read, or the thumbnails it made, or what it checked.
    static func lap(_ lap: ScanLap, locale: Locale = .current) -> String {
        let time = duration(lap.seconds, locale: locale)
        if lap.read > 0 { return "\(count(lap.read, locale: locale)) \(lap.read == 1 ? "image" : "images") in \(time)" }
        if lap.thumbnails > 0 { return "\(count(lap.thumbnails, locale: locale)) \(lap.thumbnails == 1 ? "thumbnail" : "thumbnails") in \(time)" }
        return "\(count(lap.checked, locale: locale)) \(lap.checked == 1 ? "file" : "files") checked in \(time)"
    }

    /// The status bar's line for a scan that just ended; nil when it found nothing new ("Up to date"
    /// says that already).
    static func note(_ lap: ScanLap, record: Bool, locale: Locale = .current) -> LapNote? {
        guard lap.didWork else { return nil }
        return LapNote(text: self.lap(lap, locale: locale) + (record ? " · new record" : ""), record: record)
    }

    /// From the first image to the last: "7 years, 9 months", "3 months", "12 days", "one day".
    static func span(from oldest: Date, to newest: Date, calendar: Calendar = .current) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: calendar.startOfDay(for: oldest), to: calendar.startOfDay(for: newest))
        let y = c.year ?? 0, m = c.month ?? 0, d = c.day ?? 0
        func unit(_ n: Int, _ name: String) -> String { "\(n) \(name)\(n == 1 ? "" : "s")" }
        if y > 0 { return m > 0 ? "\(unit(y, "year")), \(unit(m, "month"))" : unit(y, "year") }
        if m > 0 { return unit(m, "month") }
        return d > 0 ? unit(d + 1, "day") : "one day"
    }

    /// "2026-08-14" → "14 Aug 2026" (the locale's order).
    static func day(_ key: String, locale: Locale = .current) -> String {
        let parts = key.split(separator: "-").compactMap { Int($0) }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        guard parts.count == 3, let date = calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2])) else { return key }
        var style = Date.FormatStyle(date: .abbreviated, time: .omitted, locale: locale)
        style.timeZone = .gmt
        return date.formatted(style)
    }

    /// "2,400 × 1,600 · 3.8 MP".
    static func pixels(width: Int, height: Int, locale: Locale = .current) -> String {
        let mp = Double(width) * Double(height) / 1e6
        let digits = mp < 9.95 ? 1 : 0
        return "\(count(width, locale: locale)) × \(count(height, locale: locale)) · "
            + mp.formatted(.number.precision(.fractionLength(digits)).locale(locale)) + " MP"
    }

    /// How far the grid was scrolled, as a length on the screen: "4.2 m", "38 m", "1.2 km". nil
    /// under a metre: not worth a line yet.
    static func distance(points: Double, millimetresPerPoint: Double, locale: Locale = .current) -> String? {
        let metres = points * millimetresPerPoint / 1000
        guard metres >= 1 else { return nil }
        if metres < 9.95 { return metres.formatted(.number.precision(.fractionLength(1)).locale(locale)) + " m" }
        if metres < 999.5 { return "\(Int(metres.rounded())) m" }
        return (metres / 1000).formatted(.number.precision(.fractionLength(1)).locale(locale)) + " km"
    }

    /// When a scan ended: the time for today, the date otherwise.
    static func when(_ date: Date, now: Date = Date(), calendar: Calendar = .current, locale: Locale = .current) -> String {
        if calendar.isDate(date, inSameDayAs: now) {
            return "today, " + date.formatted(Date.FormatStyle(date: .omitted, time: .shortened, locale: locale, calendar: calendar, timeZone: calendar.timeZone))
        }
        return date.formatted(Date.FormatStyle(date: .abbreviated, time: .omitted, locale: locale, calendar: calendar, timeZone: calendar.timeZone))
    }

    /// The pilot's one line under the title. It only ever says what the numbers say.
    static func quip(_ state: FlightLogState, total: Int, locale: Locale = .current) -> String {
        if let best = state.best, best.perSecond >= 1000 {
            return "\(count(Int(best.perSecond.rounded()), locale: locale)) images a second. Try to keep up."
        }
        if let best = state.best {
            return "\(speed(best.perSecond, locale: locale)). Didn't even lower the goggles."
        }
        if let last = state.last, last.didWork { return "Short hop. Give me a real folder." }
        if total == 0 { return "Nothing in the hold yet." }
        if state.check != nil { return "Nothing new since the last flight. I checked." }
        return "Engines warm. Nothing logged yet."
    }
}

/// Screen points to a length on the desk.
enum Odometer {
    /// About 110 points to the inch, when the display does not say how wide it is.
    static let fallback = 25.4 / 110

    @MainActor static func millimetresPerPoint(_ screen: NSScreen? = NSApp.mainWindow?.screen ?? NSScreen.main) -> Double {
        guard let screen, let id = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID else { return fallback }
        let width = Double(CGDisplayScreenSize(id).width)
        guard width > 0, screen.frame.width > 0 else { return fallback }
        return width / Double(screen.frame.width)
    }
}

/// The pilot's portrait for the flight log: a 720 px crop of the app icon's master, bundled by
/// `scripts/build-app.sh`. Decoded once, off the main thread; nil when run as a bare executable.
enum PilotArt {
    private static let decoded = Task.detached(priority: .userInitiated) { () -> CGImage? in
        guard let url = Bundle.main.url(forResource: "PilotLog", withExtension: "jpg"),
              let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(source, 0, [kCGImageSourceShouldCacheImmediately: true] as CFDictionary)
    }

    static func image() async -> CGImage? { await decoded.value }
}
