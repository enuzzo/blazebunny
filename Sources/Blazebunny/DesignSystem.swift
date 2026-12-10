import SwiftUI
import BlazebunnyCore
import AppKit

/// Blazebunny's design system. Every size, spacing and control style in the
/// app comes from here, so the UI stays on one grid and one vocabulary.
///
/// Rules:
/// - Spacing is a 4 pt scale; layout uses 8, 12, 16 and 24.
/// - Toolbar: system controls only (they become Liquid Glass with the 27 SDK).
///   View-level actions (Save Search, Inspector) live there.
/// - Filter row: only `PillStyle` controls, all 28 pt high.
/// - Inspector: one prominent action (Copy Prompt), every other button bordered,
///   all at the regular control size.
/// - Glass is allowed on chrome and containers (sidebar, inspector panel,
///   collection cards, popovers) through shared styles in this file, and never
///   over the image grid: thumbnails stay sharp and uncovered.
enum DS {
    enum Space {
        static let xs: CGFloat = 4
        static let s: CGFloat = 8
        static let m: CGFloat = 12
        static let l: CGFloat = 16
        static let xl: CGFloat = 24
        /// Between an icon and the text next to it (sidebar rows).
        static let iconText: CGFloat = 10
        /// Between a small icon and its label inside a control.
        static let iconGap: CGFloat = 6
        /// Horizontal padding inside a pill.
        static let pillInset: CGFloat = 10
        /// Padding of popovers and sheets' inner blocks is `m`; a sheet's own margin is this.
        static let sheet: CGFloat = 20
        /// Around a value that turns into a link on hover (2 pt above and below, `iconGap` at the sides).
        static let hairGap: CGFloat = 2
    }

    enum Size {
        /// Height of every control in the filter row and of inspector table rows.
        static let control: CGFloat = 28
        /// Height of the filter row.
        static let filterRow: CGFloat = 44
        /// Title, count and filter pills share this one row.
        static let headerRow: CGFloat = 52
        static let statusBar: CGFloat = 32
        /// Fixed icon column in sidebar rows, so every row's text lines up.
        static let sidebarIcon: CGFloat = 20
        /// Height of a sidebar row.
        static let sidebarRow: CGFloat = 28
        /// Column for the disclosure chevron in front of every sidebar row (empty when a row has none).
        static let sidebarChevron: CGFloat = 14
        /// How far each folder level moves in.
        static let sidebarIndent: CGFloat = 14
        /// Width and height of the thin marker at the leading edge of the selected row.
        static let sidebarMarkerWidth: CGFloat = 3
        static let sidebarMarkerHeight: CGFloat = 14
        /// Glyphs: folder, library and view icons in the sidebar.
        static let sidebarGlyph: CGFloat = 14
        /// Tiny glyphs inside pills (chevron, clear cross).
        static let microIcon: CGFloat = 8
        /// Height of a small status badge (source chip, ghost badge).
        static let badge: CGFloat = 22
        /// Advance of one digit or separator in the mono at 11.5 pt (0.612 em), rounded up.
        static let monoDigitWidth: CGFloat = 7.2
        static let dataBar: CGFloat = 72
        static let dataBarHeight: CGFloat = 4
        /// Charts: the gauge (a compact instrument beside its caption: wide enough for its 41 ticks
        /// to read as ticks, narrow enough to leave the caption half the inspector), its arc, the
        /// dot in front of a named share and the column its percentage sits in ("100%").
        static let gauge: CGFloat = 144
        static let gaugeStroke: CGFloat = 8
        static let chartDot: CGFloat = 6
        static let percentColumn: CGFloat = 32
        static let inspectorLabel: CGFloat = 92
        /// Thumbnails: the slider's range, its starting value and the step of ⌘+ and ⌘−.
        static let thumbnailMin: CGFloat = 80
        static let thumbnailDefault: CGFloat = 160
        static let thumbnailMax: CGFloat = 360
        static let thumbnailStep: CGFloat = 40
        static let toolbarSlider: CGFloat = 100
        /// Height of a month header in the grid.
        static let monthHeader: CGFloat = 40
        /// The source badge in a thumbnail's corner, and the glyph inside it.
        static let cellBadge: CGFloat = 18
        /// Full-screen viewer: the thumbnail strip's cells, the ivory mat of the "frame" background,
        /// the margin around a fitted image, and the width of the hit area of the side arrows.
        static let viewerStripCell: CGFloat = 56
        static let viewerMat: CGFloat = 28
        static let viewerMargin: CGFloat = 24
        static let viewerSideArrow: CGFloat = 88
        static let cellBadgeGlyph: CGFloat = 10
        /// The selection ring around a thumbnail, and how far the image steps back inside it.
        static let selectionRing: CGFloat = 2
        static let selectionInset: CGFloat = 4
        /// Air between a ghost row's dashed outline and the key inside it.
        static let ghostKeyInset: CGFloat = 3
        /// Tallest the inspector's preview image gets, so the details below stay in view.
        static let previewMaxHeight: CGFloat = 300
        /// Icon scale: tiny marks (colour dot, pill chevron), glyphs in popover rows, the ghost in a
        /// badge, in a row, and next to the title.
        static let dot: CGFloat = 8
        static let glyphColumn: CGFloat = 18
        static let iconSmall: CGFloat = 12
        static let iconBadge: CGFloat = 14
        static let iconRow: CGFloat = 16
        static let iconTitle: CGFloat = 18
        /// The clear button at the end of an active pill.
        static let pillClear: CGFloat = 20
        /// Thin vertical rule between groups of pills.
        static let pillRule: CGFloat = 20
        /// Colour swatches in the save-search sheet.
        static let swatch: CGFloat = 16
        /// Popovers and sheets.
        static let popover: CGFloat = 280
        static let popoverWide: CGFloat = 360
        static let popoverMaxHeight: CGFloat = 420
        static let sheet: CGFloat = 380
        static let preferences: CGFloat = 440
        /// Height of the month histogram in the date popover.
        static let histogram: CGFloat = 72
        /// Shortest placeholder block ("No values in this view").
        static let placeholder: CGFloat = 64
        /// The pilot's portrait in the flight log: width to height (the crop of the icon's master
        /// that holds the flames, the goggles and the grin).
        static let portraitAspect: CGFloat = 5 / 4
    }

