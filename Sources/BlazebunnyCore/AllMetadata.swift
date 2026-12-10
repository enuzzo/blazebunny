import Foundation
import ImageIO
import UniformTypeIdentifiers

/// One piece of metadata, ready to show and to copy.
public struct MetadataField: Sendable, Equatable, Identifiable {
    /// Unique inside its group: the key path it was read from.
    public var id: String { key }
    public var label: String
    public var value: String
    /// Where it was read from (`FNumber`, `xmp:CreatorTool`, `IPTC › Contact Info › City`), for the help tag.
    public var key: String
    /// Numbers and data are set in the mono face.
    public var isData: Bool
    /// The inspector already shows it above (the file's name and kind): left out of the section on
    /// screen, kept in what is copied.
    public var shownAbove = false

    public init(label: String, value: String, key: String, isData: Bool = false) {
        self.label = label
        self.value = value
        self.key = key
        self.isData = isData
    }
}

public struct MetadataGroup: Sendable, Equatable, Identifiable {
    /// What a group is about, so the inspector can give it an icon and, where it means something, a tint.
    public enum Kind: String, Sendable {
        case file, image, credentials, text, exif, tiff, location, iptc, xmp, maker, other
    }

    public var id: String { title }
    public var kind: Kind
    public var title: String
    public var fields: [MetadataField]
    /// What the section shows: the fields the inspector does not already show above. Copying takes all.
    public var shownFields: [MetadataField] { fields.filter { !$0.shownAbove } }

    public init(kind: Kind, title: String, fields: [MetadataField]) {
        self.kind = kind
        self.title = title
        self.fields = fields
    }
}

/// Every piece of metadata a file carries, read on demand for the one image the inspector shows:
/// the file itself, ImageIO's properties (EXIF, TIFF, GPS, IPTC, maker notes and the rest), every XMP
/// tag, PNG text chunks and what its Content Credentials name. Read-only, and never stored in the index.
public enum AllMetadata {
    public static func read(url: URL, kind: ItemKind) -> [MetadataGroup] {
        var groups: [MetadataGroup] = []
        groups.append(fileGroup(url))
        guard !kind.isVideo, let src = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary) else {
            return groups
        }
        let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [String: Any] ?? [:]
        groups.append(imageGroup(src, props))

        var store: [UInt8]?
        var pngText: [String: String] = [:]
        if kind == .png, let fh = try? FileHandle(forReadingFrom: url) {
            if let info = try? PNGTextReader.read(fileHandle: fh) { store = info.c2pa; pngText = info.text }
            try? fh.close()
        } else {
            store = ContentCredentials.manifest(url: url, kind: kind)
        }
        // The same inputs the scan gave `ContentCredentials.maker`, so "Looks like" agrees with the badge.
        let xmpText = pngText["XML:com.adobe.xmp"] ?? CGImageSourceCopyMetadataAtIndex(src, 0, nil)
            .flatMap { CGImageMetadataCreateXMPData($0, nil) }.flatMap { String(data: $0 as Data, encoding: .utf8) }
        let iptc = props[kCGImagePropertyIPTCDictionary as String] as? [String: Any]
        let tiff = props[kCGImagePropertyTIFFDictionary as String] as? [String: Any]
        let hasCamera = tiff?[kCGImagePropertyTIFFMake as String] != nil || tiff?[kCGImagePropertyTIFFModel as String] != nil
        if let g = credentialsGroup(store: store, xmp: xmpText, credit: iptc?[kCGImagePropertyIPTCCredit as String] as? String,
                                    hasCamera: hasCamera) { groups.append(g) }
        if !pngText.isEmpty { groups.append(textGroup(pngText)) }

