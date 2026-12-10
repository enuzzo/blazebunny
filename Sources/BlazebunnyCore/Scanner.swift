import Foundation

public struct ScanProgress: Sendable, Equatable {
    public enum Phase: String, Sendable { case enumerating, metadata, thumbnails, done }
    public var phase: Phase
    public var total = 0
    public var metadataDone = 0
    public var thumbnailsDone = 0
    /// What this scan itself did (the two above count everything the index holds): files whose
    /// metadata it read and thumbnails it made. Both stay 0 on a scan that found nothing new.
    public var metadataRead = 0
    public var thumbnailsMade = 0
    public var bytesRead: Int64 = 0
    /// Files left unread because their contents are in the cloud. Counted in the two "done" numbers
    /// above (nothing more will be read of them unless the user asks), and said apart in the status.
    public var onlineOnly = 0
    public var elapsed: TimeInterval = 0
    public init(phase: Phase) { self.phase = phase }
}

/// Indexes a folder in three resumable phases: enumerate, metadata,
/// thumbnails. Source files are only ever opened for reading.
public final class FolderScanner: @unchecked Sendable {
    public let root: URL
    let index: LibraryIndex
    let thumbnails: ThumbnailStore?
    let ioConcurrency: Int

    private let lock = NSLock()
    private var priority: [Int64] = []
    private var cancelled = false
    private var _metadataReads = 0
    private var _bytesRead: Int64 = 0

    /// Number of files whose metadata was read (for tests and benchmarks).
    public var metadataReads: Int { lock.withLock { _metadataReads } }

    /// Called after each batch of thumbnails is saved, with where each one is. The grid shows them
    /// from this, so it does not have to reload the whole list just because thumbnails were made.
    /// Set it before `run`; it is called on the scanner's task.
    public var onThumbnails: (@Sendable ([(id: Int64, location: ThumbnailLocation)]) -> Void)?

    /// Called with the colours of the same thumbnails, just before `onThumbnails`.
    public var onPlaceholders: (@Sendable ([(id: Int64, placeholder: ThumbnailPlaceholder)]) -> Void)?

    /// Whether the folder is still there as a directory. Checked before pruning and
    /// before saving each batch, so a disk that vanishes mid-scan cannot wipe the index
    /// or mark unread files as failed. Replaceable in tests.
    public var isRootReachable: @Sendable () -> Bool

    /// Whether a file's contents are in the cloud and not on this Mac (`OnlineOnly.check`). Such a file
    /// is listed but not read, unless the library downloads online-only files. Replaceable in tests.
    public var isOnlineOnly: @Sendable (URL) -> Bool = OnlineOnly.check

    /// `ioConcurrency` nil picks the number of files read at once from the kind of disk the folder
    /// is on (`VolumeKind`): more on a solid-state disk, two on anything that may be a spinning one.
    public init(root: URL, index: LibraryIndex, thumbnails: ThumbnailStore?, ioConcurrency: Int? = nil) {
        let root = root.standardizedFileURL
        self.root = root
        self.index = index
        self.thumbnails = thumbnails
        self.ioConcurrency = max(1, ioConcurrency ?? VolumeKind(of: root).recommendedIOConcurrency)
        self.isRootReachable = {
            var isDir: ObjCBool = false
            return FileManager.default.fileExists(atPath: root.path, isDirectory: &isDir) && isDir.boolValue
        }
    }

    public func cancel() { lock.withLock { cancelled = true } }
    var isCancelled: Bool { lock.withLock { cancelled } || Task.isCancelled }

    /// Thumbnails for these items are made before any other.
    public func prioritize(ids: [Int64]) {
        lock.withLock { priority = ids }
    }