    /// The shadcn scale: "medium" (8) is every control, 12 is a card or a well, 14 the window.
    /// Discs (dots, avatars) are round; nothing else is a capsule.
    enum Radius {
        static let small: CGFloat = 4
        /// A key inside a sunk track (segmented control).
        static let inner: CGFloat = 6
        static let medium: CGFloat = 8
        static let cell: CGFloat = 8
        /// Cards, wells and the ghost outline around the content area.
        static let large: CGFloat = 12
        static let panel: CGFloat = 12
        static let window: CGFloat = 14
        /// Tiny shapes: histogram bars, orientation glyphs.
        static let hair: CGFloat = 2
    }

    /// Tints by meaning, never by decoration.
    enum Tint {
        /// Lighter indigo so text in this tint keeps a readable contrast on the dark window.
        static let midjourney = Color(red: 0.68, green: 0.72, blue: 1.0)
        static let stableDiffusion = Color(red: 0.557, green: 0.839, blue: 0.627)
        static let camera = Color(red: 0.486, green: 0.812, blue: 0.890)
        /// The sources read from Content Credentials, on hues no other tint uses (between the camera's
        /// cyan and Stable Diffusion's green, a lime, an orchid), matched in lightness to the three above.
        static let openAI = Color(red: 0.498, green: 0.863, blue: 0.769)
        static let google = Color(red: 0.788, green: 0.886, blue: 0.478)
        static let firefly = Color(red: 0.898, green: 0.608, blue: 0.910)
        static let otherAI = Color(red: 0.663, green: 0.706, blue: 0.761)

        /// The tint of an image's source; nil for the sources that carry none (screenshot, unknown).
        static func source(_ s: ItemSource?) -> Color? {
            switch s {
            case .midjourney: return midjourney
            case .stableDiffusion: return stableDiffusion
            case .camera: return camera
            case .openAI: return openAI
            case .google: return google
            case .firefly: return firefly
            case .otherAI: return otherAI
            case .screenshot, .unknown, nil: return nil
            }
        }

