import Testing
import Foundation
import AppKit
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers
@testable import Blazebunny
import BlazebunnyCore

/// Bugs found in the review of 2026-12-08, at the level of the model. Ghosts only: nothing is saved.
@Suite("LibraryModel, review pass", .serialized) @MainActor
struct ReviewPassModelTests {
    /// A folder of generated PNGs of one flat colour. Nothing real.
    func makeFolder(count: Int, width: Int = 40, height: Int = 30, red: CGFloat = 0.8) throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("bb-review-model-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.setFillColor(CGColor(red: red, green: 0.3, blue: 0.1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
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

    @Test func theViewerNeverShowsAnImageOfTheLibraryBefore() async throws {
        // Larger than a thumbnail, so the viewer decodes the original and keeps it.
        let first = try makeFolder(count: 2, width: 1200, height: 900, red: 0.9)
        let second = try makeFolder(count: 2, width: 1200, height: 900, red: 0.1)
        defer { for f in [first, second] { try? FileManager.default.removeItem(at: f) } }
        let model = LibraryModel()
        defer { model.viewerOpen = false; for g in model.ghosts { model.closeGhost(g) } }

        model.open(first, ghost: true)
        try await wait("the first scan") { model.scanFinished && model.grid.items.count == 2 && model.grid.items.allSatisfy { $0.width == 1200 } }
        let id = model.grid.items[0].id
        model.viewerOpen = true   // as the viewer does; no window is needed to feed its image
        model.selection = [id]
        try await wait("the viewer's sharp image") { model.viewerPreview.isSharp && model.viewerPreview.imageID == id }
        let shownBefore = try #require(model.viewerPreview.sharpImage)
        model.viewerOpen = false

        // Another library: its items have the same ids (they start from 1 in every index).
        model.open(second, ghost: true)
        #expect(model.viewerPreview.sharpImage == nil && model.viewerPreview.imageID == nil)
        try await wait("the second scan") { model.scanFinished && model.grid.items.count == 2 && model.grid.items.allSatisfy { $0.width == 1200 } }
        #expect(model.grid.position(ofID: id) != nil)
        model.viewerOpen = true
        model.selection = [id]
        // Nothing sharp is at hand for this image yet: what was decoded belongs to the other library.
        #expect(!model.viewerPreview.isSharp)
        try await wait("the viewer's sharp image") { model.viewerPreview.isSharp }
        #expect(model.viewerPreview.sharpImage !== shownBefore)
    }

    @Test func aFolderThatGoesAwayIsNotUpToDateAndIsScannedWhenItIsBack() async throws {
        let folder = try makeFolder(count: 4)
        let away = folder.deletingLastPathComponent().appendingPathComponent(folder.lastPathComponent + "-away")
        defer { for f in [folder, away] { try? FileManager.default.removeItem(at: f) } }
        let model = LibraryModel()
        defer { for g in model.ghosts { model.closeGhost(g) } }

        model.open(folder, ghost: true)
        #expect(model.isOnline)
        // Gone before the scan starts (the scan waits for the first grid).
        try FileManager.default.moveItem(at: folder, to: away)
        try await wait("the scan to give up") { !model.isOnline }
        // Not "Up to date", not "No Images", and no status left on "reading…".
        #expect(model.progress == nil)
        #expect(!model.scanFinished)
        #expect(model.scanFailure == nil)
        #expect(model.contentState == .looking)

        // Back, with no disk mounted to announce it: the app notices when it comes to the front.
        try FileManager.default.moveItem(at: away, to: folder)
        NotificationCenter.default.post(name: NSApplication.didBecomeActiveNotification, object: nil)
        try await wait("the scan") { model.scanFinished && model.grid.items.count == 4 }
        #expect(model.isOnline)
        #expect(model.counts.total == 4)
    }
}
