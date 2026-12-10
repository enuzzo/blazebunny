import Foundation
import Testing
@testable import BlazebunnyCore

/// Online-only files (iCloud Drive, Dropbox…) are listed but never read, so a scan downloads nothing.
/// Real dataless files cannot be made in a test: the scanner's check is replaced by a set of names.
struct OnlineOnlyTests {
    struct Setup {
        let folder: URL
        let lib: Library
        let cloud: Locked<Set<String>>
        func scanner() -> FolderScanner {
            let s = FolderScanner(root: folder, index: lib.index, thumbnails: lib.thumbnails)
            let cloud = cloud
            s.isOnlineOnly = { url in cloud.withLock { $0.contains(url.lastPathComponent) } }
            return s
        }
        func id(_ name: String) throws -> Int64 {
            try #require(try lib.index.items().first { $0.relPath == name }?.id)
        }
    }

    func setup(online: Set<String>) throws -> Setup {
        let base = FileManager.default.temporaryDirectory.appendingPathComponent("bb-cloud-" + UUID().uuidString)
        let folder = base.appendingPathComponent("images")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for i in 0..<4 {
            try PNGFixture.midjourney(prompt: "an invented lantern \(i) --ar 3:2 --v 7", width: 120, height: 80)
                .write(to: folder.appendingPathComponent("p\(i).png"))
        }
        return Setup(folder: folder, lib: try Library(root: folder, base: base.appendingPathComponent("libs")), cloud: Locked(online))
    }

    @Test func onlineOnlyFilesAreListedButNotRead() async throws {
        let s = try setup(online: ["p1.png", "p3.png"])
        let scanner = s.scanner()
        let last = Locked<ScanProgress?>(nil)
        let finished = try await scanner.run { p in last.withLock { $0 = p } }

        #expect(finished)
        #expect(scanner.metadataReads == 2)
        let c = try s.lib.index.counts()
        #expect(c.total == 4)
        #expect(c.metadataDone == 2 && c.metadataFailed == 0 && c.metadataOnlineOnly == 2)
        #expect(c.thumbnailsDone == 2 && c.thumbnailsFailed == 0 && c.thumbnailsOnlineOnly == 2)
        // The scan is done: what waits in the cloud counts as done for now, and is said apart.
        let p = try #require(last.withLock { $0 })
        #expect(p.phase == .done && p.metadataDone == 4 && p.thumbnailsDone == 4 && p.onlineOnly == 2)

        let held = try s.id("p1.png")
        #expect(try s.lib.index.onlineOnlyIDs() == [held, try s.id("p3.png")])
        let d = try #require(try s.lib.index.detail(id: held))
        #expect(d.isOnlineOnly && d.metadata == nil && !d.metadataFailed)
        let sizes = try s.lib.index.onlineOnlySummary()
        #expect(sizes.count == 2 && sizes.bytes > 0)
        // Listed all the same: found by name, sorted by the file's date.
        #expect(try s.lib.index.items(search: "p3").count == 1)
    }

    @Test func aFileDownloadedSinceIsReadAtTheNextScan() async throws {
        let s = try setup(online: ["p2.png"])
        try await s.scanner().run()
        s.cloud.withLock { $0 = [] }   // opened in the Finder: now on this Mac
        let second = s.scanner()
        try await second.run()
        #expect(second.metadataReads == 1)
        let c = try s.lib.index.counts()
        #expect(c.metadataDone == 4 && c.metadataOnlineOnly == 0 && c.thumbnailsDone == 4)
        #expect(try s.lib.index.detail(id: try s.id("p2.png"))?.metadata?.source == .midjourney)
    }

    @Test func aFileReadBeforeTheCloudTookItBackKeepsWhatWasRead() async throws {
        let s = try setup(online: [])
        try await s.scanner().run()
        s.cloud.withLock { $0 = ["p0.png"] }   // evicted by iCloud to free space
        let second = s.scanner()
        try await second.run()
        #expect(second.metadataReads == 0)
        let c = try s.lib.index.counts()
        #expect(c.metadataDone == 4 && c.thumbnailsDone == 4 && c.thumbnailsOnlineOnly == 0)
        #expect(try s.lib.index.detail(id: try s.id("p0.png"))?.isOnlineOnly == false)
    }

