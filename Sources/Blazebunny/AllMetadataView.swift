import SwiftUI
import AppKit
import BlazebunnyCore

/// Every piece of metadata of the image the inspector shows, grouped, and copyable by row, by group
/// or all at once. Read from the file once the selection rests, off the main thread; nothing of it is
/// kept in the index. Its own view, so reading it redraws this section alone.
struct AllMetadataSection: View {
    let itemID: Int64
    /// The file's date: a file changed under the same id is read again.
    let mtime: Double
    let url: URL?
    let kind: ItemKind
    let online: Bool
    /// The file is being downloaded: when that ends, it is read again.
    var fetching = false
    /// The tint of the image's source, for the groups about where it comes from.
    let sourceTint: Color?

    @State private var loaded: (key: Key, groups: [MetadataGroup], inCloud: Bool)?
    @AppStorage("inspector.allMetadata.collapsed") private var collapsedRaw = ""
    @State private var copied: String?

    private var groups: [MetadataGroup]? { loaded?.key == key ? loaded?.groups : nil }
    private var key: Key { Key(id: itemID, mtime: mtime, online: online, fetching: fetching) }
    private var inCloud: Bool { loaded?.key == key && loaded?.inCloud == true }
    private var collapsed: Set<String> { Set(collapsedRaw.split(separator: "\u{1F}").map(String.init)) }

    var body: some View {
        VStack(alignment: .leading, spacing: DS.Space.m) {
            HStack(alignment: .firstTextBaseline, spacing: DS.Space.s) {
                SectionTitle("All metadata")
                if let groups {
                    Text("\(groups.reduce(0) { $0 + $1.shownFields.count })").dsText(.caption, .number).foregroundStyle(.secondary)
                }
                Spacer()
                if let groups {
                    Button { copy("all", AllMetadata.text(groups)) } label: { CopyLabel(title: "Copy All", copied: copied == "all") }
                        .buttonStyle(.key)
                        .help("Copy every group as text")
                }
            }
            if !online {
                Text("The disk is not connected, so only what the index holds is shown above.")
                    .dsText(.meta).foregroundStyle(.secondary)
            } else if let groups {
                if inCloud {
                    Text("Online only: the file’s own metadata is read once it is on this Mac.")
                        .dsText(.meta).foregroundStyle(.secondary)
                }
                ForEach(groups) { g in
                    MetadataGroupView(group: g, tint: tint(g.kind), collapsed: collapsed.contains(g.title),
                                      copied: copied, toggle: { toggle(g.title) }, copy: copy, copyAll: { copy("all", AllMetadata.text(groups)) })
                        // A new image starts with its long groups short again.
                        .id("\(itemID)/\(g.title)")
                }
            } else {
                Text("Reading the file…").dsText(.meta).foregroundStyle(.secondary)
            }
        }
        .task(id: key) {
            guard online, let url else { return }
            // Arrowing through the grid reads nothing: only the image the selection rests on.
            try? await Task.sleep(for: .milliseconds(150))
            guard !Task.isCancelled else { return }
            let kind = kind
            // A file in the cloud is not opened (that would download it): what the file system says only.
            let read = await Task.detached(priority: .userInitiated) { () -> (groups: [MetadataGroup], inCloud: Bool) in
                OnlineOnly.check(url) ? ([AllMetadata.fileGroup(url)], true) : (AllMetadata.read(url: url, kind: kind), false)
            }.value
            guard !Task.isCancelled else { return }
            loaded = (key, read.groups, read.inCloud)
        }
    }

    private struct Key: Equatable { let id: Int64; let mtime: Double; let online: Bool; let fetching: Bool }

    /// Tints by meaning only: where the image comes from, and the location rose. The rest stays grey.
    func tint(_ kind: MetadataGroup.Kind) -> Color? {
        switch kind {
        case .credentials, .text: return sourceTint
        case .exif: return DS.Tint.camera
        case .location: return DS.Tint.location
        default: return nil
        }
    }

    func toggle(_ title: String) {
        var c = collapsed
        if !c.insert(title).inserted { c.remove(title) }
        collapsedRaw = c.sorted().joined(separator: "\u{1F}")
    }

    func copy(_ id: String, _ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        copied = id
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(1.4))
            if copied == id { copied = nil }
        }
    }
}

/// One group: a header that folds it and copies it, then its rows. Long groups show their first rows
/// and the rest on request.
struct MetadataGroupView: View {
    let group: MetadataGroup
    let tint: Color?
    let collapsed: Bool
    let copied: String?
    let toggle: () -> Void
    let copy: (String, String) -> Void
    let copyAll: () -> Void
    @State private var showAll = false

    static let longGroup = 12
    static let shortened = 8

