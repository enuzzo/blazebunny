import SwiftUI
import AppKit
import BlazebunnyCore

@main
struct BlazebunnyApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate
    @State private var model = LibraryModel()

    init() {
        Perf.launchMark("appInitStart")
        Typeface.registerBundled()
        Perf.launchMark("appInit")
    }

    var body: some Scene {
        Window("Blazebunny", id: "main") {
            ContentView(model: model)
                .frame(minWidth: 1000, minHeight: 600)
        }
        // These belong to the main window (they were attached to the Settings scene, where the size did nothing).
        .defaultSize(width: 1440, height: 900)
        .windowToolbarStyle(.unified)
        .commands {
            CommandGroup(replacing: .appInfo) {
                Button("About Blazebunny") { BuildInfo.showAbout() }
            }
            CommandGroup(replacing: .newItem) {
                Button("Open Folder…") { model.openFolderPanel() }
                    .keyboardShortcut("o")
                Button("Open Ghost Folder…") { model.openFolderPanel(ghost: true) }
                    .keyboardShortcut("o", modifiers: [.command, .shift])
                Button("Close Ghost") { if let g = model.currentLibrary, g.isGhost { model.closeGhost(g) } }
                    .disabled(!model.currentIsGhost)
            }
            CommandGroup(after: .textEditing) {
                Button("Find") { model.searchFocusRequest += 1 }
                    .keyboardShortcut("f")
                    .disabled(model.library == nil)
            }
            CommandMenu("Library") {
                Button("Rescan") { model.rescan() }
                    .keyboardShortcut("r")
                    .disabled(model.library == nil || !model.isOnline)
                Divider()
                Button("Clear All") { model.clearAll() }
                    .keyboardShortcut(.delete, modifiers: [.command, .shift])
                    .disabled(model.library == nil)
            }
            CommandGroup(after: .toolbar) {
                // The title is a view of its own: the app's scenes are not rebuilt when it changes.
                Button { model.fillCells.toggle() } label: { FillMenuTitle(model: model) }
                    .keyboardShortcut("f", modifiers: [.command, .option])
                Button("Bigger Thumbnails") { model.cellSize = min(DS.Size.thumbnailMax, model.cellSize + DS.Size.thumbnailStep) }
                    .keyboardShortcut("+")
                Button("Smaller Thumbnails") { model.cellSize = max(DS.Size.thumbnailMin, model.cellSize - DS.Size.thumbnailStep) }
                    .keyboardShortcut("-")
                Divider()
            }
        }
        Settings {
            PreferencesView()
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        // Needed when launched as a bare executable (swift run).
        NSApp.setActivationPolicy(.regular)
        NSApp.activate()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

/// The window: sidebar, grid column and inspector. Its body reads only what changes rarely (title,
/// alerts); everything that changes often (the grid's items, the scan's progress, thumbnail size,
/// the selection) is read by a small view of its own, so a tick of one never redraws the others.
struct ContentView: View {
    @Bindable var model: LibraryModel
    @State private var showInspector = true
    @State private var showSave = false
    @AppStorage(Typeface.defaultsKey) private var useBrandTypeface = true
    @FocusState private var searchFocused: Bool

    var body: some View {
        // The font modifier reads the environment, so it sits inside `.environment`.
        content
            .dsText(.body)
            .tint(DS.Tint.accent)
            .environment(\.brandTypeface, useBrandTypeface && Typeface.isAvailable)
    }

    var content: some View {
        NavigationSplitView {
            SidebarView(model: model)
                .navigationSplitViewColumnWidth(min: 220, ideal: 248, max: 340)
        } detail: {
            DetailColumn(model: model)
                .inspector(isPresented: $showInspector) {
                    // The inspector is a raised card on the shell; its back is the flight log.
                    InspectorCard(model: model)
                        .padding(.vertical, DS.Space.s)
                        .padding(.trailing, DS.Space.m)
                        .background { WindowBackdrop() }
                        .inspectorColumnWidth(min: 300, ideal: 352, max: 520)
                }
        }
        .toolbar(removing: .title)
        .background { WindowBackdrop() }
        .preferredColorScheme(.dark)
        .searchable(text: $model.query.text, placement: .toolbar, prompt: "Search prompts and names")
        .searchFocused($searchFocused)
        .onChange(of: model.searchFocusRequest) { _, _ in searchFocused = true }
        // The flight log is the back of the inspector card: asking for it shows the card.
        .onChange(of: model.flightLogShown) { _, shown in if shown { showInspector = true } }
        .onChange(of: showInspector) { _, shown in if !shown, model.flightLogShown { model.flightLogShown = false } }
        .onReceive(NotificationCenter.default.publisher(for: .benchToggleInspector)) { note in
            // The bench can also say which state it wants, so a toggle lost to a busy window
            // server does not leave every later phase measured with the wrong panels.
            showInspector = (note.object as? Bool) ?? !showInspector
        }
        .toolbar {
            ToolbarItemGroup { ThumbnailControls(model: model) }
            ToolbarItem { SaveSearchButton(model: model, showSave: $showSave) }
            ToolbarItem {
                Button { showInspector.toggle() } label: { Label("Inspector", systemImage: "sidebar.right") }
                    .help("Show or hide the inspector (⌥⌘I)")
                    .keyboardShortcut("i", modifiers: [.command, .option])
            }
        }
        .sheet(isPresented: $showSave) { SaveSearchSheet(model: model, existing: nil) }
        .background {
            Button("") { if model.library != nil { showSave = true } }
                .keyboardShortcut("s")
                .hidden()
            // The flight log has no menu item: it is found in the status bar. This is its key.
            Button("") { if model.library != nil { model.flightLogShown.toggle() } }
                .keyboardShortcut("l", modifiers: [.command, .option])
                .hidden()
        }
        .alert("Blazebunny", isPresented: Binding(get: { model.errorMessage != nil }, set: { if !$0 { model.errorMessage = nil } })) {
            Button("OK") { model.errorMessage = nil }
        } message: {
            Text(model.errorMessage ?? "")
        }
        .alert(model.onlineOnlyPrompt.map { "Download \($0.count.formatted()) Online-Only \($0.count == 1 ? "Image" : "Images")?" } ?? "",
               isPresented: Binding(get: { model.onlineOnlyPrompt != nil }, set: { if !$0 { model.onlineOnlyPrompt = nil } }),
               presenting: model.onlineOnlyPrompt) { _ in
            Button("Download") { model.setDownloadsOnlineOnly(true) }
            Button("Cancel", role: .cancel) {}
        } message: { p in
            Text(OnlineOnlyText.question(bytes: p.bytes))
        }
    }
}

/// The inspector as a card with two faces: the inspector, and the flight log on its back. It reads
/// only which face is up, and turns over when that changes (Reduce Motion: it just changes).
struct InspectorCard: View {
    let model: LibraryModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        FlipCard(flipped: model.flightLogShown && model.library != nil) {
            face { InspectorView(model: model) }
        } back: {
            face { FlightLogView(model: model) }
        }
        .animation(reduceMotion ? nil : DS.Motion.flip, value: model.flightLogShown)
    }

    private func face(@ViewBuilder _ content: () -> some View) -> some View {
        content()
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .clipShape(RoundedRectangle(cornerRadius: DS.Radius.large, style: .continuous))
            .raised()
    }
}

struct FillMenuTitle: View {
    let model: LibraryModel
    var body: some View { Text(model.fillCells ? "Fit Thumbnails" : "Fill Thumbnails") }
}

/// Fill or fit, thumbnail size and sort order: the toolbar's grid controls.
struct ThumbnailControls: View {
    @Bindable var model: LibraryModel

    var body: some View {
        Picker("Thumbnails", selection: $model.fillCells) {
            Text("Fill").tag(true)
            Text("Fit").tag(false)
        }
        .pickerStyle(.segmented)
        .help("Fill crops thumbnails to squares; Fit shows whole images (⌥⌘F)")
        Slider(value: $model.cellSize, in: DS.Size.thumbnailMin...DS.Size.thumbnailMax) { Text("Thumbnail Size") }
            .frame(width: DS.Size.toolbarSlider)
            .help("Thumbnail size (⌘+ / ⌘−)")
        Picker("Sort", selection: $model.query.sort) {
            ForEach(ItemSort.allCases, id: \.self) { Text($0.title).tag($0) }
        }
        .pickerStyle(.menu)
        .help("Sort order. Dates are the ones embedded in the file when present.")
    }
}

struct SaveSearchButton: View {
    let model: LibraryModel
    @Binding var showSave: Bool

    var body: some View {
        if let s = model.activeSavedSearch, model.savedSearchIsModified {
            // Saving a new search is the safe primary action; overwriting is a menu choice.
            Menu {
                Button("Save as New Search…") { showSave = true }
                Button("Update “\(s.name)” with Current Filters") { model.updateSavedSearch(s.id) }
            } label: {
                Label("Save Search", systemImage: "bookmark.fill")
            } primaryAction: {
                showSave = true
            }
            .help("Save these filters as a new search. “\(s.name)” has changed: open the menu to update it instead.")
        } else {
            Button { showSave = true } label: { Label("Save Search", systemImage: "bookmark") }
                .help("Save the current filters and search as a sidebar item (⌘S)")
                .disabled(model.library == nil)
        }
    }
}

/// The middle column: header row, grid (or what stands in for it) and the status bar.
struct DetailColumn: View {
    let model: LibraryModel

    var body: some View {
        VStack(spacing: 0) {
            if model.library == nil {
                ContentUnavailableView {
                    Label("Blazebunny", systemImage: "hare")
                } description: {
                    Text("Hops through your archive faster than you can scroll.\nOpen a folder of images to start. Blazebunny only reads it.")
                } actions: {
                    // The one thing to do here: the view's accent key.
                    Button("Open Folder…") { model.openFolderPanel() }.keyboardShortcut("o").buttonStyle(.primaryKey(large: true))
                }
                // Fills the column: hugging its text, it sat in a box of backdrop with the status bar
                // squeezed under the button.
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                // Header, filters and grid sit in one sunk well on the shell; thumbnails stay uncovered.
                VStack(spacing: 0) {
                    HeaderRow(model: model)
                    Divider().overlay(DS.Palette.hairline)
                    GridArea(model: model)
                }
                .clipShape(RoundedRectangle(cornerRadius: DS.Radius.large, style: .continuous))
                .sunk()
                .ghostOutline(model.currentIsGhost)
                .padding(.top, DS.Space.s)
                .padding(.horizontal, DS.Space.s)
            }
            StatusBar(model: model)
        }
        .background { WindowBackdrop() }
        .navigationTitle(model.viewTitle)
    }
}

/// One row: what you are looking at, then how to narrow it.
struct HeaderRow: View {
    let model: LibraryModel

    var body: some View {
        HStack(spacing: 0) {
            PageHeader(title: model.viewTitle, subtitle: subtitle, isGhost: model.currentIsGhost,
                       contextKind: model.contextKind, crumbs: model.contextCrumbs) { model.selectSidebar($0) }
                .padding(.leading, DS.Space.l)
            FilterRow(model: model)
        }
        .frame(height: DS.Size.headerRow)
    }

    var subtitle: String {
        // Only the first screen is loaded yet: do not show a count that is about to change.
        if model.isPartialPage { return "" }
        // The total of what is being browsed: the library, or the open folder with everything below it.
        let total = model.query.folder.flatMap { model.folderTree.nodes[$0]?.subtreeCount } ?? model.counts.total
        let shown = model.grid.items.count
        if shown == total { return "\(total.formatted()) images" }
        return "\(shown.formatted()) of \(total.formatted()) images"
    }
}

/// The grid, or the message that stands in for it when there is nothing to show.
struct GridArea: View {
    let model: LibraryModel

    var body: some View {
        if Perf.firstScanDemo {
            FirstScanView(libraryName: model.currentLibrary?.name ?? model.viewTitle, found: model.counts.total)
        } else {
            content
        }
    }

    @ViewBuilder var content: some View {
        switch model.contentState {
        case .grid:
            GridHost(model: model)
        case .noMatches:
            if let message = model.emptyViewMessage {
                // A built-in view with nothing in it (Generated in a library of photos) is not a
                // filter gone wrong: say what is missing, offer nothing to clear.
                ContentUnavailableView(message.title, systemImage: message.symbol, description: Text(message.text))
                    .frame(maxHeight: .infinity)
            } else {
                ContentUnavailableView {
                    Label("No Matches", systemImage: "line.3.horizontal.decrease.circle")
                } description: {
                    Text(model.query.filter.isEmpty && model.query.text.isEmpty && model.query.folder != nil
                         ? "No images in this folder."
                         : model.query.filter.isEmpty && !model.query.text.isEmpty
                         ? "No images match “\(model.query.text)”."
                         : "No images match these filters.")
                } actions: {
                    // Nothing to clear: no button, rather than one that cannot be pressed.
                    if !(model.query.filter.isEmpty && model.query.text.isEmpty) {
                        Button("Clear All") { model.clearAll() }.buttonStyle(.key(large: true))
                    }
                }
                .frame(maxHeight: .infinity)
            }
        case .looking:
            if model.isOnline {
                // The first scan: the empty grid tells what is happening (`FirstScanView`).
                FirstScanView(libraryName: model.currentLibrary?.name ?? model.viewTitle, found: model.progress?.total ?? 0)
            } else {
                ContentUnavailableView {
                    Label("Folder not connected", systemImage: "externaldrive.badge.xmark")
                } description: {
                    Text("Connect the disk to read this folder.")
                }
                .frame(maxHeight: .infinity)
            }
        case .noImages:
            ContentUnavailableView("No Images", systemImage: "photo.on.rectangle",
                                   description: Text("This folder has no supported images."))
                .frame(maxHeight: .infinity)
        }
    }
}

/// Reads exactly what the grid needs, so nothing else that changes in the model reaches it.
struct GridHost: View {
    let model: LibraryModel

    var body: some View {
        GridView(model: model, revision: model.grid.revision, cloudRevision: model.onlineOnlyRevision, cellSize: model.cellSize, fill: model.fillCells)
    }
}

/// Large, light page title above the filters. The window title stays set for
/// accessibility and Mission Control; only its toolbar rendering is removed.
struct PageHeader: View {
    let title: String
    let subtitle: String
    var isGhost = false
    var contextKind = ""
    var crumbs: [LibraryModel.Crumb] = []
    var onSelect: (SidebarItem) -> Void = { _ in }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if !contextKind.isEmpty { ContextLine(kind: contextKind, crumbs: crumbs, isGhost: isGhost, onSelect: onSelect) }
            titleRow
        }
        .frame(maxWidth: 380, alignment: .leading)
        .fixedSize(horizontal: true, vertical: false)
        .animation(DS.Motion.view, value: title)
    }

    private var titleRow: some View {
        HStack(alignment: .firstTextBaseline, spacing: DS.Space.s) {
            if isGhost { GhostIcon(size: DS.Size.iconTitle).alignmentGuide(.firstTextBaseline) { $0[.bottom] - 2 } }
            Text(title)
                .dsText(.title)
                .lineLimit(1)
                .truncationMode(.middle)
            if !subtitle.isEmpty {
                RichText(subtitle, .label)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .fixedSize()
            }
        }
    }
}

