import AppKit
import SwiftUI
import Observation
import BlazebunnyCore

extension Notification.Name {
    /// The viewer closed on another image: the grid selects it and scrolls to it.
    static let gridRevealSelection = Notification.Name("bbGridRevealSelection")
}

// MARK: - Preferences

/// What the full-screen viewer shows behind the image (Preferences > Viewer). Default: solid black.
enum ViewerBackground: String, CaseIterable, Identifiable {
    case black, white, cream, frame, custom

    static let key = "viewerBackground"
    static let customKey = "viewerCustomColor"
    static let defaultCustom = "#202020"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .black: "Black"
        case .white: "White"
        case .cream: "Cream"
        case .frame: "Frame"
        case .custom: "Custom colour"
        }
    }

    func color(custom: String) -> Color {
        switch self {
        case .black: DS.Palette.viewerBlack
        case .white: DS.Palette.viewerWhite
        case .cream: DS.Palette.viewerCream
        case .frame: DS.Palette.viewerFrame
        case .custom: HexColor.color(custom) ?? DS.Palette.viewerBlack
        }
    }

    /// Controls over a light background turn ink, so they stay readable.
    func isLight(custom: String) -> Bool {
        switch self {
        case .white, .cream: true
        case .black, .frame: false
        case .custom: HexColor.luminance(custom) > 0.5
        }
    }
}

/// A colour kept in the defaults as `#RRGGBB` (sRGB).
enum HexColor {
    static func components(_ hex: String) -> (Double, Double, Double)? {
        var s = hex.trimmingCharacters(in: .whitespaces)
        if s.hasPrefix("#") { s.removeFirst() }
        guard s.count == 6, let v = UInt32(s, radix: 16) else { return nil }
        return (Double((v >> 16) & 0xFF) / 255, Double((v >> 8) & 0xFF) / 255, Double(v & 0xFF) / 255)
    }

    static func color(_ hex: String) -> Color? {
        components(hex).map { Color(.sRGB, red: $0.0, green: $0.1, blue: $0.2) }
    }

    static func luminance(_ hex: String) -> Double {
        guard let (r, g, b) = components(hex) else { return 0 }
        return 0.2126 * r + 0.7152 * g + 0.0722 * b
    }

    static func hex(_ color: Color) -> String {
        guard let c = NSColor(color).usingColorSpace(.sRGB) else { return ViewerBackground.defaultCustom }
        func byte(_ x: CGFloat) -> Int { Int((min(max(x, 0), 1) * 255).rounded()) }
        return String(format: "#%02X%02X%02X", byte(c.redComponent), byte(c.greenComponent), byte(c.blueComponent))
    }
}

// MARK: - State

/// Zoom steps of the viewer: fitted to the screen, or a fixed number of image pixels per screen pixel.
enum ViewerZoom: Equatable {
    case fit
    case actual(Double)

    static let steps: [Double] = [0.5, 1, 2, 4]

    var title: String {
        switch self {
        case .fit: "Fit"
        case .actual(let z): "\(Int((z * 100).rounded()))%"
        }
    }
}

/// What the viewer shows apart from the image: zoom, whether the controls are up, the full-size decode.
@MainActor @Observable
final class ViewerState {
    var zoom: ViewerZoom = .fit { didSet { if zoom != oldValue { zoomChanged() } } }
    var chromeVisible = true
    /// The original at full size, for zoom steps above fit (decoded when asked, dropped when the image changes).
    private(set) var full: CGImage?
    private(set) var fullID: Int64?

    @ObservationIgnored weak var model: LibraryModel?
    @ObservationIgnored private var hideTask: Task<Void, Never>?
    @ObservationIgnored private var fullTask: Task<Void, Never>?

