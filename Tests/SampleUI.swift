import AppKit
import AVFoundation
import SwiftUI

struct MeterAnchor: NSViewRepresentable {
    final class Marker: NSView {
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }
    func makeNSView(context: Context) -> Marker { Marker() }
    func updateNSView(_ view: Marker, context: Context) {}
}

/// Locate the SwiftUI button in this process without AX or screen capture.
struct SampleAnchor: NSViewRepresentable {
    let title: String
    let symbol: String
    let tint: Color
    let opacity: Double
    final class Marker: NSView {
        var symbol = ""
        var buttonTint: Color = .clear
        var buttonOpacity = 0.0
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }
    func makeNSView(context: Context) -> Marker { Marker() }
    func updateNSView(_ view: Marker, context: Context) {
        view.identifier = NSUserInterfaceItemIdentifier(title)
        view.symbol = symbol
        view.buttonTint = tint
        view.buttonOpacity = opacity
    }
}

@MainActor
enum SampleUI {
    private static let testingVoices = ProcessInfo.processInfo.environment["TEST_VOICES"] == "1"
    private static let screenshotPath = ProcessInfo.processInfo.environment["SCREENSHOT"]
    static var authorized = testingVoices || screenshotPath != nil ||
        ProcessInfo.processInfo.environment["TIMED_INPUT"] != nil
    private enum WorkspaceRequest: Equatable {
        case open(URL)
        case access
    }
    private static var requests = [WorkspaceRequest]()
    static func open(_ url: URL) { requests.append(.open(url)) }
    static func requestAccess() { requests.append(.access) }

    static var barLevels = [CGFloat]()
    private static var openedMenuMatches = false
    static var guidanceVisible = false
    static var errorVisible = false
    private static var frames = [CGImage]()
    private static var passes = 0
    private static var failures = 0
    private static var observedText: String?
    private static var spoken = [String]()
    private static var voices = [Voice]()
    private static weak var player: AVAudioPlayer?
    private static var start = 0.0
    private static var elapsed: Double { ProcessInfo.processInfo.systemUptime - start }

    /// Every test starts with the settings of a new installation. The test app has its own preferences.
    static func forgetSavedSettings() {
        for key in ["voice", "speed"] { UserDefaults.standard.removeObject(forKey: key) }
    }

    nonisolated static func event(_ name: String, pid: Int32 = 0) {
        print("EVENT \(name) \(ProcessInfo.processInfo.systemUptime) \(pid)")
        fflush(stdout)
    }

    private static func log(_ message: String) {
        print(String(format: "%5.2fs  %@", elapsed, message))
        fflush(stdout)
    }

    private static func require(_ ok: Bool, _ reason: String) {
        if !ok { log("FAIL " + reason); exit(1) }
    }

    static func windows() throws -> [CGImage] {
        require(authorized, "unauthorized window scan")
        passes += 1
        if failures > 0 {
            failures -= 1
            throw VoiceError(message: "Simulated input failure")
        }
        return frames
    }

    static func observed(_ reading: Reading?) { observedText = reading?.text }

    static func played(_ line: String, voice: Voice, audio: AVAudioPlayer) {
        event("play")
        player = audio
        require(audio.volume == 0 && audio.isPlaying && audio.duration > 0.1, "expected muted playback")
        spoken.append(line)
        voices.append(voice)
        log("Muted \(voice.label) · \(line)")
    }

    private static func controls(_ view: NSView) -> [NSView] {
        [view] + view.subviews.flatMap { controls($0) }
    }

    private static func wait(_ limit: Double, _ reason: String, until condition: () -> Bool) async {
        let deadline = elapsed + limit
        while !condition() && elapsed < deadline { try? await Task.sleep(for: .milliseconds(10)) }
        require(condition(), reason)
    }

    // Events stay in this process and address only the isolated test app's windows.
    private static func postClick(_ view: NSView, right: Bool = false, position: Double = 0.5) {
        guard let window = view.window else { log("FAIL no window for click"); exit(1) }
        let point = view.convert(NSPoint(x: view.bounds.width * position, y: view.bounds.midY), to: nil)
        let types: [NSEvent.EventType] = right ? [.rightMouseDown, .rightMouseUp] : [.leftMouseDown, .leftMouseUp]
        for type in types {
            let event = NSEvent.mouseEvent(with: type, location: point, modifierFlags: [],
                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                context: nil, eventNumber: 0, clickCount: 1, pressure: type == types[0] ? 1 : 0)!
            window.postEvent(event, atStart: false)
        }
    }

