import SwiftUI
import AppKit

/// A Lucide line icon (ISC, see NOTICE), bundled unmodified as SVG in `Resources/Icons` and drawn as a
/// template, so it takes the foreground style like an SF Symbol. Used where the owner chose Lucide
/// (the groups of "All metadata", 2026-12-10). Falls back to an SF Symbol when the file is missing,
/// as in a bare `swift run` or in tests, which have no app bundle.
struct LineIcon: View {
    let name: String
    let fallback: String
    var size: CGFloat = DS.Size.iconBadge

    var body: some View {
        if let image = Self.image(name) {
            Image(nsImage: image)
                .renderingMode(.template)
                .resizable()
                .interpolation(.high)
                .frame(width: size, height: size)
        } else {
            Image(systemName: fallback).dsIcon(size - 2)
        }
    }

    @MainActor private static var cache: [String: NSImage?] = [:]
    /// Where the icons are: the app bundle's `Icons`; tests point it at `Resources/Icons`.
    @MainActor static var directory = Bundle.main.resourceURL?.appendingPathComponent("Icons")

    /// Read once per name; an SVG is a few hundred bytes.
    @MainActor static func image(_ name: String) -> NSImage? {
        if let hit = cache[name] { return hit }
        let url = directory?.appendingPathComponent("\(name).svg")
        let image = url.flatMap(NSImage.init(contentsOf:))
        image?.isTemplate = true
        cache[name] = image
        return image
    }
}