    /// The mouse moved: show the controls, and hide them again after a short rest.
    func poke() {
        if !chromeVisible { withMotion { chromeVisible = true } }
        hideTask?.cancel()
        hideTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1.6))
            guard !Task.isCancelled, let self else { return }
            self.hideChrome()
        }
    }

    func hideChrome() {
        hideTask?.cancel()
        guard chromeVisible else { return }
        withMotion { chromeVisible = false }
        NSCursor.setHiddenUntilMouseMoves(true)
    }

    private func withMotion(_ change: () -> Void) {
        if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion { change() } else { withAnimation(.easeOut(duration: 0.2), change) }
    }

    /// The selection moved to another image.
    func imageChanged() {
        if fullID != model?.selection.last { full = nil; fullID = nil }
        zoomChanged()
    }

    private func zoomChanged() {
        fullTask?.cancel()
        guard case .actual = zoom, let model, let id = model.selection.last, fullID != id,
              let request = model.viewerRequest(id: id) else { return }
        let pixels = max(request.width ?? 0, request.height ?? 0)
        guard pixels > 0 else { return }
        fullTask = Task { [weak self] in
            // A short rest, so holding an arrow key at 100% does not read every original on the way.
            try? await Task.sleep(for: .milliseconds(80))
            if Task.isCancelled { return }
            let image = await Task.detached(priority: .userInitiated) { PreviewDecoder.decode(url: request.url, maxPixel: pixels) }.value
            guard !Task.isCancelled, let self, self.model?.selection.last == id else { return }
            self.full = image
            self.fullID = id
        }
    }

    func reset() {
        hideTask?.cancel()
        fullTask?.cancel()
        full = nil
        fullID = nil
        zoom = .fit
        chromeVisible = true
    }
}

// MARK: - Model

extension LibraryModel {
    func viewerRequest(id: Int64) -> PreviewModel.Request? {
        guard let position = grid.position(ofID: id), let lib = library else { return nil }
        let item = grid.items[position]
        return PreviewModel.Request(id: item.id, url: lib.root.appendingPathComponent(item.relPath), width: item.width, height: item.height)
    }

    /// Opens the full-screen viewer on the selected image (the first one when nothing is selected).
    func openViewer() {
        guard library != nil, !grid.items.isEmpty, !viewerOpen else { return }
        if selection.isEmpty { selection = [grid.items[0].id] }
        let window = NSApp.keyWindow ?? NSApp.mainWindow
        ViewerController.shared.open(model: self, over: window)
    }

    func closeViewer() {
        guard viewerOpen else { return }
        ViewerController.shared.close()
    }

    /// Moves the selection `delta` images along the grid's order, staying in range.
    func stepViewer(_ delta: Int) {
        guard !grid.items.isEmpty else { return }
        let here = selection.last.flatMap { grid.position(ofID: $0) } ?? 0
        let there = min(max(here + delta, 0), grid.items.count - 1)
        guard there != here || selection.count != 1 else { return }
        selection = [grid.items[there].id]
    }

    func showInViewer(_ id: Int64) {
        guard selection != [id] else { return }
        selection = [id]
    }
}

// MARK: - Window

/// A borderless window over the whole screen: no title bar, no toolbar, nothing but the image.
final class ViewerWindow: NSWindow {
    var onKey: ((NSEvent) -> Bool)?

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }

    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown, onKey?(event) == true { return }
        super.sendEvent(event)
    }
}

/// Opens and closes the viewer window, and turns key presses into steps.
@MainActor
final class ViewerController {
    static let shared = ViewerController()

    private var window: ViewerWindow?
    private weak var model: LibraryModel?
    private weak var parent: NSWindow?
    let state = ViewerState()

    func open(model: LibraryModel, over parent: NSWindow?) {
        guard window == nil, let screen = parent?.screen ?? NSScreen.main else { return }
        self.model = model
        self.parent = parent
        state.reset()
        state.model = model
        let preview = model.viewerPreview
        preview.box = CGSize(width: screen.frame.width - 2 * DS.Size.viewerMargin, height: screen.frame.height - 2 * DS.Size.viewerMargin)
        preview.scale = screen.backingScaleFactor
        model.viewerOpen = true
        if let id = model.selection.last { model.showPreview(id: id, previous: nil) }

        let w = ViewerWindow(contentRect: screen.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        w.isReleasedWhenClosed = false
        w.backgroundColor = .black
        w.collectionBehavior = [.fullScreenAuxiliary, .moveToActiveSpace]
        w.hasShadow = false
        w.acceptsMouseMovedEvents = true
        w.contentView = NSHostingView(rootView: ViewerView(model: model, state: state, close: { [weak self] in self?.close() }))
        w.onKey = { [weak self] event in self?.key(event) ?? false }
        w.setFrame(screen.frame, display: false)
        NSApp.presentationOptions = [.autoHideDock, .autoHideMenuBar]
        w.alphaValue = 0
        w.makeKeyAndOrderFront(nil)
        let quick = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = quick ? 0 : 0.18
            w.animator().alphaValue = 1
        }
        window = w
        state.poke()
    }

