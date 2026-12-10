import Testing
import Foundation
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers
@testable import Blazebunny
import BlazebunnyCore

/// Bugs left by the review of 2026-12-08, fixed on 2026-12-10. Ghosts only: nothing is saved.
@Suite("LibraryModel, bug pass", .serialized) @MainActor
struct BugPassModelTests {
    /// A folder of generated PNGs of one flat colour. Nothing real.
    func makeFolder(count: Int) throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("bb-bugpass-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let context = CGContext(data: nil, width: 40, height: 30, bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.setFillColor(CGColor(red: 0.2, green: 0.6, blue: 0.4, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 40, height: 30))
        let image = context.makeImage()!
        for i in 0..<count {
            let destination = CGImageDestinationCreateWithURL(folder.appendingPathComponent("img\(i).png") as CFURL,
                                                              UTType.png.identifier as CFString, 1, nil)!
            CGImageDestinationAddImage(destination, image, nil)
            CGImageDestinationFinalize(destination)
        }
        return folder
    }

    func wait(_ what: String, timeout: Double = 20, until done: () -> Bool) async throws {
        let start = Date()
        while !done() {
            if Date().timeIntervalSince(start) > timeout { Issue.record("timed out waiting for \(what)"); return }
            try await Task.sleep(for: .milliseconds(20))
        }
    }

    @Test func deletingTheSavedSearchOnScreenAlsoDropsItsFilters() async throws {
        let folder = try makeFolder(count: 3)
        defer { try? FileManager.default.removeItem(at: folder) }
        let model = LibraryModel()
        defer { for g in model.ghosts { model.closeGhost(g) } }

        model.open(folder, ghost: true)
        try await wait("the first scan") { model.scanFinished && model.grid.items.count == 3 }
        model.query.text = "img1"
        model.saveCurrentSearch(name: "One", color: TagColor.allCases[0], folder: nil)
        let saved = try #require(model.activeSavedSearch)
        #expect(model.query.text == "img1")

        model.deleteSavedSearch(saved.id)
        #expect(model.query.text.isEmpty)
        #expect(model.query.filter == FilterState())
        if case .library = model.sidebarSelection {} else { Issue.record("the library is not selected") }
    }

    @Test func theViewerMovesOnWhenAScanRemovesItsImage() async throws {
        let folder = try makeFolder(count: 3)
        defer { try? FileManager.default.removeItem(at: folder) }
        let model = LibraryModel()
        defer { model.viewerOpen = false; for g in model.ghosts { model.closeGhost(g) } }

        model.open(folder, ghost: true)
        try await wait("the first scan") { model.scanFinished && model.grid.items.count == 3 }
        let shown = model.grid.items[1]
        model.viewerOpen = true   // as the viewer does; no window is needed for the model
        model.selection = [shown.id]

        try FileManager.default.removeItem(at: folder.appendingPathComponent(shown.relPath))
        model.rescan()
        try await wait("the rescan") { model.scanFinished && model.grid.items.count == 2 }
        try await wait("the selection to move") { model.selection != [shown.id] }
        #expect(model.selection.count == 1)
        #expect(model.selection.allSatisfy { model.grid.position(ofID: $0) != nil })
    }

    @Test func aSelectionLosesTheImagesAScanRemoved() async throws {
        let folder = try makeFolder(count: 3)
        defer { try? FileManager.default.removeItem(at: folder) }
        let model = LibraryModel()
        defer { for g in model.ghosts { model.closeGhost(g) } }

        model.open(folder, ghost: true)
        try await wait("the first scan") { model.scanFinished && model.grid.items.count == 3 }
        let gone = model.grid.items[0], kept = model.grid.items[2]
        model.selection = [gone.id, kept.id]

        try FileManager.default.removeItem(at: folder.appendingPathComponent(gone.relPath))
        model.rescan()
        try await wait("the rescan") { model.scanFinished && model.grid.items.count == 2 }
        try await wait("the selection to drop the image") { model.selection == [kept.id] }
        #expect(model.detail?.id == kept.id)
    }
}