    var body: some View {
        VStack(alignment: .leading, spacing: DS.Space.xs) {
            HStack(spacing: DS.Space.s) {
                Button(action: toggle) {
                    HStack(spacing: DS.Space.iconGap) {
                        Image(systemName: "chevron.right")
                            .dsIcon(DS.Size.microIcon, weight: .semibold)
                            .rotationEffect(.degrees(collapsed ? 0 : 90))
                            .foregroundStyle(.tertiary)
                            .frame(width: DS.Size.iconSmall)
                        LineIcon(name: Self.icon(group.kind).lucide, fallback: Self.icon(group.kind).symbol)
                            .foregroundStyle(tint ?? .secondary)
                            .frame(width: DS.Size.glyphColumn)
                        Text(group.title).dsText(.labelStrong)
                        Text("\(group.shownFields.count)").dsText(.meta, .number).foregroundStyle(.secondary)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(collapsed ? "Show \(group.title)" : "Fold \(group.title)")
                Spacer()
                CopyIcon(copied: copied == "group:" + group.title) { copy("group:" + group.title, AllMetadata.text([group])) }
                    .help("Copy the \(group.title) group as text")
            }
            .frame(minHeight: DS.Size.control)
            if !collapsed {
                let shown = group.shownFields
                let long = shown.count > Self.longGroup && !showAll
                VStack(spacing: 0) {
                    ForEach(long ? Array(shown.prefix(Self.shortened)) : shown) { f in
                        MetadataRow(field: f, copied: copied == rowID(f), copy: { copy(rowID(f), f.value) })
                            .contextMenu {
                                Button("Copy Value") { copy(rowID(f), f.value) }
                                Button("Copy “\(f.label): …”") { copy(rowID(f), AllMetadata.line(f)) }
                                Divider()
                                Button("Copy \(group.title)") { copy("group:" + group.title, AllMetadata.text([group])) }
                                Button("Copy All Metadata", action: copyAll)
                            }
                    }
                }
                if long {
                    Button("Show all \(shown.count)") { showAll = true }
                        .buttonStyle(.plain)
                        .dsText(.meta)
                        .foregroundStyle(.secondary)
                        .padding(.leading, DS.Size.inspectorLabel + DS.Space.s)
                }
            }
        }
        .padding(.top, DS.Space.s)
        .overlay(alignment: .top) { Rectangle().fill(DS.Palette.rowRule).frame(height: 1) }
    }

    func rowID(_ f: MetadataField) -> String { "row:" + group.title + "/" + f.key }

    /// One Lucide line icon per kind of group (the owner's choice, 2026-12-10), with the SF Symbol
    /// drawn when the icon files are not there.
    static func icon(_ kind: MetadataGroup.Kind) -> (lucide: String, symbol: String) {
        switch kind {
        case .file: return ("file", "doc")
        case .image: return ("image", "photo")
        case .credentials: return ("badge-check", "checkmark.seal")
        case .text: return ("align-left", "text.alignleft")
        case .exif: return ("aperture", "camera.aperture")
        case .tiff: return ("table", "tablecells")
        case .location: return ("map-pin", "location")
        case .iptc: return ("newspaper", "newspaper")
        case .xmp: return ("code-xml", "chevron.left.forwardslash.chevron.right")
        case .maker: return ("wrench", "wrench.and.screwdriver")
        case .other: return ("list", "list.bullet.rectangle")
        }
    }
}

/// A label and its value, selectable; a copy key shows on hover.
struct MetadataRow: View {
    let field: MetadataField
    let copied: Bool
    let copy: () -> Void
    @State private var hover = false

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: DS.Space.s) {
            Text(field.label)
                .foregroundStyle(.secondary)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
                .frame(width: DS.Size.inspectorLabel, alignment: .leading)
            Text(Self.shown(field.value))
                .dsText(.label, field.isData ? .number : .text)
                .lineLimit(6)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
            CopyIcon(copied: copied, action: copy)
                .opacity(hover || copied ? 1 : 0)
                .help("Copy the value")
        }
        .dsText(.label)
        .padding(.vertical, DS.Space.xs)
        .frame(minHeight: DS.Size.control)
        .background(hover ? DS.Palette.rowHover : .clear, in: RoundedRectangle(cornerRadius: DS.Radius.small))
        .onHover { hover = $0 }
        .help(field.key)
    }
}

extension MetadataRow {
    /// Long text (a ComfyUI workflow can be hundreds of KB) is shown as its start and its size; copying
    /// still gives the whole value. Setting it all in a `Text` would stall the main thread.
    static let shownLimit = 2_000
    static func shown(_ value: String) -> String {
        guard value.count > shownLimit else { return value }
        let size = ByteCountFormatter.string(fromByteCount: Int64(value.utf8.count), countStyle: .memory)
        return String(value.prefix(shownLimit)) + "… (\(size) in all; Copy gives the whole text)"
    }
}

/// A small borderless copy key that turns into a check for a moment.
struct CopyIcon: View {
    let copied: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: copied ? "checkmark" : "doc.on.doc")
                .dsIcon(DS.Size.iconSmall)
                .foregroundStyle(copied ? DS.Tint.accentText : Color.secondary)
                .frame(width: DS.Size.glyphColumn, height: DS.Size.glyphColumn)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
