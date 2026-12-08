// Builds Resources/AppIcon.icns from two square masters, Apple frameworks only.
//   swift scripts/make-icon.swift <large.png> <small.png> [out.icns]
// <large> is used from 128 pt up, <small> (a simpler drawing of the same character) for 16 and 32 pt,
// where detail turns to noise. Each master is full-bleed square artwork: this script places it on the
// macOS icon grid (an 824 px tile in a 1024 px canvas, rounded corners, a soft drop shadow).
import AppKit

let args = CommandLine.arguments
guard args.count >= 3 else {
    FileHandle.standardError.write("usage: make-icon.swift <large.png> <small.png> [out.icns]\n".data(using: .utf8)!)
    exit(1)
}
let out = args.count > 3 ? args[3] : "Resources/AppIcon.icns"

func load(_ path: String) -> CGImage {
    guard let image = NSImage(contentsOfFile: path),
          let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
        FileHandle.standardError.write("cannot read \(path)\n".data(using: .utf8)!)
        exit(1)
    }
    return cg
}

let large = load(args[1])
let small = load(args[2])

/// One icon image of `px` pixels: the master clipped to the grid's tile, over a shadow, transparent around.
func render(_ master: CGImage, px: Int) -> Data {
    let s = CGFloat(px)
    let space = CGColorSpace(name: CGColorSpace.sRGB)!
    let ctx = CGContext(data: nil, width: px, height: px, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.interpolationQuality = .high
    // macOS grid: 824/1024 tile, 100/1024 margin, corner radius 185.4/1024 (Apple's template).
    let tile = CGRect(x: s * 100 / 1024, y: s * 100 / 1024, width: s * 824 / 1024, height: s * 824 / 1024)
    let radius = s * 185.4 / 1024
    let path = CGPath(roundedRect: tile, cornerWidth: radius, cornerHeight: radius, transform: nil)
    // Shadow under the tile (Apple's template: 28 px blur, 12 px down, 50% black at 1024).
    if px >= 64 {
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: -s * 12 / 1024), blur: s * 28 / 1024,
                      color: CGColor(gray: 0, alpha: 0.5))
        ctx.addPath(path)
        ctx.setFillColor(CGColor(gray: 0.1, alpha: 1))
        ctx.fillPath()
        ctx.restoreGState()
    }
    ctx.saveGState()
    ctx.addPath(path)
    ctx.clip()
    ctx.draw(master, in: tile)
    // Tactile "raised" edge: a hairline of light along the tile's rim, bright at the top, gone at the bottom.
    if px >= 64 {
        ctx.addPath(path)
        ctx.setLineWidth(max(2, s * 4 / 1024))
        ctx.replacePathWithStrokedPath()
        ctx.clip()
        let light = CGGradient(colorsSpace: space, colors: [CGColor(gray: 1, alpha: 0.22), CGColor(gray: 1, alpha: 0.03),
                                                            CGColor(gray: 1, alpha: 0)] as CFArray,
                               locations: [0, 0.35, 1])!
        ctx.drawLinearGradient(light, start: CGPoint(x: 0, y: tile.maxY), end: CGPoint(x: 0, y: tile.minY), options: [])
    }
    ctx.restoreGState()
    let rep = NSBitmapImageRep(cgImage: ctx.makeImage()!)
    return rep.representation(using: .png, properties: [:])!
}

let fm = FileManager.default
let iconset = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("AppIcon-\(getpid()).iconset")
try? fm.removeItem(at: iconset)
try fm.createDirectory(at: iconset, withIntermediateDirectories: true)
defer { try? fm.removeItem(at: iconset) }

// (points, scale): the small master below 128 pt.
for (pt, scale) in [(16, 1), (16, 2), (32, 1), (32, 2), (128, 1), (128, 2), (256, 1), (256, 2), (512, 1), (512, 2)] {
    let name = scale == 1 ? "icon_\(pt)x\(pt).png" : "icon_\(pt)x\(pt)@2x.png"
    let data = render(pt < 128 ? small : large, px: pt * scale)
    try data.write(to: iconset.appendingPathComponent(name))
}

let task = Process()
task.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
task.arguments = ["-c", "icns", iconset.path, "-o", out]
try task.run()
task.waitUntilExit()
guard task.terminationStatus == 0 else { exit(task.terminationStatus) }
print("Wrote \(out)")
