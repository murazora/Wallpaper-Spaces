// Run with "xcrun swift script/make_icon.swift" from the repository root.
// All drawing units are in a top-left-origin 1024 point artboard.
import CoreGraphics
import Foundation
import ImageIO

let root = URL(fileURLWithPath: CommandLine.arguments.dropFirst().first ??
    "Open Wallpaper Engine/Resources/Assets.xcassets/AppIcon.appiconset")
let space = CGColorSpace(name: CGColorSpace.sRGB)!
let paper = CGColor(srgbRed: 0.978, green: 0.971, blue: 0.942, alpha: 1)
let ink = CGColor(srgbRed: 0.024, green: 0.024, blue: 0.028, alpha: 1)
let vermilion = CGColor(srgbRed: 1, green: 0.238, blue: 0.102, alpha: 1)

func tile(_ inset: CGFloat) -> CGPath {
    // Smooth corners, with continuous curvature into each straight section.
    let path = CGMutablePath()
    let side: CGFloat = 512 - inset
    let exponent = 2.0 / 4.63
    func axis(_ v: Double) -> CGFloat {
        if abs(v) < 1e-12 { return 512 }
        return 512 + (v < 0 ? -1 : 1) * side * pow(abs(v), exponent)
    }
    for n in 0..<1024 {
        let a = Double(n) * .pi / 512
        let p = CGPoint(x: axis(cos(a)), y: axis(sin(a)))
        if n == 0 { path.move(to: p) } else { path.addLine(to: p) }
    }
    path.closeSubpath()
    return path
}

func bands(_ c: CGContext, count: Int, width: CGFloat, color: CGColor) {
    c.setStrokeColor(color)
    c.setLineCap(.round)
    for i in 0..<count {
        let t = CGFloat(i) / CGFloat(count - 1)
        c.setLineWidth(width * (1 - 0.17 * t))
        c.move(to: CGPoint(x: -24, y: 561 + t * 196))
        c.addCurve(to: CGPoint(x: 534, y: 590 + t * 146),
                   control1: CGPoint(x: 195, y: 336 + t * 194),
                   control2: CGPoint(x: 335, y: 535 + t * 188))
        c.addCurve(to: CGPoint(x: 1050, y: 382 + t * 245),
                   control1: CGPoint(x: 742, y: 648 + t * 109),
                   control2: CGPoint(x: 843, y: 460 + t * 220))
        c.strokePath()
    }
}

func draw(_ c: CGContext, size: Int) {
    let scale = CGFloat(size) / 1024
    c.translateBy(x: 0, y: CGFloat(size))
    c.scaleBy(x: scale, y: -scale)
    let silhouette = tile(99)
    c.saveGState()
    c.setShadow(offset: CGSize(width: 0, height: -14 * scale),
                blur: 25 * scale, color: CGColor(gray: 0, alpha: 0.27))
    c.addPath(silhouette)
    c.setFillColor(ink)
    c.fillPath()
    c.restoreGState()
    c.addPath(silhouette)
    c.clip()
    let sky = CGGradient(colorsSpace: space, colors: [
        CGColor(srgbRed: 0.15, green: 0.15, blue: 0.165, alpha: 1),
        ink, CGColor(srgbRed: 0.06, green: 0.06, blue: 0.071, alpha: 1)
    ] as CFArray, locations: [0, 0.64, 1])!
    c.drawLinearGradient(sky, start: CGPoint(x: 360, y: 96), end: CGPoint(x: 620, y: 929),
                         options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    let disk = CGRect(x: 330, y: 221, width: 472, height: 472)
    c.setFillColor(paper)
    c.fillEllipse(in: disk)
    let count = size <= 16 ? 2 : size <= 32 ? 3 : size <= 64 ? 4 : 6
    let stroke: CGFloat = [2: 56, 3: 34, 4: 25, 6: 14.8][count]!
    bands(c, count: count, width: stroke, color: paper)
    c.saveGState()
    c.addEllipse(in: disk)
    c.clip()
    bands(c, count: count, width: stroke, color: ink)
    c.restoreGState()
    let radius: CGFloat = size <= 16 ? 62 : size <= 32 ? 49 : 43
    c.setFillColor(vermilion)
    c.fillEllipse(in: CGRect(x: 245 - radius, y: 350 - radius, width: 2 * radius, height: 2 * radius))
    c.addPath(tile(100))
    c.setLineWidth(size <= 32 ? 8 : 3)
    c.setStrokeColor(CGColor(gray: 1, alpha: 0.23))
    c.strokePath()
}

func save(_ url: URL, size: Int) {
    let multiplier = min(12, 4096 / size)
    func make(_ n: Int) -> CGContext {
        CGContext(data: nil, width: n, height: n, bitsPerComponent: 8, bytesPerRow: 4 * n,
                  space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    }
    let large = make(size * multiplier)
    large.scaleBy(x: CGFloat(multiplier), y: CGFloat(multiplier))
    draw(large, size: size)
    let pixels = make(size)
    pixels.interpolationQuality = .high
    pixels.draw(large.makeImage()!, in: CGRect(x: 0, y: 0, width: size, height: size))
    let png = CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil)!
    CGImageDestinationAddImage(png, pixels.makeImage()!, nil)
    precondition(CGImageDestinationFinalize(png))
}

try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
var rows = [[String: String]]()
for points in [16, 32, 128, 256, 512] {
    for scale in 1...2 {
        let size = "\(points)x\(points)"
        let suffix = scale == 2 ? "@2x" : ""
        let file = "icon_\(size)\(suffix).png"
        save(root.appendingPathComponent(file), size: points * scale)
        rows.append(["filename": file, "idiom": "mac", "scale": "\(scale)x", "size": size])
    }
}
let metadata: [String: Any] = ["images": rows, "info": ["author": "xcode", "version": 1]]
let bytes = try JSONSerialization.data(withJSONObject: metadata, options: [.prettyPrinted, .sortedKeys])
try (bytes + Data([10])).write(to: root.appendingPathComponent("Contents.json"), options: .atomic)