        // ImageIO's dictionaries, in a fixed order, then any it has that we do not name.
        let known: [(String, MetadataGroup.Kind, String)] = [
            (kCGImagePropertyExifDictionary as String, .exif, "EXIF"),
            (kCGImagePropertyExifAuxDictionary as String, .exif, "EXIF, lens and body"),
            (kCGImagePropertyTIFFDictionary as String, .tiff, "TIFF"),
            (kCGImagePropertyGPSDictionary as String, .location, "Location"),
            (kCGImagePropertyIPTCDictionary as String, .iptc, "IPTC"),
        ]
        var used = Set<String>()
        for (key, k, title) in known {
            guard let dict = props[key] as? [String: Any] else { continue }
            used.insert(key)
            var fields = flatten(dict, prefix: [])
            if k == .location {
                let coords = coordinates(dict)
                if !coords.isEmpty {
                    let raw: Set<String> = ["Latitude", "LatitudeRef", "Longitude", "LongitudeRef"]
                    fields.removeAll { raw.contains($0.key) }
                }
                fields.insert(contentsOf: coords, at: 0)
            }
            if !fields.isEmpty { groups.append(MetadataGroup(kind: k, title: title, fields: fields)) }
        }
        // ImageIO also offers EXIF, TIFF, GPS and IPTC again as XMP tags (raw: "14/5" for f/2.8): only
        // what XMP adds is shown. A value counts as already shown only if those groups have it and it says
        // something on its own: a rating of 3 is not the EXIF file source 3.
        let echoed: Set<MetadataGroup.Kind> = [.exif, .tiff, .location, .iptc]
        let shown = Set(groups.filter { echoed.contains($0.kind) }.flatMap { $0.fields.map { $0.value.replacingOccurrences(of: "T", with: " ") } })
        if var g = xmpGroup(src) {
            g.fields.removeAll { f in
                let v = f.value.replacingOccurrences(of: "T", with: " ")
                return shown.contains(v) && (v.count > 3 || v.contains(where: \.isLetter))
            }
            if !g.fields.isEmpty { groups.append(g) }
        }
        let shownText = Set(pngText.values)
        for key in props.keys.sorted() where !used.contains(key) {
            guard let dict = props[key] as? [String: Any] else { continue }
            // ImageIO's {PNG} repeats the text chunks already shown whole under "PNG text".
            let fields = flatten(dict, prefix: []).filter { !shownText.contains($0.value) }
            guard !fields.isEmpty else { continue }
            let name = key.trimmingCharacters(in: CharacterSet(charactersIn: "{}"))
            if name.hasPrefix("Maker") {
                groups.append(MetadataGroup(kind: .maker, title: "Maker notes (\(name.dropFirst(5)))", fields: fields))
            } else {
                groups.append(MetadataGroup(kind: .other, title: name, fields: fields))
            }
        }
        return shownOnce(groups)
    }

    /// A field whose label and value an earlier group already shows (the size of a PNG under EXIF too,
    /// a credit under IPTC and XMP) is dropped; a group left empty goes with it.
    static func shownOnce(_ groups: [MetadataGroup]) -> [MetadataGroup] {
        var seen = Set<String>()
        return groups.compactMap { g in
            var g = g
            g.fields = g.fields.filter { seen.insert($0.label + "\u{1F}" + $0.value).inserted || g.kind == .file }
            return g.fields.isEmpty ? nil : g
        }
    }

    /// The groups as plain text: a title line, then one "label: value" line per field.
    public static func text(_ groups: [MetadataGroup]) -> String {
        groups.map { g in ([g.title] + g.fields.map(line)).joined(separator: "\n") }.joined(separator: "\n\n")
    }

    public static func line(_ f: MetadataField) -> String { "\(f.label): \(f.value)" }

    // MARK: - Groups

    public static func fileGroup(_ url: URL) -> MetadataGroup {
        var name = MetadataField(label: "Name", value: url.lastPathComponent, key: "name")
        name.shownAbove = true
        var f = [name]
        let keys: Set<URLResourceKey> = [.fileSizeKey, .creationDateKey, .contentModificationDateKey, .contentTypeKey]
        if let v = try? url.resourceValues(forKeys: keys) {
            if let type = v.contentType {
                var kind = MetadataField(label: "Kind", value: type.localizedDescription ?? type.identifier, key: "contentType")
                kind.shownAbove = true
                f.append(kind)
            }
            if let size = v.fileSize {
                // The inspector shows the rounded size; this is the exact one.
                f.append(MetadataField(label: "Size", value: "\(size.formatted()) bytes", key: "fileSize", isData: true))
            }
            if let d = v.creationDate { f.append(MetadataField(label: "Created", value: stamp(d), key: "creationDate", isData: true)) }
            if let d = v.contentModificationDate { f.append(MetadataField(label: "Modified", value: stamp(d), key: "contentModificationDate", isData: true)) }
        }
        f.append(MetadataField(label: "Folder", value: url.deletingLastPathComponent().path, key: "folder"))
        return MetadataGroup(kind: .file, title: "File", fields: f)
    }

    static func imageGroup(_ src: CGImageSource, _ props: [String: Any]) -> MetadataGroup {
        var f: [MetadataField] = []
        if let type = CGImageSourceGetType(src) as String? {
            f.append(MetadataField(label: "Format", value: UTType(type)?.localizedDescription ?? type, key: "type"))
        }
        let count = CGImageSourceGetCount(src)
        if count > 1 { f.append(MetadataField(label: "Images", value: "\(count)", key: "count", isData: true)) }
        let top = props.filter { !($0.value is [String: Any]) }
        let order = [kCGImagePropertyPixelWidth, kCGImagePropertyPixelHeight, kCGImagePropertyDPIWidth, kCGImagePropertyDPIHeight,
                     kCGImagePropertyDepth, kCGImagePropertyColorModel, kCGImagePropertyProfileName, kCGImagePropertyOrientation,
                     kCGImagePropertyHasAlpha, kCGImagePropertyIsFloat, kCGImagePropertyIsIndexed].map { $0 as String }
        let sorted = order.filter { top[$0] != nil } + top.keys.filter { !order.contains($0) }.sorted()
        for key in sorted {
            guard let v = top[key], let s = format(v, key: key) else { continue }
            f.append(MetadataField(label: label(key), value: s.text, key: key, isData: s.isData))
        }
        return MetadataGroup(kind: .image, title: "Image", fields: f)
    }

    static func textGroup(_ text: [String: String]) -> MetadataGroup {
        var f: [MetadataField] = []
        for key in text.keys.sorted() {
            let v = text[key]!
            // The XMP packet has its own group; here only its size.
            if key == "XML:com.adobe.xmp" {
                f.append(MetadataField(label: "XMP packet", value: ByteCountFormatter.string(fromByteCount: Int64(v.utf8.count), countStyle: .memory),
                                       key: key, isData: true))
            } else {
                f.append(MetadataField(label: key, value: v, key: key))
            }
        }
        return MetadataGroup(kind: .text, title: "PNG text", fields: f)
    }

    static func credentialsGroup(store: [UInt8]?, xmp: String?, credit: String? = nil, hasCamera: Bool = false) -> MetadataGroup? {
        guard let store else { return nil }
        var f = [MetadataField(label: "Store", value: ByteCountFormatter.string(fromByteCount: Int64(store.count), countStyle: .memory)
                               + ", not verified", key: "c2pa", isData: false)]
        if let maker = ContentCredentials.maker(c2pa: store, xmp: xmp, credit: credit, hasCamera: hasCamera) {
            f.append(MetadataField(label: "Looks like", value: maker.title, key: "maker"))
        }
        let c = C2PASummary(store)
        if !c.generators.isEmpty { f.append(MetadataField(label: "Made with", value: c.generators.joined(separator: ", "), key: "claim_generator")) }
        if !c.agents.isEmpty { f.append(MetadataField(label: "Software", value: c.agents.joined(separator: ", "), key: "softwareAgent")) }
        if !c.actions.isEmpty { f.append(MetadataField(label: "Actions", value: c.actions.joined(separator: ", "), key: "action")) }
        if !c.sourceTypes.isEmpty { f.append(MetadataField(label: "Source type", value: c.sourceTypes.joined(separator: ", "), key: "digitalSourceType")) }
        if !c.signers.isEmpty { f.append(MetadataField(label: "Signed by", value: c.signers.joined(separator: ", "), key: "certificate O")) }
        return MetadataGroup(kind: .credentials, title: "Content Credentials", fields: f)
    }

    static func xmpGroup(_ src: CGImageSource) -> MetadataGroup? {
        guard let meta = CGImageSourceCopyMetadataAtIndex(src, 0, nil) else { return nil }
        var f: [MetadataField] = []
        CGImageMetadataEnumerateTagsUsingBlock(meta, nil, nil) { _, tag in
            let prefix = CGImageMetadataTagCopyPrefix(tag) as String? ?? ""
            let name = CGImageMetadataTagCopyName(tag) as String? ?? ""
            if Self.echoedNamespaces.contains(prefix) { return true }
            let key = prefix.isEmpty ? name : "\(prefix):\(name)"
            for (path, value) in xmpValues(tag, path: []) {
                let fieldKey = ([key] + path).joined(separator: " › ")
                let base = label(name)
                f.append(MetadataField(label: path.isEmpty ? base : ([base] + path.map(label)).joined(separator: " › "),
                                       value: value, key: fieldKey, isData: isNumber(value)))
            }
            return true
        }
        return f.isEmpty ? nil : MetadataGroup(kind: .xmp, title: "XMP", fields: f)
    }

    /// Namespaces that hold what the EXIF and TIFF groups already show (ImageIO's own, `iio`, too).
    static let echoedNamespaces: Set<String> = ["exif", "exifEX", "tiff", "iio"]

    /// A tag's leaves: a simple value is one; an array of simple values is joined; a structure is
    /// flattened with its field names.
    static func xmpValues(_ tag: CGImageMetadataTag, path: [String]) -> [([String], String)] {
        guard let value = CGImageMetadataTagCopyValue(tag) else { return [] }
        if let s = value as? String { return s.isEmpty ? [] : [(path, s)] }
        if let a = value as? [CGImageMetadataTag] {
            let parts = a.flatMap { xmpValues($0, path: path) }
            if parts.allSatisfy({ $0.0 == path }) { return parts.isEmpty ? [] : [(path, parts.map(\.1).joined(separator: ", "))] }
            // A list of structures (xmpMM:History): each element numbered, so no two rows share a key.
            return a.enumerated().flatMap { i, tag in xmpValues(tag, path: path + ["\(i + 1)"]) }
        }
        if let d = value as? [String: CGImageMetadataTag] {
            return d.keys.sorted().flatMap { xmpValues(d[$0]!, path: path + [$0]) }
        }
        return [(path, "\(value)")]
    }

    // MARK: - ImageIO dictionaries

    static func flatten(_ dict: [String: Any], prefix: [String]) -> [MetadataField] {
        var out: [MetadataField] = []
        for key in dict.keys.sorted(by: { order($0) < order($1) || (order($0) == order($1) && $0 < $1) }) {
            let v = dict[key]!
            let path = prefix + [key]
            if let sub = v as? [String: Any] {
                out += flatten(sub, prefix: path)
            } else if let arr = v as? [Any], arr.contains(where: { $0 is [String: Any] }) {
                for (i, item) in arr.enumerated() {
                    if let sub = item as? [String: Any] { out += flatten(sub, prefix: path + ["\(i + 1)"]) }
                    else if let s = format(item, key: key) { out.append(MetadataField(label: (path + ["\(i + 1)"]).map(label).joined(separator: " › "), value: s.text, key: (path + ["\(i + 1)"]).joined(separator: " › "), isData: s.isData)) }
                }
            } else if let s = format(v, key: key) {
                out.append(MetadataField(label: path.map(label).joined(separator: " › "), value: s.text, key: path.joined(separator: " › "), isData: s.isData))
            }
        }
        return out
    }

    /// The common fields first, in the order a photographer reads them; the rest alphabetically.
    static let leading = ["Make", "Model", "LensMake", "LensModel", "DateTimeOriginal", "DateTimeDigitized", "DateTime",
                          "ExposureTime", "FNumber", "ISOSpeedRatings", "FocalLength", "FocalLenIn35mmFilm",
                          "ExposureBiasValue", "ExposureProgram", "MeteringMode", "Flash", "WhiteBalance"]
    static func order(_ key: String) -> Int { leading.firstIndex(of: key) ?? leading.count }

    static func coordinates(_ gps: [String: Any]) -> [MetadataField] {
        guard let lat = gps[kCGImagePropertyGPSLatitude as String] as? Double,
              let lon = gps[kCGImagePropertyGPSLongitude as String] as? Double else { return [] }
        let ns = (gps[kCGImagePropertyGPSLatitudeRef as String] as? String) ?? "N"
        let ew = (gps[kCGImagePropertyGPSLongitudeRef as String] as? String) ?? "E"
        let value = String(format: "%.5f° %@, %.5f° %@", lat, ns, lon, ew)
        return [MetadataField(label: "Coordinates", value: value, key: "Latitude, Longitude", isData: true)]
    }

    // MARK: - Values

    static func format(_ v: Any, key: String) -> (text: String, isData: Bool)? {
        if let s = v as? String {
            let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !t.isEmpty else { return nil }
            if key.hasPrefix("DateTime") || (key.hasSuffix("Date") && t.count == 19) { return (exifDate(t), true) }
            // IPTC: "20240501" and "071200" or "071200+0200".
            if key.hasSuffix("Date") || key == "DateCreated", t.count == 8, t.allSatisfy(\.isNumber) {
                let c = Array(t)
                return ("\(String(c[0..<4]))-\(String(c[4..<6]))-\(String(c[6..<8]))", true)
            }
            if key.hasSuffix("Time") || key == "TimeCreated", t.count >= 6, t.prefix(6).allSatisfy(\.isNumber) {
                let c = Array(t)
                let zone = t.count > 6 ? " " + String(c[6...]) : ""
                return ("\(String(c[0..<2])):\(String(c[2..<4])):\(String(c[4..<6]))" + zone, true)
            }
            if key == "DigitalSourceType" { return (sourceType(t), false) }
            return (t, isNumber(t))
        }
        if let n = v as? NSNumber {
            if CFGetTypeID(n) == CFBooleanGetTypeID() { return (n.boolValue ? "Yes" : "No", false) }
            // A 0/0 rational in a broken file: nothing to show (and `Int(nan)` would trap).
            guard n.doubleValue.isFinite else { return nil }
            if let named = Enumerations.name(key, n.intValue), Double(n.intValue) == n.doubleValue { return (named, false) }
            return (unit(n.doubleValue, key: key), true)
        }
        if let a = v as? [Any] {
            let parts = a.compactMap { format($0, key: key)?.text }
            guard !parts.isEmpty else { return nil }
            if key == "ISOSpeedRatings" || key == "PhotographicSensitivity" { return ("ISO " + parts.joined(separator: ", "), true) }
            if key == "JFIFVersion" || key == "ExifVersion" || key == "FlashPixVersion", parts.count >= 2 {
                return (parts.joined(separator: "."), true)
            }
            return (parts.joined(separator: ", "), parts.allSatisfy(isNumber))
        }
        if let d = v as? Data { return d.isEmpty ? nil : ("\(d.count) bytes", true) }
        if let d = v as? Date { return (stamp(d), true) }
        return ("\(v)", false)
    }

    static func unit(_ d: Double, key: String) -> String {
        switch key {
        case "ExposureTime":
            return d >= 1 || d <= 0 ? "\(trim(d)) s" : "1/\(Int((1 / d).rounded())) s"
        case "FNumber": return "f/\(trim(d))"
        case "FocalLength", "FocalLenIn35mmFilm": return "\(trim(d)) mm"
        case "ExposureBiasValue": return (d > 0 ? "+" : "") + trim(d) + " EV"
        case "Altitude", "SubjectDistance", "HPositioningError": return "\(trim(d)) m"
        default: return trim(d)
        }
    }

    static func trim(_ d: Double) -> String {
        if d == d.rounded(), abs(d) < 1e15 { return String(Int(d)) }
        var s = String(format: "%.4f", d)
        while s.hasSuffix("0") { s.removeLast() }
        return s
    }

    static func isNumber(_ s: String) -> Bool {
        !s.isEmpty && s.allSatisfy { $0.isNumber || ".,-+/: ".contains($0) }
    }

    /// IPTC digital source types (a URL ending in a code) in words.
    static func sourceType(_ url: String) -> String {
        let code = url.split(separator: "/").last.map(String.init) ?? url
        return ["trainedAlgorithmicMedia": "AI-generated", "compositeWithTrainedAlgorithmicMedia": "Edited with AI",
                "algorithmicallyEnhanced": "Enhanced by software", "algorithmicMedia": "Made by software",
                "digitalCapture": "Camera capture", "compositeSynthetic": "Composite with synthetic parts",
                "composite": "Composite", "minorHumanEdits": "Minor human edits", "dataDrivenMedia": "Made from data",
                "virtualRecording": "Virtual recording", "screenCapture": "Screen capture",
                "digitalCreation": "Made by hand, digitally"][code] ?? label(code)
    }

    /// EXIF writes dates as "2024:05:01 12:00:00".
    static func exifDate(_ s: String) -> String {
        guard s.count >= 10, s[s.index(s.startIndex, offsetBy: 4)] == ":" else { return s }
        var c = Array(s)
        c[4] = "-"; c[7] = "-"
        return String(c)
    }

    static func stamp(_ d: Date) -> String {
        d.formatted(.iso8601.year().month().day().time(includingFractionalSeconds: false).timeSeparator(.colon).dateTimeSeparator(.space))
    }

    /// `FocalLenIn35mmFilm` → "Focal Len In 35mm Film"; a few get a name people use.
    static func label(_ key: String) -> String {
        if let named = names[key] { return named }
        var out = ""
        let chars = Array(key)
        for (i, ch) in chars.enumerated() {
            if i > 0 {
                let prev = chars[i - 1]
                let next = i + 1 < chars.count ? chars[i + 1] : nil
                let upperAfterLower = ch.isUppercase && (prev.isLowercase || prev.isNumber)
                let acronymEnd = ch.isUppercase && prev.isUppercase && (next?.isLowercase ?? false)
                let digitAfterLetter = ch.isNumber && prev.isLetter && !(i >= 2 && chars[i - 2].isNumber)
                if upperAfterLower || acronymEnd || digitAfterLetter || ch == "_" { out.append(" ") }
            }
            if ch != "_" { out.append(ch) }
        }
        return out.prefix(1).uppercased() + out.dropFirst()
    }

    static let names: [String: String] = [
        "PixelWidth": "Width", "PixelHeight": "Height", "PixelXDimension": "Width", "PixelYDimension": "Height",
        "DPIWidth": "Resolution, horizontal", "DPIHeight": "Resolution, vertical", "Depth": "Bits per channel",
        "ColorModel": "Colour model", "ProfileName": "Colour profile", "HasAlpha": "Transparency",
        "FNumber": "Aperture", "ExposureTime": "Shutter", "ISOSpeedRatings": "ISO", "PhotographicSensitivity": "ISO",
        "FocalLenIn35mmFilm": "Focal length, 35 mm", "ExposureBiasValue": "Exposure bias",
        "DateTimeOriginal": "Taken", "DateTimeDigitized": "Digitized", "DateTime": "Modified",
        "ShutterSpeedValue": "Shutter (APEX)", "ApertureValue": "Aperture (APEX)", "MaxApertureValue": "Widest aperture (APEX)",
        "BrightnessValue": "Brightness (APEX)", "ColorSpace": "Colour space", "LensModel": "Lens", "LensMake": "Lens maker",
        "BodySerialNumber": "Body serial", "LensSerialNumber": "Lens serial", "Make": "Maker", "Model": "Model",
        "XResolution": "Resolution, horizontal", "YResolution": "Resolution, vertical",
        "LatitudeRef": "Latitude ref", "LongitudeRef": "Longitude ref", "AltitudeRef": "Altitude ref",
        "ImgDirection": "Direction", "sRGBIntent": "sRGB intent", "InterlaceType": "Interlace",
        "JFIFVersion": "JFIF version", "DensityUnit": "Density unit", "XDensity": "Density, horizontal", "YDensity": "Density, vertical", "ImgDirectionRef": "Direction ref", "DestBearing": "Bearing to subject",
    ]
}

