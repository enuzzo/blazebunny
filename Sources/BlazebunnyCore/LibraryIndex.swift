import Foundation

public struct FileRecord: Sendable, Equatable {
    public var relPath: String
    public var size: Int64
    public var mtime: Double
    public var kind: ItemKind
    /// Its contents are in the cloud, not on this Mac (`OnlineOnly`).
    public var isOnlineOnly: Bool
    public init(relPath: String, size: Int64, mtime: Double, kind: ItemKind, isOnlineOnly: Bool = false) {
        self.relPath = relPath
        self.size = size
        self.mtime = mtime
        self.kind = kind
        self.isOnlineOnly = isOnlineOnly
    }
}

/// What the index knows of a file, to tell what a new listing changes.
public struct KnownFile: Sendable, Equatable {
    public var size: Int64
    public var mtime: Double
    /// Listed as online-only and left unread (`meta_state` or `thumb_state` is `onlineOnly`).
    public var heldOnline: Bool
    /// Something of it is still to read (metadata pending or due again, or its thumbnail pending).
    public var unread: Bool
}

public struct BrowseItem: Hashable, Sendable, Identifiable {
    public var id: Int64
    public var relPath: String
    public var sortDate: Double
    public var width: Int?
    public var height: Int?
    /// Where the thumbnail sits in the packs; nil while it has not been made. Carried here so a
    /// grid cell reads its thumbnail without asking the index.
    public var thumbnail: ThumbnailLocation?
    public var source: ItemSource?
    public var aspect: String?

    public init(id: Int64, relPath: String, sortDate: Double, width: Int? = nil, height: Int? = nil,
                thumbnail: ThumbnailLocation? = nil, source: ItemSource? = nil, aspect: String? = nil) {
        self.id = id
        self.relPath = relPath
        self.sortDate = sortDate
        self.width = width
        self.height = height
        self.thumbnail = thumbnail
        self.source = source
        self.aspect = aspect
    }

    public var hasThumbnail: Bool { thumbnail != nil }
    /// The file's name without its folders.
    public var fileName: Substring { relPath.lastIndex(of: "/").map { relPath[relPath.index(after: $0)...] } ?? relPath[...] }
}

public struct ItemDetail: Sendable, Equatable {
    public var id: Int64
    public var relPath: String
    public var kind: ItemKind
    public var size: Int64
    public var mtime: Double
    /// nil while metadata has not been read yet.
    public var metadata: ItemMetadata?
    public var metadataFailed: Bool
    /// Online-only and not read yet: its contents are in the cloud.
    public var isOnlineOnly = false
}

public struct PendingItem: Sendable, Equatable {
    public var id: Int64
    public var relPath: String
    public var kind: ItemKind
    public var mtime: Double
}

public struct ThumbnailLocation: Sendable, Hashable {
    public var pack: Int
    public var offset: Int64
    public var length: Int
    public init(pack: Int, offset: Int64, length: Int) {
        self.pack = pack
        self.offset = offset
        self.length = length
    }
}

/// One folder of the library's tree. The library root itself is not a node: top-level
/// folders have `parentID == nil`. Items directly in the root belong to no node.
public struct DirNode: Sendable, Equatable, Identifiable {
    public var id: Int64
    public var parentID: Int64?
    public var name: String
    /// Path relative to the library root, "/"-separated, no leading slash.
    public var path: String
    /// 1 for a top-level folder.
    public var depth: Int
    /// Items directly in this folder.
    public var directCount: Int
    /// Items in this folder and every folder below it.
    public var subtreeCount: Int
}

public enum ItemSort: String, Codable, Sendable, CaseIterable {
    case newestFirst, oldestFirst, name

    public var title: String {
        switch self {
        case .newestFirst: return "Newest First"
        case .oldestFirst: return "Oldest First"
        case .name: return "Name"
        }
    }

    public var isByDate: Bool { self != .name }
}

/// The SQLite index of one library, shared between the scanner and the UI.
///
/// Three connections to the same WAL database, each serialised on its own lock: the **writer**
/// (the scanner, and the few edits the UI makes), a read-only one for **lists** (everything a view
/// shows: items, counts, facets, summary) and a read-only one for **lookups** (one image's detail).
/// A reader never waits for the writer, so arrowing through images and reloading the grid stay
/// quick while a scan writes; a lookup never waits for a long list query either.
public final class LibraryIndex: @unchecked Sendable {
    static let schemaVersion = 5

