import Foundation
import Testing
@testable import BlazebunnyCore

struct FlightLogTests {
    func makeIndex() throws -> LibraryIndex {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("bb-flight-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return try LibraryIndex(url: dir.appendingPathComponent("index.sqlite"))
    }

    /// Noon, local time, on a day of 2026.
    func noon(_ month: Int, _ day: Int) -> Date {
        Calendar.current.date(from: DateComponents(year: 2026, month: month, day: day, hour: 12))!
    }

    @Test func factsOfAnEmptyLibraryAreEmpty() throws {
        let facts = try makeIndex().flightFacts()
        #expect(facts == FlightFacts())
        #expect(facts.largestMegapixels == nil)
    }

    @Test func factsFindTheSpanTheBusiestDayTheBiggestImageAndTheLongestPrompt() throws {
        let idx = try makeIndex()
        try idx.upsertFiles((0..<6).map { FileRecord(relPath: "f\($0).png", size: 10, mtime: 1, kind: .png) })
        let ids = try idx.items(sort: .name).map(\.id)
        try idx.saveMetadata([
            (ids[0], ItemMetadata(width: 300, height: 200, createdAt: noon(3, 1), promptRaw: "one two three --v 7")),
            (ids[1], ItemMetadata(width: 4000, height: 3000, createdAt: noon(5, 9))),
            (ids[2], ItemMetadata(width: 100, height: 9000, createdAt: noon(5, 9), promptRaw: "a much longer invented prompt of nine words here")),
            (ids[3], ItemMetadata(width: 640, height: 480, createdAt: noon(5, 9))),
            (ids[4], ItemMetadata(width: 640, height: 480, createdAt: noon(8, 14))),
            (ids[5], ItemMetadata(width: 640, height: 480, createdAt: noon(8, 14))),
        ])
        let f = try idx.flightFacts()
        #expect(f.oldest == noon(3, 1))
        #expect(f.newest == noon(8, 14))
        // Three images on 9 May against two on 14 August.
        #expect(f.busiestDay == FlightFacts.Day(day: "2026-05-09", count: 3))
        #expect(f.activeDays == 3)
        // 4000 x 3000 has more pixels than 100 x 9000.
        #expect(f.largestWidth == 4000 && f.largestHeight == 3000)
        #expect(f.largestMegapixels == 12)
        #expect(f.longestPromptWords == 9)
    }

    @Test func aLibraryWithoutPromptsOrSizesSaysNothingAboutThem() throws {
        let idx = try makeIndex()
        try idx.upsertFiles([FileRecord(relPath: "a.png", size: 10, mtime: noon(1, 2).timeIntervalSince1970, kind: .png)])
        let f = try idx.flightFacts()
        #expect(f.longestPromptWords == nil)
        #expect(f.largestWidth == nil)
        // The file's date stands in for an image with no date of its own.
        #expect(f.busiestDay == FlightFacts.Day(day: "2026-01-02", count: 1))
    }

    @Test func lapsAreKeptAndOnlyAFasterFairLapIsARecord() throws {
        let idx = try makeIndex()
        #expect(idx.flightLaps().last == nil && idx.flightLaps().best == nil)
        let at = Date(timeIntervalSince1970: 1_800_000_000)

        // A scan that did nothing is not kept.
        #expect(try idx.logLap(ScanLap(read: 0, thumbnails: 0, checked: 500, seconds: 0.1, at: at)) == false)
        #expect(idx.flightLaps().last == nil)

        // Too few images for a speed: kept as the last flight, no record.
        let hop = ScanLap(read: 3, thumbnails: 3, checked: 3, seconds: 0.001, at: at)
        #expect(try idx.logLap(hop) == false)
        #expect(idx.flightLaps().last == hop)
        #expect(idx.flightLaps().best == nil)

        // The first fair lap sets the record without beating anything.
        let first = ScanLap(read: 1000, thumbnails: 1000, checked: 1003, seconds: 2, at: at)
        #expect(first.perSecond == 500)
        #expect(try idx.logLap(first) == false)
        #expect(idx.flightLaps().best == first)

        // Slower: the last flight changes, the record stays.
        let slower = ScanLap(read: 400, thumbnails: 400, checked: 1403, seconds: 2, at: at)
        #expect(try idx.logLap(slower) == false)
        #expect(idx.flightLaps().last == slower)
        #expect(idx.flightLaps().best == first)

        // Faster: a new record.
        let faster = ScanLap(read: 900, thumbnails: 900, checked: 2303, seconds: 1, at: at)
        #expect(try idx.logLap(faster) == true)
        #expect(idx.flightLaps().best == faster)

        // Thumbnails only (a scan picked up again): kept, never a record.
        let resumed = ScanLap(read: 0, thumbnails: 5000, checked: 5000, seconds: 0.5, at: at)
        #expect(resumed.didWork && !resumed.countsForRecord)
        #expect(try idx.logLap(resumed) == false)
        #expect(idx.flightLaps().last == resumed)
        #expect(idx.flightLaps().best == faster)
    }

    @Test func aScanReportsWhatItReadItselfAndASecondOneReadsNothing() async throws {
        let base = FileManager.default.temporaryDirectory.appendingPathComponent("bb-flight-" + UUID().uuidString)
        let folder = base.appendingPathComponent("images")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: base) }
        for i in 0..<5 { try PNGFixture.plainPNG(width: 60, height: 40).write(to: folder.appendingPathComponent("p\(i).png")) }
        let library = try Library(root: folder, base: base.appendingPathComponent("libs"))

        let first = Locked<ScanProgress?>(nil)
        try await FolderScanner(root: folder, index: library.index, thumbnails: library.thumbnails).run { p in
            if p.phase == .done { first.withLock { $0 = p } }
        }
        let p1 = try #require(first.withLock { $0 })
        #expect(p1.metadataRead == 5 && p1.thumbnailsMade == 5 && p1.total == 5)
        let lap = ScanLap(p1)
        #expect(lap.read == 5 && lap.thumbnails == 5 && lap.checked == 5 && lap.didWork)

        let second = Locked<ScanProgress?>(nil)
        try await FolderScanner(root: folder, index: library.index, thumbnails: library.thumbnails).run { p in
            if p.phase == .done { second.withLock { $0 = p } }
        }
        let p2 = try #require(second.withLock { $0 })
        // Everything is known already: the totals still say 5, the scan itself read nothing.
        #expect(p2.metadataDone == 5 && p2.metadataRead == 0 && p2.thumbnailsMade == 0)
        #expect(!ScanLap(p2).didWork)
    }
}