/// Numbered EXIF and TIFF values with their names.
enum Enumerations {
    static func name(_ key: String, _ v: Int) -> String? {
        switch key {
        case "Orientation":
            return [1: "Normal", 2: "Mirrored", 3: "Rotated 180°", 4: "Mirrored, rotated 180°", 5: "Mirrored, rotated 90° left",
                    6: "Rotated 90° right", 7: "Mirrored, rotated 90° right", 8: "Rotated 90° left"][v]
        case "ExposureProgram":
            return [0: "Not defined", 1: "Manual", 2: "Normal program", 3: "Aperture priority", 4: "Shutter priority",
                    5: "Creative program", 6: "Action program", 7: "Portrait mode", 8: "Landscape mode"][v]
        case "MeteringMode":
            return [0: "Unknown", 1: "Average", 2: "Centre-weighted average", 3: "Spot", 4: "Multi-spot", 5: "Pattern",
                    6: "Partial", 255: "Other"][v]
        case "Flash":
            return v & 1 == 1 ? (v & 0x40 != 0 ? "Fired, red-eye reduction" : "Fired") : (v == 0x20 ? "No flash function" : "Did not fire")
        case "WhiteBalance": return [0: "Auto", 1: "Manual"][v]
        case "ExposureMode": return [0: "Auto", 1: "Manual", 2: "Auto bracket"][v]
        case "ColorSpace": return [1: "sRGB", 0xFFFF: "Uncalibrated"][v]
        case "ResolutionUnit", "FocalPlaneResolutionUnit": return [1: "None", 2: "Inch", 3: "Centimetre"][v]
        case "SceneCaptureType": return [0: "Standard", 1: "Landscape", 2: "Portrait", 3: "Night scene"][v]
        case "SensingMethod":
            return [1: "Not defined", 2: "One-chip colour area", 3: "Two-chip colour area", 4: "Three-chip colour area",
                    5: "Colour sequential area", 7: "Trilinear", 8: "Colour sequential linear"][v]
        case "LightSource":
            return [0: "Unknown", 1: "Daylight", 2: "Fluorescent", 3: "Tungsten", 4: "Flash", 9: "Fine weather",
                    10: "Cloudy", 11: "Shade", 17: "Standard light A", 18: "Standard light B", 19: "Standard light C",
                    20: "D55", 21: "D65", 22: "D75", 23: "D50", 24: "ISO studio tungsten", 255: "Other"][v]
        case "Contrast", "Sharpness": return [0: "Normal", 1: "Soft", 2: "Hard"][v]
        case "Saturation": return [0: "Normal", 1: "Low", 2: "High"][v]
        case "GainControl": return [0: "None", 1: "Low gain up", 2: "High gain up", 3: "Low gain down", 4: "High gain down"][v]
        case "SubjectDistRange": return [0: "Unknown", 1: "Macro", 2: "Close", 3: "Distant"][v]
        case "CustomRendered": return [0: "Normal", 1: "Custom"][v]
        case "Compression": return [1: "None", 5: "LZW", 6: "JPEG (old)", 7: "JPEG", 8: "Deflate", 32773: "PackBits"][v]
        case "PhotometricInterpretation": return [0: "White is zero", 1: "Black is zero", 2: "RGB", 5: "CMYK", 6: "YCbCr"][v]
        case "AltitudeRef": return [0: "Above sea level", 1: "Below sea level"][v]
        case "sRGBIntent": return [0: "Perceptual", 1: "Relative colorimetric", 2: "Saturation", 3: "Absolute colorimetric"][v]
        case "InterlaceType": return [0: "None", 1: "Adam7"][v]
        case "DensityUnit": return [0: "Aspect ratio only", 1: "Pixels per inch", 2: "Pixels per centimetre"][v]
        default: return nil
        }
    }
}

