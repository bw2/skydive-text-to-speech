import CoreGraphics
import CoreText
import Foundation

/// A synthetic transparent overlay for the offline tests.
enum Fixture {
    static func image(_ lines: [String], dark: Bool = true, offset: Int = 0,
                      radius: CGFloat = 17, scale: Int = 2, pill: Bool = false,
                      background: Bool = false) -> CGImage {
        let ctx = CGContext(data: nil, width: 640 * scale, height: 260 * scale, bitsPerComponent: 8,
                            bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.scaleBy(x: CGFloat(scale), y: CGFloat(scale))
        if background {
            ctx.setFillColor(red: 0.27, green: 0.38, blue: 0.57, alpha: 1)
            ctx.fill(CGRect(x: 0, y: 0, width: 640, height: 260))
        }
        let bounds = CGRect(x: 38 + offset, y: 49 + offset / 2, width: pill ? 192 : 492,
                            height: 24 + 27 * lines.count)
        ctx.setFillColor(gray: dark ? 0.06 : 0.99, alpha: 1)
        ctx.addPath(CGPath(roundedRect: bounds, cornerWidth: radius, cornerHeight: radius, transform: nil))
        ctx.fillPath()
        let font = CTFontCreateWithName("Helvetica" as CFString, 19, nil)
        for (i, text) in lines.enumerated() {
            let attributed = NSAttributedString(string: text, attributes: [
                NSAttributedString.Key(kCTFontAttributeName as String): font,
                NSAttributedString.Key(kCTForegroundColorAttributeName as String):
                    CGColor(gray: dark ? 1 : 0, alpha: 1)
            ])
            ctx.textPosition = CGPoint(x: bounds.minX + 18, y: bounds.maxY - 32 - CGFloat(i * 27))
            CTLineDraw(CTLineCreateWithAttributedString(attributed), ctx)
        }
        return ctx.makeImage()!
    }
}