    /// Returns true when the scan ran to its end (its last report is `.done`), false when it stopped
    /// before that: it was cancelled, or the folder went away. A scan that stops reports no `.done`.
    @discardableResult
    public func run(progress: @escaping @Sendable (ScanProgress) -> Void = { _ in }) async throws -> Bool {
        let start = Date()
        var p = ScanProgress(phase: .enumerating)
        func report() {
            p.elapsed = Date().timeIntervalSince(start)
            p.bytesRead = lock.withLock { _bytesRead }
            progress(p)
        }

        // Phase 1: enumerate.
        report()
        let known = try index.knownFiles()
        // Online-only files are read only when the user asked for this library (they download).
        let readsOnlineOnly = try index.downloadsOnlineOnly()
        var holdOnline: [String] = []
        var releaseOnline: [String] = []
        var seen = Set<String>()
        var batch: [FileRecord] = []
        // The listing reports how many entries it has seen, so the status never sits on "0".
        let listing = enumerate { seenCount in
            p.total = seenCount
            report()
        }
        if isCancelled { return false }
        try index.upsertDirectories(listing.dirs)
        for record in listing.records {
            if isCancelled { return false }
            seen.insert(record.relPath)
            let k = known[record.relPath]
            let unchanged = k.map { $0.size == record.size && $0.mtime == record.mtime } ?? false
            // In the cloud and not to be read: whatever of it is still to read waits. On this Mac again
            // (downloaded), or to be read anyway: what waited is read now.
            if record.isOnlineOnly && !readsOnlineOnly {
                if !unchanged || k?.unread == true { holdOnline.append(record.relPath) }
            } else if unchanged, k?.heldOnline == true {
                releaseOnline.append(record.relPath)
            }
            if unchanged { continue }
            batch.append(record)
            if batch.count >= 500 {
                try index.upsertFiles(batch)
                batch.removeAll(keepingCapacity: true)
                p.total = seen.count
                report()
            }
        }
        try index.upsertFiles(batch)
        try index.holdOnline(relPaths: holdOnline)
        try index.releaseOnline(relPaths: releaseOnline)
        // Only prune rows for files that are really gone. A listing that hit errors, an
        // unreachable root, or an empty result for a library that had files all look the
        // same as "everything was deleted", and must never wipe the index.
        let listingIsTrustworthy = listing.complete && isRootReachable() && !(seen.isEmpty && !known.isEmpty)
        let gone = known.keys.filter { !seen.contains($0) }
        if listingIsTrustworthy, !gone.isEmpty { try index.deleteFiles(relPaths: gone) }
        if listingIsTrustworthy { try index.removeDirectories(keeping: Set(listing.dirs)) }

        // Images read by an older detection that may now read differently are read again, once, and
        // only when the folder is really there (an unplugged disk must not leave them half done).
        if listingIsTrustworthy { try index.queueDetectionUpdate() }
        var counts = try index.counts()
        p.total = counts.total
        p.metadataDone = counts.metadataDone + counts.metadataFailed + counts.metadataOnlineOnly
        p.thumbnailsDone = counts.thumbnailsDone + counts.thumbnailsFailed + counts.thumbnailsOnlineOnly
        p.onlineOnly = counts.thumbnailsOnlineOnly
        p.phase = .metadata
        report()

        // Phases 2 and 3 alternate in time slices, so thumbnails (visible items
        // first) appear while metadata is still being read. Each round reads one
        // batch of metadata, then makes thumbnails for about as long again.
        // Metadata runs in enumeration order (close to on-disk order).
        while !isCancelled {
            let roundStart = Date()
            var didWork = false

            let pendingMeta = try index.pendingMetadata(limit: 64)
            if !pendingMeta.isEmpty {
                didWork = true
                p.phase = .metadata
                let results = await mapConcurrently(pendingMeta) { item -> (id: Int64, read: Read<ItemMetadata>) in
                    (item.id, self.readMetadata(item, readsOnlineOnly: readsOnlineOnly))
                }
                // The disk may have vanished during this batch: do not record failures for it.
                guard isRootReachable() else { return false }
                try index.saveMetadata(results.compactMap { r in r.read.isHeld ? nil : (r.id, r.read.value) })
                let held = results.filter(\.read.isHeld).map(\.id)
                // A scan stopped meanwhile holds nothing: the next one (perhaps one that downloads)
                // may already have listed these files.
                if !isCancelled { try index.holdOnline(ids: held) }
                p.onlineOnly += held.count
                p.metadataDone += results.count
                p.metadataRead += results.count - held.count
                report()
            }
            if isCancelled { return false }

            if let thumbnails {
                // About as long as the metadata batch took, so metadata (search, filters,
                // dates) is ready soon while thumbnails still appear continuously.
                let budget = pendingMeta.isEmpty ? 0 : max(0.05, Date().timeIntervalSince(roundStart))
                let sliceStart = Date()
                repeat {
                    guard let batch = try await makeThumbnailBatch(thumbnails, readsOnlineOnly: readsOnlineOnly) else { return false }
                    if batch.processed == 0 { break }
                    didWork = true
                    if pendingMeta.isEmpty { p.phase = .thumbnails }
                    p.thumbnailsDone += batch.processed
                    p.thumbnailsMade += batch.processed - batch.held
                    p.onlineOnly += batch.held
                    report()
                } while !isCancelled && Date().timeIntervalSince(sliceStart) < budget
            }
            if !didWork { break }
        }
        if isCancelled { return false }
        // A folder that is gone (and left nothing pending to stumble on) was not scanned: "done"
        // would tell the user it is up to date.
        guard isRootReachable() else { return false }
        counts = try index.counts()
        p.metadataDone = counts.metadataDone + counts.metadataFailed + counts.metadataOnlineOnly
        p.thumbnailsDone = counts.thumbnailsDone + counts.thumbnailsFailed + counts.thumbnailsOnlineOnly
        p.onlineOnly = counts.thumbnailsOnlineOnly
        p.phase = .done
        report()
        return true
    }