        /// Location (GPS) group in the metadata inspector: rose #E2ABC6, matched lightness to the others.
        static let location = Color(red: 0.886, green: 0.671, blue: 0.776)
        /// The accent (Ember): the one primary action, the selection ring, the tip of a chart.
        /// Applied to the window with `.tint`, so `Color.accentColor` is this colour too.
        static let accent = Color(red: 0.949, green: 0.416, blue: 0.129)
        static let accentNS = NSColor(srgbRed: 0.949, green: 0.416, blue: 0.129, alpha: 1)
        /// The top of an accent key's gradient.
        static let accentHi = Color(red: 1.0, green: 0.549, blue: 0.290)
        /// Text and icons on an accent fill (7:1 or better).
        static let onAccent = Color(red: 0.110, green: 0.039, blue: 0.0)
        /// The accent as text on the dark surfaces (4.5:1 or better).
        static let accentText = Color(red: 1.0, green: 0.616, blue: 0.384)
        /// Text of an active filter.
        static var activeText: Color { accentText }
        /// One opacity for every tinted fill.
        static let fill: Double = 0.15
        /// Sidebar icons: one tint per kind of thing, matched in lightness. Colour sits on the icon
        /// only; text stays neutral. Folders and saved searches take their tints from the palette
        /// below; a library is violet.
        static let library = Color(red: 0.76, green: 0.66, blue: 1.0)
        static let folder = Color(red: 0.557, green: 0.839, blue: 0.627)
        /// Opacity of the selected sidebar row's fill (the accent, clearly visible, not flat grey).
        static let selection: Double = 0.30
        /// Offline or something needs attention. Distinct from the amber of ghosts.
        static let warning = Color(red: 0.96, green: 0.45, blue: 0.38)
    }
}

// MARK: - Type scale

extension DS {
    /// The app's type scale. Sizes follow Apple's macOS text styles (body 13,
    /// callout 12, subheadline 11, minimum 10); hierarchy comes from weight and
    /// colour as much as size, and light weights are kept for large display
    /// numbers only. Rationale and sources: `docs/DESIGN-SYSTEM.md`.
    struct TextStyle {
        let size: CGFloat
        let weight: Font.Weight
        /// Points taken off the size when the text is set in the mono: Space Mono is about 12%
        /// wider than Space Grotesk, so 0.5 pt less keeps lines visually even.
        var monoAdjust: CGFloat = 0
        /// Letter spacing in points: tighter on big titles, looser on small caps.
        var tracking: CGFloat = 0

        /// One big statistic (library count). The only place a light-looking, large size is used.
        static let display = TextStyle(size: 40, weight: .regular)
        /// A page or view title. 20 sits between Apple's Title 2 (17) and Title 1 (22) and fits the 52 pt header row.
        static let title = TextStyle(size: 20, weight: .medium, tracking: -0.3)
        /// A sheet or popover heading.
        static let headline = TextStyle(size: 13, weight: .semibold)
        /// Default text: sidebar rows, general copy.
        static let body = TextStyle(size: 13, weight: .regular)
        /// Long text people actually read: the prompt in the inspector.
        static let reading = TextStyle(size: 15, weight: .regular)
        /// Controls and table rows: pills, inspector rows, footer.
        static let label = TextStyle(size: 12, weight: .regular, monoAdjust: 0.5)
        static let labelStrong = TextStyle(size: 12, weight: .semibold, monoAdjust: 0.5)
        /// Secondary information: counts next to titles, notes.
        static let meta = TextStyle(size: 11, weight: .regular, monoAdjust: 0.5)
        static let metaStrong = TextStyle(size: 11, weight: .semibold)
        /// Smallest text (the macOS minimum is 10): uppercase section captions.
        static let caption = TextStyle(size: 10, weight: .semibold, tracking: 0.6)
    }
}