    func close() {
        guard let w = window, let model else { return }
        window = nil
        model.viewerOpen = false
        model.viewerPreview.clear()
        state.reset()
        NSApp.presentationOptions = []
        w.orderOut(nil)
        parent?.makeKeyAndOrderFront(nil)
        // Back in the main window: the inspector catches up, the grid shows where the viewer ended.
        if let id = model.selection.last {
            model.showPreview(id: id, previous: nil)
            model.loadDetail(id)
        }
        NotificationCenter.default.post(name: .gridRevealSelection, object: nil)
    }

    /// Keys of the viewer. Returns false for keys it leaves to the system (⌘Q, ⌘W, …).
    private func key(_ event: NSEvent) -> Bool {
        guard let model else { return false }
        let mods = event.modifierFlags.intersection([.command, .control, .option])
        if mods.contains(.command) {
            if event.charactersIgnoringModifiers == "w" { close(); return true }
            return false
        }
        state.hideChrome()
        switch event.keyCode {
        case 53, 49: close()                                  // Esc, Space
        case 123, 126: model.stepViewer(-1); state.imageChanged() // left, up
        case 124, 125: model.stepViewer(1); state.imageChanged()  // right, down
        case 115: model.stepViewer(-model.items.count); state.imageChanged() // Home
        case 119: model.stepViewer(model.items.count); state.imageChanged()  // End
        case 116: model.stepViewer(-10); state.imageChanged()  // Page Up
        case 121: model.stepViewer(10); state.imageChanged()   // Page Down
        case 36: model.openOriginal()                        // Return
        default:
            switch event.charactersIgnoringModifiers {
            case "0", "f": state.zoom = .fit
            case "1": state.zoom = .actual(1)
            case "2": state.zoom = .actual(2)
            case "z": state.zoom = state.zoom == .fit ? .actual(1) : .fit
            case "+", "=": zoomStep(1)
            case "-": zoomStep(-1)
            default: return false
            }
        }
        return true
    }

    private func zoomStep(_ direction: Int) {
        let steps = ViewerZoom.steps
        switch state.zoom {
        case .fit: state.zoom = .actual(direction > 0 ? 1 : 0.5)
        case .actual(let z):
            let i = steps.firstIndex(of: z) ?? 1
            let j = i + direction
            state.zoom = j < 0 ? .fit : .actual(steps[min(j, steps.count - 1)])
        }
    }
}

// MARK: - Views

struct ViewerView: View {
    let model: LibraryModel
    let state: ViewerState
    let close: () -> Void
    @AppStorage(ViewerBackground.key) private var backgroundRaw = ViewerBackground.black.rawValue
    @AppStorage(ViewerBackground.customKey) private var customHex = ViewerBackground.defaultCustom
    @AppStorage(Typeface.defaultsKey) private var useBrandTypeface = true

    private var background: ViewerBackground { ViewerBackground(rawValue: backgroundRaw) ?? .black }

    var body: some View {
        ZStack {
            background.color(custom: customHex).ignoresSafeArea()
            ViewerImage(preview: model.viewerPreview, state: state, framed: background == .frame)
            ViewerSideArrows(model: model, state: state)
            ViewerChrome(model: model, state: state, light: background.isLight(custom: customHex), close: close)
        }
        .onContinuousHover { phase in if case .active = phase { state.poke() } }
        .dsText(.body)
        .tint(DS.Tint.accent)
        .preferredColorScheme(.dark)
        .environment(\.brandTypeface, useBrandTypeface && Typeface.isAvailable)
    }
}