    // Open a menu with a click, check its items, then dismiss it without choosing one.
    private static func clickAndCheckMenu(_ view: NSView, right: Bool = false, _ reason: String,
                                          matches: @escaping @MainActor (NSMenu) -> Bool) async {
        openedMenuMatches = false
        let observer = NotificationCenter.default.addObserver(forName: NSMenu.didBeginTrackingNotification,
                                                               object: nil, queue: .main) { note in
            MainActor.assumeIsolated {
                guard let menu = note.object as? NSMenu else { return }
                openedMenuMatches = matches(menu)
                DispatchQueue.main.async { menu.cancelTrackingWithoutAnimation() }
            }
        }
        postClick(view, right: right)
        await wait(2, reason) { openedMenuMatches }
        NotificationCenter.default.removeObserver(observer)
    }

    // Measure the painted tip of our own window mask without taking a screenshot.
    private static func checkArrow(_ panel: VoicePanel, under anchor: NSRect) {
        guard let data = panel.backdrop.maskImage?.tiffRepresentation,
              let bitmap = NSBitmapImageRep(data: data) else { log("FAIL missing popup mask"); exit(1) }
        let scale = CGFloat(bitmap.pixelsWide) / panel.frame.width
        let pixels = (0..<bitmap.pixelsWide).filter {
            (bitmap.colorAt(x: $0, y: Int(scale))?.alphaComponent ?? 0) > 0.5
        }
        guard let first = pixels.first, let last = pixels.last else { log("FAIL no arrow tip"); exit(1) }
        let tip = panel.frame.minX + CGFloat(first + last + 1) / (2 * scale)
        log("Arrow offset \(tip - anchor.midX) pt")
        require(CGFloat(last - first) / scale < 14 && abs(tip - anchor.midX) <= 0.5 &&
                abs(panel.frame.maxY - anchor.minY) <= 0.5, "arrow not directly below menu icon")
    }

