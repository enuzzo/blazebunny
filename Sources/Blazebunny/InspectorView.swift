import SwiftUI
import AppKit
import BlazebunnyCore

/// The panel on the right. Sections adapt to the image's source:
/// Prompt and Midjourney/Generation for generated images, Camera for photos, File always.
struct InspectorView: View {
    let model: LibraryModel
    @State private var copiedExposure = false

    var body: some View {
        if let d = model.detail {
            ScrollView {
                VStack(alignment: .leading, spacing: DS.Space.xl) {
                    PreviewImage(preview: model.preview)
                        .help("Space or a double-click in the grid opens the viewer")
                    if model.selection.count > 1 {
                        Text("\(model.selection.count) selected — copy puts one prompt per line")
                            .dsText(.meta).foregroundStyle(.secondary)
                    }
                    // Its thumbnail or its details wait for the file to come from the cloud.
                    if d.isOnlineOnly { OnlineOnlyNote(model: model, id: d.id) }
                    if let m = d.metadata {
                        // Parsed once per draw: `prompt` splits the text and its parameters every time it is asked.
                        let prompt = m.prompt
                        let text = prompt?.text ?? m.promptRaw.flatMap { $0.isEmpty ? nil : $0 }
                        // An image that says nothing about where it comes from gets no badge: "Unknown"
                        // on every picture of a plain folder read like an error.
                        if m.source != .unknown || text != nil { header(m, hasPrompt: text != nil) }
                        if let text { promptSection(m, text, hasParameters: prompt != nil) }
                        else if m.source == .camera, let e = m.camera?.exposureSummary { exposureAction(e) }
                        if let p = prompt, !p.parameters.isEmpty { midjourneySection(p) }
                        if let g = m.generator { generationSection(g) }
                        // An AI edit of a photo keeps the camera's data.
                        if let c = m.camera, m.source == .camera || m.source.isFromCredentials { cameraSection(c) }
                    } else if d.isOnlineOnly {
                        EmptyView()
                    } else if d.metadataFailed {
                        Label("Could not read this file.", systemImage: "exclamationmark.triangle").foregroundStyle(.secondary)
                    } else {
                        Label("Reading metadata…", systemImage: "hourglass").foregroundStyle(.secondary)
                    }
                    fileSection(d)
                    actions
                    AllMetadataSection(itemID: d.id, mtime: d.mtime, url: model.originalURL(d.relPath), kind: d.kind, online: model.isOnline,
                                       fetching: model.fetching.contains(d.id),
                                       sourceTint: DS.Tint.source(d.metadata?.source))
                }
                .padding(DS.Space.l)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        } else if model.library != nil {
            // The summary is read from the index only while it is on screen.
            LibrarySummaryView(model: model)
                .onAppear { model.summaryVisible = true }
                .onDisappear { model.summaryVisible = false }
        } else {
            // No library is open, so there is no image to select: say what will be here, and fill the
            // card (hugging its text, it floated in the middle of the shell).
            ContentUnavailableView("Nothing Open", systemImage: "photo.on.rectangle",
                                   description: Text("Open a folder to see what it holds."))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    func header(_ m: ItemMetadata, hasPrompt: Bool) -> some View {
        HStack(spacing: DS.Space.s) {
            // Content Credentials are read, not verified: the badge says what the image looks like.
            Label(badgeTitle(m.source), systemImage: m.source.symbol)
                .dsText(.metaStrong)
                .padding(.horizontal, DS.Space.s)
                .frame(height: DS.Size.badge)
                .sunk(radius: DS.Radius.inner, fill: DS.Palette.track)
                .foregroundStyle(sourceTint(m.source))
                .onTapGesture { model.addFilter(.source, m.source.rawValue) }
                .help(badgeHelp(m.source))
            Spacer()
            if hasPrompt || m.camera != nil {
                Text("Click a value to filter").dsText(.meta).foregroundStyle(.secondary)
            }
        }
    }

    func badgeTitle(_ s: ItemSource) -> String {
        switch s {
        case .otherAI: return "Looks AI-made"
        default: return s.isFromCredentials ? "Looks like \(s.title)" : s.title
        }
    }

    func badgeHelp(_ s: ItemSource) -> String {
        switch s {
        case .otherAI:
            return "Its Content Credentials say an AI tool made it, one Blazebunny does not name (read, not verified). Click to show only these images."
        default:
            return s.isFromCredentials
                ? "Its Content Credentials or IPTC data name \(s.title) (read, not verified). Click to show only these images."
                : "Show only \(s.title) images"
        }
    }

    func sourceTint(_ s: ItemSource) -> Color {
        DS.Tint.source(s) ?? .secondary
    }

    func promptSection(_ m: ItemMetadata, _ text: String, hasParameters: Bool) -> some View {
        VStack(alignment: .leading, spacing: DS.Space.m) {
            Text(text)
                .dsText(.reading)
                .lineSpacing(3)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
            // One accent key per view: Copy Prompt. The others are raised graphite keys.
            HStack(spacing: DS.Space.s) {
                Button { model.copy(.prompt) } label: { CopyLabel(title: "Copy Prompt", copied: model.copiedKind == .prompt) }
                    .buttonStyle(.primaryKey(large: true))
                    .help("Copy the prompt (⌘C)")
                if hasParameters {
                    Button { model.copy(.text) } label: { CopyLabel(title: "Copy Text", copied: model.copiedKind == .text) }
                        .buttonStyle(.key)
                        .help("Copy the prompt without its parameters")
                    Button { model.copy(.parameters) } label: { CopyLabel(title: "Parameters", copied: model.copiedKind == .parameters) }
                        .buttonStyle(.key)
                        .help("Copy the parameters")
                }
            }
            if let neg = m.generator?.negativePrompt, !neg.isEmpty {
                VStack(alignment: .leading, spacing: DS.Space.xs) {
                    SectionTitle("Negative prompt")
                    Text(neg).dsText(.label).foregroundStyle(.secondary).textSelection(.enabled)
                }
            }
        }
    }

    func midjourneySection(_ p: MidjourneyPrompt) -> some View {
        InfoTable(title: "Midjourney") {
            ForEach(Array(p.parameters.enumerated()), id: \.offset) { _, param in
                InfoRow(label: paramLabel(param.name)) {
                    switch param.name {
                    case "ar", "aspect":
                        FilterLink(param.value) { model.addFilter(.shape, "r:" + param.value) }
                    case "v", "version":
                        FilterLink(param.value) { model.addFilter(.version, param.value) }
                    case "niji":
                        FilterLink("niji " + param.value) { model.addFilter(.version, param.value.isEmpty ? "niji" : "niji " + param.value) }
                    default:
                        FilterLink(param.value.isEmpty ? param.name : param.value) { model.addFilter(.param, paramFacetKey(param)) }
                        if param.name == "sref" || param.name == "cref" || param.name == "profile" || param.name == "p" {
                            Button { copyString(param.value) } label: { Image(systemName: "doc.on.doc") }
                                .buttonStyle(.borderless).help("Copy")
                        }
                    }
                }
            }
            if let job = p.jobID {
                InfoRow(label: "Job ID") { Text(job).dsText(.label, .number).textSelection(.enabled).lineLimit(1).truncationMode(.middle) }
            }
        }
    }

    func paramLabel(_ name: String) -> String {
        ["ar": "Aspect", "aspect": "Aspect", "v": "Version", "version": "Version", "niji": "Niji", "raw": "Style", "style": "Style",
         "stylize": "Stylize", "s": "Stylize", "chaos": "Chaos", "c": "Chaos", "sref": "Style ref", "cref": "Character ref",
         "sw": "Style weight", "cw": "Char. weight", "weird": "Weird", "w": "Weird", "q": "Quality", "quality": "Quality",
         "profile": "Profile", "p": "Profile", "no": "Exclude", "seed": "Seed", "tile": "Tile", "hd": "HD", "exp": "Exp",
         "preview": "Preview", "personalize": "Personalize"][name] ?? name.capitalized
    }

    func generationSection(_ g: GeneratorInfo) -> some View {
        InfoTable(title: "Generation") {
            if let t = g.tool { InfoRow(label: "Tool") { Text(t) } }
            if let m = g.model { InfoRow(label: "Model") { Text(m).lineLimit(1).truncationMode(.middle) } }
            if let s = g.steps { InfoRow(label: "Steps") { Text("\(s)").dsText(.label, .number) } }
            if let c = g.cfg { InfoRow(label: "CFG") { Text(CameraInfo.trim(c)).dsText(.label, .number) } }
            if let s = g.sampler { InfoRow(label: "Sampler") { Text(s) } }
            if let s = g.seed { InfoRow(label: "Seed") { Text(s).dsText(.label, .number).textSelection(.enabled) } }
        }
    }

    /// For a photo there is no prompt, so the one filled button copies its exposure.
    func exposureAction(_ exposure: String) -> some View {
        Button {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(exposure, forType: .string)
            copiedExposure = true
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(1.4))
                copiedExposure = false
            }
        } label: {
            CopyLabel(title: "Copy Exposure", copied: copiedExposure)
        }
        .buttonStyle(.primaryKey(large: true))
        .help("Copy the exposure (\(exposure))")
    }

    func cameraSection(_ c: CameraInfo) -> some View {
        InfoTable(title: "Camera") {
            if let cam = c.camera { InfoRow(label: "Camera") { FilterLink(cam, mono: false) { model.addFilter(.camera, cam) } } }
            if let l = c.lens { InfoRow(label: "Lens") { Text(l).lineLimit(1) } }
            if let e = c.exposureSummary { InfoRow(label: "Exposure") { Text(e).dsText(.label, .number) } }
        }
    }

    func fileSection(_ d: ItemDetail) -> some View {
        let m = d.metadata
        return InfoTable(title: "File") {
            if let date = m?.createdAt {
                InfoRow(label: "Created") {
                    Text(date.formatted(date: .abbreviated, time: .shortened)).dsText(.label, .number)
                    Text(sourceNote(m!.createdSource)).dsText(.meta).foregroundStyle(.secondary)
                }
            }
            if let a = m?.author, !a.isEmpty { InfoRow(label: "Author") { Text(a) } }
            if let w = m?.width, let h = m?.height {
                InfoRow(label: "Dimensions") {
                    Text("\(w) × \(h)").dsText(.label, .number)
                    if let ar = m?.aspect { FilterLink(ar) { model.addFilter(.shape, "r:" + ar) } }
                }
            }
            InfoRow(label: "Type") {
                FilterLink(d.kind.title, mono: false) { model.addFilter(.type, d.kind.rawValue) }
                Text(ByteCountFormatter.string(fromByteCount: d.size, countStyle: .file)).foregroundStyle(.secondary)
            }
            InfoRow(label: "Name") {
                Text((d.relPath as NSString).lastPathComponent).dsText(.label, .number).textSelection(.enabled)
                    .lineLimit(1).truncationMode(.middle)
            }
        }
    }

    var actions: some View {
        VStack(alignment: .leading, spacing: DS.Space.s) {
            HStack(spacing: DS.Space.s) {
                Button("Show in Finder") { model.revealInFinder() }.buttonStyle(.key(large: true))
                Button("Open") { model.openOriginal() }.buttonStyle(.key(large: true))
                    .help("Open in the default app (Return)")
            }
            .disabled(!model.isOnline)
            if !model.isOnline {
                Label("Disk not connected — the original is not reachable.", systemImage: "externaldrive.badge.xmark")
                    .dsText(.meta).foregroundStyle(DS.Tint.warning)
            }
        }
    }

    func sourceNote(_ s: CreatedSource) -> String {
        switch s {
        case .pngText: return "embedded"
        case .exif: return "EXIF"
        case .xmp: return "XMP"
        case .file: return "file date"
        }
    }

    func copyString(_ s: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(s, forType: .string)
    }
}

struct SectionTitle: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text.uppercased()).dsText(.caption).foregroundStyle(.secondary)
    }
}

