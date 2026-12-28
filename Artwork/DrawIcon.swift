// Original vector artwork for Skydive Reader. Draws only into local bitmap contexts.
import CoreGraphics
import Foundation
import ImageIO

let space = CGColorSpace(name: CGColorSpace.sRGB)!

func color(_ hex: Int, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: CGFloat(hex >> 16) / 255, green: CGFloat(hex >> 8 & 255) / 255,
            blue: CGFloat(hex & 255) / 255, alpha: alpha)
}

func canvas(_ size: Int) -> CGContext {
    CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
              space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
}

// The shoulders flatten gradually where the tile meets each straight edge.
func tile() -> CGPath {
    let path = CGMutablePath()
    path.move(to: CGPoint(x: 512, y: 100))
    for turn in 0..<4 {
        let rotation = CGAffineTransform(translationX: 512, y: 512)
            .rotated(by: CGFloat(turn) * .pi / 2)
        path.addLine(to: CGPoint(x: 122, y: -412), transform: rotation)
        path.addCurve(to: CGPoint(x: 349, y: -349), control1: CGPoint(x: 244, y: -412),
                      control2: CGPoint(x: 300, y: -398), transform: rotation)
        path.addCurve(to: CGPoint(x: 412, y: -122), control1: CGPoint(x: 398, y: -300),
                      control2: CGPoint(x: 412, y: -244), transform: rotation)
    }
    path.closeSubpath()
    return path
}

func balloon() -> CGPath {
    let path = CGMutablePath()
    path.move(to: CGPoint(x: 512, y: 254))
    func curve(_ x1: CGFloat, _ y1: CGFloat, _ x2: CGFloat, _ y2: CGFloat, _ x: CGFloat, _ y: CGFloat) {
        path.addCurve(to: CGPoint(x: x, y: y), control1: CGPoint(x: x1, y: y1),
                      control2: CGPoint(x: x2, y: y2))
    }
    curve(732, 254, 815, 298, 815, 473)
    curve(815, 648, 732, 704, 512, 704)
    curve(493, 704, 475, 703, 458, 702)
    curve(420, 742, 372, 769, 315, 780)
    curve(300, 783, 292, 770, 301, 757)
    curve(324, 724, 334, 696, 336, 678)
    curve(244, 648, 209, 590, 209, 473)
    curve(209, 298, 292, 254, 512, 254)
    path.closeSubpath()
    return path
}

func draw(compact: Bool) -> CGImage {
    let context = canvas(2048)
    context.translateBy(x: 0, y: 2048)
    context.scaleBy(x: 2, y: -2)
    func gradient(_ colors: [CGColor], _ x1: CGFloat, _ y1: CGFloat, _ x2: CGFloat, _ y2: CGFloat) {
        context.drawLinearGradient(CGGradient(colorsSpace: space, colors: colors as CFArray, locations: nil)!,
            start: CGPoint(x: x1, y: y1), end: CGPoint(x: x2, y: y2),
            options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    }
    func inside(_ shape: CGPath, _ paint: () -> Void) {
        context.saveGState()
        context.addPath(shape)
        context.clip()
        paint()
        context.restoreGState()
    }
    func relief(_ shape: CGPath, depth: CGFloat, blur: CGFloat, fill: CGColor, shadow: CGColor) {
        context.saveGState()
        context.translateBy(x: 0, y: depth)
        context.setShadow(offset: CGSize(width: 0, height: -blur), blur: blur * 2, color: shadow)
        context.addPath(shape)
        context.setFillColor(fill)
        context.fillPath()
        context.restoreGState()
    }

    let base = tile()
    relief(base, depth: 1, blur: 18, fill: color(0x003768), shadow: color(0x001629, 0.32))
    inside(base) {
        gradient([color(0xabe5ff), color(0x58d5f4), color(0x278ced), color(0x003768)], 264, 87, 720, 925)
        let swell = CGMutablePath()
        swell.move(to: CGPoint(x: 90, y: 520))
        swell.addCurve(to: CGPoint(x: 940, y: 306), control1: CGPoint(x: 440, y: 840),
                       control2: CGPoint(x: 725, y: 588))
        swell.addLine(to: CGPoint(x: 940, y: 940))
        swell.addLine(to: CGPoint(x: 90, y: 940))
        swell.closeSubpath()
        inside(swell) {
            gradient([color(0xa8e6ff, 0.46), color(0x116fe0, 0.1), color(0x101f63, 0.45)], 890, 442, 270, 880)
        }
        if !compact {
            context.addPath(base)
            context.setLineWidth(11)
            context.replacePathWithStrokedPath()
            context.clip()
            gradient([color(0xffffff, 0.67), color(0xd8fff8, 0.05), color(0x03173a, 0.48)], 512, 96, 512, 924)
        }
    }

    let face = balloon()
    relief(face, depth: 15, blur: 40, fill: color(0x8ed1de), shadow: color(0x002340, 0.55))
    relief(face, depth: 8, blur: 10, fill: color(0xc6e6f1), shadow: color(0x00466a, 0.2))
    inside(face) {
        gradient([color(0xffffff), color(0xf7ffff), color(0xd6effb)], 460, 290, 531, 769)
        context.addPath(face)
        context.setLineWidth(10)
        context.setStrokeColor(color(0xffffff, 0.65))
        context.strokePath()
    }

    // Five wider bars keep the waveform legible at menu and list sizes.
    let heights: [CGFloat] = compact ? [108, 228, 316, 170, 104] : [76, 170, 278, 132, 214, 146, 70]
    let width: CGFloat = compact ? 65 : 46
    let spacing: CGFloat = compact ? 98 : 69
    for (index, height) in heights.enumerated() {
        let x = 512 + CGFloat(index - heights.count / 2) * spacing
        let rect = CGRect(x: x - width / 2, y: 478 - height / 2, width: width, height: height)
        let bar = CGPath(roundedRect: rect, cornerWidth: width / 2, cornerHeight: width / 2, transform: nil)
        inside(bar) {
            gradient([color(0x24b9ff), color(0x126acf), color(0x003768)], x, 349, x, 599)
            if !compact {
                context.addPath(bar)
                context.setLineWidth(6)
                context.setStrokeColor(color(0x003553, 0.22))
                context.strokePath()
            }
        }
    }
    return context.makeImage()!
}

let folder = URL(fileURLWithPath: "Artwork/SkydiveReader.iconset", isDirectory: true)
try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
let regular = draw(compact: false)
let small = draw(compact: true)
for points in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let pixels = points * scale
        let bitmap = canvas(pixels)
        bitmap.interpolationQuality = .high
        bitmap.draw(points <= 32 ? small : regular, in: CGRect(x: 0, y: 0, width: pixels, height: pixels))
        let name = "icon_\(points)x\(points)\(scale == 2 ? "@2x" : "").png"
        let file = folder.appendingPathComponent(name)
        let dest = CGImageDestinationCreateWithURL(file as CFURL, "public.png" as CFString, 1, nil)!
        CGImageDestinationAddImage(dest, bitmap.makeImage()!, nil)
        precondition(CGImageDestinationFinalize(dest), "Could not write \(name)")
    }
}