    final class Connection: @unchecked Sendable {
        let db: SQLiteDB
        private let lock = NSLock()
        init(_ db: SQLiteDB) { self.db = db }
        func sync<T>(_ body: (SQLiteDB) throws -> T) rethrows -> T {
            lock.lock()
            defer { lock.unlock() }
            return try body(db)
        }
    }

    let writer: Connection
    private(set) var lists: Connection
    private(set) var lookups: Connection
    private var db: SQLiteDB { writer.db }
    /// Folder path to `dirs.id`. Only touched under the writer's lock (or during migration).
    private var dirCache: [String: Int64] = [:]
    /// The last month histogram, valid while the database has not changed.
    var histogramCache: (key: String, version: Int64, months: [MonthCount])?

    public init(url: URL) throws {
        // An index file that predates the creation-date key tells us when the
        // library was first opened; a new file is created now.
        let existingDate = FileManager.default.fileExists(atPath: url.path)
            ? (try? url.resourceValues(forKeys: [.creationDateKey]).creationDate) : nil
        let main = try SQLiteDB(path: url.path)
        writer = Connection(main)
        try main.exec("PRAGMA journal_mode=WAL; PRAGMA synchronous=NORMAL; PRAGMA foreign_keys=ON;")
        // Placeholders so every stored property is set before `migrate()` may throw.
        lists = writer
        lookups = writer
        try migrate()
        try main.run("INSERT OR IGNORE INTO library(key, value) VALUES('created_at', ?)",
                     [String((existingDate ?? Date()).timeIntervalSince1970)])
        lists = Self.openReader(path: url.path) ?? writer
        lookups = Self.openReader(path: url.path) ?? writer
    }

    /// A reader that cannot be opened (an odd file system) is replaced by the writer: slower, still correct.
    private static func openReader(path: String) -> Connection? {
        guard let db = try? SQLiteDB(path: path, readOnly: true),
              (try? db.exec("PRAGMA temp_store=MEMORY;")) != nil else { return nil }
        return Connection(db)
    }

    private func sync<T>(_ body: () throws -> T) rethrows -> T {
        try writer.sync { _ in try body() }
    }

    // MARK: - Schema