    /// Makes one batch of thumbnails, the prioritised (visible) items first.
    /// Returns how many were processed (0 means nothing is left) and how many of them wait online-only.
    /// Returns nil when the disk vanished during the batch (nothing is recorded).
    private func makeThumbnailBatch(_ thumbnails: ThumbnailStore, readsOnlineOnly: Bool) async throws -> (processed: Int, held: Int)? {
        let wanted = lock.withLock { () -> [Int64] in
            let w = priority
            priority = []
            return w
        }
        var pending = try index.pendingThumbnails(ids: wanted)
        if pending.isEmpty { pending = try index.pendingThumbnails(limit: ioConcurrency * 4) }
        if pending.isEmpty { return (0, 0) }
        let all = await mapConcurrently(pending) { item -> (id: Int64, location: ThumbnailLocation?, placeholder: ThumbnailPlaceholder?, held: Bool) in
            let url = self.root.appendingPathComponent(item.relPath)
            // Gone to the cloud since it was listed: making its thumbnail would download it.
            if !readsOnlineOnly, self.isOnlineOnly(url) { return (item.id, nil, nil, true) }
            do {
                let made = try await ThumbnailMaker.makeWithPlaceholder(from: url, kind: item.kind)
                self.addBytes(url)
                return (item.id, try thumbnails.append(made.data), made.placeholder, false)
            } catch {
                // Could not be downloaded (offline): it waits, it did not fail.
                return (item.id, nil, nil, self.isOnlineOnly(url))
            }
        }
        guard isRootReachable() else { return nil }
        let held = all.filter(\.held).map(\.id)
        if !isCancelled { try index.holdOnline(ids: held) }
        let results = all.filter { !$0.held }.map { (id: $0.id, location: $0.location, placeholder: $0.placeholder) }
        try index.saveThumbnails(results)
        let made = results.compactMap { r in r.location.map { (id: r.id, location: $0) } }
        if !made.isEmpty {
            let colours = results.compactMap { r in r.location == nil ? nil : r.placeholder.map { (id: r.id, placeholder: $0) } }
            if !colours.isEmpty { onPlaceholders?(colours) }
            onThumbnails?(made)
        }
        return (all.count, held.count)
    }