/// The image: fitted (on an ivory mat for the "frame" background), or at a fixed zoom in a scroll view.
private struct ViewerImage: View {
    let preview: PreviewModel
    let state: ViewerState
    let framed: Bool

    var body: some View {
        GeometryReader { geo in
            switch state.zoom {
            case .fit:
                fitted(in: geo.size)
            case .actual(let z):
                zoomed(z, in: geo.size)
            }
        }
    }

    private var best: CGImage? { preview.sharpImage ?? preview.image }

    @ViewBuilder private func fitted(in size: CGSize) -> some View {
        let margin = DS.Size.viewerMargin + (framed ? DS.Size.viewerMat : 0)
        let box = CGSize(width: max(1, size.width - 2 * margin), height: max(1, size.height - 2 * margin))
        let aspect = preview.aspect > 0 ? preview.aspect : 1
        let fit = min(box.width / aspect, box.height)
        let w = fit * aspect, h = fit
        ZStack {
            if let image = preview.image {
                Image(decorative: image, scale: 1).resizable().interpolation(.high)
            }
            if let sharp = preview.sharpImage {
                Image(decorative: sharp, scale: 1).resizable().interpolation(.high).transition(.opacity)
            }
        }
        .frame(width: w, height: h)
        .padding(framed ? DS.Size.viewerMat : 0)
        .background {
            if framed {
                RoundedRectangle(cornerRadius: DS.Radius.cell, style: .continuous)
                    .fill(LinearGradient(colors: [DS.Palette.ivoryTop, DS.Palette.ivoryBottom], startPoint: .top, endPoint: .bottom))
                    .shadow(color: .black.opacity(0.5), radius: 18, y: 8)
            }
        }
        .frame(width: size.width, height: size.height)
    }

    @ViewBuilder private func zoomed(_ z: Double, in size: CGSize) -> some View {
        let scale = preview.scale
        let image = (state.fullID == preview.imageID ? state.full : nil) ?? best
        let px = image.map { CGFloat(max($0.width, $0.height)) } ?? 1
        // Points per image pixel at this zoom, from the image's real long side (not the decode's).
        let long = CGFloat(max(state.model?.viewerRequest(id: preview.imageID ?? -1).map { max($0.width ?? 0, $0.height ?? 0) } ?? 0, Int(px)))
        let aspect = preview.aspect > 0 ? preview.aspect : 1
        let longPoints = long * z / scale
        let w = aspect >= 1 ? longPoints : longPoints * aspect
        let h = aspect >= 1 ? longPoints / aspect : longPoints
        ScrollView([.horizontal, .vertical]) {
            Group {
                if let image {
                    Image(decorative: image, scale: 1).resizable().interpolation(z >= 2 ? .none : .high)
                }
            }
            .frame(width: w, height: h)
            .frame(minWidth: size.width, minHeight: size.height)
        }
        .scrollIndicators(.never)
        .defaultScrollAnchor(.center)
    }
}

/// Wide invisible hit areas at the left and right edges: a click steps back or forward.
private struct ViewerSideArrows: View {
    let model: LibraryModel
    let state: ViewerState

    var body: some View {
        HStack(spacing: 0) {
            side(-1, "chevron.left")
            Spacer(minLength: 0)
            side(1, "chevron.right")
        }
    }

    private func side(_ delta: Int, _ symbol: String) -> some View {
        Color.clear
            .frame(width: DS.Size.viewerSideArrow)
            .contentShape(Rectangle())
            .overlay {
                if state.chromeVisible {
                    Image(systemName: symbol)
                        .dsText(.title)
                        .foregroundStyle(.white.opacity(0.7))
                        .frame(width: DS.Size.control + DS.Space.m, height: DS.Size.control + DS.Space.m)
                        .raisedKey()
                        .transition(.opacity)
                }
            }
            .onTapGesture { model.stepViewer(delta); state.imageChanged() }
    }
}

/// The top bar and the strip, shown only while the mouse moves.
private struct ViewerChrome: View {
    let model: LibraryModel
    let state: ViewerState
    let light: Bool
    let close: () -> Void