/// A titled two-column table with hairline separators, 28 pt rows.
struct InfoTable<Content: View>: View {
    let title: String
    @ViewBuilder var content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: DS.Space.xs) {
            SectionTitle(title)
            VStack(spacing: 0) { content }
        }
    }
}

struct InfoRow<Value: View>: View {
    let label: String
    @ViewBuilder var value: Value
    @State private var hover = false
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: DS.Space.s) {
            Text(label).foregroundStyle(.secondary).frame(width: DS.Size.inspectorLabel, alignment: .leading)
            HStack(spacing: DS.Space.iconGap) { value }
            Spacer(minLength: 0)
        }
        .dsText(.label)
        .frame(minHeight: DS.Size.control)
        // Value rows carry no rule: the column grid and a quiet hover highlight do the work.
        .background(hover ? DS.Palette.rowHover : .clear, in: RoundedRectangle(cornerRadius: DS.Radius.small))
        .onHover { hover = $0 }
    }
}

/// A value that adds itself as a filter when clicked.
struct FilterLink: View {
    let text: String
    let mono: Bool
    let action: () -> Void
    @State private var hover = false

    init(_ text: String, mono: Bool = true, action: @escaping () -> Void) {
        self.text = text
        self.mono = mono
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            Text(text)
                .dsText(.label, mono ? .number : .text)
                .lineLimit(1)
                .truncationMode(.middle)
                .padding(.horizontal, DS.Space.iconGap)
                .padding(.vertical, DS.Space.hairGap)
                .background(hover ? Color.accentColor.opacity(DS.Tint.fill) : .clear, in: RoundedRectangle(cornerRadius: DS.Radius.small))
                .foregroundStyle(hover ? Color.accentColor : .primary)
        }
        .buttonStyle(.plain)
        .padding(.leading, -DS.Space.iconGap)
        .onHover { hover = $0 }
        .help("Filter by \(text)")
    }
}