/// What can be read from a C2PA store without decoding it: text values that follow a few CBOR keys
/// in its claims and assertions, and the organisations named in its certificates. Byte scans only,
/// so a store that is shaped differently gives fewer names, never a wrong verdict: nothing here
/// says whether the store is valid.
struct C2PASummary {
    var generators: [String] = []
    var agents: [String] = []
    var actions: [String] = []
    var sourceTypes: [String] = []
    var signers: [String] = []

    init(_ store: [UInt8]) {
        generators = Self.texts(after: "claim_generator", in: store)
        // claim_generator_info (C2PA 1.3+): a list of maps whose "name" is the tool.
        for range in Self.ranges(of: Array("claim_generator_info".utf8), in: store) {
            generators += Self.texts(after: "name", in: Array(store[range.upperBound..<min(store.count, range.upperBound + 256)])).prefix(1)
        }
        agents = Self.texts(after: "softwareAgent", in: store)
        for range in Self.ranges(of: Array("softwareAgent".utf8), in: store) {
            agents += Self.texts(after: "name", in: Array(store[range.upperBound..<min(store.count, range.upperBound + 128)])).prefix(1)
        }
        actions = Self.texts(after: "action", in: store).filter { $0.hasPrefix("c2pa.") }
        sourceTypes = Self.texts(after: "digitalSourceType", in: store).map { AllMetadata.sourceType($0) }
        signers = Self.organisations(in: store)
        generators = Self.unique(generators); agents = Self.unique(agents)
        actions = Self.unique(actions); sourceTypes = Self.unique(sourceTypes)
    }