    private func migrate() throws {
        try db.exec("""
        CREATE TABLE IF NOT EXISTS library(key TEXT PRIMARY KEY, value TEXT);
        CREATE TABLE IF NOT EXISTS items(
          id INTEGER PRIMARY KEY,
          rel_path TEXT UNIQUE NOT NULL,
          file_name TEXT NOT NULL,
          file_size INTEGER NOT NULL,
          file_mtime REAL NOT NULL,
          kind TEXT NOT NULL,
          width INTEGER, height INTEGER,
          created_at REAL,
          created_source TEXT,
          author TEXT,
          prompt_raw TEXT,
          prompt_text TEXT,
          params TEXT,
          aspect TEXT,
          job_id TEXT,
          xmp TEXT,
          meta_state INTEGER NOT NULL DEFAULT 0,
          thumb_pack INTEGER, thumb_offset INTEGER, thumb_length INTEGER,
          thumb_state INTEGER NOT NULL DEFAULT 0
        );
        CREATE INDEX IF NOT EXISTS items_meta ON items(meta_state);
        CREATE INDEX IF NOT EXISTS items_thumb ON items(thumb_state);
        CREATE VIRTUAL TABLE IF NOT EXISTS items_fts USING fts5(
          prompt_text, file_name, content='items', content_rowid='id', tokenize='unicode61 remove_diacritics 2');
        CREATE TRIGGER IF NOT EXISTS items_ai AFTER INSERT ON items BEGIN
          INSERT INTO items_fts(rowid, prompt_text, file_name) VALUES (new.id, new.prompt_text, new.file_name);
        END;
        CREATE TRIGGER IF NOT EXISTS items_ad AFTER DELETE ON items BEGIN
          INSERT INTO items_fts(items_fts, rowid, prompt_text, file_name) VALUES('delete', old.id, old.prompt_text, old.file_name);
        END;
        CREATE TRIGGER IF NOT EXISTS items_au AFTER UPDATE OF prompt_text, file_name ON items BEGIN
          INSERT INTO items_fts(items_fts, rowid, prompt_text, file_name) VALUES('delete', old.id, old.prompt_text, old.file_name);
          INSERT INTO items_fts(rowid, prompt_text, file_name) VALUES (new.id, new.prompt_text, new.file_name);
        END;
        """)
        var version = 1
        try db.query("SELECT value FROM library WHERE key = 'schema_version'") { version = Int($0.string(0) ?? "1") ?? 1 }
        if version < 2 {
            try db.transaction {
                for col in ["source TEXT", "orientation TEXT", "mj_version TEXT", "camera TEXT", "camera_json TEXT", "generator_json TEXT"] {
                    try db.exec("ALTER TABLE items ADD COLUMN \(col)")
                }
                try db.exec("""
                CREATE TABLE item_params(
                  item_id INTEGER NOT NULL REFERENCES items(id) ON DELETE CASCADE,
                  name TEXT NOT NULL, value TEXT NOT NULL, facet TEXT NOT NULL);
                CREATE INDEX item_params_item ON item_params(item_id);
                CREATE INDEX item_params_facet ON item_params(facet, item_id);
                CREATE INDEX items_source ON items(source);
                CREATE TABLE saved_searches(
                  id INTEGER PRIMARY KEY, name TEXT NOT NULL, color TEXT NOT NULL, folder TEXT,
                  position INTEGER NOT NULL, query TEXT NOT NULL);
                UPDATE items SET meta_state = 0;
                """)
                try db.run("INSERT OR REPLACE INTO library(key, value) VALUES('schema_version', '2')")
            }
        }
        if version < 3 {
            // Folder tree. Filled from the stored paths only: no disk is read, and thumbnails and
            // metadata are untouched.
            try db.transaction {
                try db.exec("""
                CREATE TABLE IF NOT EXISTS dirs(
                  id INTEGER PRIMARY KEY,
                  parent_id INTEGER,
                  name TEXT NOT NULL,
                  path TEXT UNIQUE NOT NULL,
                  depth INTEGER NOT NULL);
                CREATE INDEX IF NOT EXISTS dirs_parent ON dirs(parent_id);
                ALTER TABLE items ADD COLUMN dir_id INTEGER;
                """)
                _ = try ensureDir("")
                var rows: [(Int64, String)] = []
                try db.query("SELECT id, rel_path FROM items") { rows.append(($0.int(0), $0.string(1) ?? "")) }
                for (id, path) in rows {
                    try db.run("UPDATE items SET dir_id = ? WHERE id = ?", [try ensureDir(Self.dirPath(of: path)), id])
                }
                // Folder scope and the counts per folder: one index covers both.
                try db.exec("CREATE INDEX IF NOT EXISTS items_dir_sort ON items(dir_id, coalesce(created_at, file_mtime))")
                try db.run("INSERT OR REPLACE INTO library(key, value) VALUES('schema_version', '3')")
            }
        }
        if version < 4 {
            // One index that holds everything the grid, the counts, the facets and the summary read,
            // in date order: those queries walk it and never touch the wide rows (prompt, XMP). On a
            // 100k library it is about 15 MB and builds in a fraction of a second. It replaces the
            // plain date index. The name index gives the first rows of a name-sorted view at once.
            try db.transaction {
                try db.exec("""
                CREATE INDEX IF NOT EXISTS items_browse ON items(
                  coalesce(created_at, file_mtime), id, rel_path, width, height, thumb_pack, thumb_offset, thumb_length,
                  source, aspect, kind, orientation, mj_version, camera, file_size,
                  (prompt_raw IS NOT NULL AND prompt_raw != ''));
                CREATE INDEX IF NOT EXISTS items_name ON items(file_name COLLATE NOCASE);
                DROP INDEX IF EXISTS items_sort;
                """)
                try db.run("INSERT OR REPLACE INTO library(key, value) VALUES('schema_version', '4')")
            }
        }
        if version < 5 {
            // Each thumbnail's colours (`ThumbnailPlaceholder`, 32 bytes), in a table of their own:
            // the browse index and the grid's query stay exactly as they were, and the app reads this
            // table once per library. It starts empty; the colours of thumbnails made before are
            // filled in from the packs in the background (`PlaceholderBackfill`), no disk is read.
            try db.transaction {
                try db.exec("""
                CREATE TABLE IF NOT EXISTS item_placeholders(
                  item_id INTEGER PRIMARY KEY REFERENCES items(id) ON DELETE CASCADE,
                  colors BLOB NOT NULL);
                """)
                try db.run("INSERT OR REPLACE INTO library(key, value) VALUES('schema_version', '5')")
            }
        }
    }

    /// Refreshes the query planner's statistics (sampled, so cheap even on 100k rows). Without
    /// them SQLite guesses, and can walk a big filter or full-text index instead of the folder index.
    public func optimize() throws {
        try sync { try db.exec("PRAGMA analysis_limit=1000; PRAGMA optimize=0x10002;") }
    }

    // MARK: - Library key/value

    public func setValue(_ value: String?, forKey key: String) throws {
        try sync { try db.run("INSERT OR REPLACE INTO library(key, value) VALUES(?, ?)", [key, value]) }
    }

