import CoreGraphics
import CoreText
import Foundation

enum OverlayFixtures {
    static let first = "This is a test of Skydive Reader"
    static let second = "The second test is ready."

    // A single 10-point line in a small rounded panel, 144 x 28 points by default.
    static func label(_ text: String, width: Int = 144, height: Int = 28,
                      radius: CGFloat = 9, scale: Int = 2, dark: Bool = true,
                      tight: Bool = false) -> CGImage {
        let w = tight ? width : 640, h = tight ? height : 260
        let ctx = CGContext(data: nil, width: w * scale, height: h * scale, bitsPerComponent: 8,
                            bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.scaleBy(x: CGFloat(scale), y: CGFloat(scale))
        let bounds = CGRect(x: tight ? 0 : 38, y: tight ? 0 : h - 160 - height,
                            width: width, height: height)
        ctx.setFillColor(gray: dark ? 0 : 1, alpha: 1)
        ctx.addPath(CGPath(roundedRect: bounds, cornerWidth: radius, cornerHeight: radius, transform: nil))
        ctx.fillPath()
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [
            NSAttributedString.Key(kCTFontAttributeName as String): CTFontCreateWithName("Helvetica" as CFString, 10, nil),
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): CGColor(gray: dark ? 1 : 0, alpha: 1)
        ]))
        ctx.textPosition = CGPoint(x: (bounds.midX - CTLineGetTypographicBounds(line, nil, nil, nil) / 2).rounded(),
                                   y: bounds.midY - 4)
        CTLineDraw(line, ctx)
        return ctx.makeImage()!
    }

    static func verify() throws {
        func check(_ image: CGImage, _ scale: Int, _ expected: String?, _ name: String) throws {
            let result = try Detector.scan(image, scale: CGFloat(scale))
            guard result.text == expected else {
                print("FAIL", name, result.note, result.text ?? "—")
                exit(1)
            }
        }
        let small = CGSize(width: 144, height: 20)
        precondition(Scope.window(owner: Scope.bundle, visible: true, layer: 8, title: nil, size: small))
        precondition(!Scope.window(owner: "other", visible: true, layer: 8, title: nil, size: small))
        precondition(!Scope.window(owner: Scope.bundle, visible: false, layer: 8, title: nil, size: small))
        precondition(!Scope.window(owner: Scope.bundle, visible: true, layer: 0, title: "Main", size: small))
        precondition(!Scope.window(owner: Scope.bundle, visible: true, layer: 8, title: nil,
                                   size: CGSize(width: 144, height: 19)))
        for scale in [1, 2] {
            for dark in [true, false] {
                for h in [20, 24, 28, 32, 34] {
                    try check(label(second, height: h, radius: h == 20 ? 6 : 9, scale: scale, dark: dark,
                                    tight: h == 20), scale, second, "height \(h), \(scale)x, dark \(dark)")
                }
                for h in 20...33 {
                    let image = label(second, height: h, radius: CGFloat(h) / 2, scale: scale, dark: dark, tight: true)
                    var detector = Detector(image: image, scale: CGFloat(scale))
                    precondition(detector?.boxes().isEmpty == true, "compact capsule admitted")
                }
            }
        }
        print("PASS 20 short-label combinations at 10 pt, 56 capsule rejections and capture scope")
        let long = "The reader can follow a longer response as it moves across the screen."
        try check(label(long, width: 380), 2, long, "long label")
        try check(label(first, width: 184), 2, first, "unpunctuated reply")
        try check(label("It is ready.", width: 92), 2, "It is ready.", "three-word answer")
        try check(label(second, height: 19, radius: 6), 2, nil, "undersized")
        try check(label(second, radius: 0), 2, nil, "square corners")
        for control in ["Listening...", "Skydive", "Waiting for permission", "Open this window",
                        "Click here to see more.", "Share your screen", "Voice settings", ""] {
            try check(label(control), 2, nil, "compact negative")
        }
        print("PASS long, short and unpunctuated replies, size and shape negatives, statuses and controls")
        let replies = ["Close enough, I think.", "Close to ten people came.", "Allow about ten minutes.",
                       "Cancel culture is complicated.", "Resume writing takes practice.", "Pause for a moment.",
                       "Enable means to make possible.", "Mute swans are quiet.", "Retry it tomorrow morning."]
        for reply in replies {
            try check(label(reply, width: 200), 2, reply, "small-panel reply: \(reply)")
        }
        try check(Fixture.image([replies[0]]), 2, replies[0], "regular-panel reply: \(replies[0])")
        print("PASS", replies.count, "small-panel replies that start with words capsules reject")
    }
}