extension View {
    /// Sizes an SF Symbol from the icon scale in `DS.Size` (symbols take their size from a font; this
    /// is the one place that says so, so views never write a font).
    func dsIcon(_ size: CGFloat, weight: Font.Weight = .regular) -> some View {
        font(.system(size: size, weight: weight))
    }

    /// Sets text from the type scale. Words are sans; numbers and data are mono.
    func dsText(_ style: DS.TextStyle, _ role: TextRole = .text) -> some View {
        dsFont(style.size - (role == .number ? style.monoAdjust : 0), weight: style.weight, role)
            .tracking(style.tracking)
    }
}

// MARK: - Dark glass language

extension DS {
    /// Near-black surfaces and hairlines. The app is dark-only.
    enum Palette {
        static let window = Color(red: 0.047, green: 0.051, blue: 0.059)
        /// Tactile surfaces: the shell (window chrome), the sunk well the grid sits in, raised cards,
        /// raised keys, and the ivory key that marks what is selected. Top and bottom of each gradient.
        static let shellTop = Color(red: 0.137, green: 0.141, blue: 0.153)
        static let shellBottom = Color(red: 0.098, green: 0.102, blue: 0.114)
        static let well = Color(red: 0.039, green: 0.043, blue: 0.051)
        static let wellNS = NSColor(srgbRed: 0.039, green: 0.043, blue: 0.051, alpha: 1)
        static let track = Color(red: 0.051, green: 0.055, blue: 0.063)
        static let cardTop = Color(red: 0.145, green: 0.149, blue: 0.165)
        static let cardBottom = Color(red: 0.114, green: 0.118, blue: 0.129)
        static let keyTop = Color(red: 0.122, green: 0.125, blue: 0.137)
        static let keyBottom = Color(red: 0.094, green: 0.098, blue: 0.110)
        static let ivoryTop = Color(red: 0.965, green: 0.945, blue: 0.906)
        static let ivoryBottom = Color(red: 0.847, green: 0.820, blue: 0.761)
        /// Text and icons on ivory: primary and secondary.
        static let ink = Color(red: 0.090, green: 0.086, blue: 0.102)
        static let ink2 = Color(red: 0.369, green: 0.353, blue: 0.322)
        /// Full-screen viewer backgrounds (Preferences > Viewer). Cream is a warm paper white; the
        /// frame is the shell's graphite with the image on an ivory mat.
        static let viewerBlack = Color.black
        static let viewerWhite = Color.white
        static let viewerCream = Color(red: 0.961, green: 0.937, blue: 0.886)
        static let viewerFrame = Color(red: 0.118, green: 0.122, blue: 0.133)
        /// Activity dots: off, a file not read yet, lit, the pilot bunny's dark body (a step above a file
        /// so the body reads inside its ivory outline), the smoke over a sleeping bunny.
        static let dotOff = Color(red: 0.165, green: 0.169, blue: 0.188)
        static let dotFile = Color(red: 0.239, green: 0.247, blue: 0.275)
        static let dotLit = Color(red: 0.851, green: 0.859, blue: 0.886)
        static let dotBody = Color(red: 0.275, green: 0.282, blue: 0.310)
        static let dotSmoke = Color(red: 0.50, green: 0.506, blue: 0.533)
        static let glow = Color(red: 0.30, green: 0.34, blue: 0.45)
        static let hairline = Color.white.opacity(0.09)
        /// Rules between table rows.
        static let rowRule = Color.white.opacity(0.10)
        /// Outline of a control that is off (3:1 is the target for control boundaries; 0.20 is the
        /// strongest that does not make pills shout).
        static let controlStroke = Color.white.opacity(0.20)
        /// Bars that show data are neutral: the accent is kept for selection.
        static let dataBar = Color.white.opacity(0.45)
        static let dataTrack = Color.white.opacity(0.08)
        /// Charts: a share bar that is not the largest, the dark end of the gauge's arc and its lit ticks.
        static let barNeutral = Color(white: 0.42)
        static let gaugeStart = Color(white: 0.36)
        static let gaugeLit = Color(white: 0.79)
        /// A sidebar row under the pointer.
        static let hover = Color.white.opacity(0.07)
        static let glassFill = Color.white.opacity(0.045)
        static let glassFillSolid = Color(red: 0.094, green: 0.098, blue: 0.110)
        /// A value row under the pointer in the inspector.
        static let rowHover = Color.white.opacity(0.04)
        /// Histogram bars that are not selected.
        static let histogramBar = Color.primary.opacity(0.22)
        /// A pill while it is pressed (and the almost-clear fill that keeps the whole pill clickable).
        static let pressed = Color.primary.opacity(0.10)
        static let hitArea = Color.primary.opacity(0.0001)
        /// Opacity of the window colour behind a pinned month header.
        static let headerVeil: CGFloat = 0.88
        /// A thumbnail cell before its image arrives, and the dark chip behind the source badge (AppKit colours for the grid).
        static let cellPlaceholder = NSColor.labelColor.withAlphaComponent(0.04)
        static let badgeScrim = NSColor.black.withAlphaComponent(0.5)
        /// The cloud in the empty cell of an online-only file: quieter than secondary text.
        static let cloudGlyph = NSColor.labelColor.withAlphaComponent(0.32)
    }