    public func value(forKey key: String) throws -> String? {
        try lookups.sync { db in
            var v: String?
            try db.query("SELECT value FROM library WHERE key = ?", [key]) { v = $0.string(0) }
            return v
        }
    }

    /// When this library was first opened on this Mac.
    public func createdAt() throws -> Date? {
        try value(forKey: "created_at").flatMap(Double.init).map { Date(timeIntervalSince1970: $0) }
    }

    // MARK: - Files

    public func knownFiles() throws -> [String: KnownFile] {
        try sync {
            var out: [String: KnownFile] = [:]
            let held = Self.onlineOnly
            try db.query("SELECT rel_path, file_size, file_mtime, meta_state, thumb_state FROM items") { r in
                let meta = r.int(3), thumb = r.int(4)
                out[r.string(0)!] = KnownFile(size: r.int(1), mtime: r.double(2) ?? 0,
                                              heldOnline: meta == held || meta == Self.dueAgainHeld || thumb == held,
                                              unread: meta == 0 || meta == Int64(Self.metaDueAgain) || thumb == 0)
            }
            return out
        }
    }

    // MARK: - Online-only files

    /// `meta_state` and `thumb_state` of a file that is online-only and was not read: it is listed (name,
    /// size, date) and waits, without counting as pending or failed, until it is on this Mac.
    public static let onlineOnly: Int64 = 4
    /// `meta_state` of a file read before, due a new read (`metaDueAgain`) and online-only now: what was
    /// read still shows, and the new read waits with it. Released, it is due again (3), not read (1).
    public static let dueAgainHeld: Int64 = 5

    /// Holds these files back: what was still to read waits as online-only. What was already read stays
    /// (an image read before the cloud took it back keeps its thumbnail and prompt); one due a new read
    /// keeps what it has.
    public func holdOnline(relPaths: [String]) throws {
        try holdOnline(column: "rel_path", relPaths)
    }

    public func holdOnline(ids: [Int64]) throws {
        try holdOnline(column: "id", ids)
    }

    private func holdOnline(column: String, _ keys: [Any]) throws {
        guard !keys.isEmpty else { return }
        try sync {
            try db.transaction {
                for k in keys {
                    try db.run("""
                    UPDATE items SET
                      meta_state = CASE meta_state WHEN 0 THEN \(Self.onlineOnly) WHEN \(Self.metaDueAgain) THEN \(Self.dueAgainHeld) ELSE meta_state END,
                      thumb_state = CASE thumb_state WHEN 0 THEN \(Self.onlineOnly) ELSE thumb_state END
                    WHERE \(column) = ?
                    """, [k])
                }
            }
        }
    }

    /// These files are on this Mac now (downloaded), or may be read anyway: what waited is pending again.
    public func releaseOnline(relPaths: [String]) throws {
        try releaseOnline(column: "rel_path", relPaths)
    }

    /// Returns how many of them were waiting: 0 means there is nothing new to read.
    @discardableResult
    public func releaseOnline(ids: [Int64]) throws -> Int {
        try releaseOnline(column: "id", ids)
    }

    @discardableResult
    private func releaseOnline(column: String, _ keys: [Any]) throws -> Int {
        guard !keys.isEmpty else { return 0 }
        return try sync {
            var released = 0
            try db.transaction {
                for k in keys {
                    try db.run("""
                    UPDATE items SET
                      meta_state = CASE meta_state WHEN \(Self.onlineOnly) THEN 0 WHEN \(Self.dueAgainHeld) THEN \(Self.metaDueAgain) ELSE meta_state END,
                      thumb_state = CASE thumb_state WHEN \(Self.onlineOnly) THEN 0 ELSE thumb_state END
                    WHERE \(column) = ? AND (meta_state IN (\(Self.onlineOnly), \(Self.dueAgainHeld)) OR thumb_state = \(Self.onlineOnly))
                    """, [k])
                    released += Int(db.changes)
                }
            }
            return released
        }
    }

    /// Whether the user asked for this library's online-only files to be downloaded and read.
    public func downloadsOnlineOnly() throws -> Bool {
        try value(forKey: "download_online_only") == "1"
    }

    /// Changes it; turning it on releases every waiting file, so the next scan reads them.
    public func setDownloadsOnlineOnly(_ on: Bool) throws {
        try setValue(on ? "1" : "0", forKey: "download_online_only")
        if on {
            try sync {
                try db.run("UPDATE items SET meta_state = 0 WHERE meta_state = \(Self.onlineOnly)")
                try db.run("UPDATE items SET meta_state = \(Self.metaDueAgain) WHERE meta_state = \(Self.dueAgainHeld)")
                try db.run("UPDATE items SET thumb_state = 0 WHERE thumb_state = \(Self.onlineOnly)")
            }
        }
    }

