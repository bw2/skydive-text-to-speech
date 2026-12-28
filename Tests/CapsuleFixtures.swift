import AVFoundation
import CoreGraphics
import CoreText
import Foundation
import ImageIO

/// Offline fixtures for the Window OCR detector.
#if !SAMPLE_UI_TEST
@main
#endif
enum CapsuleFixtures {
    static let reply = "The second test is ready."
    static let shortReply = "Yes, it works."
    static let sampleReply = "The sample update is ready."

    // A 2x image of a 42-point-high capsule with centered 19-point text. It is
    // 239 points wide unless fitted to the text.
    static func frame(_ text: String, offset: Int = 0, transparent: Bool = false, dark: Bool = true,
                      fitted: Bool = false) -> CGImage {
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [
            NSAttributedString.Key(kCTFontAttributeName as String): CTFontCreateWithName("Helvetica" as CFString, 19, nil),
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): CGColor(gray: dark ? 1 : 0, alpha: 1)
        ]))
        let length = CTLineGetTypographicBounds(line, nil, nil, nil)
        let width = fitted ? max(48, Int(length.rounded()) + 30) : 239
        let canvas = max(268, width + 28)
        let ctx = CGContext(data: nil, width: canvas * 2, height: 134, bitsPerComponent: 8,
                            bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.scaleBy(x: 2, y: 2)
        if !transparent {
            ctx.setFillColor(gray: dark ? 1 : 0, alpha: 1)
            ctx.fill(CGRect(x: 0, y: 0, width: canvas, height: 67))
        }
        let rect = CGRect(x: 16 + offset, y: 16, width: width, height: 42)
        ctx.setFillColor(gray: dark ? 0 : 1, alpha: 1)
        ctx.addPath(CGPath(roundedRect: rect, cornerWidth: 21, cornerHeight: 21, transform: nil))
        ctx.fillPath()
        precondition(length < rect.width - 8)
        ctx.textPosition = CGPoint(x: rect.midX - length / 2, y: rect.minY + 14)
        CTLineDraw(line, ctx)
        return ctx.makeImage()!
    }

