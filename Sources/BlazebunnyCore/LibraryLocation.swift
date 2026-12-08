import Foundation
import CryptoKit

/// Where a library's data lives on this Mac, and its stable identity.
public enum LibraryLocation {
    public static var defaultBase: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Blazebunny/Libraries", isDirectory: true)
    }

    /// Volume UUID (or volume name when there is none) plus the folder's path
    /// relative to the volume root, hashed. The same disk mounted elsewhere
    /// gives the same id.
    public static func libraryID(for folder: URL) -> String {
        let folder = folder.standardizedFileURL.resolvingSymlinksInPath()
        let values = try? folder.resourceValues(forKeys: [.volumeUUIDStringKey, .volumeURLKey, .volumeNameKey])
        let volumePath = values?.volume?.standardizedFileURL.path ?? "/"
        var rel = folder.path
        if rel.hasPrefix(volumePath) { rel = String(rel.dropFirst(volumePath.count)) }
        rel = rel.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        let volume = values?.volumeUUIDString ?? "name:" + (values?.volumeName ?? "unknown")
        let digest = SHA256.hash(data: Data((volume + "\u{0}" + rel).utf8))
        return digest.prefix(10).map { String(format: "%02x", $0) }.joined()
    }

    /// Where the library of `folder` keeps its data under `base`.
    ///
    /// A folder that cannot be reached (its disk is not connected, or it was moved) has no volume to
    /// ask, so its id would come out different from the one it had when it was indexed, and the
    /// library would open empty instead of showing its index. Such a folder is looked up among the
    /// libraries already in `base`, by the folder path each index remembers.
    public static func directory(for folder: URL, base: URL = defaultBase) -> URL {
        let computed = base.appendingPathComponent(libraryID(for: folder), isDirectory: true)
        if (try? folder.checkResourceIsReachable()) == true { return computed }
        return existingDirectory(forRoot: folder, base: base) ?? computed
    }

    /// The library in `base` whose index was made for `folder`, if there is one. With several (an
    /// empty one may have been left by an earlier open while the folder was away), the largest index.
    static func existingDirectory(forRoot folder: URL, base: URL) -> URL? {
        let fm = FileManager.default
        guard let children = try? fm.contentsOfDirectory(at: base, includingPropertiesForKeys: nil) else { return nil }
        let wanted = comparablePath(folder.path)
        var best: (url: URL, size: Int64)?
        for child in children {
            let index = child.appendingPathComponent("index.sqlite")
            guard let size = (try? fm.attributesOfItem(atPath: index.path))?[.size] as? NSNumber,
                  let db = try? SQLiteDB(path: index.path, readOnly: true) else { continue }
            var root: String?
            try? db.query("SELECT value FROM library WHERE key = 'root_path'") { root = $0.string(0) }
            guard let root, comparablePath(root) == wanted else { continue }
            if best == nil || size.int64Value > best!.size { best = (child, size.int64Value) }
        }
        return best?.url
    }

    /// The same folder may be written with or without `/private` in front (`/tmp`, `/var`).
    private static func comparablePath(_ path: String) -> String {
        var p = path
        if p.hasPrefix("/private/") { p.removeFirst("/private".count) }
        while p.count > 1, p.hasSuffix("/") { p.removeLast() }
        return p
    }
}

/// An opened library: its index and thumbnails.
public final class Library: @unchecked Sendable {
    public let root: URL
    public let directory: URL
    public let index: LibraryIndex
    public let thumbnails: ThumbnailStore

    public init(root: URL, base: URL = LibraryLocation.defaultBase) throws {
        self.root = root
        directory = LibraryLocation.directory(for: root, base: base)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        index = try LibraryIndex(url: directory.appendingPathComponent("index.sqlite"))
        thumbnails = try ThumbnailStore.shared(directory: directory)
        try index.setValue(root.path, forKey: "root_path")
    }
}
