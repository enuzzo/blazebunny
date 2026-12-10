import Foundation

/// Reads a file's header region with as few reads as possible: one window at the start, grown when
/// a structure runs past it, replaced by a fresh read when a walker jumps far ahead (a skipped chunk).
/// Read-only: it only ever reads from the handle it is given.
struct ByteWindow {
    let handle: FileHandle
    let size: Int
    private(set) var start = 0
    private(set) var buffer: [UInt8] = []
    private let window: Int

    init(handle: FileHandle, window: Int = 4096) throws {
        self.handle = handle
        self.window = window
        size = Int(try handle.seekToEnd())
        try handle.seek(toOffset: 0)
    }

    /// `count` bytes at `offset`, or nil when the file ends before them.
    mutating func bytes(at offset: Int, count: Int) throws -> ArraySlice<UInt8>? {
        guard offset >= 0, count >= 0, offset + count <= size else { return nil }
        let end = offset + count
        if offset >= start, end <= start + buffer.count {
            return buffer[(offset - start)..<(end - start)]
        }
        if offset >= start, offset <= start + buffer.count {
            // Runs past the window: extend it, doubling (by 1 MB at most) to keep the reads few without
            // reading far into image data after a large chunk.
            let have = start + buffer.count
            let want = min(size, max(end, have + min(buffer.count, 1 << 20), start + window)) - have
            try handle.seek(toOffset: UInt64(have))
            buffer += try handle.read(upToCount: want).map([UInt8].init) ?? []
        } else {
            // Somewhere else (a jump past a skipped chunk): a fresh window there.
            start = offset
            try handle.seek(toOffset: UInt64(offset))
            buffer = try handle.read(upToCount: max(count, window)).map([UInt8].init) ?? []
        }
        guard end <= start + buffer.count else { return nil }
        return buffer[(offset - start)..<(end - start)]
    }
}

extension ArraySlice where Element == UInt8 {
    func be32(_ at: Int) -> UInt32 {
        let i = startIndex + at
        return UInt32(self[i]) << 24 | UInt32(self[i + 1]) << 16 | UInt32(self[i + 2]) << 8 | UInt32(self[i + 3])
    }

    func le32(_ at: Int) -> UInt32 {
        let i = startIndex + at
        return UInt32(self[i]) | UInt32(self[i + 1]) << 8 | UInt32(self[i + 2]) << 16 | UInt32(self[i + 3]) << 24
    }

    func be16(_ at: Int) -> Int {
        let i = startIndex + at
        return Int(self[i]) << 8 | Int(self[i + 1])
    }
}