    @Test func aLibraryThatDownloadsReadsThemAndNothingWaits() async throws {
        let s = try setup(online: ["p0.png", "p1.png"])
        try await s.scanner().run()
        try s.lib.index.setDownloadsOnlineOnly(true)
        // Released at once: the next scan reads them (reading is what downloads them).
        #expect(try s.lib.index.counts().metadataOnlineOnly == 0)
        let second = s.scanner()
        try await second.run()
        #expect(second.metadataReads == 2)
        let c = try s.lib.index.counts()
        #expect(c.metadataDone == 4 && c.thumbnailsDone == 4 && c.thumbnailsOnlineOnly == 0)
        // Turned off again: files already read stay read; new online-only ones wait.
        try s.lib.index.setDownloadsOnlineOnly(false)
        try PNGFixture.plainPNG(width: 40, height: 40).write(to: s.folder.appendingPathComponent("new.png"))
        s.cloud.withLock { $0.insert("new.png") }
        try await s.scanner().run()
        #expect(try s.lib.index.counts().metadataOnlineOnly == 1)
    }

    @Test func oneFileCanBeReleasedByHand() async throws {
        let s = try setup(online: ["p0.png"])
        try await s.scanner().run()
        let id = try s.id("p0.png")
        // What the inspector's Download does once the file is here.
        s.cloud.withLock { $0 = [] }
        try s.lib.index.releaseOnline(ids: [id])
        #expect(try s.lib.index.detail(id: id)?.isOnlineOnly == false)
        let second = s.scanner()
        try await second.run()
        #expect(second.metadataReads == 1)
    }

    @Test func aFileDueANewReadKeepsItsPlaceInTheQueueWhileInTheCloud() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("bb-due-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let idx = try LibraryIndex(url: dir.appendingPathComponent("index.sqlite"))
        try idx.upsertFiles([FileRecord(relPath: "a.png", size: 10, mtime: 1, kind: .png)])
        let id = try #require(try idx.pendingMetadata(limit: 5).first?.id)
        try idx.saveMetadata([(id, ItemMetadata(width: 1, height: 1, source: .unknown))])
        try idx.saveThumbnails([(id: id, location: ThumbnailLocation(pack: 0, offset: 0, length: 1), placeholder: nil)])
        #expect(try idx.queueDetectionUpdate() == 1)
        // Evicted before its new read: it waits, still showing what was read, and is not read now.
        try idx.holdOnline(ids: [id])
        #expect(try idx.pendingMetadata(limit: 5).isEmpty)
        let held = try #require(try idx.detail(id: id))
        #expect(held.isOnlineOnly && held.metadata != nil)
        #expect(try idx.knownFiles()["a.png"]?.heldOnline == true)
        #expect(try idx.counts().metadataOnlineOnly == 1)
        // Downloaded: the new read is still due (the detection update ran once and will not run again).
        #expect(try idx.releaseOnline(ids: [id]) == 1)
        #expect(try idx.pendingMetadata(limit: 5).map(\.id) == [id])
        #expect(try idx.detail(id: id)?.metadata != nil)
        // Nothing was waiting a second time: nothing to read, no scan needed.
        try idx.saveMetadata([(id, ItemMetadata(width: 1, height: 1, source: .unknown))])
        #expect(try idx.releaseOnline(ids: [id]) == 0)
    }

    @Test func aRealFileIsNotOnlineOnly() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("bb-local-\(UUID().uuidString).png")
        try PNGFixture.plainPNG(width: 8, height: 8).write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        #expect(!OnlineOnly.check(url))
        #expect(!OnlineOnly.check(url.appendingPathExtension("missing")))
    }
}