    enum Motion {
        /// View changes: short, never during fast scroll.
        static let view = Animation.easeOut(duration: 0.3)
        /// Hover and selection in the sidebar.
        static let quick = Animation.easeOut(duration: 0.12)
        /// A key or pill turning on, a selection arriving: short and springy.
        static let spring = Animation.spring(duration: 0.32, bounce: 0.28)
        /// A number rolling to its new value.
        static let roll = Animation.easeOut(duration: 0.45)
        /// The gauge's arc and ticks arriving at their value, once, when the gauge appears.
        static let gauge = Animation.easeOut(duration: 0.45)
        /// The inspector card turning over to the flight log and back.
        static let flip = Animation.easeInOut(duration: 0.42)
        /// The grid's reflow: how long thumbnails glide to their new place (ease-out), how long the
        /// width must rest before the reflow starts (a side panel has finished sliding), and the
        /// shortest time between two reflows while the size slider is dragged.
        static let reflowDuration: TimeInterval = 0.24
        static let reflowSettle: TimeInterval = 0.06
        static let reflowStep: TimeInterval = 0.10
        /// A thumbnail arriving over its placeholder colours: a short cross-fade, only when the cell
        /// has been waiting at least `thumbnailFadeAfter` (an image that is there within a few frames
        /// just appears) and the grid is not scrolling faster than `fastScroll` points a second, now
        /// or within the last `fastScrollHold`.
        static let thumbnailFade: TimeInterval = 0.18
        static let thumbnailFadeAfter: TimeInterval = 0.05
        static let fastScroll: CGFloat = 1500
        static let fastScrollHold: TimeInterval = 0.2
    }
}

/// The window's shell: graphite, a little lighter at the top, still. No glow: surfaces carry the depth.
struct WindowBackdrop: View {
    var body: some View {
        LinearGradient(colors: [DS.Palette.shellTop, DS.Palette.shellBottom], startPoint: .top, endPoint: .bottom)
            .ignoresSafeArea()
    }
}

// MARK: - Tactile surfaces

/// A raised surface (card, key): a graphite gradient lit from above, a hairline highlight on its top
/// edge and a short soft shadow under it.
struct Raised: ViewModifier {
    var radius: CGFloat = DS.Radius.large
    var top = DS.Palette.cardTop
    var bottom = DS.Palette.cardBottom
    var shadow: CGFloat = 8

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        content.background {
            shape.fill(LinearGradient(colors: [top, bottom], startPoint: .top, endPoint: .bottom))
                .overlay(shape.strokeBorder(LinearGradient(colors: [.white.opacity(0.09), .white.opacity(0.02)],
                                                           startPoint: .top, endPoint: .bottom), lineWidth: 1))
                .shadow(color: .black.opacity(0.55), radius: shadow, y: shadow * 0.6)
        }
    }
}