    /// How many files wait online-only, and how many bytes they would download.
    public func onlineOnlySummary() throws -> (count: Int, bytes: Int64) {
        try lists.sync { db in
            var out = (0, Int64(0))
            try db.query("SELECT count(*), coalesce(sum(file_size), 0) FROM items WHERE thumb_state = \(Self.onlineOnly)") { r in
                out = (Int(r.int(0)), r.int(1))
            }
            return out
        }
    }

    /// The items whose thumbnail waits online-only: the grid draws a cloud for them.
    public func onlineOnlyIDs() throws -> Set<Int64> {
        try lists.sync { db in
            var out = Set<Int64>()
            try db.query("SELECT id FROM items WHERE thumb_state = \(Self.onlineOnly)") { out.insert($0.int(0)) }
            return out
        }
    }

    /// Inserts new files; files whose size or mtime changed get their
    /// metadata and thumbnail reset to pending.
    public func upsertFiles(_ files: [FileRecord]) throws {
        try sync {
            try folderTransaction {
                for f in files {
                    let dir = try ensureDir(Self.dirPath(of: f.relPath))
                    try db.run("""
                    INSERT INTO items(rel_path, file_name, file_size, file_mtime, kind, dir_id) VALUES(?, ?, ?, ?, ?, ?)
                    ON CONFLICT(rel_path) DO UPDATE SET
                      file_size = excluded.file_size, file_mtime = excluded.file_mtime, kind = excluded.kind,
                      dir_id = excluded.dir_id,
                      meta_state = 0, thumb_state = 0, thumb_pack = NULL, thumb_offset = NULL, thumb_length = NULL
                    WHERE items.file_size != excluded.file_size OR items.file_mtime != excluded.file_mtime
                       OR items.dir_id IS NOT excluded.dir_id
                    """, [f.relPath, (f.relPath as NSString).lastPathComponent, f.size, f.mtime, f.kind.rawValue, dir])
                }
            }
        }
    }

    public func deleteFiles(relPaths: [String]) throws {
        try sync {
            try db.transaction {
                for p in relPaths { try db.run("DELETE FROM items WHERE rel_path = ?", [p]) }
            }
        }
    }

    // MARK: - Folders

    /// "a/b/c.png" -> "a/b"; a file in the root -> "".
    static func dirPath(of relPath: String) -> String {
        guard let i = relPath.lastIndex(of: "/") else { return "" }
        return String(relPath[..<i])
    }

    /// Finds or creates the folder row for `path` and every folder above it.
    private func ensureDir(_ path: String) throws -> Int64 {
        if let id = dirCache[path] { return id }
        var found: Int64?
        try db.query("SELECT id FROM dirs WHERE path = ?", [path]) { found = $0.int(0) }
        if let found { dirCache[path] = found; return found }
        var parent: Int64?
        var name = ""
        var depth = 0
        if !path.isEmpty {
            let parentPath = Self.dirPath(of: path)
            parent = try ensureDir(parentPath)
            name = path.lastIndex(of: "/").map { String(path[path.index(after: $0)...]) } ?? path
            depth = path.reduce(1) { $1 == "/" ? $0 + 1 : $0 }
        }
        try db.run("INSERT INTO dirs(parent_id, name, path, depth) VALUES(?, ?, ?, ?)", [parent, name, path, depth])
        let id = db.lastInsertRowID
        dirCache[path] = id
        return id
    }

    /// Records folders even when they hold no supported image (so empty folders show in the tree).
    public func upsertDirectories(_ paths: [String]) throws {
        try sync {
            try folderTransaction { for p in paths where !p.isEmpty { _ = try ensureDir(p) } }
        }
    }

    /// A transaction that may add folder rows. When it fails those rows are rolled back, so the ids
    /// remembered for them are forgotten too: kept, they would point at no folder, or later at
    /// another one that was given the same id.
    private func folderTransaction(_ body: () throws -> Void) throws {
        do {
            try db.transaction(body)
        } catch {
            dirCache.removeAll()
            throw error
        }
    }

    /// Stands for a folder that is not in the index: no item is in it.
    public static let missingFolder: Int64 = -1

    /// What to pass as `folder` to the view queries for a folder path: nil (the whole library) only
    /// when there is no path. A path that is no longer in the index (the folder was removed or
    /// renamed on disk) gives `missingFolder`, so the view is empty instead of showing everything.
    public func folderScope(forPath path: String?) -> Int64? {
        guard let path else { return nil }
        return (try? dirID(forPath: path)) ?? Self.missingFolder
    }