/// The selected image, large. `PreviewModel` decides what to show (the thumbnail at once, a sharper
/// decode when the selection rests); this view only draws it, and reads nothing else, so stepping
/// through images redraws this view alone. Tall images are capped so the details
/// stay visible.
struct PreviewImage: View {
    let preview: PreviewModel
    @Environment(\.displayScale) private var displayScale

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: DS.Radius.cell).fill(.quaternary)
            if let image = preview.image {
                Image(decorative: image, scale: 1)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
            }
            // The sharper image fades in over the thumbnail; the thumbnail is never taken away first.
            if let sharp = preview.sharpImage {
                Image(decorative: sharp, scale: 1)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .transition(.opacity)
            }
        }
        .aspectRatio(preview.aspect, contentMode: .fit)
        .frame(maxWidth: .infinity, maxHeight: DS.Size.previewMaxHeight)
        .clipShape(RoundedRectangle(cornerRadius: DS.Radius.cell))
        // A sunk bezel around the image, like a screen set into the card.
        .padding(DS.Space.iconGap)
        .frame(maxWidth: .infinity)
        .sunk(radius: DS.Radius.large)
        // The space an image can take here, so originals are decoded at this size and no larger.
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width in
            preview.box = CGSize(width: max(width, 1), height: DS.Size.previewMaxHeight)
            preview.scale = displayScale
        }
    }
}

/// An online-only image the scan left unread: what it is, and a key to download it.
struct OnlineOnlyNote: View {
    let model: LibraryModel
    let id: Int64

    var body: some View {
        let fetching = model.fetching.contains(id)
        VStack(alignment: .leading, spacing: DS.Space.s) {
            Label("Online only. Its thumbnail and prompt are read once it is on this Mac.", systemImage: "icloud")
                .dsText(.meta).foregroundStyle(.secondary)
            Button(fetching ? "Downloading…" : "Download") { model.fetchFromCloud(id) }
                .buttonStyle(.key)
                .disabled(fetching || !model.isOnline)
                .help("Download this image from iCloud Drive or your cloud app, then read it")
        }
    }
}
