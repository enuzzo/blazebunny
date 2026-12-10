import Foundation
import ImageIO
import UniformTypeIdentifiers
import Testing
@testable import BlazebunnyCore

/// The full-metadata reader, on files made in code with made-up values.
struct AllMetadataTests {
    func temp(_ ext: String) -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("bb-all-" + UUID().uuidString + "." + ext)
    }

    /// A JPEG with EXIF, TIFF, GPS and IPTC properties and one XMP tag.
    func photo() throws -> URL {
        let url = temp("jpg")
        let dest = try #require(CGImageDestinationCreateWithURL(url as CFURL, UTType.jpeg.identifier as CFString, 1, nil))
        let props: [CFString: Any] = [
            kCGImagePropertyTIFFDictionary: [kCGImagePropertyTIFFMake: "Demo", kCGImagePropertyTIFFModel: "Cam One"],
            kCGImagePropertyExifDictionary: [kCGImagePropertyExifFNumber: 2.8, kCGImagePropertyExifExposureTime: 0.004,
                                             kCGImagePropertyExifISOSpeedRatings: [100], kCGImagePropertyExifFlash: 16,
                                             kCGImagePropertyExifFocalLength: 26.0, kCGImagePropertyExifExposureProgram: 3,
                                             kCGImagePropertyExifDateTimeOriginal: "2024:05:01 12:30:00"],
            kCGImagePropertyGPSDictionary: [kCGImagePropertyGPSLatitude: 46.0037, kCGImagePropertyGPSLatitudeRef: "N",
                                            kCGImagePropertyGPSLongitude: 8.9511, kCGImagePropertyGPSLongitudeRef: "E",
                                            kCGImagePropertyGPSAltitude: 273.5],
            kCGImagePropertyIPTCDictionary: [kCGImagePropertyIPTCKeywords: ["lake", "fog"], kCGImagePropertyIPTCCity: "Test City"],
        ]
        let meta = CGImageMetadataCreateMutable()
        _ = CGImageMetadataSetValueWithPath(meta, nil, "xmp:CreatorTool" as CFString, "Demo Editor 2" as CFString)
        CGImageDestinationAddImageAndMetadata(dest, PNGFixture.image(width: 40, height: 30), meta, props as CFDictionary)
        #expect(CGImageDestinationFinalize(dest))
        return url
    }

    func field(_ groups: [MetadataGroup], _ title: String, _ label: String) -> String? {
        groups.first { $0.title == title }?.fields.first { $0.label == label }?.value
    }

    @Test func aPhotoShowsEveryGroupWithReadableValues() throws {
        let url = try photo()
        defer { try? FileManager.default.removeItem(at: url) }
        let g = AllMetadata.read(url: url, kind: .jpeg)
        let titles = g.map(\.title)
        for t in ["File", "Image", "EXIF", "TIFF", "Location", "IPTC"] { #expect(titles.contains(t), "missing \(t)") }
        #expect(field(g, "Image", "Width") == "40")
        #expect(field(g, "EXIF", "Aperture") == "f/2.8")
        #expect(field(g, "EXIF", "Shutter") == "1/250 s")
        #expect(field(g, "EXIF", "ISO") == "ISO 100")
        #expect(field(g, "EXIF", "Focal Length") == "26 mm")
        #expect(field(g, "EXIF", "Flash") == "Did not fire")
        #expect(field(g, "EXIF", "Exposure Program") == "Aperture priority")
        #expect(field(g, "EXIF", "Taken") == "2024-05-01 12:30:00")
        #expect(field(g, "TIFF", "Maker") == "Demo")
        #expect(field(g, "Location", "Coordinates") == "46.00370° N, 8.95110° E")
        #expect(field(g, "Location", "Altitude") == "273.5 m")
        #expect(field(g, "Location", "Latitude") == nil)   // in the coordinates already
        #expect(field(g, "IPTC", "Keywords") == "lake, fog")
        // What ImageIO echoes from EXIF as XMP ("14/5") is not shown twice.
        #expect(!(g.first { $0.title == "XMP" }?.fields.contains { $0.key.hasPrefix("exif:") || $0.value == "lake, fog" } ?? false))
        // The photographer's fields come first.
        let exif = try #require(g.first { $0.title == "EXIF" }).fields.map(\.label)
        #expect(exif.firstIndex(of: "Taken")! < exif.firstIndex(of: "Flash")!)
    }

    @Test func aGeneratedPNGShowsItsTextAndWhatItsCredentialsName() throws {
        // A made-up store: a claim generator and a software agent as CBOR text, an organisation in DER.
        func cbor(_ s: String) -> [UInt8] {
            let n = s.utf8.count
            return (n < 24 ? [UInt8(0x60 + n)] : [0x78, UInt8(n)]) + Array(s.utf8)
        }
        var store: [UInt8] = Array("jumbjumdc2pa".utf8)
        store += cbor("claim_generator") + cbor("Demo_Tool/1.0")
        store += cbor("action") + cbor("c2pa.created") + cbor("softwareAgent") + cbor("Demo Model")
        store += cbor("digitalSourceType") + cbor("http://cv.iptc.org/newscodes/digitalsourcetype/trainedAlgorithmicMedia")
        store += [0x06, 0x03, 0x55, 0x04, 0x0A, 0x0C, 9] + Array("Demo Inc.".utf8)
        let plain = PNGFixture.make(text: [.init(type: "tEXt", key: "Description", value: "a lantern in fog --v 7"),
                                           .init(type: "iTXt", key: "XML:com.adobe.xmp", value: "<x:xmpmeta xmlns:x=\"adobe:ns:meta/\"></x:xmpmeta>")])
        let ihdrEnd = 8 + 8 + 13 + 4
        let data = plain.prefix(ihdrEnd) + PNGFixture.chunk("caBX", Data(store)) + plain.suffix(from: ihdrEnd)
        let url = temp("png")
        try data.write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        let g = AllMetadata.read(url: url, kind: .png)
        #expect(field(g, "PNG text", "Description") == "a lantern in fog --v 7")
        #expect(field(g, "PNG text", "XMP packet") != nil)
        #expect(field(g, "Content Credentials", "Made with") == "Demo_Tool/1.0")
        #expect(field(g, "Content Credentials", "Software") == "Demo Model")
        #expect(field(g, "Content Credentials", "Actions") == "c2pa.created")
        #expect(field(g, "Content Credentials", "Source type") == "AI-generated")
        #expect(field(g, "Content Credentials", "Signed by") == "Demo Inc.")
        #expect(field(g, "Content Credentials", "Looks like") == "Other AI")
        // The prompt is shown once, under PNG text, not again under ImageIO's own PNG group.
        #expect(!(g.first { $0.title == "PNG" }?.fields.contains { $0.value.contains("lantern") } ?? false))
    }

    @Test func xmpTagsAreShownWithReadableNames() throws {
        let url = temp("jpg")
        defer { try? FileManager.default.removeItem(at: url) }
        let dest = try #require(CGImageDestinationCreateWithURL(url as CFURL, UTType.jpeg.identifier as CFString, 1, nil))
        let meta = CGImageMetadataCreateMutable()
        #expect(CGImageMetadataSetValueWithPath(meta, nil, "xmp:CreatorTool" as CFString, "Demo Editor 2" as CFString))
        #expect(CGImageMetadataSetValueWithPath(meta, nil, "photoshop:Credit" as CFString, "Made with Demo" as CFString))
        CGImageDestinationAddImageAndMetadata(dest, PNGFixture.image(width: 40, height: 30), meta, nil)
        #expect(CGImageDestinationFinalize(dest))
        let g = AllMetadata.read(url: url, kind: .jpeg)
        #expect(field(g, "XMP", "Creator Tool") == "Demo Editor 2", "\(g.first { $0.title == "XMP" }?.fields ?? [])")
        // ImageIO also reads it as IPTC: shown once, wherever it lands.
        #expect(g.flatMap(\.fields).filter { $0.value == "Made with Demo" }.count == 1)
    }

    @Test func copiedTextHasATitleAndOneLinePerField() {
        let groups = [MetadataGroup(kind: .exif, title: "EXIF", fields: [.init(label: "Aperture", value: "f/2.8", key: "FNumber"),
                                                                        .init(label: "ISO", value: "ISO 100", key: "ISOSpeedRatings")]),
                      MetadataGroup(kind: .file, title: "File", fields: [.init(label: "Name", value: "a.jpg", key: "name")])]
        #expect(AllMetadata.text(groups) == "EXIF\nAperture: f/2.8\nISO: ISO 100\n\nFile\nName: a.jpg")
    }

    @Test func codedValuesBecomeWords() {
        #expect(AllMetadata.format("20240501", key: "DateCreated")?.text == "2024-05-01")
        #expect(AllMetadata.format("071200+0200", key: "TimeCreated")?.text == "07:12:00 +0200")
        #expect(AllMetadata.format([1, 0, 1], key: "JFIFVersion")?.text == "1.0.1")
        #expect(AllMetadata.format(0 as NSNumber, key: "sRGBIntent")?.text == "Perceptual")
        #expect(AllMetadata.sourceType("http://cv.iptc.org/newscodes/digitalsourcetype/compositeWithTrainedAlgorithmicMedia") == "Edited with AI")
    }

    @Test func aValueShownOnceIsNotRepeatedByALaterGroup() {
        let groups = AllMetadata.shownOnce([
            MetadataGroup(kind: .image, title: "Image", fields: [.init(label: "Width", value: "1024", key: "PixelWidth")]),
            MetadataGroup(kind: .exif, title: "EXIF", fields: [.init(label: "Width", value: "1024", key: "PixelXDimension")]),
        ])
        #expect(groups.map(\.title) == ["Image"])
    }

    @Test func whatTheInspectorShowsAboveIsCopiedButNotShownAgain() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("bb-above-\(UUID().uuidString).txt")
        try Data("hello".utf8).write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        let g = AllMetadata.fileGroup(url)
        #expect(g.shownFields.map(\.label).contains("Name") == false)
        #expect(g.shownFields.first { $0.label == "Size" }?.value == "5 bytes")
        #expect(AllMetadata.text([g]).contains("Name: " + url.lastPathComponent))
    }

    @Test func keysBecomeWords() {
        #expect(AllMetadata.label("FocalLength") == "Focal Length")
        #expect(AllMetadata.label("SubsecTimeOriginal") == "Subsec Time Original")
        #expect(AllMetadata.label("GPSVersion") == "GPS Version")
        #expect(AllMetadata.label("Contact Info") == "Contact Info")
        #expect(AllMetadata.label("photoshop_Credit") == "Photoshop Credit")
        #expect(AllMetadata.label("FocalLenIn35mmFilm") == "Focal length, 35 mm")
    }

    @Test func aVideoShowsItsFileOnly() throws {
        let url = temp("mov")
        try Data([0, 0, 0, 8]).write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        #expect(AllMetadata.read(url: url, kind: .mov).map(\.title) == ["File"])
    }
}
