import SwiftUI

/// The Preferences window (⌘,).
struct PreferencesView: View {
    @AppStorage(Typeface.defaultsKey) private var useBrandTypeface = true
    @AppStorage(ViewerBackground.key) private var viewerBackground = ViewerBackground.black.rawValue
    @AppStorage(ViewerBackground.customKey) private var viewerCustom = ViewerBackground.defaultCustom

    var body: some View {
        Form {
            Section("Appearance") {
                Toggle("Use Space Grotesk and Space Mono", isOn: $useBrandTypeface)
                    .disabled(!Typeface.isAvailable)
                Text(Typeface.isAvailable
                     ? "Space Grotesk for text, Space Mono for numbers. Turn off to use the system font."
                     : "The bundled fonts are not available in this build, so the system font is used.")
                    .dsText(.label)
                    .foregroundStyle(.secondary)
            }
            Section("Viewer") {
                Picker("Background", selection: $viewerBackground) {
                    ForEach(ViewerBackground.allCases) { Text($0.title).tag($0.rawValue) }
                }
                if viewerBackground == ViewerBackground.custom.rawValue {
                    ColorPicker("Colour", selection: Binding(
                        get: { HexColor.color(viewerCustom) ?? DS.Palette.viewerBlack },
                        set: { viewerCustom = HexColor.hex($0) }), supportsOpacity: false)
                }
                Text("Open the viewer with Space or a double-click. Arrows move, 0 fits, 1 and 2 zoom, Esc closes.")
                    .dsText(.label)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .dsText(.body)
        .frame(width: DS.Size.preferences)
        .fixedSize(horizontal: false, vertical: true)
        .preferredColorScheme(.dark)
        .environment(\.brandTypeface, useBrandTypeface && Typeface.isAvailable)
    }
}