/// A sunk surface (the grid's well, a track, a field): darker than what surrounds it, shaded from the
/// top edge inwards, with a faint light on its lower lip.
struct Sunk: ViewModifier {
    var radius: CGFloat = DS.Radius.large
    var fill = DS.Palette.well

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        content.background {
            shape.fill(fill.shadow(.inner(color: .black.opacity(0.75), radius: 3, y: 2)))
                .overlay(shape.strokeBorder(.white.opacity(0.04), lineWidth: 1))
        }
    }
}

/// The ivory key: what is selected. Ink text sits on it.
struct IvoryKey: ViewModifier {
    var radius: CGFloat = DS.Radius.medium

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        content.background {
            shape.fill(LinearGradient(colors: [DS.Palette.ivoryTop, DS.Palette.ivoryBottom], startPoint: .top, endPoint: .bottom))
                .overlay(shape.strokeBorder(.white.opacity(0.6), lineWidth: 0.5))
                .shadow(color: .black.opacity(0.6), radius: 5, y: 3)
        }
    }
}

/// A picture set into a card (the pilot's portrait): clipped to the control radius, a dark line
/// around it and a faint light on its lower lip, like the sunk well, with nothing over the picture.
struct Framed: ViewModifier {
    var radius: CGFloat = DS.Radius.medium

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        content
            .clipShape(shape)
            .overlay(shape.strokeBorder(.black.opacity(0.55), lineWidth: 1))
            .background(shape.fill(.white.opacity(0.06)).offset(y: 1))
    }
}

extension View {
    func framed(radius: CGFloat = DS.Radius.medium) -> some View { modifier(Framed(radius: radius)) }
    func raised(radius: CGFloat = DS.Radius.large) -> some View { modifier(Raised(radius: radius)) }
    func raisedKey(radius: CGFloat = DS.Radius.medium) -> some View {
        modifier(Raised(radius: radius, top: DS.Palette.keyTop, bottom: DS.Palette.keyBottom, shadow: 3))
    }
    func sunk(radius: CGFloat = DS.Radius.large, fill: Color = DS.Palette.well) -> some View { modifier(Sunk(radius: radius, fill: fill)) }
    func ivoryKey(radius: CGFloat = DS.Radius.medium) -> some View { modifier(IvoryKey(radius: radius)) }
}

/// Sidebar rows: icon in a fixed column, a little air before the text.
struct SidebarLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: DS.Space.iconText) {
            configuration.icon.frame(width: DS.Size.sidebarIcon, alignment: .center)
            configuration.title
        }
    }
}

/// Whether the row being drawn is the selected one: its content switches to ink on the ivory key.
private struct RowSelectedKey: EnvironmentKey { static let defaultValue = false }
extension EnvironmentValues {
    var rowSelected: Bool {
        get { self[RowSelectedKey.self] }
        set { self[RowSelectedKey.self] = newValue }
    }
}

/// What every sidebar row shares: 28 pt height, a visible hover, and the selected row as an ivory key
/// with ink content. The system's grey selection is switched off (`SidebarTableTweaks`).
struct SidebarRowChrome: ViewModifier {
    var selected: Bool
    /// A ghost row: its dashed outline takes the key's place, so the key (and the hover) sit inside it,
    /// with air between, instead of the dashes running over the key's edge.
    var ghost = false
    @State private var hovering = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: DS.Radius.medium, style: .continuous)
        content
            .frame(height: DS.Size.sidebarRow)
            .environment(\.rowSelected, selected)
            // Content sits flush with the section title; the key is drawn around it, not by padding it.
            .background {
                let inset = ghost ? DS.Size.ghostKeyInset : 0
                if selected {
                    Color.clear.ivoryKey().padding(.horizontal, -DS.Space.s + inset).padding(.vertical, 1 + inset)
                        .transition(.scale(scale: 0.94).combined(with: .opacity))
                } else if hovering {
                    shape.fill(DS.Palette.hover).padding(.horizontal, -DS.Space.s + inset).padding(.vertical, inset)
                }
            }
            .overlay {
                // Around the whole row, where an ordinary row's key ends; the key sits inside it, so the
                // dashes run around it on the dark sidebar, in the ghost's amber whether or not selected.
                if ghost {
                    RoundedRectangle(cornerRadius: DS.Radius.medium + DS.Size.ghostKeyInset, style: .continuous)
                        .strokeBorder(DS.Tint.ghost.opacity(selected ? 0.8 : 0.55), style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
                        .padding(.horizontal, -DS.Space.s)
                        .padding(.vertical, 1)
                        .allowsHitTesting(false)
                }
            }
            .contentShape(shape)
            .onHover { hovering = $0 }
            .animation(reduceMotion ? nil : DS.Motion.quick, value: hovering)
            .animation(reduceMotion ? nil : DS.Motion.spring, value: selected)
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
            .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 0, trailing: 0))
    }
}

