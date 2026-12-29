import AppKit

/// Draws the App Store and README pictures from the app's real controls, without capturing the screen.
@MainActor
enum StoreScreenshot {
    static let reply = "Hi, this is Skydive.\nWhat should I do next?"
    private static let scale: CGFloat = 2.3
    private static let arrowHeight: CGFloat = 24

    static func writeStorePicture(controls: NSView, to path: String) throws {
        try write(size: NSSize(width: 1440, height: 900), to: path) {
            draw("Hear Skydive messages\nspoken out loud", at: NSRect(x: 90, y: 560, width: 740, height: 150), size: 58,
                 weight: .bold)
            draw("Ten natural voices that run entirely on your Mac.\nPause, replay, and choose your speed.",
                 at: NSRect(x: 90, y: 440, width: 700, height: 100), size: 28, weight: .regular)
            draw("Works with OpenAI's Skydive", at: NSRect(x: 90, y: 130, width: 700, height: 40), size: 22,
                 weight: .medium)

            NSColor(white: 0.97, alpha: 1).setFill()
            NSBezierPath(roundedRect: NSRect(x: 90, y: 245, width: 440, height: 130), xRadius: 32, yRadius: 32).fill()
            let tail = NSBezierPath()
            tail.move(to: NSPoint(x: 136, y: 247))
            tail.line(to: NSPoint(x: 122, y: 206))
            tail.line(to: NSPoint(x: 186, y: 247))
            tail.fill()
            draw(reply, at: NSRect(x: 124, y: 264, width: 390, height: 92), size: 32, weight: .medium,
                 color: NSColor(white: 0.1, alpha: 1))
            try draw(controls, at: NSPoint(x: 1330 - controls.bounds.width * scale, y: 330))
        }
    }

    /// The controls under a menu bar that holds the app's icon between common macOS items.
    static func writeReadmePicture(controls: NSView, icon: NSImage, to path: String) throws {
        let margin: CGFloat = 76
        let menuBarHeight = 24 * scale
        let popup = NSSize(width: controls.bounds.width * scale, height: controls.bounds.height * scale)
        let size = NSSize(width: (popup.width + margin * 2).rounded(),
                          height: (popup.height + arrowHeight + menuBarHeight + 44).rounded())
        try write(size: size, to: path) {
            let menuBar = NSRect(x: 0, y: size.height - menuBarHeight, width: size.width, height: menuBarHeight)
            NSColor(white: 0.97, alpha: 1).setFill()
            menuBar.fill()
            try draw(icon, center: NSPoint(x: size.width / 2, y: menuBar.midY), pointSize: 16)
            for (symbol, x) in [("wifi", size.width - 224), ("battery.100percent", size.width - 164)] {
                guard let image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil) else {
                    throw VoiceError(message: "Could not draw \(symbol)")
                }
                try draw(image, center: NSPoint(x: x, y: menuBar.midY), pointSize: 13)
            }
            draw("9:41 AM", at: NSRect(x: size.width - 130, y: menuBar.midY - 18, width: 130, height: 36),
                 size: 13 * scale, weight: .regular, color: .black)
            try draw(controls, at: NSPoint(x: margin, y: menuBar.minY - arrowHeight - popup.height))
        }
    }

    private static func draw(_ controls: NSView, at origin: NSPoint) throws {
        guard let popup = picture(of: controls) else { throw VoiceError(message: "Could not draw the controls") }
        let body = NSRect(x: origin.x, y: origin.y,
                          width: controls.bounds.width * scale, height: controls.bounds.height * scale)
        NSColor(white: 0.97, alpha: 1).setFill()
        NSBezierPath(roundedRect: body, xRadius: 36, yRadius: 36).fill()
        let arrow = NSBezierPath()
        arrow.move(to: NSPoint(x: body.midX - 26, y: body.maxY - 1))
        arrow.line(to: NSPoint(x: body.midX, y: body.maxY + arrowHeight))
        arrow.line(to: NSPoint(x: body.midX + 26, y: body.maxY - 1))
        arrow.fill()
        popup.draw(in: body)
    }

    private static func draw(_ symbol: NSImage, center: NSPoint, pointSize: CGFloat) throws {
        guard let image = symbol.withSymbolConfiguration(.init(pointSize: pointSize * scale, weight: .regular)) else {
            throw VoiceError(message: "Could not draw a menu bar icon")
        }
        image.draw(in: NSRect(x: center.x - image.size.width / 2, y: center.y - image.size.height / 2,
                              width: image.size.width, height: image.size.height))
    }

    private static func write(size: NSSize, to path: String, drawContent: () throws -> Void) throws {
        guard let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width) * 2,
                                            pixelsHigh: Int(size.height) * 2, bitsPerSample: 8, samplesPerPixel: 4,
                                            hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                                            bytesPerRow: 0, bitsPerPixel: 0) else {
            throw VoiceError(message: "Could not draw the picture")
        }
        bitmap.size = size
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
        NSGradient(starting: NSColor(srgbRed: 0.10, green: 0.20, blue: 0.42, alpha: 1),
                   ending: NSColor(srgbRed: 0.36, green: 0.62, blue: 0.86, alpha: 1))?
            .draw(in: NSRect(origin: .zero, size: size), angle: 70)
        try drawContent()
        NSGraphicsContext.current?.flushGraphics()

        // The App Store accepts only pictures without transparency.
        let opaque = CGContext(data: nil, width: bitmap.pixelsWide, height: bitmap.pixelsHigh, bitsPerComponent: 8,
                               bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                               bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
        opaque?.draw(bitmap.cgImage!, in: CGRect(x: 0, y: 0, width: bitmap.pixelsWide, height: bitmap.pixelsHigh))
        guard let image = opaque?.makeImage(),
              let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) else {
            throw VoiceError(message: "Could not save the picture")
        }
        try png.write(to: URL(fileURLWithPath: path))
    }

    private static func picture(of view: NSView) -> NSImage? {
        let scale = 6
        guard let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(view.bounds.width) * scale,
                                            pixelsHigh: Int(view.bounds.height) * scale, bitsPerSample: 8,
                                            samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return nil }
        bitmap.size = view.bounds.size
        view.cacheDisplay(in: view.bounds, to: bitmap)
        let image = NSImage(size: view.bounds.size)
        image.addRepresentation(bitmap)
        return image
    }

    private static func draw(_ text: String, at box: NSRect, size: CGFloat, weight: NSFont.Weight,
                             color: NSColor = .white) {
        text.draw(in: box, withAttributes: [.font: NSFont.systemFont(ofSize: size, weight: weight),
                                            .foregroundColor: color])
    }
}