/// Which build is running: version, commit count and commit (`+` = built with uncommitted changes).
/// Stamped into the app's Info.plist by `scripts/build-app.sh`; a bare `swift run` shows "dev".
enum BuildInfo {
    static let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0"
    static let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "dev"
    static let commit = Bundle.main.infoDictionary?["BlazebunnyCommit"] as? String ?? "dev"
    static let builtAt = Bundle.main.infoDictionary?["BlazebunnyBuiltAt"] as? String ?? ""
    /// The standard About panel, with the build spelled out under the version.
    @MainActor static func showAbout() {
        let credits = NSAttributedString(string: "Build \(build) · \(builtAt.isEmpty ? "dev" : builtAt)\nCommit \(commit)",
                                         attributes: [.font: NSFont.systemFont(ofSize: 11), .foregroundColor: NSColor.secondaryLabelColor])
        NSApp.orderFrontStandardAboutPanel(options: [.credits: credits])
    }
    static var short: String { "v\(version) · \(builtAt.isEmpty ? "b" + build : builtAt) · \(commit)" }
    static var long: String { "Blazebunny \(version), build \(build), commit \(commit)" + (builtAt.isEmpty ? "" : ", built \(builtAt)") }
}

/// The status bar at rest: the done panel and "Up to date", or for a few seconds what the scan
/// that just ended did ("3,012 images in 1.8 s"). A click turns the inspector over to the flight log.
struct LandedKey: View {
    let model: LibraryModel