extension View {
    func sidebarRow(selected: Bool, ghost: Bool = false) -> some View { modifier(SidebarRowChrome(selected: selected, ghost: ghost)) }
}
/// Section title in the sidebar. All of them share one quiet style; a tint
/// and icon are only for ghosts.
struct SidebarHeader: View {
    let title: String
    var icon: AnyView?
    var tint: Color = .secondary

    init(_ title: String, tint: Color = .secondary, @ViewBuilder icon: () -> some View = { EmptyView() }) {
        self.title = title
        self.tint = tint
        let built = icon()
        self.icon = (built is EmptyView) ? nil : AnyView(built)
    }

    var body: some View {
        HStack(spacing: DS.Space.iconGap) {
            icon
            Text(title).dsText(.headline)
        }
        .foregroundStyle(tint)
    }
}

/// The one style for everything in the filter row: filter pills and the
/// actions next to them. A raised graphite key when off, the ivory key when on.
struct PillStyle: ButtonStyle {
    var isOn = false
    var tint: Color = .accentColor

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(isOn ? DS.Palette.ink : .primary)
            .padding(.horizontal, DS.Space.pillInset)
            .pillChrome(isOn: isOn, tint: tint, isPressed: configuration.isPressed)
    }
}

/// The pill itself: label type, 28 pt height, 8 pt corners. Off: a raised graphite key. On: the ivory
/// key, which springs in. Pressed: it sinks a point. Shared by `PillStyle` (one button) and the filter
/// pills (a button and a clear button in one key).
struct PillChrome: ViewModifier {
    var isOn: Bool
    var tint: Color
    var isPressed = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: DS.Radius.medium, style: .continuous)
        content
            .dsText(.label)
            .frame(height: DS.Size.control)
            .background {
                if isOn {
                    Color.clear.ivoryKey().transition(.scale(scale: 0.92).combined(with: .opacity))
                } else if isPressed {
                    Color.clear.sunk(radius: DS.Radius.medium, fill: DS.Palette.track)
                } else {
                    Color.clear.raisedKey()
                }
            }
            .contentShape(shape)
            .offset(y: isPressed ? 1 : 0)
            .scaleEffect(isPressed ? 0.98 : 1)
            .animation(reduceMotion ? nil : DS.Motion.spring, value: isOn)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.09), value: isPressed)
    }
}

extension View {
    func pillChrome(isOn: Bool, tint: Color = .accentColor, isPressed: Bool = false) -> some View {
        modifier(PillChrome(isOn: isOn, tint: tint, isPressed: isPressed))
    }
}

