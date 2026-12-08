import Foundation
import Testing
@testable import BlazebunnyCore

/// Bugs found in the review of 2026-12-08, one test each.
struct ReviewPassTests {
    func makeFolder(count: Int) throws -> (base: URL, folder: URL) {
        let base = FileManager.default.temporaryDirectory.appendingPathComponent("bb-review-" + UUID().uuidString)
        let folder = base.appendingPathComponent("images")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for i in 0..<count {
            try PNGFixture.plainPNG(width: 30, height: 30).write(to: folder.appendingPathComponent("p\(i).png"))
        }
        return (base, folder)
    }

    func rec(_ path: String) -> FileRecord { FileRecord(relPath: path, size: 10, mtime: 100, kind: .png) }

    // MARK: - A library whose folder is away

    @Test func aLibraryWhoseFolderIsAwayOpensTheIndexItHad() async throws {
        let (base, folder) = try makeFolder(count: 5)
        defer { try? FileManager.default.removeItem(at: base) }
        let libs = base.appendingPathComponent("libs")
        var directory: URL
        do {
            let lib = try Library(root: folder, base: libs)
            try await FolderScanner(root: folder, index: lib.index, thumbnails: nil).run()
            directory = lib.directory
        }
        // The disk is unplugged (or the folder moved): the library must still show what it indexed.
        try FileManager.default.moveItem(at: folder, to: base.appendingPathComponent("away"))
        let offline = try Library(root: folder, base: libs)
        #expect(offline.directory.lastPathComponent == directory.lastPathComponent)
        #expect(try offline.index.counts().total == 5)
        // Back again: the same library, by its own id.
        try FileManager.default.moveItem(at: base.appendingPathComponent("away"), to: folder)
        #expect(try Library(root: folder, base: libs).directory.lastPathComponent == directory.lastPathComponent)
    }

    @Test func anAwayFolderIsMatchedOnlyToItsOwnLibrary() async throws {
        let (base, folder) = try makeFolder(count: 2)
        defer { try? FileManager.default.removeItem(at: base) }
        let libs = base.appendingPathComponent("libs")
        _ = try Library(root: folder, base: libs)
        // A folder that was never indexed and is not there gets a library of its own, not this one.
        let other = base.appendingPathComponent("never-there")
        #expect(LibraryLocation.existingDirectory(forRoot: other, base: libs) == nil)
        #expect(try Library(root: other, base: libs).index.counts().total == 0)
        // Of two libraries that remember the same folder, the one with the larger index is the real one.
        try FileManager.default.moveItem(at: folder, to: base.appendingPathComponent("away"))
        let real = try #require(LibraryLocation.existingDirectory(forRoot: folder, base: libs))
        let stray = libs.appendingPathComponent("stray")
        try FileManager.default.createDirectory(at: stray, withIntermediateDirectories: true)
        let big = try LibraryIndex(url: stray.appendingPathComponent("index.sqlite"))
        try big.setValue(folder.path, forKey: "root_path")
        try big.upsertFiles((0..<3000).map { rec("some/long/folder/name/to/make/the/index/grow/file-\($0).png") })
        try big.writer.sync { try $0.exec("PRAGMA wal_checkpoint(TRUNCATE)") }
        #expect(LibraryLocation.existingDirectory(forRoot: folder, base: libs)?.lastPathComponent == "stray")
        #expect(real.lastPathComponent != "stray")
    }

    // MARK: - A scan that stops

    @Test func aScanSaysWhetherItRanToItsEnd() async throws {
        let (base, folder) = try makeFolder(count: 80)
        defer { try? FileManager.default.removeItem(at: base) }
        let lib = try Library(root: folder, base: base.appendingPathComponent("libs"))
        let phases = Locked<[ScanProgress.Phase]>([])

        // The folder goes away during the first batch: the scan stops and never reports "done".
        let stopped = FolderScanner(root: folder, index: lib.index, thumbnails: nil)
        let calls = Locked(0)
        stopped.isRootReachable = { calls.withLock { $0 += 1; return $0 <= 1 } }
        #expect(try await stopped.run { p in phases.withLock { $0.append(p.phase) } } == false)
        #expect(!phases.withLock { $0 }.contains(.done))

        // A folder that is gone before the scan starts was not scanned either.
        let gone = FolderScanner(root: folder, index: try LibraryIndex(url: base.appendingPathComponent("empty.sqlite")), thumbnails: nil)
        gone.isRootReachable = { false }
        phases.withLock { $0 = [] }
        #expect(try await gone.run { p in phases.withLock { $0.append(p.phase) } } == false)
        #expect(!phases.withLock { $0 }.contains(.done))

        // A cancelled scan did not finish; a plain one did, and says so last.
        let cancelled = FolderScanner(root: folder, index: lib.index, thumbnails: nil)
        cancelled.cancel()
        #expect(try await cancelled.run() == false)
        phases.withLock { $0 = [] }
        #expect(try await FolderScanner(root: folder, index: lib.index, thumbnails: nil).run { p in phases.withLock { $0.append(p.phase) } })
        #expect(phases.withLock { $0 }.last == .done)
        #expect(try lib.index.counts().metadataDone == 80)
    }

