import AppKit
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

enum Artwork: String, CaseIterable {
    case prism = "PrismIcon"
    case cobalt = "CobaltIcon"
    case spectrum = "SpectrumIcon"
    case orbital = "OrbitalIcon"
}

let size = 1024
let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!

func color(_ hex: UInt32, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255,
            blue: CGFloat(hex & 255) / 255, alpha: alpha)
}

func path(_ points: [(CGFloat, CGFloat)]) -> CGPath {
    let path = CGMutablePath()
    if let first = points.first { path.move(to: CGPoint(x: first.0, y: first.1)) }
    for pair in points.dropFirst() { path.addLine(to: CGPoint(x: pair.0, y: pair.1)) }
    path.closeSubpath()
    return path
}

func fill(_ ctx: CGContext, _ points: [(CGFloat, CGFloat)], _ shade: CGColor) {
    ctx.addPath(path(points)); ctx.setFillColor(shade); ctx.fillPath()
}

func line(_ ctx: CGContext, _ points: [(CGFloat, CGFloat)], _ shade: CGColor, _ width: CGFloat) {
    guard let first = points.first else { return }
    ctx.setLineWidth(width)
    ctx.setLineJoin(.round)
    ctx.setLineCap(.round)
    ctx.setStrokeColor(shade)
    ctx.move(to: CGPoint(x: first.0, y: first.1))
    for point in points.dropFirst() { ctx.addLine(to: CGPoint(x: point.0, y: point.1)) }
    ctx.strokePath()
}

func gradient(_ ctx: CGContext, _ start: UInt32, _ end: UInt32) {
    let colors = [color(start), color(end)] as CFArray
    let shade = CGGradient(colorsSpace: colorSpace, colors: colors, locations: [0, 1])!
    ctx.drawLinearGradient(shade, start: CGPoint(x: 170, y: 110), end: CGPoint(x: 850, y: 918),
                           options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
}

func draw(_ artwork: Artwork) -> CGImage {
    let ctx = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8,
                        bytesPerRow: 0, space: colorSpace,
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.translateBy(x: 0, y: CGFloat(size)); ctx.scaleBy(x: 1, y: -1)
    let border = CGPath(roundedRect: CGRect(x: 88, y: 88, width: 848, height: 848),
                        cornerWidth: 198, cornerHeight: 198, transform: nil)
    ctx.saveGState()
    ctx.addPath(border); ctx.clip()
    switch artwork {
    case .prism, .cobalt:
        let blue = artwork == .cobalt
        gradient(ctx, blue ? 0x254479 : 0x292E43, blue ? 0x07162E : 0x080B15)
        let origins: [(CGFloat, CGFloat)] = [(424, 529), (431, 542), (439, 556)]
        for (index, shade) in [UInt32(0x60EDF5), 0x7973FF, 0xF2878F].enumerated() {
            let point = origins[index]
            fill(ctx, [point, (963, 550 + CGFloat(index) * 32), (963, 578 + CGFloat(index) * 32)], color(shade))
        }
        fill(ctx, [(293, 692), (497, 288), (705, 692)], color(blue ? 0x94CEFD : 0xABB4DB, 0.49))
        fill(ctx, [(497, 288), (591, 321), (785, 647), (705, 692)], color(blue ? 0x3458B0 : 0x70759A, 0.77))
        fill(ctx, [(293, 692), (705, 692), (785, 647)], color(0x282E53, 0.85))
        line(ctx, [(112, 414), (409, 535)], color(0xF9F8FF), 17)
        line(ctx, [(293, 692), (497, 288), (705, 692), (293, 692)], color(0xF1F4FF, 0.88), 11)
        line(ctx, [(497, 288), (591, 321), (785, 647), (705, 692)], color(0xAAB9E4, 0.75), 5)
        ctx.setFillColor(color(0xFFFFFF))
        ctx.fillEllipse(in: CGRect(x: 400, y: 526, width: 19, height: 19))
    case .spectrum:
        gradient(ctx, 0x342951, 0x171126)
        let shades: [UInt32] = [0x75E3F5, 0x7AA5FF, 0xA691FF, 0xFD91AF, 0xFDBC8C, 0xEFE7FF]
        for (index, shade) in shades.enumerated() {
            let x = CGFloat(index % 3) * 167 + 259
            let y = CGFloat(index / 3) * 204 + 310
            fill(ctx, [(x, y + 140), (x + 84, y), (x + 168, y + 140)], color(shade))
        }
    case .orbital:
        gradient(ctx, 0x364B66, 0x141C33)
        ctx.setStrokeColor(color(0x87AACD, 0.60)); ctx.setLineWidth(12)
        ctx.strokeEllipse(in: CGRect(x: 257, y: 257, width: 510, height: 510))
        fill(ctx, [(286, 746), (417, 477), (731, 280), (615, 633), (471, 618)],
             color(0xDCEEFF))
        fill(ctx, [(417, 477), (506, 511), (731, 280), (615, 633), (471, 618)], color(0x89B6DD))
        fill(ctx, [(317, 671), (381, 584), (432, 642), (337, 716)], color(0xF2A4B7))
        ctx.setFillColor(color(0x132842)); ctx.fillEllipse(in: CGRect(x: 527, y: 441, width: 66, height: 66))
    }
    ctx.restoreGState()
    ctx.addPath(border); ctx.setStrokeColor(color(0xDAE7FF, 0.33)); ctx.setLineWidth(4); ctx.strokePath()
    return ctx.makeImage()!
}

let output = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
for artwork in Artwork.allCases {
    let url = output.appendingPathComponent(artwork.rawValue + ".png")
    let destination = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)!
    CGImageDestinationAddImage(destination, draw(artwork), nil)
    guard CGImageDestinationFinalize(destination) else { fatalError("Could not write \(url.path)") }
}
