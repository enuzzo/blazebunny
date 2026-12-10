import Foundation

/// Content Credentials (C2PA) and IPTC marks that tell which AI tool made an image.
///
/// The C2PA manifest store is found where each format keeps it (a PNG `caBX` chunk, JPEG APP11
/// segments, a WebP `C2PA` chunk) and only searched for plain names: the issuer in the signing
/// certificate, the tool in the claim, the IPTC "digital source type" in its actions. Nothing is
/// verified, so the app says an image *looks like* it came from a tool, never that it did.
/// Invisible watermarks (SynthID and the like) cannot be read this way.
public enum ContentCredentials {
    /// APP11 payloads stop being read past this much: a store is a few hundred KB at most.
    static let maxBytes = 8 << 20

    /// The C2PA store of a JPEG: the payloads of its APP11 segments, in order, up to the image data.
    static func jpegManifest(_ handle: FileHandle) throws -> [UInt8]? {
        var w = try ByteWindow(handle: handle, window: 64 << 10)
        guard let soi = try w.bytes(at: 0, count: 2), soi.first == 0xFF, soi.last == 0xD8 else { return nil }
        var off = 2
        var out: [UInt8] = []
        while let marker = try w.bytes(at: off, count: 4), marker.first == 0xFF {
            let code = marker[marker.startIndex + 1]
            // Fill bytes, and markers that carry no length.
            if code == 0xFF { off += 1; continue }
            if code == 0xD8 || (0xD0...0xD7).contains(code) || code == 0x01 { off += 2; continue }
            // Start of scan: the image data follows, and no metadata after it is read.
            if code == 0xDA || code == 0xD9 { break }
            let length = marker.be16(2)
            guard length >= 2 else { break }
            if code == 0xEB, out.count + length <= maxBytes, let body = try w.bytes(at: off + 4, count: length - 2) {
                // "JP", box instance (2), sequence number (4), then the box; every segment after the
                // first repeats the box's 8-byte header (LBox, TBox). Both go, so a name split across
                // two segments is whole again.
                if body.count > 8, body.prefix(2).elementsEqual("JP".utf8) {
                    let sequence = body.be32(4)
                    out += body.dropFirst(sequence > 1 ? 16 : 8)
                } else {
                    out += body
                }
            }
            off += 2 + length
        }
        return out.isEmpty ? nil : out
    }

    /// The C2PA store of a WebP: the body of its `C2PA` chunk.
    static func webpManifest(_ handle: FileHandle) throws -> [UInt8]? {
        var w = try ByteWindow(handle: handle, window: 4096)
        guard let head = try w.bytes(at: 0, count: 12), Array(head.prefix(4)) == Array("RIFF".utf8),
              Array(head.suffix(4)) == Array("WEBP".utf8) else { return nil }
        var off = 12
        while let chunk = try w.bytes(at: off, count: 8) {
            let fourcc = String(decoding: chunk.prefix(4), as: UTF8.self)
            let length = Int(chunk.le32(4))
            if fourcc == "C2PA", length <= maxBytes { return try w.bytes(at: off + 8, count: length).map(Array.init) }
            off += 8 + length + (length & 1)
        }
        return nil
    }

    /// Reads the store of a file of `kind`, if the format has one. Never throws: a file that cannot
    /// be walked simply has no credentials.
    public static func manifest(url: URL, kind: ItemKind) -> [UInt8]? {
        guard kind == .jpeg || kind == .webp, let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        return (try? (kind == .jpeg ? jpegManifest(handle) : webpManifest(handle))) ?? nil
    }

    // MARK: - Who made it

    /// The IPTC digital source type of an image made by AI. Case-sensitive on purpose: the composite of
    /// a photo and AI ("compositeWithTrainedAlgorithmicMedia") has a capital T and is an edit, not this.
    static let generatedMark = "trainedAlgorithmicMedia"
    static let compositeMark = "compositeWithTrainedAlgorithmicMedia"
    static let openAIMarks = ["OpenAI", "ChatGPT", "GPT-4o", "gpt-image", "DALL-E", "DALL\u{00B7}E"]
    static let googleMarks = ["Made with Google AI", "Gemini", "Imagen", "Google LLC"]
    /// The XMP fields that say who made an image. Only these are searched: a prompt or caption elsewhere
    /// in the packet ("Gemini twins", "imagen" in Spanish) must never decide the source.
    static let creditFields = ["photoshop:Credit", "xmp:CreatorTool", "Iptc4xmpExt:DigitalSourceType", "plus:DigitalSourceType"]

    /// The tool an image looks like it came from, from its C2PA store, the credit fields of its XMP
    /// and its IPTC credit. Nil when nothing says it is AI-made: a camera or an editor also signs C2PA
    /// (a Pixel signs every photo as Google LLC), so a known issuer counts only with an AI mark, except
    /// names that only AI tools carry (Firefly, OpenAI). A photo (`hasCamera`) stays a photo unless it
    /// says it was generated whole: an AI edit (Magic Editor, Generative Fill) is still the user's photo.
    public static func maker(c2pa: [UInt8]?, xmp: String?, credit: String? = nil, hasCamera: Bool = false) -> ItemSource? {
        let store = c2pa.map { Data($0) } ?? Data()
        let text = (xmp.map { xmpCredits($0) } ?? []).joined(separator: "\n") + "\n" + (credit ?? "")
        func has(_ marks: [String], inStore: Bool = true, inText: Bool = true) -> Bool {
            marks.contains { mark in
                (inStore && store.range(of: Data(mark.utf8)) != nil) || (inText && text.contains(mark))
            }
        }
        let generated = has([generatedMark])
        let isAI = generated || has([compositeMark]) || text.contains("Made with Google AI")
        if hasCamera && !generated { return nil }
        if has(["Firefly"], inText: false) || (isAI && has(["Firefly"])) { return .firefly }
        if has(openAIMarks, inText: false) || (isAI && has(openAIMarks)) { return .openAI }
        guard isAI else { return nil }
        if has(googleMarks) { return .google }
        // AI by its own words, from a tool we do not name: only with a C2PA store, because an
        // XMP mark alone is what Midjourney's downloads carry (they keep their own rule).
        return c2pa == nil ? nil : .otherAI
    }

    /// The values of the credit fields of an XMP packet, as elements or as attributes.
    static func xmpCredits(_ xmp: String) -> [String] {
        creditFields.flatMap { name -> [String] in
            let n = NSRegularExpression.escapedPattern(for: name)
            let patterns = [n + #"\s*=\s*"([^"]*)""#, "<" + n + #"[^>]*>([\s\S]*?)</"# + n + ">"]
            return patterns.flatMap { p -> [String] in
                guard let re = try? NSRegularExpression(pattern: p) else { return [] }
                return re.matches(in: xmp, range: NSRange(xmp.startIndex..., in: xmp)).compactMap {
                    Range($0.range(at: 1), in: xmp).map { String(xmp[$0]) }
                }
            }
        }
    }
}
