import Foundation

/// One finished scan, as the flight log keeps it: what it did and how long it took.
public struct ScanLap: Codable, Sendable, Equatable {
    /// Images whose metadata this scan read (new or changed files).
    public var read: Int
    /// Thumbnails this scan made.
    public var thumbnails: Int
    /// Files the library held when the scan ended.
    public var checked: Int
    /// From the first listing to the last thumbnail.
    public var seconds: Double
    public var at: Date

    public init(read: Int, thumbnails: Int, checked: Int, seconds: Double, at: Date) {
        self.read = read
        self.thumbnails = thumbnails
        self.checked = checked
        self.seconds = seconds
        self.at = at
    }

    public init(_ p: ScanProgress, at: Date = Date()) {
        self.init(read: p.metadataRead, thumbnails: p.thumbnailsMade, checked: p.total, seconds: p.elapsed, at: at)
    }

    /// A scan that found nothing new did no reading: it is a check, not a flight.
    public var didWork: Bool { read > 0 || thumbnails > 0 }

    /// Images read a second, over the whole scan (listing, metadata and thumbnails).
    public var perSecond: Double { seconds > 0 ? Double(read) / seconds : 0 }

    /// A speed only means something over a fair number of images: three files read in a
    /// millisecond are not a record.
    public static let recordMinimum = 200
    public var countsForRecord: Bool { read >= Self.recordMinimum && seconds > 0 }
}

/// Things the whole library can say about itself, read for the flight log only.
public struct FlightFacts: Sendable, Equatable {
    public struct Day: Sendable, Equatable {
        /// Local calendar day, "2026-08-14".
        public var day: String
        public var count: Int
    }
    public var oldest: Date?
    public var newest: Date?
    /// The local day with the most images (the latest one when two are equal).
    public var busiestDay: Day?
    /// Days that have at least one image.
    public var activeDays = 0
    /// The image with the most pixels.
    public var largestWidth: Int?
    public var largestHeight: Int?
    /// Words in the longest prompt, nil when no image has one.
    public var longestPromptWords: Int?
    public init() {}

    public var largestMegapixels: Double? {
        guard let w = largestWidth, let h = largestHeight else { return nil }
        return Double(w) * Double(h) / 1e6
    }
}

extension LibraryIndex {
    static let lastLapKey = "flight_last"
    static let bestLapKey = "flight_best"

    /// Reads the facts in four passes over the items (about 170 ms in all on 100 000 items, measured
    /// with `bbscopebench`): only ever called off the main thread, when the flight log is opened.
    /// Each pass takes the list connection on its own, so a grid reload asked meanwhile waits for
    /// one of them at most, not for all four.
    public func flightFacts() throws -> FlightFacts {
        var f = FlightFacts()
        try lists.sync { db in
            try db.query("SELECT min(\(Self.dateExpr)), max(\(Self.dateExpr)) FROM items") { r in
                f.oldest = r.double(0).map { Date(timeIntervalSince1970: $0) }
                f.newest = r.double(1).map { Date(timeIntervalSince1970: $0) }
            }
        }
        try lists.sync { db in
            try db.query("""
            SELECT day, n, count(*) OVER () FROM (
              SELECT date(\(Self.dateExpr), 'unixepoch', 'localtime') AS day, count(*) AS n FROM items GROUP BY day)
            WHERE day IS NOT NULL ORDER BY n DESC, day DESC LIMIT 1
            """) { r in
                if let day = r.string(0) { f.busiestDay = .init(day: day, count: Int(r.int(1))) }
                f.activeDays = Int(r.int(2))
            }
        }
        try lists.sync { db in
            try db.query("""
            SELECT width, height FROM items WHERE width > 0 AND height > 0
            ORDER BY width * height DESC, id LIMIT 1
            """) { r in
                f.largestWidth = r.intOrNil(0)
                f.largestHeight = r.intOrNil(1)
            }
        }
        try lists.sync { db in
            try db.query("""
            SELECT coalesce(nullif(prompt_text, ''), prompt_raw) AS p FROM items WHERE \(Self.hasPromptExpr)
            ORDER BY length(p) DESC, id LIMIT 1
            """) { r in
                if let p = r.string(0) { f.longestPromptWords = p.split(whereSeparator: \.isWhitespace).count }
            }
        }
        return f
    }

    /// The last scan that read something, and the fastest one, as stored with the library's index
    /// (never in the scanned folder; a ghost's go away with it).
    public func flightLaps() -> (last: ScanLap?, best: ScanLap?) {
        func lap(_ key: String) -> ScanLap? {
            guard let text = try? value(forKey: key), let data = text.data(using: .utf8) else { return nil }
            return try? JSONDecoder().decode(ScanLap.self, from: data)
        }
        return (lap(Self.lastLapKey), lap(Self.bestLapKey))
    }

    /// Keeps a finished scan. A scan that did nothing is not kept. Returns true when it beat an
    /// earlier record (the first scan that counts sets the record without beating anything).
    @discardableResult
    public func logLap(_ lap: ScanLap) throws -> Bool {
        guard lap.didWork else { return false }
        let text = String(decoding: try JSONEncoder().encode(lap), as: UTF8.self)
        let best = flightLaps().best
        try setValue(text, forKey: Self.lastLapKey)
        guard lap.countsForRecord, lap.perSecond > (best?.perSecond ?? 0) else { return false }
        try setValue(text, forKey: Self.bestLapKey)
        return best != nil
    }
}
