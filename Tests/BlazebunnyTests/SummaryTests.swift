import Testing
import Foundation
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers
@testable import Blazebunny
import BlazebunnyCore

@Suite("Summary wording") @MainActor
struct SummaryTests {
    func decimal(_ value: Double) -> String { value.formatted(.number.precision(.fractionLength(1))) }

    @Test func aShareReadsAsAWholeNumberFromTenAndNeverRoundsAPartToAllOrNothing() {
        #expect(GaugeChart.percentText(0.632) == "63")
        #expect(GaugeChart.percentText(0.10) == "10")
        #expect(GaugeChart.percentText(1) == "100")
        #expect(GaugeChart.percentText(0.9999) == "99")          // a part is never "100"
        #expect(GaugeChart.percentText(0.043) == decimal(4.3))
        #expect(GaugeChart.percentText(0.0004) == "<" + decimal(0.1))   // something is never "0"
        #expect(GaugeChart.percentText(0) == decimal(0))
        #expect(GaugeChart.percentText(7) == "100" && GaugeChart.percentText(-1) == decimal(0))
    }

    @Test func theStatusBarSaysOnlyWhatALibraryHas() {
        var counts = LibraryIndex.Counts()
        counts.total = 1200
        counts.thumbnailsDone = 1200
        // A library of photos: no prompts to count, every thumbnail made.
        #expect(StatusBar.summaryText(counts, scanning: false) == "\(1200.formatted()) indexed")
        counts.withPrompt = 300
        #expect(StatusBar.summaryText(counts, scanning: false) == "\(1200.formatted()) indexed · 300 with prompt")
        // Thumbnails are named while some are missing, and not twice during a scan.
        counts.thumbnailsDone = 900
        #expect(StatusBar.summaryText(counts, scanning: false) == "\(1200.formatted()) indexed · 300 with prompt · 900 thumbnails")
        #expect(StatusBar.summaryText(counts, scanning: true) == "\(1200.formatted()) indexed · 300 with prompt")
    }

    @Test func anEmptyBuiltInViewSaysWhatIsMissingAndAFilterGoneWrongDoesNot() async throws {
        // A folder of plain generated PNGs: nothing with a prompt, nothing from a camera.
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("bb-summary-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let context = CGContext(data: nil, width: 40, height: 30, bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.setFillColor(CGColor(red: 0.2, green: 0.6, blue: 0.4, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 40, height: 30))
        for i in 0..<3 {
            let destination = CGImageDestinationCreateWithURL(folder.appendingPathComponent("img\(i).png") as CFURL,
                                                              UTType.png.identifier as CFString, 1, nil)!
            CGImageDestinationAddImage(destination, context.makeImage()!, nil)
            CGImageDestinationFinalize(destination)
        }
        let model = LibraryModel()
        defer { for g in model.ghosts { model.closeGhost(g) } }
        model.open(folder, ghost: true)
        let start = Date()
        while !(model.scanFinished && model.grid.items.count == 3), Date().timeIntervalSince(start) < 20 {
            try await Task.sleep(for: .milliseconds(20))
        }
        #expect(model.grid.items.count == 3)
        #expect(model.emptyViewMessage == nil)                      // the library itself is not a view
        model.selectSidebar(.view(.generated))
        #expect(model.emptyViewMessage?.title == "No Generated Images")
        model.selectSidebar(.view(.photos))
        #expect(model.emptyViewMessage?.title == "No Photos")
        model.selectSidebar(.view(.recent))
        #expect(model.emptyViewMessage?.title == "Nothing Recent")  // whatever moment "30 days ago" was taken at
        // A filter or a search on top of the view is the user's own: that is "No Matches", with Clear All.
        model.query.text = "lantern"
        #expect(model.emptyViewMessage == nil)
        model.query.text = ""
        model.selectSidebar(.view(.photos))
        model.toggle(.type, "png")
        #expect(model.emptyViewMessage == nil)
    }
}