    static func unique(_ a: [String]) -> [String] {
        var seen = Set<String>()
        return a.filter { seen.insert($0).inserted }
    }

    static func ranges(of needle: [UInt8], in hay: [UInt8]) -> [Range<Int>] {
        guard !needle.isEmpty, hay.count >= needle.count else { return [] }
        var out: [Range<Int>] = []
        var i = 0
        let first = needle[0]
        while i <= hay.count - needle.count {
            if hay[i] == first, Array(hay[i..<(i + needle.count)]) == needle { out.append(i..<(i + needle.count)); i += needle.count }
            else { i += 1 }
        }
        return out
    }

    /// The CBOR text strings that follow the text key `key` (encoded as a CBOR text string itself).
    static func texts(after key: String, in store: [UInt8]) -> [String] {
        let k = Array(key.utf8)
        guard k.count < 24 else { return [] }
        let encoded = [UInt8(0x60 + k.count)] + k
        return ranges(of: encoded, in: store).compactMap { cborText(at: $0.upperBound, in: store) }
    }

    static func cborText(at i: Int, in b: [UInt8]) -> String? {
        guard i < b.count else { return nil }
        let head = b[i]
        var len = 0, start = i + 1
        switch head {
        case 0x60...0x77: len = Int(head - 0x60)
        case 0x78: guard i + 1 < b.count else { return nil }; len = Int(b[i + 1]); start = i + 2
        case 0x79: guard i + 2 < b.count else { return nil }; len = Int(b[i + 1]) << 8 | Int(b[i + 2]); start = i + 3
        default: return nil
        }
        guard len > 0, len <= 512, start + len <= b.count, let s = String(bytes: b[start..<(start + len)], encoding: .utf8) else { return nil }
        return s
    }

    /// The values of X.509 "organizationName" attributes (OID 2.5.4.10) in the store's certificates.
    static func organisations(in b: [UInt8]) -> [String] {
        let oid: [UInt8] = [0x06, 0x03, 0x55, 0x04, 0x0A]
        let names = ranges(of: oid, in: b).compactMap { r -> String? in
            let i = r.upperBound
            guard i + 1 < b.count, [0x0C, 0x13, 0x14, 0x16].contains(b[i]) else { return nil }
            let len = Int(b[i + 1])
            guard len < 0x80, i + 2 + len <= b.count else { return nil }
            return String(bytes: b[(i + 2)..<(i + 2 + len)], encoding: .utf8)
        }
        return unique(names)
    }
}