    var body: some View {
        Button { model.flightLogShown.toggle() } label: {
            HStack(spacing: DS.Space.m) {
                ActivityDots(mode: .done)
                if let note = model.lapNote {
                    if note.record { Image(systemName: "flame.fill").dsIcon(DS.Size.iconSmall) }
                    RichText(note.text, .label).foregroundStyle(.primary)
                } else {
                    Text("Up to date").dsText(.label)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(model.flightLogShown ? "Close the flight log (⌥⌘L)" : "Flight log (⌥⌘L)")
        .accessibilityLabel(model.lapNote.map { "\($0.text). Flight log" } ?? "Up to date. Flight log")
    }
}

struct StatusBar: View {
    let model: LibraryModel

    var body: some View {
        HStack(spacing: DS.Space.m) {
            if model.library != nil {
                // State shows by exception: quiet when connected, coral when not.
                Image(systemName: model.isOnline ? "externaldrive" : "externaldrive.badge.xmark")
                    .foregroundStyle(model.isOnline ? Color.secondary : DS.Tint.warning)
                    .help(model.isOnline ? "Folder connected" : "Folder not connected: browsing the cached index")
                // No rolling digits here: the header's subtitle already rolls the same counts, and every
                // rolling text costs the main thread a blur of its glyphs for each frame of the roll.
                RichText(summary, .label)
                if model.counts.thumbnailsOnlineOnly > 0 { OnlineOnlyKey(model: model) }
                Spacer()
                if let p = model.progress, p.phase != .done {
                    // Activity in dots: a beam finding files while listing and reading, thumbnails being made.
                    ActivityDots(mode: p.phase == .thumbnails ? .working : .scanning)
                    RichText(phaseText(p), .label)
                } else if let failure = model.scanFailure {
                    // A scan that stopped must not leave a stale "listing" status behind.
                    Label("Scan stopped · Rescan with ⌘R", systemImage: "exclamationmark.triangle")
                        .foregroundStyle(DS.Tint.warning)
                        .help(failure)
                } else if model.scanFinished, model.isOnline {
                    LandedKey(model: model)
                }
            }
        }
        .foregroundStyle(.secondary)
        .padding(.horizontal, DS.Space.l)
        // The whole width also when it is empty (no library): its rule was a dash under the welcome.
        .frame(maxWidth: .infinity)
        .frame(height: DS.Size.statusBar)
        .overlay(alignment: .top) { Divider() }
    }

    var summary: String {
        let c = model.counts
        // While scanning, the thumbnail count is on the right: do not say it twice.
        let scanning = model.progress.map { $0.phase != .done } ?? false
        return Self.summaryText(c, scanning: scanning)
    }

    /// Only what says something: a library of photos has no prompts to count, and thumbnails are
    /// worth a word only while some are still missing.
    static func summaryText(_ c: LibraryIndex.Counts, scanning: Bool) -> String {
        var parts = ["\(c.total.formatted()) indexed"]
        if c.withPrompt > 0 { parts.append("\(c.withPrompt.formatted()) with prompt") }
        // Online-only files have none on purpose: they are counted apart, by `OnlineOnlyKey`.
        if !scanning, c.thumbnailsDone + c.thumbnailsOnlineOnly < c.total { parts.append("\(c.thumbnailsDone.formatted()) thumbnails") }
        return parts.joined(separator: " · ")
    }

    func phaseText(_ p: ScanProgress) -> String {
        switch p.phase {
        case .enumerating: return "Listing files… \(p.total.formatted())"
        case .metadata:
            return "Reading metadata \(p.metadataDone.formatted()) / \(p.total.formatted()) · Thumbnails \(p.thumbnailsDone.formatted())"
        case .thumbnails:
            let mbps = p.elapsed > 0 ? Double(p.bytesRead) / 1e6 / p.elapsed : 0
            return "Thumbnails \(p.thumbnailsDone.formatted()) / \(p.total.formatted()) · \(String(format: "%.1f", mbps)) MB/s"
        case .done: return ""
        }
    }
}

/// The words about online-only files, in one place.
enum OnlineOnlyText {
    static func question(bytes: Int64) -> String {
        "They are in iCloud Drive or another cloud, not on this Mac ("
            + ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
            + " in all). Each is read once, for its thumbnail and prompt; the thumbnails stay when the cloud"
            + " frees the space again. New online-only images in this library are downloaded too, until you"
            + " turn this off in the library’s menu."
    }
}

/// "1,240 online only" in the status bar: files in the cloud the scan left unread. A click asks
/// whether to download and read them.
struct OnlineOnlyKey: View {
    let model: LibraryModel

    var body: some View {
        let n = model.counts.thumbnailsOnlineOnly
        Button { model.askToDownloadOnlineOnly() } label: {
            HStack(spacing: DS.Space.iconGap) {
                Image(systemName: "icloud").dsIcon(DS.Size.iconSmall)
                Text("\(n.formatted()) online only").dsText(.label)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(model.downloadsOnlineOnly
              ? "Online only, waiting to be downloaded (is the Mac offline?). Click to try again."
              : "Kept in the cloud, not on this Mac: listed but not read, so nothing is downloaded. Click to download and read them.")
    }
}
