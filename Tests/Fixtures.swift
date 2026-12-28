import Foundation

@main
enum Fixtures {
    static func check(_ condition: Bool, _ label: String) {
        guard condition else {
            print("FAIL", label)
            exit(1)
        }
        print("PASS", label)
    }

    static func main() throws {
        let lines = ["The first line is complete.", "Here is the second line."]
        let size = CGSize(width: 470, height: 110)
        check(Scope.window(owner: Scope.bundle, visible: true, layer: 20, title: nil, size: size),
              "on-screen Skydive overlay")
        for other in [nil, "com.apple.Safari", "com.openai.chat", "com.longfellowlabs.agentspeech"] {
            check(!Scope.window(owner: other, visible: true, layer: 20, title: nil, size: size),
                  "reject other owner")
        }
        check(!Scope.window(owner: Scope.bundle, visible: true, layer: 0, title: "Settings", size: size),
              "exclude normal titled window")
        check(!Scope.window(owner: Scope.bundle, visible: false, layer: 20, title: nil, size: size),
              "exclude hidden window")
        try OverlayFixtures.verify()
        let fourteen = ["The quick brown fox jumps over the", "lazy dog and runs across the field"]
        for punctuation in ["", ".", "?", "!"] {
            let expected = fourteen.joined(separator: " ") + punctuation
            let image = Fixture.image([fourteen[0], fourteen[1] + punctuation], dark: punctuation != "?")
            let result = try Detector.scan(image, scale: 2)
            check(Reply.words(expected).count == 14 && result.text == expected && !result.isCapsule,
                  "14-word regular reply ending '\(punctuation)'")
        }
        var moving = Transcript()
        for (i, scale) in [2, 1, 2, 2].enumerated() {
            let image = Fixture.image(lines, dark: i % 2 == 0, offset: i * 18, scale: scale, background: i == 1)
            let read = try Detector.scan(image, scale: CGFloat(scale))
            print(read.note, read.text ?? "—")
            check(Reply.key(read.text ?? "") == Reply.key(lines.joined(separator: " ")), "ordered multiline \(i)")
            check(read.box?.minX == CGFloat((38 + i * 18) * scale), "moved box \(i)")
            let spoken = moving.observe(read.text, at: Double(i) * 0.5)
            check(spoken.map(Reply.key) == [nil, Reply.key(lines[0]), Reply.key(lines[1]), nil][i],
                  "stable moving reply \(i)")
        }
        let pill = try Detector.scan(Fixture.image(["Listening..."], radius: 25, pill: true), scale: 2)
        check(pill.text == nil, "compact status capsule")
        let status = try Detector.scan(Fixture.image(["Listening..."]), scale: 2)
        check(status.text == nil && status.box != nil, "status in a reply-shaped panel")
        let rect = try Detector.scan(Fixture.image(lines, radius: 0), scale: 2)
        check(rect.box == nil && rect.text == nil, "ordinary rectangular panel")
        let blank = try Detector.scan(Fixture.image([" "]), scale: 2)
        check(blank.box == nil, "empty overlay")
        let one = try Detector.scan(Fixture.image(["Everything is ready."]), scale: 2)
        check(Reply.key(one.text ?? "") == ["everything", "is", "ready"], "single line")
        var flicker = Transcript()
        check(flicker.observe("A fleeting guess", at: 0) == nil &&
              flicker.observe("A fleeting guess", at: 0.5) == nil &&
              flicker.observe(nil, at: 0.7) == nil &&
              flicker.observe("A fleeting guess", at: 1.1) == nil &&
              flicker.observe("A fleeting guess", at: 4) == nil, "missing frame and long gap reset stability")
        var tracker = Transcript()
        let cases: [(Double, String?, String?)] = [
            (0, "An early guess", nil), (0.4, "An early correction", nil), (0.9, nil, nil),
            (1, "This is growing", nil), (1.4, "This is growing fast", nil),
            (1.9, "This is growing fast", nil), (2.4, "This is growing fast.", "This is growing fast."),
            (2.9, "This is growing fast.\nNext part", nil),
            (3.4, "This is growing fast. Next part here.", nil),
            (3.9, "This is growing fast. Next part here.", nil),
            (4.4, "This is growing fast. Next part here.", "Next part here."),
            (5, nil, nil), (6, "THIS is growing fast!", nil), (6.5, "THIS is growing fast!", nil),
            (7, "THIS is growing fast!", nil), (8, "It costs 22 dollars", nil),
            (8.5, "It costs 22 dollars", nil), (9, "It costs 22 dollars", "It costs 22 dollars"),
            (10, "It costs 23 dollars", nil), (10.5, "It costs 23 dollars", nil),
            (11, "It costs 23 dollars", "It costs 23 dollars"),
            (50, "It costs 23 dollars", nil), (50.5, "It costs 23 dollars", nil),
            (51, "It costs 23 dollars", "It costs 23 dollars")
        ]
        for (time, text, expected) in cases {
            let actual = tracker.observe(text, at: time)
            if actual != expected { print("Mismatch", time, actual ?? "—") }
            check(actual == expected, "timeline at \(time)s")
            if time == 4.4 {
                check(tracker.lastReply == "This is growing fast. Next part here.", "replay includes the earlier part")
            }
        }
        check(tracker.lastReply == "It costs 23 dollars", "replay has the last reply only")
        verifyRepliesWithSharedOpenings()
        for status in ["Skydive · Listening…", "Thinking...", "Working on it", "Press Esc to stop",
                       "Waiting for permission", "Settings", "Ask Skydive", "Stop", "Ready"] {
            check(Reply.accept(status) == nil, "reject \(status)")
        }
    }

