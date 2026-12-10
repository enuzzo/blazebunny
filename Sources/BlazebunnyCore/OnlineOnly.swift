import Foundation
import Darwin

/// Files whose contents are kept in the cloud and not on this Mac (iCloud Drive with "Optimize Mac
/// Storage", Dropbox, Google Drive or OneDrive set to online-only). The Finder lists them with their
/// name, size and date, but opening one downloads it. A scan must not do that behind the user's back:
/// such files are listed from what the file system says and read only when the user asks.
public enum OnlineOnly {
    /// The flag APFS sets on a file whose data is not on the disk (`SF_DATALESS` in <sys/stat.h>).
    static let datalessFlag: UInt32 = 0x4000_0000

    /// True when the file's contents are not on this Mac. One `lstat`: it reads the file's record,
    /// never its contents, so it downloads nothing.
    public static func check(_ url: URL) -> Bool {
        var s = stat()
        guard lstat(url.path, &s) == 0 else { return false }
        return s.st_flags & datalessFlag != 0
    }

    /// Asks for the file's contents (the system downloads them) and waits until they are here or the
    /// read fails. Reads one byte: a dataless file is brought in whole when its data is first touched.
    /// Never writes. Call it off the main thread: a download can take a while.
    public static func download(_ url: URL) -> Bool {
        guard let h = try? FileHandle(forReadingFrom: url) else { return false }
        defer { try? h.close() }
        _ = try? h.read(upToCount: 1)
        return !check(url)
    }
}
