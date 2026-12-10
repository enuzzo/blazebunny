import Foundation
import ImageIO
import UniformTypeIdentifiers
import CoreGraphics
import Testing
@testable import BlazebunnyCore

/// Content Credentials (C2PA) and IPTC marks. The stores are made up: plain bytes shaped like a JUMBF
/// box with the names a real one carries, never a real image's.
struct ContentCredentialsTests {
    let fileDate = Date(timeIntervalSince1970: 1_700_000_000)
    static let aiMark = "http://cv.iptc.org/newscodes/digitalsourcetype/trainedAlgorithmicMedia"

    /// A stand-in for a C2PA manifest store: a JUMBF-looking header, then the given names.
    func store(_ names: String...) -> Data {
        var d = Data([0, 0, 0, 0x40]) + Data("jumbjumd".utf8) + Data("c2pa".utf8) + Data([0, 0x11, 0])
        for n in names { d += Data([0xA1, 0x60]) + Data(n.utf8) + Data([0]) }
        return d
    }

    func write(_ data: Data, ext: String) throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("bb-c2pa-" + UUID().uuidString + "." + ext)
        try data.write(to: url)
        return url
    }

    /// A PNG with a `caBX` chunk right after IHDR, where the C2PA tools put it.
    func png(c2pa: Data?, text: [PNGFixture.TextChunk] = []) -> Data {
        let plain = PNGFixture.make(text: text)
        guard let c2pa else { return plain }
        let ihdrEnd = 8 + 8 + 13 + 4
        return plain.prefix(ihdrEnd) + PNGFixture.chunk("caBX", c2pa) + plain.suffix(from: ihdrEnd)
    }

    /// A JPEG (optionally with a camera's make and model) with the store in APP11 segments after SOI,
    /// split like the JPEG embedding does when it is larger than one segment.
    func jpeg(c2pa: Data?, make: String? = nil, model: String? = nil, segment: Int = 65_000) -> Data {
        let out = NSMutableData()
        let dest = CGImageDestinationCreateWithData(out, UTType.jpeg.identifier as CFString, 1, nil)!
        var props: [CFString: Any] = [:]
        if let make { props[kCGImagePropertyTIFFDictionary] = [kCGImagePropertyTIFFMake: make, kCGImagePropertyTIFFModel: model ?? make] }
        CGImageDestinationAddImage(dest, PNGFixture.image(width: 48, height: 32), props as CFDictionary)
        CGImageDestinationFinalize(dest)
        let plain = out as Data
        guard let c2pa else { return plain }
        var segments = Data()
        var rest = c2pa[...]
        var n: UInt32 = 1
        while !rest.isEmpty {
            // "JP", box instance, sequence number, then a slice of the store.
            let piece = rest.prefix(segment)
            rest = rest.dropFirst(piece.count)
            // Every segment after the first repeats the JUMBF box's header (LBox, TBox), as the spec says.
            let boxHeader = n > 1 ? PNGFixture.be32(UInt32(c2pa.count + 8)) + Data("jumb".utf8) : Data()
            let payload = Data("JP".utf8) + Data([0, 1]) + PNGFixture.be32(n) + boxHeader + piece
            n += 1
            segments += Data([0xFF, 0xEB, UInt8((payload.count + 2) >> 8), UInt8((payload.count + 2) & 0xFF)]) + payload
        }
        return plain.prefix(2) + segments + plain.suffix(from: 2)
    }

    func read(_ data: Data, kind: ItemKind) throws -> ItemMetadata {
        let url = try write(data, ext: kind == .png ? "png" : "jpg")
        defer { try? FileManager.default.removeItem(at: url) }
        return try MetadataReader.read(url: url, kind: kind, fileDate: fileDate)
    }

    // MARK: - Who made it

    @Test func namesOnlyAIToolsCarryAreEnough() {
        #expect(ContentCredentials.maker(c2pa: [UInt8](store("ChatGPT", "OpenAI, L.L.C.")), xmp: nil) == .openAI)
        #expect(ContentCredentials.maker(c2pa: [UInt8](store("Adobe_Firefly", "Adobe Inc.")), xmp: nil) == .firefly)
    }

    @Test func aKnownIssuerNeedsAnAIMark() {
        // A Pixel signs every photo: without the AI source type it is a camera's credential.
        #expect(ContentCredentials.maker(c2pa: [UInt8](store("Google LLC", "Pixel Camera")), xmp: nil) == nil)
        #expect(ContentCredentials.maker(c2pa: [UInt8](store("Google LLC", Self.aiMark)), xmp: nil) == .google)
        #expect(ContentCredentials.maker(c2pa: nil, xmp: "<photoshop:Credit>Made with Google AI</photoshop:Credit>") == .google)
        #expect(ContentCredentials.maker(c2pa: nil, xmp: nil, credit: "Made with Google AI") == .google)
    }

    @Test func anUnknownAIToolIsOtherAIOnlyWithAStore() {
        #expect(ContentCredentials.maker(c2pa: [UInt8](store("Microsoft Corporation", Self.aiMark)), xmp: nil) == .otherAI)
        // An XMP mark alone is what Midjourney's downloads carry: left to its own rule.
        #expect(ContentCredentials.maker(c2pa: nil, xmp: "<Iptc4xmpExt:DigitalSourceType>\(Self.aiMark)</Iptc4xmpExt:DigitalSourceType>") == nil)
        // An editor's credential (no AI) says nothing.
        #expect(ContentCredentials.maker(c2pa: [UInt8](store("Adobe Photoshop", "Adobe Inc.")), xmp: nil) == nil)
    }

    // MARK: - Where each format keeps it

    @Test func aPNGWithCredentialsBeforeItsImage() throws {
        let m = try read(png(c2pa: store("ChatGPT", "OpenAI", Self.aiMark)), kind: .png)
        #expect(m.source == .openAI)
        #expect(m.source.isGenerated && m.source.isFromCredentials)
        #expect(m.width == 64 && m.height == 48)
    }

    @Test func aMidjourneyPromptWinsOverCredentials() throws {
        let prompt = PNGFixture.TextChunk(type: "tEXt", key: "Description", value: "a cat --v 7 Job ID: 00000000-0000-0000-0000-000000000000")
        let m = try read(png(c2pa: store("Google LLC", Self.aiMark), text: [prompt]), kind: .png)
        #expect(m.source == .midjourney)
    }

    @Test func aJPEGWithCredentialsInAPP11() throws {
        let m = try read(jpeg(c2pa: store("Google LLC", "Gemini", Self.aiMark)), kind: .jpeg)
        #expect(m.source == .google)
        #expect(m.width == 48 && m.height == 32)
    }

    @Test func aStoreSplitOverManyAPP11SegmentsIsReadWhole() throws {
        // The issuer sits after 150 KB of assertions (a thumbnail, say): three segments.
        let big = store("c2pa.thumbnail") + Data(repeating: 0x55, count: 150_000) + store("OpenAI")
        let m = try read(jpeg(c2pa: big), kind: .jpeg)
        #expect(m.source == .openAI)
    }

    @Test func aNameSplitAcrossTwoSegmentsIsFound() throws {
        // "OpenAI" straddles the end of the first segment.
        let lead = Data(repeating: 0x55, count: 1_000 - 3)
        let m = try read(jpeg(c2pa: lead + Data("OpenAI".utf8) + Data(repeating: 0x55, count: 500), segment: 1_000), kind: .jpeg)
        #expect(m.source == .openAI)
    }

    @Test func aPromptThatNamesAToolDoesNotDecide() {
        let xmp = """
        <x:xmpmeta xmlns:x="adobe:ns:meta/"><rdf:RDF><rdf:Description
          Iptc4xmpExt:DigitalSourceType="http://cv.iptc.org/newscodes/digitalsourcetype/trainedAlgorithmicMedia">
          <dc:description><rdf:Alt><rdf:li>Gemini twins in a field, imagen de estudio</rdf:li></rdf:Alt></dc:description>
        </rdf:Description></rdf:RDF></x:xmpmeta>
        """
        #expect(ContentCredentials.maker(c2pa: nil, xmp: xmp) == nil)
        let credited = xmp.replacingOccurrences(of: "<dc:description>", with: "<photoshop:Credit>Made with Google AI</photoshop:Credit><dc:description>")
        #expect(ContentCredentials.maker(c2pa: nil, xmp: credited) == .google)
    }

    @Test func aPhotoSignedByItsCameraStaysAPhoto() throws {
        let m = try read(jpeg(c2pa: store("Google LLC", "Pixel Camera"), make: "Google", model: "Pixel 9 Pro"), kind: .jpeg)
        #expect(m.source == .camera)
        #expect(m.camera?.camera == "Google Pixel 9 Pro")
    }

    @Test func anAIEditOfAPhotoStaysAPhoto() throws {
        // Magic Editor, Generative Fill: still the user's photo, so it stays in Photos.
        let edited = try read(jpeg(c2pa: store("Google LLC", "http://cv.iptc.org/newscodes/digitalsourcetype/compositeWithTrainedAlgorithmicMedia"),
                                   make: "Google", model: "Pixel 9 Pro"), kind: .jpeg)
        #expect(edited.source == .camera)
        let filled = try read(jpeg(c2pa: store("Adobe_Firefly", "Adobe Inc."), make: "Canon", model: "EOS R5"), kind: .jpeg)
        #expect(filled.source == .camera)
        // Without a camera the composite is the tool's.
        #expect(ContentCredentials.maker(c2pa: [UInt8](store("Google LLC", "compositeWithTrainedAlgorithmicMedia")), xmp: nil) == .google)
    }

    @Test func aWebPKeepsItsStoreInAC2PAChunk() throws {
        func chunk(_ fourcc: String, _ body: Data) -> Data {
            let n = UInt32(body.count)
            return Data(fourcc.utf8) + Data([UInt8(n & 0xFF), UInt8((n >> 8) & 0xFF), UInt8((n >> 16) & 0xFF), UInt8(n >> 24)])
                + body + (body.count % 2 == 1 ? Data([0]) : Data())
        }
        let body = chunk("VP8X", Data(repeating: 0, count: 10)) + chunk("VP8L", Data(repeating: 7, count: 33))
            + chunk("C2PA", store("Adobe_Firefly"))
        let size = UInt32(4 + body.count)
        let webp = Data("RIFF".utf8) + Data([UInt8(size & 0xFF), UInt8((size >> 8) & 0xFF), UInt8((size >> 16) & 0xFF), UInt8(size >> 24)])
            + Data("WEBP".utf8) + body
        let url = try write(webp, ext: "webp")
        defer { try? FileManager.default.removeItem(at: url) }
        let found = try #require(ContentCredentials.manifest(url: url, kind: .webp))
        #expect(ContentCredentials.maker(c2pa: found, xmp: nil) == .firefly)
    }

    // MARK: - The PNG walker

    @Test func aHugeChunkBeforeTheTextIsSkippedNotFailed() throws {
        // 20 MB of private data before the text: once recorded as a failure (no size, no date).
        let data = PNGFixture.make(text: [.init(type: "tEXt", key: "Description", value: "after the big chunk")], padding: 20 << 20)
        let m = try read(data, kind: .png)
        #expect(m.width == 64 && m.height == 48)
        #expect(m.promptRaw == "after the big chunk")
    }

    @Test func aStoreTooLargeIsSkipped() throws {
        let m = try read(png(c2pa: store("OpenAI") + Data(repeating: 1, count: 9 << 20)), kind: .png)
        #expect(m.source == .unknown)
        #expect(m.width == 64)
    }
}

