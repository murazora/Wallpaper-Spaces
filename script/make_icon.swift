// From the repository root, run xcrun swift script/make_icon.swift.
// An optional output path writes only an icon set, leaving the checkout untouched.
// 1024-unit vector artwork. The bitmap is sampled separately for each macOS icon size.
import CoreGraphics
import Foundation
import ImageIO

let space = CGColorSpace(name: CGColorSpace.sRGB)!
let white = 0xffffff
let black = 0x000000
typealias Point = CGPoint
typealias Tone = (CGFloat, Int, CGFloat)
func rgb(_ hex: Int, _ a: CGFloat = 1) -> CGColor {
    CGColor(
        srgbRed: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255,
        blue: CGFloat(hex & 255) / 255, alpha: a)
}
func pt(_ x: CGFloat, _ y: CGFloat) -> Point { Point(x: x, y: y) }
/// Use a superellipse at each corner with straight sections between them.
func roundBox(_ rect: CGRect, _ reach: CGFloat, _ power: Double) -> CGPath {
    let shape = CGMutablePath()
    let r = min(reach, min(rect.width, rect.height) / 2)
    let centers = [
        pt(rect.maxX - r, rect.minY + r), pt(rect.maxX - r, rect.maxY - r),
        pt(rect.minX + r, rect.maxY - r), pt(rect.minX + r, rect.minY + r),
    ]
    func unit(_ x: Double) -> CGFloat {
        abs(x) < 1e-12 ? 0 : copysign(pow(abs(x), 2 / power), x)
    }
    for (i, center) in centers.enumerated() {
        for n in 0...96 {
            let t = .pi * (Double(i - 1) + Double(n) / 96) / 2
            let p = pt(center.x + r * unit(cos(t)), center.y + r * unit(sin(t)))
            if i == 0 && n == 0 { shape.move(to: p) } else { shape.addLine(to: p) }
        }
    }
    shape.closeSubpath()
    return shape
}

struct Art {
    let c: CGContext
    let size: Int
    var k: CGFloat { CGFloat(size) / 1024 }