    @Test func aCancelledScanStopsListingTheFolder() throws {
        let (base, folder) = try makeFolder(count: 0)
        defer { try? FileManager.default.removeItem(at: base) }
        // Empty files are enough: listing does not open them.
        for i in 0..<900 { FileManager.default.createFile(atPath: folder.appendingPathComponent("f\(i).png").path, contents: nil) }
        let lib = try Library(root: folder, base: base.appendingPathComponent("libs"))
        let scanner = FolderScanner(root: folder, index: lib.index, thumbnails: nil)
        let listing = scanner.enumerate { _ in scanner.cancel() }
        #expect(!listing.complete, "a listing cut short must never be trusted for pruning")
        #expect(listing.records.count < 900)
        #expect(FolderScanner(root: folder, index: lib.index, thumbnails: nil).enumerate().records.count == 900)
    }

    // MARK: - Folders

    @Test func aFailedWriteDoesNotLeaveFolderIdsBehind() throws {
        let base = FileManager.default.temporaryDirectory.appendingPathComponent("bb-review-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: base) }
        let idx = try LibraryIndex(url: base.appendingPathComponent("index.sqlite"))
        // A write that fails half way (a full disk, in real life): its folder rows are rolled back.
        try idx.writer.sync { try $0.exec("""
            CREATE TRIGGER boom BEFORE INSERT ON items WHEN new.file_name = 'boom.png'
            BEGIN SELECT RAISE(ABORT, 'no space'); END
            """) }
        #expect(throws: (any Error).self) { try idx.upsertFiles([rec("a/b/1.png"), rec("a/b/boom.png")]) }
        #expect(try idx.directoryTree().isEmpty)
        try idx.writer.sync { try $0.exec("DROP TRIGGER boom") }
        // Another folder takes the ids the rolled-back rows had; then the first one is listed again.
        try idx.upsertFiles([rec("c/d/2.png")])
        try idx.upsertFiles([rec("a/b/1.png")])
        let tree = try idx.directoryTree()
        #expect(tree.map(\.path).sorted() == ["a", "a/b", "c", "c/d"])
        #expect(tree.first { $0.path == "a/b" }?.directCount == 1)
        #expect(tree.first { $0.path == "c/d" }?.directCount == 1)
        let ab = try #require(try idx.dirID(forPath: "a/b"))
        #expect(try idx.items(folder: ab).map(\.relPath) == ["a/b/1.png"])
    }

    @Test func aFolderThatIsNoLongerInTheIndexShowsNothing() throws {
        let base = FileManager.default.temporaryDirectory.appendingPathComponent("bb-review-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: base) }
        let idx = try LibraryIndex(url: base.appendingPathComponent("index.sqlite"))
        try idx.upsertFiles([rec("root.png"), rec("a/1.png"), rec("a/b/2.png")])
        #expect(idx.folderScope(forPath: nil) == nil)
        #expect(try idx.items(folder: idx.folderScope(forPath: "a")).count == 2)
        // A saved search or a selected folder may name a folder that was removed since: it is empty,
        // it is not the whole library.
        let missing = idx.folderScope(forPath: "renamed-away")
        #expect(missing == LibraryIndex.missingFolder)
        #expect(try idx.items(folder: missing).isEmpty)
        #expect(try idx.items(folder: missing, limit: 400).isEmpty)
        #expect(try idx.items(search: "root", sort: .name, folder: missing).isEmpty)
        #expect(try idx.summary(folder: missing).total == 0)
        #expect(try idx.facetCounts(.type, filter: FilterState(), search: nil, folder: missing).isEmpty)
        #expect(try idx.monthHistogram(filter: FilterState(), search: nil, folder: missing).isEmpty)
    }
}