    static func run(_ reader: Reader, item: NSStatusItem, panel: VoicePanel) async {
        guard let icon = item.button else { log("FAIL no menu icon"); exit(1) }
        start = ProcessInfo.processInfo.systemUptime
        try? await Task.sleep(for: .milliseconds(500))
        require(NSApp.activationPolicy() == .accessory && icon.image != nil && !panel.isVisible,
                "expected menu bar only on launch")
        require(reader.enabled == authorized && reader.needsAccess != authorized, "unexpected startup mode")
        require((passes > 0) == authorized && spoken.isEmpty && barLevels.isEmpty, "unexpected startup scan")
        log("PASS launch before opening menu, authorized = \(authorized)")
        if let screenshotPath {
            panel.appearance = NSAppearance(named: .aqua)
            reader.voice = .jessica
            reader.speed = 1.3
            frames = [Fixture.image(StoreScreenshot.reply.components(separatedBy: "\n"))]
            await wait(90, "speech for the screenshot") { barLevels.count == Speech.barCount }
            panel.setContentSize(panel.backdrop.fittingSize)
            panel.layoutIfNeeded()
            try? await Task.sleep(for: .milliseconds(500))
            do {
                if ProcessInfo.processInfo.environment["README_PICTURE"] == "1", let image = icon.image {
                    try StoreScreenshot.writeReadmePicture(controls: panel.controls, icon: image, to: screenshotPath)
                } else {
                    try StoreScreenshot.writeStorePicture(controls: panel.controls, to: screenshotPath)
                }
            } catch { require(false, error.localizedDescription) }
            exit(0)
        }
        func openControls() async {
            if panel.isVisible { return }
            postClick(icon)
            await wait(2, "status click did not open controls") { panel.isVisible }
            await wait(2, "controls did not get the keyboard focus") { panel.isKeyWindow }
            try? await Task.sleep(for: .milliseconds(150))
        }
        await openControls()
        let content = panel.controls
        let pickers = controls(content).compactMap { $0 as? NSPopUpButton }
        guard pickers.count == 1, let picker = pickers.first,
              let header = picker.itemArray.first, header.isSectionHeader, !header.isEnabled,
              picker.itemTitles == ["Select voice:", "Heart", "Michael", "Bella", "Jessica", "Nicole", "Sarah", "Adam", "Echo", "Liam", "Onyx"],
              picker.titleOfSelectedItem == "Heart"
        else { log("FAIL expected the Voice dropdown with Heart selected"); exit(1) }
        func markers(_ titles: String...) -> [SampleAnchor.Marker] {
            controls(content).compactMap { $0 as? SampleAnchor.Marker }
                .filter { titles.contains($0.identifier?.rawValue ?? "") }
        }
        guard let slider = markers("Speed").first, reader.speed == 1
        else { log("FAIL expected the speed slider at 1"); exit(1) }
        func isAvailable(_ title: String) -> Bool { markers(title).first?.buttonOpacity == 1 }
        func checkControl(_ title: String) -> SampleAnchor.Marker {
            require(panel.isVisible && panel.isKeyWindow, "popup lost focus before checking \(title)")
            let buttons = markers("Enable Voice", "Disable Voice")
            guard buttons.count == 1, let button = buttons.first, button.identifier?.rawValue == title,
                  let meter = controls(content).compactMap({ $0 as? MeterAnchor.Marker }).first,
                  let window = button.window, let bar = icon.window else { log("FAIL expected one button named \(title) and meter"); exit(1) }
            require(button.buttonTint == (reader.enabled ? .black : .gray) &&
                    button.symbol == (reader.enabled ? "stop.fill" : "speaker.wave.2.fill") &&
                    button.buttonOpacity == (reader.needsAccess ? 0.6 : 1), "unexpected control style")
            let circle = window.convertToScreen(button.convert(button.bounds, to: nil))
            let anchor = bar.convertToScreen(icon.convert(icon.bounds, to: nil))
            let dx = circle.midX - anchor.midX
            log("Popup \(Int(content.bounds.width)) × \(Int(content.bounds.height)) pt, button offset \(dx) pt")
            checkArrow(panel, under: anchor)
            require(circle.width == 36 && circle.height == 36 && circle.maxY <= anchor.minY &&
                    abs(dx) <= 0.5 / window.backingScaleFactor, "circle not directly below status icon")
            let bars = meter.convert(meter.bounds, to: content)
            let target = button.convert(button.bounds, to: content)
            let menu = picker.convert(picker.bounds, to: content)
            let speed = slider.convert(slider.bounds, to: content)
            require(content.isFlipped && bars.size == NSSize(width: 44, height: 18) && bars.minX > target.maxX &&
                    abs(bars.midY - target.midY) <= 0.5 && speed.minY >= target.maxY && menu.minY >= speed.maxY &&
                    menu.maxX <= content.bounds.maxX, "expected button and meter, then speed, then voice")
            return button
        }
        func click(_ title: String) {
            log(title)
            postClick(checkControl(title))
        }
        func clickPlayback(_ title: String) async {
            await openControls()
            await wait(1, "\(title) is not available") { isAvailable(title) }
            log(title)
            postClick(markers(title)[0])
        }
        func setAccess(_ allowed: Bool) {
            authorized = allowed
            NotificationCenter.default.post(name: NSApplication.didBecomeActiveNotification, object: NSApp)
        }
        func choose(_ voice: Voice) async {
            await openControls()
            picker.selectItem(withTitle: voice.label)
            picker.sendAction(picker.action, to: picker.target)
            await wait(1, "voice selection") { reader.voice == voice && picker.titleOfSelectedItem == voice.label }
        }
        func disable() async {
            await openControls()
            click("Disable Voice")
            await wait(2, "stop failed") { !reader.enabled && player?.isPlaying != true && barLevels.isEmpty }
            let before = passes
            try? await Task.sleep(for: .milliseconds(550))
            require(passes == before, "scan after disabling")
        }

        require(requests.isEmpty, "asked for permission or opened Settings on launch")
        if testingVoices {
            for (index, voice) in Voice.allCases.enumerated() {
                await choose(voice)
                let line = "\(voice.label) is here."
                frames = [Fixture.image([line])]
                await wait(9, "no playback for \(voice.label)") { spoken.count == index + 1 }
                require(voices.last == voice && spoken.last == line, "wrong voice or text for \(voice.label)")
                await wait(2, "no meter for \(voice.label)") {
                    player?.isPlaying == true && barLevels.contains(where: { $0 > 0 })
                }
                // A click elsewhere during the voice sweep dismisses the popup.
                await openControls()
                _ = checkControl("Disable Voice")
                await wait(5, "playback did not finish") { player?.isPlaying != true && barLevels.isEmpty }
            }
            await disable()
            require(voices == Voice.allCases && requests.isEmpty, "incorrect voices or unexpected permission setup")
            log("PASS ten dropdown selections through fixture OCR, muted playback, meter and completion")
            exit(0)
        }
        let yes = CapsuleFixtures.frame(CapsuleFixtures.shortReply, fitted: true)
        let sample = CapsuleFixtures.frame(CapsuleFixtures.sampleReply, fitted: true)
        if let source = ProcessInfo.processInfo.environment["TIMED_INPUT"] {
            require(["Short", "Regular"].contains(source), "unexpected timing source")
            require(!guidanceVisible && !reader.needsAccess, "unexpected guidance when authorized")
            if ProcessInfo.processInfo.environment["EARLY_READ"] != "1" {
                while elapsed < 5 { try? await Task.sleep(for: .milliseconds(20)) }
            }
            event("input")
            frames = [source == "Short" ? yes : Fixture.image([OverlayFixtures.first])]
            await wait(15, "timed playback") { spoken.count == 1 }
            try? await Task.sleep(for: .milliseconds(120))
            require((player?.currentTime ?? 0) > 0, "timed player stalled")
            await disable()
            event("stopped")
            exit(0)
        }

        require(guidanceVisible && reader.needsAccess && !errorVisible, "missing startup guidance")
        let pane = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")!
        let setup: [WorkspaceRequest] = [.access, .open(pane)]
        let tall = content.bounds.height
        click("Enable Voice")
        await wait(2, "expected the permission request and Settings") { requests == setup }
        setAccess(false)
        try? await Task.sleep(for: .milliseconds(250))
        require(!reader.enabled && guidanceVisible && passes == 0 && spoken.isEmpty && requests == setup,
                "return without granting access")
        click("Enable Voice")
        await wait(2, "wrong permission request or Settings on retry") { requests == setup + setup }
        // Keep Settings in front. No activation notification or extra click.
        authorized = true
        await wait(2, "grant did not start reading in background") {
            reader.enabled && passes > 0 && !guidanceVisible && content.bounds.height < tall
        }
        require(!errorVisible && requests == setup + setup, "unexpected action on grant")
        await disable()
        let stoppedAt = passes
        setAccess(true)
        try? await Task.sleep(for: .milliseconds(600))
        require(!reader.enabled && passes == stoppedAt, "unchanged grant overrode manual stop")
        let normalHeight = content.bounds.height
        require(content.bounds.width <= 212 && normalHeight <= 150 && tall > normalHeight + 100,
                "expected compact controls that expand for guidance")
        require(!isAvailable("Pause") && !isAvailable("Replay Last Reply"), "nothing to pause or replay yet")
        log("PASS simulated permission request and Settings twice, auto-enable on grant and manual stop")

        // Force the test icon to move, then put it back. No external menu items are queried.
        let initialLength = item.length
        let initialWidth = icon.bounds.width
        for width in [initialWidth.rounded(.down) + 38, initialLength] {
            item.length = width
            await wait(2, "test status item did not resize") {
                width == initialLength ? icon.bounds.width == initialWidth : icon.bounds.width > initialWidth
            }
            try? await Task.sleep(for: .milliseconds(250))
            _ = checkControl("Enable Voice")
        }
        log("PASS alignment after menu bar movement")

        // Force the body left as if the status item were near the right edge.
        guard let bar = icon.window, let screen = bar.screen else { log("FAIL no status screen"); exit(1) }
        let anchor = bar.convertToScreen(icon.convert(icon.bounds, to: nil))
        let limited = panel.frame.offsetBy(dx: -120, dy: 0)
        panel.align(under: anchor, in: limited)
        require(abs(panel.frame.maxX - limited.maxX) <= 0.5, "popup off screen")
        checkArrow(panel, under: anchor)
        panel.align(under: anchor, in: screen.visibleFrame)

        await clickAndCheckMenu(picker, "missing non-interactive Select voice heading") { menu in
            guard let first = menu.items.first else { return false }
            return first.title == "Select voice:" && first.isSectionHeader && !first.isEnabled && !first.isHidden
        }
        require(panel.isKeyWindow && picker.titleOfSelectedItem == "Heart", "opening menu changed selection or focus")
        panel.resignKey()
        await wait(1, "losing focus did not dismiss controls") { !panel.isVisible }
        await openControls()
        panel.cancelOperation(nil)
        await wait(1, "Escape did not dismiss controls") { !panel.isVisible }
        await openControls()
        log("PASS edge alignment, menu heading, focus loss and Escape")

        let regular = "A regular reply wins."
        let empty = Fixture.image([" "])
        frames = [yes, CapsuleFixtures.frame("Thinking...", fitted: true), empty, Fixture.image([regular])]
        await choose(.michael)
        let passBeforeEnabling = passes
        click("Enable Voice")
        await wait(1, "enabled without speech") { reader.enabled && passes > passBeforeEnabling }
        try? await Task.sleep(for: .milliseconds(100))
        _ = checkControl("Disable Voice")
        require(barLevels.isEmpty && spoken.isEmpty, "bars moving during idle OCR")
        // Vision prepares its models separately for each new app ID, which can take more than 10 seconds.
        await wait(30, "first fixture OCR did not finish") { observedText == regular }
        postClick(icon)
        await wait(1, "icon did not dismiss popup") { !panel.isVisible }
        let hiddenPass = passes
        await wait(2, "dismissal stopped reading") { passes > hiddenPass && reader.enabled }
        await openControls()
        require(picker.titleOfSelectedItem == "Michael", "reopening lost voice selection")
        await wait(10, "normal panel priority") { spoken.count == 1 }
        require(spoken == [regular] && voices == [.michael] && reader.enabled, "priority or voice")
        await wait(2, "no varying playback levels in bars") {
            player?.isPlaying == true && barLevels.count >= 3 && Set(barLevels).count >= 3
        }
        await openControls()
        _ = checkControl("Disable Voice")
        await wait(6, "regular audio or bars did not finish") { player?.isPlaying != true && barLevels.isEmpty }
        log("PASS menu bar, compact geometry, background reading, dropdown, idle, speaking and natural completion")
        await choose(.heart)
        frames = [sample]
        await wait(5, "sample reply playback") { spoken.count == 2 }
        require(spoken.last == CapsuleFixtures.sampleReply && voices.last == .heart, "sample reply or voice change")
        await wait(6, "sample audio did not finish") { player?.isPlaying != true }
        start = ProcessInfo.processInfo.systemUptime
        frames = [yes]
        await wait(4, "short reply recognition") { observedText == CapsuleFixtures.shortReply }
        log("Short reply recognized")
        await wait(5, "short playback") { spoken.count == 3 }
        require(spoken.last == CapsuleFixtures.shortReply, "wrong short reply")
        frames = [empty]
        await wait(2, "missing frame") { observedText == nil }
        frames = [CapsuleFixtures.frame("Yes, it works!", offset: -8, transparent: true, fitted: true)]
        await wait(3, "motion and punctuation") { observedText == "Yes, it works!" }
        try? await Task.sleep(for: .milliseconds(1600))
        require(spoken.count == 3, "duplicate speech")
        frames = [CapsuleFixtures.frame("The next update is ready.", fitted: true),
                  CapsuleFixtures.frame("Open settings", fitted: true)]
        await wait(3, "rejected controls") { observedText == nil }
        try? await Task.sleep(for: .milliseconds(1300))
        require(spoken.count == 3, "status reached speech")
        log("PASS normal priority, sample and short replies, voice change, motion, dedup and controls")

        frames = [CapsuleFixtures.frame("Sure!", fitted: true)]
        await wait(5, "one-word playback") { spoken.count == 4 }
        require(spoken.last == "Sure!", "wrong one-word answer")
        await wait(1, "bars did not start for stop check") { !barLevels.isEmpty && player?.isPlaying == true }
        await disable()
        frames = [yes]
        click("Enable Voice")
        await wait(3, "restart") { reader.enabled && observedText == CapsuleFixtures.shortReply }
        await disable()
        try? await Task.sleep(for: .milliseconds(800))
        require(spoken.count == 4, "cancelled result escaped")
        failures = 3
        click("Enable Voice")
        await wait(4, "persistent error not surfaced") {
            !reader.enabled && errorVisible && content.bounds.height > normalHeight
        }
        // onAppear precedes the window resize. Post the retry after the button moves.
        try? await Task.sleep(for: .milliseconds(250))
        setAccess(true)
        require(!reader.enabled && errorVisible, "activation retried a persistent error")
        log("Error displayed, retrying after layout")
        frames = [yes]
        failures = 1
        click("Enable Voice")
        await wait(1, "retry click did not enable") { reader.enabled }
        // Only a successful scan after the failure can recognize the reply. Remove it
        // before the third sighting so that it isn't spoken.
        await wait(3, "retry after failure") {
            reader.enabled && !errorVisible && failures == 0 && observedText == CapsuleFixtures.shortReply
        }
        frames = [empty]
        try? await Task.sleep(for: .milliseconds(600))
        require(reader.enabled, "transient error stopped input")
        setAccess(false)
        await wait(2, "access loss did not stop") { !reader.enabled && guidanceVisible }
        let revokedAt = passes
        setAccess(true)
        await wait(2, "restored permission did not restart reading") {
            reader.enabled && passes > revokedAt && !guidanceVisible
        }
        require(spoken.count == 4, "unexpected speech on access change")
        await disable()
        require(requests == setup + setup, "unexpected permission or Settings request")
        log("PASS one button, cancellation, transient and persistent errors, access loss and recovery")

        frames = [sample]
        click("Enable Voice")
        await wait(6, "reply for the pause check") { spoken.count == 5 && player?.isPlaying == true }
        await clickPlayback("Pause")
        await wait(1, "pause did not stop playback and bars") {
            player?.isPlaying == false && barLevels.isEmpty && isAvailable("Resume")
        }
        let pausedAt = player?.currentTime
        try? await Task.sleep(for: .milliseconds(400))
        require(player?.isPlaying == false && player?.currentTime == pausedAt && reader.enabled, "pause did not hold")
        for (position, speeds) in [(0.5, Float(1.3)...1.45), (0.99, 2...2)] {
            postClick(slider, position: position)
            await wait(1, "speed selection") { speeds.contains(reader.speed) && player?.rate == reader.speed }
            log("Speed \(reader.speed)")
        }
        require(player?.isPlaying == false, "changing the speed ended the pause")
        await clickPlayback("Resume")
        await wait(1, "resume did not continue") { player?.isPlaying == true && player?.rate == 2 }
        await wait(6, "resumed audio did not finish") { player?.isPlaying != true && !isAvailable("Pause") }
        await clickPlayback("Replay Last Reply")
        await wait(4, "no replay") { spoken.count == 6 && player?.isPlaying == true }
        require(spoken.last == CapsuleFixtures.sampleReply && player?.rate == 2, "wrong reply or speed in replay")
        await clickPlayback("Replay Last Reply")
        await wait(4, "no replay from the start") { spoken.count == 7 && player?.isPlaying == true }
        await disable()
        require(!isAvailable("Pause"), "nothing to pause after stopping")
        await clickPlayback("Replay Last Reply")
        await wait(9, "no replay while reading is off") { spoken.count == 8 && player?.isPlaying == true }
        require(!reader.enabled, "replay turned reading on")
        await wait(6, "last replay did not finish") { player?.isPlaying != true }
        await choose(.nicole)
        let nextLaunch = Reader()
        require(nextLaunch.voice == .nicole && nextLaunch.speed == 2 && nextLaunch.speech.speed == 2,
                "voice or speed not saved")
        log("PASS pause, resume, speed, replay and saved settings")
        await clickAndCheckMenu(icon, right: true, "missing right-click Quit command") { menu in
            let quit = menu.item(withTitle: "Quit Skydive Text to Speech")
            return quit?.action == #selector(NSApplication.terminate(_:)) && quit?.target === NSApp
        }
        await wait(2, "right-click did not dismiss controls") { !panel.isVisible }
        log("PASS right-click Quit targets this app, dismissed without quitting")
        log("PASS Skydive Text to Speech UI")
        exit(0)
    }
}