    /// Each reply is on screen for a number of observations, 0.45 seconds apart. Nil is a frame without text.
    static func spoken(_ screens: [(text: String?, observations: Int)], capsule: Bool = false) -> [String] {
        var transcript = Transcript()
        let frames = screens.flatMap { Array(repeating: $0.text, count: $0.observations) }
        return frames.enumerated().compactMap { index, text in
            transcript.observe(text, at: Double(index) * 0.45, capsule: capsule)
        }
    }

    static func verifyRepliesWithSharedOpenings() {
        // Eleven blank frames are about 5 seconds, well inside the 25-second history.
        for (first, second) in [("No.", "No problem at all."), ("Yes", "Yes, it works.")] {
            check(spoken([(first, 3), (nil, 11), (second, 4)], capsule: true) == [first, second],
                  "later capsule '\(second)' is read in full after '\(first)'")
        }
        for (first, second) in [("It works", "It works only on Tuesdays."),
                                ("The test is done.", "The test is done. Now relax.")] {
            check(spoken([(first, 3), (nil, 11), (second, 4)]) == [first, second],
                  "later panel '\(second)' is read in full after '\(first)'")
        }
        check(spoken([("It works", 3), ("Something else here.", 5), ("It works only on Tuesdays.", 4)]) ==
              ["It works", "Something else here.", "It works only on Tuesdays."],
              "later reply is read in full after a different reply")
        check(spoken([("It works", 3), (nil, 11), ("It works", 4)]) == ["It works"], "identical reply is read once")

        let start = "This is growing."
        for missed in 0...2 {
            check(spoken([(start, 3), (nil, missed), (start + " Next part", 1), (start + " Next part here.", 4)]) ==
                  [start, "Next part here."], "growing reply is not repeated after \(missed) missed frame(s)")
        }
        let tail = "This part grows by one word at a time without any stop until it is finally done"
        let words = Reply.words(tail)
        var growing: [(text: String?, observations: Int)] = [(start, 3)]
        for count in 1...words.count {
            growing.append((start + " " + words.prefix(count).joined(separator: " "), 1))
            if count == words.count / 2 { growing.append((nil, 1)) }
        }
        growing.append((start + " " + tail, 3))
        check(spoken(growing) == [start, tail], "slowly growing reply with a missed frame is not repeated")
    }
}