/// Libraries indexed before Content Credentials get the images that may read differently read again.
struct DetectionUpdateTests {
    @Test func onlyImagesThatMayChangeAreReadAgainAndOnlyOnce() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("bb-detect-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let idx = try LibraryIndex(url: dir.appendingPathComponent("index.sqlite"))
        let names: [(String, ItemKind)] = [("plain.png", .png), ("mj-xmp.jpg", .jpeg), ("mj-prompt.png", .png), ("pixel.jpg", .jpeg),
                                           ("canon.jpg", .jpeg), ("failed.png", .png), ("clip.mov", .mov), ("sd.png", .png)]
        try idx.upsertFiles(names.map { FileRecord(relPath: $0.0, size: 10, mtime: 1, kind: $0.1) })
        let ids = Dictionary(uniqueKeysWithValues: try idx.pendingMetadata(limit: 20).map { ($0.relPath, $0.id) })
        let mjPrompt = "a cat --v 7 Job ID: 00000000-0000-0000-0000-000000000000"
        try idx.saveMetadata([
            (ids["plain.png"]!, ItemMetadata(width: 1, height: 1, source: .unknown)),
            (ids["mj-xmp.jpg"]!, ItemMetadata(width: 1, height: 1, xmp: "trainedAlgorithmicMedia", source: .midjourney)),
            (ids["mj-prompt.png"]!, ItemMetadata(width: 1, height: 1, promptRaw: mjPrompt, source: .midjourney)),
            (ids["pixel.jpg"]!, ItemMetadata(width: 1, height: 1, source: .camera, camera: CameraInfo(camera: "Google Pixel 9 Pro"))),
            (ids["canon.jpg"]!, ItemMetadata(width: 1, height: 1, source: .camera, camera: CameraInfo(camera: "Canon EOS R5"))),
            (ids["failed.png"]!, nil),
            (ids["clip.mov"]!, ItemMetadata(width: 1, height: 1, source: .unknown)),
            (ids["sd.png"]!, ItemMetadata(width: 1, height: 1, promptRaw: "a castle", source: .stableDiffusion, generator: GeneratorInfo(tool: "A1111"))),
        ])
        #expect(try idx.pendingMetadata(limit: 20).isEmpty)

        #expect(try idx.queueDetectionUpdate() == 4)
        let again = Set(try idx.pendingMetadata(limit: 20).map(\.relPath))
        #expect(again == ["plain.png", "mj-xmp.jpg", "pixel.jpg", "failed.png"])

        // Until it is read again, a queued image still shows what was stored.
        #expect(try idx.detail(id: ids["pixel.jpg"]!)?.metadata?.camera?.camera == "Google Pixel 9 Pro")
        // A re-read that fails keeps what was there; a PNG that failed before has nothing to keep.
        try idx.saveMetadata([(ids["mj-xmp.jpg"]!, nil)])
        #expect(try idx.detail(id: ids["mj-xmp.jpg"]!)?.metadata?.source == .midjourney)

        // Read again, they are not queued a second time.
        try idx.saveMetadata(try idx.pendingMetadata(limit: 20).map { ($0.id, ItemMetadata(width: 1, height: 1, source: .unknown)) })
        #expect(try idx.queueDetectionUpdate() == 0)
        #expect(try idx.pendingMetadata(limit: 20).isEmpty)
    }
}