    /// What reading a file gave: its value (nil when it failed), or that it was held back online-only.
    enum Read<T: Sendable>: Sendable {
        case done(T?)
        case held
        var isHeld: Bool { if case .held = self { return true }; return false }
        var value: T? { if case .done(let v) = self { return v }; return nil }
    }

    func readMetadata(_ item: PendingItem, readsOnlineOnly: Bool = true) -> Read<ItemMetadata> {
        let url = root.appendingPathComponent(item.relPath)
        // Gone to the cloud since it was listed: reading it would download it.
        if !readsOnlineOnly, isOnlineOnly(url) { return .held }
        lock.withLock { _metadataReads += 1 }
        let m = try? MetadataReader.read(url: url, kind: item.kind, fileDate: Date(timeIntervalSince1970: item.mtime))
        // Could not be downloaded (offline): it waits, it did not fail.
        if m == nil, isOnlineOnly(url) { return .held }
        return .done(m)
    }

    private func addBytes(_ url: URL) {
        let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        lock.withLock { _bytesRead += Int64(size) }
    }

    /// Lists supported files in directory order, skipping hidden files and packages.
    /// `complete` is false when any directory could not be read, or the scan was cancelled meanwhile.
    func enumerate(onProgress: (Int) -> Void = { _ in }) -> (records: [FileRecord], dirs: [String], complete: Bool) {
        let keys: [URLResourceKey] = [.isRegularFileKey, .isDirectoryKey, .fileSizeKey, .contentModificationDateKey]
        let hadError = Locked(false)
        guard let e = FileManager.default.enumerator(at: root, includingPropertiesForKeys: keys,
                                                     options: [.skipsHiddenFiles, .skipsPackageDescendants],
                                                     errorHandler: { _, _ in hadError.set(true); return true })
        else { return ([], [], false) }
        let rootPath = root.resolvingSymlinksInPath().path
        var out: [FileRecord] = []
        var dirs: [String] = []
        func relative(_ url: URL) -> String {
            var path = url.resolvingSymlinksInPath().path
            if path.hasPrefix(rootPath) { path = String(path.dropFirst(rootPath.count)) }
            return path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        }
        var entries = 0
        var lastReport = Date()
        for case let url as URL in e {
            entries += 1
            // By time as well as by count: a busy or slow disk may deliver only a few entries a second.
            if entries % 200 == 0 || Date().timeIntervalSince(lastReport) > 0.25 {
                lastReport = Date()
                onProgress(entries)
                // A cancelled scan (another library was chosen) stops walking the disk here, instead
                // of listing a large or slow folder to its end for nothing.
                if isCancelled { return (out, dirs, false) }
            }
            if (try? url.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true {
                let p = relative(url)
                if !p.isEmpty { dirs.append(p) }
                continue
            }
            let kind = ItemKind(pathExtension: url.pathExtension)
            guard kind.isSupported,
                  let v = try? url.resourceValues(forKeys: Set(keys)), v.isRegularFile == true else { continue }
            out.append(FileRecord(relPath: relative(url), size: Int64(v.fileSize ?? 0),
                                  mtime: v.contentModificationDate?.timeIntervalSince1970 ?? 0, kind: kind,
                                  isOnlineOnly: isOnlineOnly(url)))
        }
        return (out, dirs, !hadError.value)
    }

    /// Runs `body` over `items` with at most `ioConcurrency` in flight, keeping order.
    func mapConcurrently<T: Sendable, R: Sendable>(_ items: [T], _ body: @escaping @Sendable (T) async -> R) async -> [R] {
        await withTaskGroup(of: (Int, R).self) { group in
            var results = [R?](repeating: nil, count: items.count)
            var next = 0
            while next < min(ioConcurrency, items.count) {
                let i = next, item = items[i]
                group.addTask { (i, await body(item)) }
                next += 1
            }
            for await (i, r) in group {
                results[i] = r
                if next < items.count {
                    let j = next, item = items[j]
                    group.addTask { (j, await body(item)) }
                    next += 1
                }
            }
            return results.map { $0! }
        }
    }
}