#if !SAMPLE_UI_TEST
    static func saved(_ path: String) -> CGImage {
        guard let source = CGImageSourceCreateWithURL(URL(fileURLWithPath: path) as CFURL, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil),
              image.width == 536, image.height == 134 else {
            fatalError("Expected a 536 x 134 pixel capsule screenshot")
        }
        return image
    }

    static func candidate(_ image: CGImage, offset: Int = 0) throws -> String? {
        let result = try Detector.scan(image, scale: 2)
        if result.text != nil {
            // Antialiasing can move the white threshold one point inward on both ends.
            let expected = CGRect(x: 32 + offset * 2, y: 18, width: 478, height: 84)
            precondition(result.isCapsule &&
                         (result.box == expected || result.box == expected.insetBy(dx: 2, dy: 0)))
        }
        return result.text
    }

    static func main() async throws {
        guard CommandLine.arguments.count <= 2 else { fatalError("Expected at most one local fixture") }
        let image = CommandLine.arguments.count == 2 ? saved(CommandLine.arguments[1]) : frame(reply)
        print("Saved input:", CommandLine.arguments.count == 2)
        // A capsule replaces a regular panel after Vision and Kokoro have both run once.
        // Only fixed synthetic constants reach the local worker. No audio is played.
        let first = "This is a test of Skydive Reader"
        let cold = ProcessInfo.processInfo.systemUptime
        let initial = try Detector.scan(Fixture.image([first]), scale: 2)
        precondition(initial.text == first && !initial.isCapsule)
        print(String(format: "Initial Vision %.3f s", ProcessInfo.processInfo.systemUptime - cold))
        let worker = try Kokoro(root: URL(fileURLWithPath: FileManager.default.currentDirectoryPath))
        defer { worker.stop() }
        _ = try await worker.render(first, voice: .heart)
        var tracker = Transcript()
        for t in [0.0, 0.5, 1.0] {
            precondition(tracker.observe(first, at: t) == (t == 1 ? first : nil))
        }
        precondition(tracker.observe(nil, at: 1.5) == nil)
        var accepted = 0
        let start = ProcessInfo.processInfo.systemUptime
        for index in 0..<5 {
            let t = ProcessInfo.processInfo.systemUptime
            let text = try candidate(image)
            precondition(text == reply, "Expected exact synthetic sentence")
            let observed = ProcessInfo.processInfo.systemUptime
            if let spoken = tracker.observe(text, at: observed - start + 2, capsule: true) {
                precondition(spoken == reply && index == 2)
                accepted += 1
                let wav = try await worker.render(reply, voice: .heart)
                let duration = try AVAudioPlayer(data: wav).duration
                precondition(duration > 0.3)
                print(String(format: "Replacement to decoded WAV %.3f s · duration %.3f s",
                             ProcessInfo.processInfo.systemUptime - start, duration))
            }
            print(String(format: "Pass %d · detection and OCR %.1f ms · elapsed %.3f s · emissions %d",
                         index + 1, (observed - t) * 1000, observed - start, accepted))
            fflush(stdout)
            try await Task.sleep(for: .milliseconds(450))
        }
        precondition(accepted == 1)
        var clock = ProcessInfo.processInfo.systemUptime - start + 2
        precondition(tracker.observe(nil, at: clock) == nil)
        for offset in [0, -10, 8, -6] {
            let synthetic = frame(reply, offset: offset, transparent: offset != 0)
            let text = try candidate(synthetic, offset: offset)
            clock += 0.5
            precondition(text == reply && tracker.observe(text, at: clock) == nil)
        }
        print("PASS exact positive, removal, motion, transparent background and no repeats")

        for text in [reply, "The next step is simple."] {
            for dark in [true, false] {
                let result = try candidate(frame(text, dark: dark))
                precondition(result == text)
            }
        }
        try verifyShortReplies()
    }

    static func verifyShortReplies() throws {
        let answers = ["Yes", "No!", "Sure!", "42", "Maybe", "Absolutely.",
                       "It works", "It works?", "It works!", shortReply, "Yes, it works",
                       "Yes, it works?", "Yes, it works!", "Does it work?", "That works for me",
                       "This should work now.", sampleReply, "The second test is ready",
                       "The second test is ready?", "The second test is ready!"]
        for text in answers {
            let result = try Detector.scan(frame(text, fitted: true), scale: 2)
            guard result.isCapsule, result.text == text else {
                print("FAIL synthetic reply", text, result.note, result.text ?? "—")
                exit(1)
            }
            var history = Transcript()
            for t in [0.0, 0.5, 1.0, 1.5, 2.0] {
                let emitted = history.observe(result.text, at: t, capsule: true)
                precondition(emitted == (t == 1 ? text : nil))
            }
        }
        print("PASS", answers.count, "fitted replies, punctuation and stable dedup")
        let controls = ["Listening...", "Working on it...", "Thinking...", "Press Esc to stop",
                        "Open this window", "Click here to continue.", "Voice settings", "Ready",
                        "Retry", "OK", "Start", "Stop", "Try again", "Show controls", "Open settings",
                        "New chat", "Ask Skydive", "Allow", "Mute microphone", "Enable Voice"]
        let statuses = ["The microphone is off.", "The screen is locked.", "A new update is ready.",
                        "Your call has ended.", "Your message was sent.", "The file has been saved.",
                        "The download is ready.", "The window is in use.", "The next update is ready.",
                        "Recording", "Screen sharing", "Your screen is shared.", "Sync complete",
                        "Connecting...", "Waiting for permission"]
        for text in controls + statuses {
            let result = try Detector.scan(frame(text, fitted: true), scale: 2)
            guard result.text == nil else {
                print("FAIL synthetic control", text, result.text ?? "—")
                exit(1)
            }
        }
        print("PASS", controls.count, "synthetic controls and", statuses.count, "synthetic statuses rejected")
        for text in ["Your order is ready.", "The report is ready.", "Yes", "No"] {
            let result = try Detector.scan(frame(text, fitted: true), scale: 2)
            if result.text != nil { print("Ambiguous synthetic label admitted:", text) }
        }
    }
#endif
}