    init(_ size: Int) {
        self.size = size
        c = CGContext(
            data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
            space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        c.translateBy(x: 0, y: CGFloat(size))
        c.scaleBy(x: k, y: -k)
        c.setAllowsAntialiasing(true)
        c.setShouldAntialias(true)
    }
    func group(_ draw: () -> Void) {
        c.saveGState()
        draw()
        c.restoreGState()
    }
    func fill(_ shape: CGPath, _ hex: Int, _ opacity: CGFloat = 1) {
        c.addPath(shape)
        c.setFillColor(rgb(hex, opacity))
        c.fillPath()
    }
    func gradient(_ stops: [Tone]) -> CGGradient {
        CGGradient(
            colorsSpace: space, colors: stops.map { rgb($0.1, $0.2) } as CFArray,
            locations: stops.map { $0.0 })!
    }
    func linear(_ start: Point, _ end: Point, _ stops: [Tone]) {
        c.drawLinearGradient(
            gradient(stops), start: start, end: end,
            options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    }
    func bloom(_ center: Point, _ w: CGFloat, _ h: CGFloat, _ color: Int, _ alpha: CGFloat) {
        group {
            c.translateBy(x: center.x, y: center.y)
            c.scaleBy(x: w, y: h)
            let tones: [Tone] = [
                (0, color, alpha), (0.28, color, alpha * 0.79),
                (0.63, color, alpha * 0.29), (1, color, 0),
            ]
            c.drawRadialGradient(
                gradient(tones), startCenter: .zero, startRadius: 0,
                endCenter: .zero, endRadius: 1, options: [])
        }
    }
    func cut(_ path: CGPath, _ draw: () -> Void) {
        group {
            c.addPath(path)
            c.clip()
            draw()
        }
    }
    func shadow(_ path: CGPath, _ y: CGFloat, _ softness: CGFloat, _ alpha: CGFloat) {
        group {
            c.setShadow(
                offset: CGSize(width: 0, height: -y * k), blur: softness * k, color: rgb(black, alpha))
            fill(path, black)
        }
    }
    func edge(_ shape: CGPath, _ line: CGFloat, _ start: Point, _ end: Point, _ stops: [Tone]) {
        group {
            c.addPath(shape)
            c.setLineWidth(line)
            c.replacePathWithStrokedPath()
            c.clip()
            linear(start, end, stops)
        }
    }
    func canvas(_ artwork: () -> Void) {
        let box = CGRect(x: 100, y: 100, width: 824, height: 824)
        let shape = roundBox(box, 278, 2.87)
        shadow(shape, 15, 26, 0.25)
        shadow(shape, 3, 5, 0.14)
        cut(shape) {
            artwork()
            edge(
                shape, 14, pt(486, 97), pt(570, 924),
                [
                    (0, white, 0.32), (0.09, white, 0.04), (0.38, white, 0), (0.65, black, 0.01),
                    (1, black, 0.19),
                ])
            edge(
                shape, 5, pt(425, 82), pt(642, 943),
                [(0, white, 0.56), (0.18, white, 0.21), (0.68, white, 0.07), (1, white, 0.15)])
        }
    }

}

func write(_ picture: CGImage, _ url: URL) {
    let stream = CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil)!
    CGImageDestinationAddImage(stream, picture, nil)
    precondition(CGImageDestinationFinalize(stream))
}

extension Art {
    // Each ridge uses a different contour and catches a little less of the sky.
    func horizon() {
        linear(
            pt(482, -40), pt(593, 684),
            [
                (0, 0x2449db, 1), (0.28, 0x578cfa, 1),
                (0.55, 0x9ccfff, 1), (0.7, 0xe9e7f9, 1), (0.89, 0xffbb9a, 1), (1, 0xff865d, 1),
            ])
        let light = pt(593, 560)
        bloom(light, 464, 327, 0xffaf5b, 0.64)
        bloom(light, 343, 229, 0xffeaa9, 0.92)
        bloom(light, 237, 100, 0xfff7dd, 1)
        // Two cubic segments per ridge, each with two controls and an endpoint.
        typealias Segment = (CGFloat, CGFloat, CGFloat, CGFloat, CGFloat, CGFloat)
        func ridge(_ first: CGFloat, _ segments: [Segment], _ paint: () -> Void) {
            let p = CGMutablePath()
            p.move(to: pt(-40, first))
            for s in segments {
                p.addCurve(to: pt(s.4, s.5), control1: pt(s.0, s.1), control2: pt(s.2, s.3))
            }
            p.addLine(to: pt(1060, 1070))
            p.addLine(to: pt(-40, 1070))
            p.closeSubpath()
            cut(p, paint)
        }
        ridge(389, [(315, 426, 410, 610, 588, 550), (724, 505, 753, 335, 1060, 312)]) {
            linear(pt(543, 380), pt(583, 674), [(0, 0x8859d7, 1), (0.6, 0xd586bd, 1), (1, 0xffbda0, 1)])
            bloom(pt(591, 559), 397, 148, 0xffcd88, 0.99)
        }
        ridge(298, [(160, 302, 313, 526, 483, 565), (680, 609, 710, 656, 1060, 689)]) {
            linear(pt(297, 359), pt(142, 636), [(0, 0x413be3, 1), (0.56, 0x6150ef, 1), (1, 0xa790ff, 1)])
            bloom(pt(572, 542), 476, 259, 0xf99bb0, 0.98)
            bloom(pt(511, 550), 283, 115, 0xffac7b, 0.72)
        }
        ridge(748, [(119, 636, 423, 640, 645, 547), (775, 491, 833, 381, 1060, 328)]) {
            linear(pt(664, 470), pt(785, 800), [(0, 0x4543db, 1), (0.5, 0x563adc, 1), (1, 0x8a70fe, 1)])
            bloom(pt(493, 539), 360, 190, 0xe184b5, 0.92)
            bloom(pt(967, 348), 464, 250, 0x2443cc, 0.72)
        }
        ridge(411, [(116, 422, 187, 549, 388, 626), (550, 688, 676, 636, 1060, 901)]) {
            linear(pt(116, 474), pt(64, 818), [(0, 0x293fcd, 1), (0.6, 0x232397, 1), (1, 0x574ee6, 1)])
            bloom(pt(590, 579), 396, 268, 0x9752f2, 0.92)
            bloom(pt(159, 570), 357, 111, 0x2a84fa, 0.48)
        }
        ridge(928, [(169, 869, 276, 735, 536, 668), (809, 598, 841, 546, 1060, 455)]) {
            linear(
                pt(653, 594), pt(796, 898),
                [
                    (0, 0x337bff, 1), (0.12, 0x2354e3, 1),
                    (0.54, 0x1c1f9f, 1), (1, 0x3521aa, 1),
                ])
            bloom(pt(470, 656), 304, 227, 0x7545fd, 0.87)
            bloom(pt(1037, 365), 491, 468, 0x0863e4, 0.65)
        }
        ridge(585, [(282, 589, 453, 812, 758, 866), (886, 889, 1001, 880, 1060, 942)]) {
            linear(pt(267, 618), pt(110, 1042), [(0, 0x23228e, 1), (0.4, 0x0d1460, 1), (1, 0x121450, 1)])
            bloom(pt(566, 798), 383, 240, 0x4930da, 0.78)
        }
        ridge(1100, [(233, 948, 402, 800, 640, 757), (833, 721, 882, 720, 1060, 646)]) {
            linear(pt(727, 714), pt(785, 1055), [(0, 0x291d9e, 1), (0.37, 0x100e69, 1), (1, 0x060745, 1)])
            bloom(pt(924, 720), 425, 172, 0x1f29b7, 0.58)
        }
    }
    func valley() {
        canvas {
            group {
                // Extend beneath the rim to avoid a seam in the smallest sizes.
                c.translateBy(x: 98, y: 98)
                c.scaleBy(x: 0.828, y: 0.828)
                horizon()
            }
        }
    }
}

/// Supersample each scale and keep the largest working buffer at 3072 pixels.
func sample(_ size: Int, draw: (Art) -> Void) -> CGImage {
    let source = Art(size * min(12, 3072 / size))
    draw(source)
    let pixels = CGContext(
        data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: size * 4,
        space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    pixels.interpolationQuality = .high
    pixels.draw(source.c.makeImage()!, in: CGRect(x: 0, y: 0, width: size, height: size))
    return pixels.makeImage()!
}

func iconSet(_ destination: URL, draw: (Art) -> Void) throws {
    var rows = [[String: String]]()
    try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: true)
    for points in [16, 32, 128, 256, 512] {
        for scale in 1...2 {
            let size = "\(points)x\(points)"
            let suffix = scale == 2 ? "@2x" : ""
            let file = "icon_\(size)\(suffix).png"
            let bitmap = sample(points * scale, draw: draw)
            write(bitmap, destination.appendingPathComponent(file))
            rows.append(["filename": file, "idiom": "mac", "scale": "\(scale)x", "size": size])
        }
    }
    let metadata: [String: Any] = ["images": rows, "info": ["author": "xcode", "version": 1]]
    let bytes = try JSONSerialization.data(withJSONObject: metadata, options: [.prettyPrinted, .sortedKeys])
    try (bytes + Data([10])).write(to: destination.appendingPathComponent("Contents.json"), options: .atomic)
}

let custom = CommandLine.arguments.dropFirst().first
let root = URL(
    fileURLWithPath: custom ?? "Open Wallpaper Engine/Resources/Assets.xcassets/AppIcon.appiconset")
try iconSet(root) { $0.valley() }
if custom == nil {
    let artwork = try Data(contentsOf: root.appendingPathComponent("icon_256x256.png"))
    try artwork.write(to: URL(fileURLWithPath: "Docs/Icon.png"), options: .atomic)
}