    var body: some View {
        VStack {
            if state.chromeVisible {
                ViewerTopBar(model: model, state: state, close: close)
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
            Spacer()
            if state.chromeVisible {
                ViewerStrip(model: model, state: state)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .padding(DS.Space.m)
    }
}

private struct ViewerTopBar: View {
    let model: LibraryModel
    let state: ViewerState
    let close: () -> Void

    var body: some View {
        HStack(spacing: DS.Space.s) {
            Button(action: close) { Image(systemName: "xmark") }
                .buttonStyle(.key)
                .help("Close (Esc or Space)")
            ViewerTitle(model: model)
            Spacer(minLength: DS.Space.m)
            zoomKey(.fit, help: "Fit to screen (0)")
            ForEach(ViewerZoom.steps, id: \.self) { z in
                zoomKey(.actual(z), help: z == 1 ? "Actual pixels (1)" : "")
            }
            Button { model.openOriginal() } label: { Text("Open") }
                .buttonStyle(.key)
                .help("Open in the default app (Return)")
        }
        .padding(DS.Space.s)
        .raised()
    }

    private func zoomKey(_ zoom: ViewerZoom, help: String) -> some View {
        Button { state.zoom = zoom } label: {
            Text(zoom.title).dsText(.label, .number)
        }
        .buttonStyle(state.zoom == zoom ? .primaryKey : .key)
        .help(help)
    }
}

/// The file's name and "12 of 3 400": a view of its own, so the rest of the bar is not redrawn per step.
private struct ViewerTitle: View {
    let model: LibraryModel

    var body: some View {
        let position = model.selection.last.flatMap { model.grid.position(ofID: $0) }
        let item = position.map { model.grid.items[$0] }
        HStack(spacing: DS.Space.s) {
            Text(item.map { ($0.relPath as NSString).lastPathComponent } ?? "")
                .dsText(.headline)
                .lineLimit(1)
                .truncationMode(.middle)
            if let position {
                Text("\(position + 1) of \(model.grid.items.count)")
                    .dsText(.label, .number)
                    .foregroundStyle(.secondary)
            }
        }
    }
}

/// A strip of thumbnails around the current image. Only the cells near it exist, so it costs the
/// same in a library of 100 or 100 000 images.
private struct ViewerStrip: View {
    let model: LibraryModel
    let state: ViewerState
    private static let reach = 7

    var body: some View {
        let items = model.grid.items
        let here = model.selection.last.flatMap { model.grid.position(ofID: $0) } ?? 0
        let lo = max(0, here - Self.reach), hi = min(items.count - 1, here + Self.reach)
        HStack(spacing: DS.Space.xs) {
            if lo <= hi {
                ForEach(lo...hi, id: \.self) { p in
                    ViewerStripCell(model: model, item: items[p], current: p == here)
                        .onTapGesture { model.showInViewer(items[p].id); state.imageChanged() }
                }
            }
        }
        .padding(DS.Space.s)
        .raised()
    }
}

private struct ViewerStripCell: View {
    let model: LibraryModel
    let item: BrowseItem
    let current: Bool
    @State private var image: CGImage?

    var body: some View {
        ZStack {
            DS.Palette.well
            if let image {
                Image(decorative: image, scale: 1).resizable().aspectRatio(contentMode: .fill)
            }
        }
        .frame(width: DS.Size.viewerStripCell, height: DS.Size.viewerStripCell)
        .clipShape(RoundedRectangle(cornerRadius: DS.Radius.cell, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: DS.Radius.cell, style: .continuous)
                .strokeBorder(current ? DS.Tint.accent : Color.clear, lineWidth: 2)
        }
        .opacity(current ? 1 : 0.72)
        .task(id: item.id) {
            if let cached = model.thumbnails.best(item.id) { image = cached.image; return }
            guard let location = model.thumbnails.location(for: item) else { return }
            let id = item.id
            model.thumbnails.load(id, at: location, detail: .small) { loaded in
                if self.item.id == id { self.image = loaded }
            }
        }
    }
}