    /// Removes folder rows that are not in `keeping`, except folders that hold items (directly or
    /// below) and the folders above those. Only call this with a trustworthy listing.
    public func removeDirectories(keeping: Set<String>) throws {
        try sync {
            var dirs: [(id: Int64, path: String)] = []
            try db.query("SELECT id, path FROM dirs WHERE path != ''") { dirs.append(($0.int(0), $0.string(1) ?? "")) }
            var keep = keeping
            try db.query("SELECT d.path FROM dirs d WHERE EXISTS (SELECT 1 FROM items WHERE items.dir_id = d.id)") { r in
                var p = r.string(0) ?? ""
                while !p.isEmpty, keep.insert(p).inserted { p = Self.dirPath(of: p) }
            }
            // Ancestors of listed folders are part of any real listing, but be safe.
            for p in keeping { var q = Self.dirPath(of: p); while !q.isEmpty, keep.insert(q).inserted { q = Self.dirPath(of: q) } }
            let doomed = dirs.filter { !keep.contains($0.path) }
            guard !doomed.isEmpty else { return }
            try db.transaction {
                for d in doomed { try db.run("DELETE FROM dirs WHERE id = ?", [d.id]); dirCache[d.path] = nil }
            }
        }
    }

    public func dirID(forPath path: String) throws -> Int64? {
        try lookups.sync { db in
            var id: Int64?
            try db.query("SELECT id FROM dirs WHERE path = ?", [path]) { id = $0.int(0) }
            return id
        }
    }

    /// Every folder with its counts, in no particular order. Built from one grouped read of the
    /// folder index and an in-memory roll-up, so it stays cheap on 100k items.
    public func directoryTree() throws -> [DirNode] {
        try lists.sync { db in
            var direct: [Int64: Int] = [:]
            try db.query("SELECT dir_id, count(*) FROM items WHERE dir_id IS NOT NULL GROUP BY dir_id") { direct[$0.int(0)] = Int($0.int(1)) }
            var rootID: Int64 = -1
            try db.query("SELECT id FROM dirs WHERE path = ''") { rootID = $0.int(0) }
            var nodes: [DirNode] = []
            try db.query("SELECT id, parent_id, name, path, depth FROM dirs WHERE path != '' ORDER BY id") { r in
                let parent = r.intOrNil(1).map(Int64.init)
                nodes.append(DirNode(id: r.int(0), parentID: parent == rootID ? nil : parent, name: r.string(2) ?? "",
                                     path: r.string(3) ?? "", depth: Int(r.int(4)),
                                     directCount: direct[r.int(0)] ?? 0, subtreeCount: direct[r.int(0)] ?? 0))
            }
            var position: [Int64: Int] = [:]
            for (i, n) in nodes.enumerated() { position[n.id] = i }
            // Deepest first, so each folder's total is complete before it is added to its parent.
            for i in nodes.indices.sorted(by: { nodes[$0].depth > nodes[$1].depth }) {
                if let p = nodes[i].parentID, let pi = position[p] { nodes[pi].subtreeCount += nodes[i].subtreeCount }
            }
            return nodes
        }
    }

    // MARK: - Metadata

    /// `meta_state` values: 0 pending, 1 read, 2 failed, 3 read but due a new read (after a detection
    /// update): its stored metadata keeps showing, and a failed re-read keeps it; 4 `onlineOnly` and
    /// 5 `dueAgainHeld`, the same two waiting for a file in the cloud.
    static let metaDueAgain = 3

    /// The version of source detection the stored metadata was read with. 2 added Content
    /// Credentials (OpenAI, Google, Firefly, other AI) and the PNG walker that skips large chunks.
    static let detectionVersion = 2