/// Buttons outside the filter row. `.primary`: the one accent key of a view (Copy Prompt).
/// `.plain`: a raised graphite key. Both 28 pt (`.large`: 32 pt), 8 pt corners; pressing sinks them.
struct KeyStyle: ButtonStyle {
    enum Kind { case primary, plain }
    var kind: Kind = .plain
    var large = false
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        let pressed = configuration.isPressed
        let shape = RoundedRectangle(cornerRadius: DS.Radius.medium, style: .continuous)
        return configuration.label
            .dsText(large ? .body : .label)
            .fontWeight(kind == .primary ? .semibold : .medium)
            .foregroundStyle(kind == .primary ? DS.Tint.onAccent : Color.primary)
            .padding(.horizontal, large ? 14 : DS.Space.m)
            .frame(height: large ? 32 : DS.Size.control)
            .background {
                switch (kind, pressed) {
                case (_, true) where kind == .plain:
                    Color.clear.sunk(radius: DS.Radius.medium, fill: DS.Palette.track)
                case (.primary, _):
                    shape.fill(LinearGradient(colors: [DS.Tint.accentHi, DS.Tint.accent], startPoint: .top, endPoint: .bottom))
                        .overlay(shape.strokeBorder(.white.opacity(0.3), lineWidth: 0.5))
                        .shadow(color: .black.opacity(pressed ? 0.3 : 0.6), radius: pressed ? 1 : 5, y: pressed ? 1 : 3)
                default:
                    Color.clear.raisedKey()
                }
            }
            .contentShape(shape)
            .opacity(isEnabled ? 1 : 0.4)
            .offset(y: pressed ? 1 : 0)
            .scaleEffect(pressed ? 0.985 : 1)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.09), value: pressed)
    }
}

extension ButtonStyle where Self == KeyStyle {
    static var key: KeyStyle { KeyStyle() }
    static var primaryKey: KeyStyle { KeyStyle(kind: .primary) }
    static func key(large: Bool) -> KeyStyle { KeyStyle(large: large) }
    static func primaryKey(large: Bool) -> KeyStyle { KeyStyle(kind: .primary, large: large) }
}

/// A label that confirms a copy in place: the title slides up and away, "Copied" with a check that
/// draws itself slides in, then it comes back.
struct CopyLabel: View {
    let title: String
    let copied: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            Text(title).opacity(copied ? 0 : 1).offset(y: copied ? -6 : 0)
            HStack(spacing: DS.Space.iconGap) {
                CheckShape().trim(from: 0, to: copied ? 1 : 0)
                    .stroke(style: StrokeStyle(lineWidth: 1.8, lineCap: .round, lineJoin: .round))
                    .frame(width: 11, height: 9)
                Text("Copied")
            }
            .opacity(copied ? 1 : 0).offset(y: copied ? 0 : 6)
        }
        .lineLimit(1)
        .fixedSize()
        .animation(reduceMotion ? nil : DS.Motion.spring, value: copied)
    }
}

struct CheckShape: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: r.minX, y: r.midY + r.height * 0.05))
        p.addLine(to: CGPoint(x: r.minX + r.width * 0.38, y: r.maxY))
        p.addLine(to: CGPoint(x: r.maxX, y: r.minY))
        return p
    }
}

/// A number that rolls its digits when it changes: each changed character slides in from below
/// while the old one slides out (offset and opacity, composited by Core Animation). Not
/// `contentTransition(.numericText)`: that blurs every glyph on the main thread for each frame of
/// the roll, about 120 ms of the main thread per change for a display-size total (measured, see
/// `docs/MILESTONES.md`, "Tactile port"). Unchanged characters stay still; Reduce Motion: no roll.
struct RollingNumber: View {
    let text: String
    let role: DS.TextStyle
    /// Spacing taken from a group separator's cell (the mono gives it a whole cell), split before
    /// and after so the separator stays centred.
    var separatorKern: CGFloat = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let chars = Array(text)
        HStack(spacing: 0) {
            // Slots counted from the right, so units stay units when the number grows a digit.
            ForEach(0..<chars.count, id: \.self) { i in
                let ch = chars[i]
                Text(String(ch))
                    .dsText(role, .number)
                    // The separator's cell is narrowed by negative padding, so the digits keep their
                    // whole glyphs.
                    .padding(.horizontal, ch.isNumber ? 0 : separatorKern / 2)
                    .id("\(chars.count - i)-\(ch)")
                    .transition(.asymmetric(insertion: .move(edge: .bottom).combined(with: .opacity),
                                            removal: .move(edge: .top).combined(with: .opacity)))
            }
        }
        // Clipped above and below only, so a digit rolls in from under the line without the
        // glyphs' side bearings being cut.
        .mask(Rectangle().padding(.horizontal, -DS.Space.m))
        .animation(reduceMotion ? nil : DS.Motion.roll, value: text)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(text)
    }
}
