import Foundation
import Compression

/// Text metadata and pixel size of a PNG, read without decoding the image.
public struct PNGTextInfo: Sendable, Equatable {
    public var width: Int
    public var height: Int
    /// Keyword → value for every tEXt, zTXt and iTXt chunk before the first IDAT.
    public var text: [String: String]
    /// The C2PA manifest store (Content Credentials) of a `caBX` chunk before the first IDAT, as
    /// found: only searched for the names of its issuer and tool, never verified.
    public var c2pa: [UInt8]?

    public init(width: Int, height: Int, text: [String: String], c2pa: [UInt8]? = nil) {
        self.width = width
        self.height = height
        self.text = text
        self.c2pa = c2pa
    }
}

/// Reads PNG text chunks with as few bytes as possible: it starts with a small read, extends it
/// only when a chunk it needs runs past the window, and jumps over the chunks it does not need
/// (a large one costs a seek, not a read). It stops at the first IDAT, where image data begins.
public enum PNGTextReader {
    public enum Error: Swift.Error, Equatable {
        case notPNG
        case truncated
    }

    static let signature: [UInt8] = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]
    /// Text chunks are small; a bigger one is skipped (its text would not be shown anyway).
    static let maxText = 16 << 20
    /// A C2PA store holds certificates and maybe a small thumbnail: a few hundred KB at most in practice.
    static let maxC2PA = 8 << 20

    /// Reads from the start of `fileHandle`, never past the first IDAT header.
    public static func read(fileHandle: FileHandle, initialWindow: Int = 4096) throws -> PNGTextInfo {
        var w = try ByteWindow(handle: fileHandle, window: initialWindow)
        guard let sig = try w.bytes(at: 0, count: 8) else {
            // Shorter than a signature: the start of one is a cut PNG, anything else is not a PNG.
            let head = try w.bytes(at: 0, count: w.size).map(Array.init) ?? []
            throw signature.starts(with: head) ? Error.truncated : Error.notPNG
        }
        guard Array(sig) == signature else { throw Error.notPNG }
        var info = PNGTextInfo(width: 0, height: 0, text: [:])
        var off = 8
        while true {
            guard let header = try w.bytes(at: off, count: 8) else { throw Error.truncated }
            let length = Int(header.be32(0))
            let type = String(decoding: header.dropFirst(4), as: UTF8.self)
            if type == "IDAT" || type == "IEND" { return info }
            // The PNG limit is 2^31 - 1; anything above is not a PNG we can walk.
            guard length < 1 << 31 else { throw Error.notPNG }
            let isText = type == "tEXt" || type == "zTXt" || type == "iTXt"
            if type == "IHDR" || (isText && length <= maxText) || (type == "caBX" && length <= maxC2PA) {
                guard let body = try w.bytes(at: off + 8, count: length) else { throw Error.truncated }
                switch type {
                case "IHDR":
                    guard body.count >= 8 else { throw Error.truncated }
                    info.width = Int(body.be32(0))
                    info.height = Int(body.be32(4))
                case "caBX":
                    info.c2pa = Array(body)
                default:
                    if let (k, v) = decodeText(type: type, Array(body)) { info.text[k] = v }
                }
            }
            off += 8 + length + 4
        }
    }

    static func decodeText(type: String, _ body: [UInt8]) -> (String, String)? {
        guard let nul = body.firstIndex(of: 0) else { return nil }
        let key = String(decoding: body[0..<nul], as: UTF8.self)
        let rest = Array(body[(nul + 1)...])
        switch type {
        case "tEXt":
            return (key, latin1(rest))
        case "zTXt":
            guard rest.count >= 1, let raw = inflate(Array(rest[1...])) else { return nil }
            return (key, latin1(raw))
        case "iTXt":
            guard rest.count >= 2 else { return nil }
            let compressed = rest[0] == 1
            var p = 2
            // language tag, then translated keyword, each NUL-terminated
            for _ in 0..<2 {
                guard let z = rest[p...].firstIndex(of: 0) else { return nil }
                p = z + 1
            }
            let payload = Array(rest[p...])
            let textBytes = compressed ? inflate(payload) : payload
            guard let t = textBytes else { return nil }
            return (key, String(decoding: t, as: UTF8.self))
        default:
            return nil
        }
    }

    static func latin1(_ b: [UInt8]) -> String {
        String(b.map { Character(Unicode.Scalar($0)) })
    }

    /// Inflates a zlib stream (2-byte header, deflate data, Adler-32).
    static func inflate(_ zlib: [UInt8]) -> [UInt8]? {
        guard zlib.count > 2 else { return nil }
        let src = Array(zlib[2...])
        var cap = max(src.count * 8, 4096)
        while cap <= 64 << 20 {
            var out = [UInt8](repeating: 0, count: cap)
            let n = compression_decode_buffer(&out, cap, src, src.count, nil, COMPRESSION_ZLIB)
            if n == 0 { return nil }
            if n < cap { return Array(out[0..<n]) }
            cap *= 4
        }
        return nil
    }
}