    /// Once per library, after an update of the detection: images read before it whose source may
    /// read differently now are read again by the scan (their thumbnails and, until then, their stored
    /// metadata stay). Only those that can change: no known source, Midjourney by its XMP mark only,
    /// photos of phones that sign C2PA or with an AI or C2PA mark in their XMP, and PNGs that failed on
    /// a large chunk (those had nothing stored, so they are plain pending). Runs in the scan, off the
    /// main thread, once the folder is known to be reachable. Returns how many.
    @discardableResult
    public func queueDetectionUpdate() throws -> Int {
        try sync {
            var version = 1
            try db.query("SELECT value FROM library WHERE key = 'detection_version'") { version = Int($0.string(0) ?? "1") ?? 1 }
            guard version < Self.detectionVersion else { return 0 }
            var changed = 0
            try db.transaction {
                try db.run("""
                UPDATE items SET meta_state = \(Self.metaDueAgain)
                WHERE meta_state = 1 AND kind IN ('png', 'jpeg', 'webp') AND (
                         source = 'unknown'
                      OR (source = 'midjourney' AND (prompt_raw IS NULL OR prompt_raw = ''))
                      OR (source = 'camera' AND (camera LIKE 'Google%' OR camera LIKE 'Samsung%'
                                                 OR xmp LIKE '%c2pa%' OR xmp LIKE '%AlgorithmicMedia%')))
                """)
                changed = Int(db.changes)
                try db.run("UPDATE items SET meta_state = 0 WHERE meta_state = 2 AND kind = 'png'")
                changed += Int(db.changes)
                try db.run("INSERT OR REPLACE INTO library(key, value) VALUES('detection_version', ?)", [String(Self.detectionVersion)])
            }
            return changed
        }
    }

    public func pendingMetadata(limit: Int) throws -> [PendingItem] {
        try pending(state: "meta_state", limit: limit, alsoDue: true)
    }

    public func saveMetadata(id: Int64, _ m: ItemMetadata?) throws {
        try saveMetadata([(id, m)])
    }

    /// Saves a batch of results in one transaction. `nil` marks a failure.
    public func saveMetadata(_ batch: [(id: Int64, metadata: ItemMetadata?)]) throws {
        let enc = JSONEncoder()
        try sync {
            try db.transaction {
                for (id, m) in batch {
                    guard let m else {
                        // A re-read that fails keeps what was read before (its source included).
                        try db.run("""
                        UPDATE items SET source = CASE WHEN meta_state = \(Self.metaDueAgain) THEN source ELSE 'unknown' END,
                          meta_state = CASE WHEN meta_state = \(Self.metaDueAgain) THEN 1 ELSE 2 END WHERE id = ?
                        """, [id])
                        continue
                    }
                    let p = m.prompt
                    let params = p.flatMap { try? String(data: enc.encode($0.parameters), encoding: .utf8) }
                    let cam = m.camera.flatMap { try? String(data: enc.encode($0), encoding: .utf8) }
                    let gen = m.generator.flatMap { try? String(data: enc.encode($0), encoding: .utf8) }
                    try db.run("""
                    UPDATE items SET width = ?, height = ?, created_at = ?, created_source = ?, author = ?,
                      prompt_raw = ?, prompt_text = ?, params = ?, aspect = ?, job_id = ?, xmp = ?, meta_state = 1,
                      source = ?, orientation = ?, mj_version = ?, camera = ?, camera_json = ?, generator_json = ?
                    WHERE id = ?
                    """, [m.width, m.height, m.createdAt?.timeIntervalSince1970, m.createdSource.rawValue, m.author,
                          m.promptRaw, m.promptText, params, m.aspect, p?.jobID, m.xmp,
                          m.source.rawValue, m.orientation?.rawValue, m.mjVersion, m.camera?.camera, cam, gen, id])
                    try db.run("DELETE FROM item_params WHERE item_id = ?", [id])
                    for param in p?.parameters ?? [] where !["ar", "aspect", "v", "version", "niji"].contains(param.name) {
                        try db.run("INSERT INTO item_params(item_id, name, value, facet) VALUES(?, ?, ?, ?)",
                                   [id, param.name, param.value, paramFacetKey(param)])
                    }
                }
            }
        }
    }

    // MARK: - Thumbnails

    public func pendingThumbnails(limit: Int) throws -> [PendingItem] {
        try pending(state: "thumb_state", limit: limit)
    }

    public func pendingThumbnails(ids: [Int64]) throws -> [PendingItem] {
        guard !ids.isEmpty else { return [] }
        return try sync {
            var out: [PendingItem] = []
            // One bound JSON array, so the SQL text is constant and the statement is cached once.
            let list = "[" + ids.map(String.init).joined(separator: ",") + "]"
            try db.query("SELECT id, rel_path, kind, file_mtime FROM items WHERE thumb_state = 0 AND id IN (SELECT value FROM json_each(?))", [list]) { r in
                out.append(PendingItem(id: r.int(0), relPath: r.string(1)!, kind: ItemKind(rawValue: r.string(2)!) ?? .other, mtime: r.double(3) ?? 0))
            }
            return out
        }
    }

    public func saveThumbnail(id: Int64, _ loc: ThumbnailLocation?, placeholder: ThumbnailPlaceholder? = nil) throws {
        try saveThumbnails([(id, loc, placeholder)])
    }

    /// Records a batch of thumbnails in one transaction. `nil` marks a failure.
    public func saveThumbnails(_ batch: [(id: Int64, location: ThumbnailLocation?)]) throws {
        try saveThumbnails(batch.map { ($0.id, $0.location, nil) })
    }

    /// Records a batch of thumbnails, each with its colours when they are known, in one transaction.
    public func saveThumbnails(_ batch: [(id: Int64, location: ThumbnailLocation?, placeholder: ThumbnailPlaceholder?)]) throws {
        guard !batch.isEmpty else { return }
        try sync {
            try db.transaction {
                for (id, loc, placeholder) in batch {
                    if let loc {
                        try db.run("UPDATE items SET thumb_pack = ?, thumb_offset = ?, thumb_length = ?, thumb_state = 1 WHERE id = ?",
                                   [loc.pack, loc.offset, loc.length, id])
                        if let placeholder {
                            try db.run("INSERT OR REPLACE INTO item_placeholders(item_id, colors) VALUES(?, ?)", [id, placeholder.data])
                        }
                    } else {
                        try db.run("UPDATE items SET thumb_state = 2 WHERE id = ?", [id])
                    }
                }
            }
        }
    }

    // MARK: - Placeholders

    /// Every thumbnail's colours, by item. One pass over a small table (about 4 MB per 100 000
    /// items, 30 ms); the app reads it once when a library opens, off the main thread. It goes
    /// through the lookup connection, so the grid's first rows never wait for it.
    public func placeholders() throws -> [Int64: ThumbnailPlaceholder] {
        try lookups.sync { db in
            var count = 0
            try db.query("SELECT count(*) FROM item_placeholders") { count = Int($0.int(0)) }
            var out: [Int64: ThumbnailPlaceholder] = [:]
            out.reserveCapacity(count)
            try db.query("SELECT item_id, colors FROM item_placeholders") { r in
                if let p = r.data(1).flatMap(ThumbnailPlaceholder.init(data:)) { out[r.int(0)] = p }
            }
            return out
        }
    }

    /// Thumbnails made before placeholders existed: where each one is in the packs.
    public func thumbnailsWithoutPlaceholder() throws -> [(id: Int64, location: ThumbnailLocation)] {
        try lookups.sync { db in
            var out: [(id: Int64, location: ThumbnailLocation)] = []
            try db.query("""
            SELECT id, thumb_pack, thumb_offset, thumb_length FROM items INDEXED BY items_browse
            WHERE thumb_pack IS NOT NULL AND id NOT IN (SELECT item_id FROM item_placeholders)
            """) { r in
                out.append((r.int(0), ThumbnailLocation(pack: Int(r.int(1)), offset: r.int(2), length: Int(r.int(3)))))
            }
            return out
        }
    }

    /// Saves colours worked out from thumbnails that already exist. An item that was deleted or
    /// whose thumbnail was reset meanwhile is skipped.
    public func savePlaceholders(_ batch: [(id: Int64, placeholder: ThumbnailPlaceholder)]) throws {
        guard !batch.isEmpty else { return }
        try sync {
            try db.transaction {
                for (id, placeholder) in batch {
                    try db.run("""
                    INSERT OR REPLACE INTO item_placeholders(item_id, colors)
                    SELECT id, ? FROM items WHERE id = ? AND thumb_state = 1
                    """, [placeholder.data, id])
                }
            }
        }
    }

    public func thumbnailLocation(id: Int64) throws -> ThumbnailLocation? {
        try lookups.sync { db in
            var loc: ThumbnailLocation?
            try db.query("SELECT thumb_pack, thumb_offset, thumb_length FROM items WHERE id = ? AND thumb_state = 1", [id]) { r in
                loc = ThumbnailLocation(pack: Int(r.int(0)), offset: r.int(1), length: Int(r.int(2)))
            }
            return loc
        }
    }

    private func pending(state: String, limit: Int, alsoDue: Bool = false) throws -> [PendingItem] {
        try sync {
            var out: [PendingItem] = []
            let which = alsoDue ? "\(state) IN (0, \(Self.metaDueAgain))" : "\(state) = 0"
            try db.query("SELECT id, rel_path, kind, file_mtime FROM items WHERE \(which) ORDER BY id LIMIT ?", [limit]) { r in
                out.append(PendingItem(id: r.int(0), relPath: r.string(1)!, kind: ItemKind(rawValue: r.string(2)!) ?? .other, mtime: r.double(3) ?? 0))
            }
            return out
        }
    }
}
